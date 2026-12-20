internal import AlParse

/// Target conditions without a preprocessor. `Target.os`, `Target.arch`, `Target.environment`, `Target.pointerBits`
/// and `Target.isDebug` are facts of the target being compiled, known before type checking. A condition built
/// from them folds to `true` or `false` here; `pruneDecidedBranches` then keeps only the chosen branch, after
/// both branches were checked.
extension Checker {
    /// The compiler-provided namespace of target facts.
    static let targetNamespace = "Target"
    /// Diagnostic code of a misused target fact.
    static let targetCode = "target"

    /// The value of one target fact.
    enum TargetFactValue {
        /// One of a closed set of names (`Target.os` is `.macOS`, `.iOS` or `.linux`).
        case symbol(String, among: [String])
        case integer(Int64)
        case boolean(Bool)
    }

    static func targetFact(_ name: String, in target: TargetFacts) -> TargetFactValue? {
        switch name {
            case "os":
                .symbol("\(target.os)", among: TargetFacts.OperatingSystem.allCases.map { "\($0)" })
            case "arch":
                .symbol("\(target.arch)", among: TargetFacts.Architecture.allCases.map { "\($0)" })
            case "environment":
                .symbol("\(target.environment)", among: TargetFacts.Environment.allCases.map { "\($0)" })
            case "pointerBits": .integer(Int64(target.pointerBits))
            case "isDebug": .boolean(target.isDebug)
            default: nil
        }
    }

