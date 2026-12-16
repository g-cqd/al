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
                if found.reports, found.owner == targetNamespace {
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

    /// Boolean structure over decided operands. Nothing is dropped here: an operand that a decided condition
    /// makes unreachable (`false && x`) stays until it has been type-checked, and goes in `pruneDecidedBranches`.
    private static func foldDecided(_ expr: Expr) -> Expr {
        switch expr {
            case .unary(.not, .boolLit(let value)): .boolLit(!value)
            case .binary(.and, .boolLit(true), let rhs): rhs
            case .binary(.and, let lhs, .boolLit(true)): lhs
            case .binary(.or, .boolLit(false), let rhs): rhs
            case .binary(.or, let lhs, .boolLit(false)): lhs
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
    static func pruneDecidedBranches() -> ExprRewriter {
        ExprRewriter { expr in
            // Operands that short-circuit evaluation never reaches.
            if case .binary(.and, .boolLit(false), _) = expr { return .boolLit(false) }
            if case .binary(.or, .boolLit(true), _) = expr { return .boolLit(true) }
            guard case .ifExpr(.boolLit(let taken), let thenBranch, let elseBranch) = expr else { return expr }
            return blockValue(taken ? thenBranch : elseBranch ?? BlockExpr(statements: [], trailingExpr: nil))
        }
    }

    /// The result of a check: the selected code with the tables built while checking all of it.
    static func checkedModule(
        _ selected: (module: ModuleFile, structs: [StructDecl], functions: [FunctionDecl]),
        meta: ModuleMetadata,
        semantics: SemanticSideTable,
        on target: (facts: TargetFacts, isRead: Bool)
    ) -> CheckedModule {
        CheckedModule(
            module: selected.module,
            diagnostics: presentConstantDiagnostics(meta.diagnostics),
            functionTypes: meta.fnSigs,
            structLayouts: meta.structLayouts,
            enumLayouts: meta.enumLayouts,
            specializedStructs: selected.structs,
            specializedFunctions: selected.functions,
            semantics: semantics,
            target: target.facts,
            readsTarget: target.isRead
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
        specializedFunctions: [FunctionDecl]
    ) -> (module: ModuleFile, structs: [StructDecl], functions: [FunctionDecl]) {
        let pruner = pruneDecidedBranches()
        let structs = specializedStructs.compactMap { decl -> StructDecl? in
            if case .structDecl(let pruned) = pruner.decl(.structDecl(decl)) { pruned } else { nil }
        }
        return (
            pruner.module(module, isTrustedStdlib: module.isTrustedStdlib), structs,
            specializedFunctions.map(pruner.function)
        )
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