    /// Replaces target facts by their values for `target`, and reports whether the module read any.
    static func foldTargetFacts(
        _ module: ModuleFile,
        target: TargetFacts,
        diagnostics: inout [CheckDiagnostic]
    ) -> (module: ModuleFile, readsTarget: Bool) {
        let found = TargetDiagnostics()
        let folder = ExprRewriter { foldTargetExpr($0, target: target, found: found) }
        // What is still a fact after folding was used where no value exists for it.
        let leftovers = ExprRewriter { expr in
            guard case .member(.ident(targetNamespace), let name) = expr else { return expr }
            found.reads = true
            switch targetFact(name, in: target) {
                case .symbol:
                    found.report(
                        "'Target.\(name)' can only be compared with '==' or '!=' or be the subject of a 'switch': it has no run-time value"
                    )
                case nil where name == "minimumOS":
                    found.report("'Target.minimumOS' is not available yet: availability checks are not implemented")
                case nil:
                    found.report(
                        "'Target' has no fact '\(name)' (os, arch, environment, pointerBits, isDebug)"
                    )
                default: break
            }
            return .boolLit(false)
        }
        let localStart = min(module.localDeclStartIndex, module.declarations.count)
        let declarations = module.declarations.enumerated()
            .map { index, decl -> Decl in
                // An imported module is reported when it is compiled itself.
                found.reports = index >= localStart
                found.owner = declaredName(decl)
                if found.reports, found.owner == targetNamespace || bindsTargetName(decl) {
                    found.report("'Target' is reserved: it names the facts of the compilation target")
                }
                return leftovers.decl(folder.decl(decl))
            }
        diagnostics += found.messages.map {
            CheckDiagnostic(message: $0.text, functionName: $0.owner, code: targetCode)
        }
        let folded = ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: declarations,
            syntax: module.syntax,
            localDeclStartIndex: module.localDeclStartIndex,
            isTrustedStdlib: module.isTrustedStdlib
        )
        return (folded, found.reads)
    }

    /// Whether anything inside `decl` is named `Target`: a parameter, a local, a loop or closure variable, a
    /// pattern binding, a generic parameter or a constant. Any of them would be read as the namespace.
    private static func bindsTargetName(_ decl: Decl) -> Bool {
        if binds([targetNamespace], in: decl) { return true }
        let carrier = constantPrefix + targetNamespace
        switch decl {
            case .function(let d): return d.name == carrier
            case .structDecl(let d): return d.methods.contains { $0.name == carrier }
            case .enumDecl(let d): return d.methods.contains { $0.name == carrier }
            case .actorDecl(let d): return d.methods.contains { $0.name == carrier }
            case .extendDecl(let d): return d.methods.contains { $0.name == carrier }
            default: return false
        }
    }

    /// Whether `decl` introduces a binding with one of `names`: a parameter, a local, a loop or closure variable,
    /// a pattern or catch binding, or a generic parameter.
    static func binds(_ names: Set<String>, in decl: Decl) -> Bool {
        func binds(_ functions: [FunctionDecl]) -> Bool {
            functions.contains { function in
                function.params.contains { names.contains($0.name) }
                    || function.genericParams.contains { names.contains($0.name) }
                    || Checker.binds(names, in: function.body)
            }
        }
        func bindsTest(_ test: TestDecl) -> Bool {
            test.paramName.map(names.contains) == true || Checker.binds(names, in: test.body)
        }
        switch decl {
            case .function(let d): return binds([d])
            case .structDecl(let d): return binds(d.methods) || d.genericParams.contains { names.contains($0.name) }
            case .enumDecl(let d): return binds(d.methods)
            case .actorDecl(let d): return binds(d.methods)
            case .extendDecl(let d): return binds(d.methods)
            case .protocolDecl(let d): return binds(d.requirements)
            case .testDecl(let d): return bindsTest(d)
            case .suiteDecl(let d): return d.tests.contains(where: bindsTest)
            default: return false
        }
    }

    private static func binds(_ names: Set<String>, in body: BlockExpr) -> Bool {
        var bound = false
        ExprWalker.visitAll(
            body,
            onStmt: { stmt in
                switch stmt {
                    case .letBind(let name, _, _), .varBind(let name, _, _), .asyncLetBind(let name, _, _),
                        .ghostBind(let name, _, _):
                        bound = bound || names.contains(name)
                    case .forRange(let loop): bound = bound || names.contains(loop.binding)
                    case .forIn(let loop): bound = bound || names.contains(loop.binding)
                    default: break
                }
            },
            onExpr: { expr in
                switch expr {
                    case .closure(let params, _): bound = bound || params.contains(where: names.contains)
                    case .doCatch(_, let binding, _): bound = bound || binding.map(names.contains) == true
                    case .switchExpr(_, let arms):
                        for case .enumCase(_, let bindings) in arms.flatMap(\.patterns) {
                            bound = bound || bindings.contains(where: names.contains)
                        }
                    default: break
                }
            }
        )
        return bound
    }

    private static func declaredName(_ decl: Decl) -> String? {
        switch decl {
            case .function(let d): d.name
            case .structDecl(let d): d.name
            case .enumDecl(let d): d.name
            case .actorDecl(let d): d.name
            case .protocolDecl(let d): d.name
            case .extendDecl(let d): d.targetTypeName
            default: nil
        }
    }

    /// One bottom-up step: children are already folded.
    private static func foldTargetExpr(_ expr: Expr, target: TargetFacts, found: TargetDiagnostics) -> Expr {
        switch expr {
            case .member(.ident(targetNamespace), let name):
                found.reads = true
                switch targetFact(name, in: target) {
                    case .integer(let value): return .intLit(value)
                    case .boolean(let value): return .boolLit(value)
                    default: return expr  // a symbol is decided by its comparison or its switch
                }
            case .binary(let op, let lhs, let rhs) where op == .eq || op == .ne:
                let sides: (fact: String, other: Expr)? =
                    if case .member(.ident(targetNamespace), let name) = lhs {
                        (name, rhs)
                    } else if case .member(.ident(targetNamespace), let name) = rhs {
                        (name, lhs)
                    } else {
                        nil
                    }
                if let sides, case .symbol(let value, let all) = targetFact(sides.fact, in: target),
                    case .contextualMember(let wanted, nil) = sides.other
                {
                    guard all.contains(wanted) else {
                        found.report(unknownSymbol(wanted, fact: sides.fact, among: all))
                        return .boolLit(false)
                    }
                    return .boolLit((value == wanted) == (op == .eq))
                }
                return foldDecided(expr)
            case .switchExpr(.member(.ident(targetNamespace), let name), let arms):
                guard case .symbol(let value, let all) = targetFact(name, in: target) else { return expr }
                return targetSwitch(fact: name, value: value, among: all, arms: arms, found: found)
            default:
                return foldDecided(expr)
        }
    }

    private static func unknownSymbol(_ wanted: String, fact: String, among all: [String]) -> String {
        "'Target.\(fact)' has no case '.\(wanted)' (\(all.map { ".\($0)" }.joined(separator: ", ")))"
    }

    /// Operators whose operands are all decided. An operand that is not a literal is left in place, whatever the
    /// other one is: it has not been type-checked yet. `pruneDecidedBranches` simplifies those after checking.
    private static func foldDecided(_ expr: Expr) -> Expr {
        switch expr {
            case .unary(.not, .boolLit(let value)): .boolLit(!value)
            case .binary(.and, .boolLit(let lhs), .boolLit(let rhs)): .boolLit(lhs && rhs)
            case .binary(.or, .boolLit(let lhs), .boolLit(let rhs)): .boolLit(lhs || rhs)
            case .binary(.eq, .boolLit(let lhs), .boolLit(let rhs)): .boolLit(lhs == rhs)
            case .binary(.ne, .boolLit(let lhs), .boolLit(let rhs)): .boolLit(lhs != rhs)
            case .binary(.eq, .intLit(let lhs), .intLit(let rhs)): .boolLit(lhs == rhs)
            case .binary(.ne, .intLit(let lhs), .intLit(let rhs)): .boolLit(lhs != rhs)
            case .binary(.lt, .intLit(let lhs), .intLit(let rhs)): .boolLit(lhs < rhs)
            case .binary(.le, .intLit(let lhs), .intLit(let rhs)): .boolLit(lhs <= rhs)
            case .binary(.gt, .intLit(let lhs), .intLit(let rhs)): .boolLit(lhs > rhs)
            case .binary(.ge, .intLit(let lhs), .intLit(let rhs)): .boolLit(lhs >= rhs)
            default: expr
        }
    }

    /// `switch Target.os { … }` becomes a chain of decided `if`s, so every arm is still type-checked. The switch
    /// must name every case or have a default: on a new target, each such switch is a place to port.
    private static func targetSwitch(
        fact: String,
        value: String,
        among all: [String],
        arms: [SwitchArm],
        found: TargetDiagnostics
    ) -> Expr {
        var covered: Set<String> = []
        var hasDefault = false
        var decided: [(matches: Bool, body: BlockExpr)] = []
        for arm in arms {
            if hasDefault {
                found.report("the default of 'switch Target.\(fact)' must be its last case")
            }
            if arm.guardExpr != nil {
                found.report("a case of 'switch Target.\(fact)' cannot have a guard: nest an 'if' in its body")
            }
            var matches = arm.isDefault
            hasDefault = hasDefault || arm.isDefault
            for pattern in arm.patterns {
                switch pattern {
                    case .wildcard:
                        matches = true
                        hasDefault = true
                    case .enumCase(let name, let bindings) where bindings.isEmpty && all.contains(name):
                        if !covered.insert(name).inserted {
                            found.report("'switch Target.\(fact)' names '.\(name)' twice")
                        }
                        matches = matches || name == value
                    case .enumCase(let name, _) where all.contains(name):
                        found.report("a case of 'switch Target.\(fact)' binds nothing: write '.\(name)'")
                    case .enumCase(let name, _):
                        found.report(unknownSymbol(name, fact: fact, among: all))
                    default:
                        found.report("a case of 'switch Target.\(fact)' must be one of its cases, such as '.\(value)'")
                }
            }
            decided.append((matches, arm.body))
        }
        let missing = all.filter { !covered.contains($0) }
        if !hasDefault, !missing.isEmpty {
            found.report(
                "'switch Target.\(fact)' must cover every case or have a default: missing "
                    + missing.map { ".\($0)" }.joined(separator: ", ")
            )
        }
        guard var chain = decided.last.map({ blockValue($0.body) }) else {
            return .block(BlockExpr(statements: [], trailingExpr: nil))
        }
        // A switch takes its first matching arm; with every case covered, the last arm needs no test.
        for arm in decided.dropLast().reversed() {
            chain = .ifExpr(
                cond: .boolLit(arm.matches),
                thenBranch: arm.body,
                elseBranch: BlockExpr(statements: [], trailingExpr: chain)
            )
        }
        return chain
    }

    /// Keeps only the chosen branch of every `if` whose condition is decided. Run after checking, so the branch
    /// that is dropped was still type-checked; what reaches the verifier and the code generators is the code of
    /// this target only.
    static func pruneDecidedBranches(decided: [(condition: Expr, value: Bool)] = []) -> ExprRewriter {
        ExprRewriter { expr in
            if !decided.isEmpty, case .ifExpr(let condition, let thenBranch, let elseBranch) = expr,
                let taken = decided.first(where: { $0.condition == condition })?.value
            {
                return blockValue(taken ? thenBranch : elseBranch ?? BlockExpr(statements: [], trailingExpr: nil))
            }
            switch expr {
                // Operands that short-circuit evaluation never reaches, and operands that decide nothing.
                case .binary(.and, .boolLit(false), _): return .boolLit(false)
                case .binary(.or, .boolLit(true), _): return .boolLit(true)
                case .binary(.and, .boolLit(true), let rhs), .binary(.or, .boolLit(false), let rhs): return rhs
                case .binary(.and, let lhs, .boolLit(true)), .binary(.or, let lhs, .boolLit(false)): return lhs
                default: break
            }
            guard case .ifExpr(.boolLit(let taken), let thenBranch, let elseBranch) = expr else { return expr }
            return blockValue(taken ? thenBranch : elseBranch ?? BlockExpr(statements: [], trailingExpr: nil))
        }
    }

    /// The result of a check: the selected code with the tables built while checking all of it.
    static func checkedModule(
        _ selected: (module: ModuleFile, structs: [StructDecl], functions: [FunctionDecl]),
        meta: ModuleMetadata,
        semantics: SemanticSideTable,
        on target: (facts: TargetFacts, isRead: Bool),
        testInfo: (paramTypes: [Int: AlType], voidOrdinals: Set<Int>) = ([:], [])
    ) -> CheckedModule {
        let invariants = collectTypeInvariants(module: selected.module, specialized: selected.structs).invariants
        var outModule = selected.module
        if meta.diagnostics.isEmpty && !meta.protocolAxioms.isEmpty {
            let propTests = synthesizeAxiomPropertyTests(
                axioms: meta.protocolAxioms,
                structLayouts: meta.structLayouts,
                structInvariants: invariants
            )
            if !propTests.isEmpty {
                outModule = ModuleFile(
                    policy: outModule.policy,
                    isSeam: outModule.isSeam,
                    name: outModule.name,
                    imports: outModule.imports,
                    declarations: outModule.declarations + propTests,
                    syntax: outModule.syntax,
                    localDeclStartIndex: outModule.localDeclStartIndex,
                    isTrustedStdlib: outModule.isTrustedStdlib
                )
            }
        }
        return CheckedModule(
            module: outModule,
            diagnostics: presentConstantDiagnostics(resolvingSendableBounds(meta.diagnostics, meta: meta)),
            functionTypes: meta.fnSigs,
            structLayouts: meta.structLayouts,
            enumLayouts: meta.enumLayouts,
            specializedStructs: selected.structs,
            specializedFunctions: selected.functions,
            semantics: semantics,
            target: target.facts,
            readsTarget: target.isRead,
            testParamTypes: testInfo.paramTypes,
            voidTestOrdinals: testInfo.voidOrdinals,
            structInvariants: invariants,
            protocolAxioms: meta.protocolAxioms
        )
    }

    /// A block as an expression; a block that is only a value is that value.
    private static func blockValue(_ block: BlockExpr) -> Expr {
        if block.statements.isEmpty, !block.isUnsafe, let only = block.trailingExpr { return only }
        return .block(block)
    }

    /// The checked module as it goes to the verifier and the code generators: both branches of a decided
    /// condition were checked, only the chosen one is kept.
    static func selectingDecidedBranches(
        _ module: ModuleFile,
        specializedStructs: [StructDecl],
        specializedFunctions: [FunctionDecl],
        decided recorded: [String: ConditionValues]
    ) -> (module: ModuleFile, structs: [StructDecl], functions: [FunctionDecl]) {
        let literals = pruneDecidedBranches()
        let decided = recorded.mapValues(decidedConditions).filter { !$0.value.isEmpty }
        func selected(_ function: FunctionDecl, as qualified: String) -> FunctionDecl {
            guard let conditions = decided[qualified] else { return literals.function(function) }
            return pruneDecidedBranches(decided: conditions).function(literals.function(function))
        }
        func methods(_ owner: String, _ list: [FunctionDecl]) -> [FunctionDecl] {
            list.map { selected($0, as: "\(owner).\($0.name)") }
        }
        func selected(_ decl: Decl) -> Decl {
            guard !decided.isEmpty else { return literals.decl(decl) }
            switch decl {
                case .function(let d): return .function(selected(d, as: d.name))
                case .structDecl(let d):
                    guard
                        case .structDecl(let pruned) = literals.decl(
                            .structDecl(d.withMembers(fields: d.fields, methods: []))
                        )
                    else { return decl }
                    return .structDecl(pruned.withMembers(fields: pruned.fields, methods: methods(d.name, d.methods)))
                case .enumDecl(let d): return .enumDecl(d.withMethods(methods(d.name, d.methods)))
                case .actorDecl(let d):
                    return .actorDecl(d.withMembers(fields: d.fields, methods: methods(d.name, d.methods)))
                case .extendDecl(let d): return .extendDecl(d.withMethods(methods(d.targetTypeName, d.methods)))
                default: return literals.decl(decl)
            }
        }
        let structs = specializedStructs.compactMap { decl -> StructDecl? in
            if case .structDecl(let pruned) = selected(.structDecl(decl)) { pruned } else { nil }
        }
        let selectedModule = ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: module.declarations.map(selected),
            syntax: module.syntax,
            localDeclStartIndex: module.localDeclStartIndex,
            isTrustedStdlib: module.isTrustedStdlib
        )
        return (selectedModule, structs, specializedFunctions.map { selected($0, as: $0.name) })
    }
}

/// Collects the reports of one target-fact pass, with the declaration each belongs to.
private final class TargetDiagnostics {
    var reports = true
    var reads = false
    var owner: String?
    var messages: [(owner: String?, text: String)] = []
    private var seen: Set<String> = []

    func report(_ text: String) {
        guard reports, seen.insert("\(owner ?? "")|\(text)").inserted else { return }
        messages.append((owner, text))
    }
}
