public import AlParse

/// Wave 4: Two-Tier Macro Expander (Tier-0 Hygienic Declarative + Built-in Attached Macros).
///
/// Expands BEFORE `AlCheck` and `AlVerify` so every generated line is type-checked,
/// ownership-checked, constant-time-audited, and `FormalSAT`-verified as plain `al`:
/// 1. Declarative `macro name(p1, p2) = expr` and freestanding `@expect(...)` / `@require(...)`.
/// 2. `@Observable` and `@Observable(.notifying)` (with `@ObservationIgnored` field exclusion),
///    generating inline branchless backing fields + getters/setters updating `obs_revision` & `obs_dirty`.
/// 3. `@propertyWrapper` lowered through the exact same Tier-0 macro pass (`_field` backing storage,
///    `field` computed `get`/`set`, optional `projectedField` accessor when `projectedValue` exists).
/// 4. `@resultBuilder` rewriting decorated function bodies into `Builder.buildBlock(...)`.
extension Checker {
    /// Expands all Tier-0 declarative macros, `@Observable`, `@propertyWrapper`, and `@resultBuilder`
    /// declarations in `module`, returning plain core `al` AST ready for `AlCheck` & `AlVerify`.
    /// Expands all Tier-0 declarative macros, `@Observable`, `@propertyWrapper`, and `@resultBuilder`
    /// declarations in `module`, returning plain core `al` AST ready for `AlCheck` & `AlVerify`.
    public static func expandMacros(
        in module: ModuleFile,
        diagnostics: inout [CheckDiagnostic]
    ) -> ModuleFile {
        // 1. Collect user declarative macros (`macro foo(a, b) = expr`), `@propertyWrapper`, and `@resultBuilder` structs.
        var userMacros: [String: MacroDecl] = [:]
        var propertyWrappers: [String: StructDecl] = [:]
        var resultBuilders: Set<String> = []
        var hasAttachedMacroWork = false
        for decl in module.declarations {
            switch decl {
                case .macroDecl(let m):
                    userMacros[m.name] = m
                    hasAttachedMacroWork = true
                case .structDecl(let s):
                    if !s.attributes.isEmpty || s.fields.contains(where: { !$0.attributes.isEmpty }) {
                        hasAttachedMacroWork = true
                    }
                    if s.attributes.contains(where: { $0.name == "propertyWrapper" }) {
                        propertyWrappers[s.name] = s
                    }
                    if s.attributes.contains(where: { $0.name == "resultBuilder" }) {
                        resultBuilders.insert(s.name)
                    }
                case .enumDecl(let e):
                    if !e.attributes.isEmpty { hasAttachedMacroWork = true }
                case .function(let fn):
                    if !fn.attributes.isEmpty { hasAttachedMacroWork = true }
                default: break
            }
        }

        // O(1) fast path: when no macros/attributes exist in a single-file module and its source bytes
        // contain no `@` (`0x40`), skip the full `ExprRewriter` AST walk with zero allocations!
        if !hasAttachedMacroWork,
            module.localDeclStartIndex == 0,
            let syntax = module.syntax,
            !syntax.sourceBytes.contains(0x40)
        {
            return module
        }

        // 2. Expand attached macros on structs & functions, and drop raw `macroDecl` templates.
        var removedBeforeLocal = 0
        var expandedDecls: [Decl] = []
        for (idx, decl) in module.declarations.enumerated() {
            switch decl {
                case .macroDecl:
                    if idx < module.localDeclStartIndex { removedBeforeLocal += 1 }
                    continue
                case .structDecl(let s):
                    let expanded = expandStructMacros(
                        s,
                        propertyWrappers: propertyWrappers,
                        resultBuilders: resultBuilders,
                        diagnostics: &diagnostics
                    )
                    expandedDecls.append(.structDecl(expanded))
                case .enumDecl(let e):
                    expandedDecls.append(.enumDecl(expandEnumMacros(e)))
                case .function(let fn):
                    expandedDecls.append(.function(expandFunctionResultBuilder(fn, resultBuilders: resultBuilders)))
                default:
                    expandedDecls.append(decl)
            }
        }

        // Rewriting `m.inner.x = 42` on `@Observable` structs (where `inner` is a tracked computed property
        // backed by `__obs_backing_inner`): mutate `m.__obs_backing_inner.x = 42` AND bump `__obs_version`/`__obs_dirty_mask`!
        let obsTrackedFields = collectObservableTrackedFieldBits(in: expandedDecls)
        if !obsTrackedFields.isEmpty {
            expandedDecls = rewriteObservableNestedWrites(in: expandedDecls, trackedBits: obsTrackedFields)
        }

        // 3. Expand freestanding `@name(...)` macro invocations (Tier-0 declarative + Tier-1 MacroSandboxVM).
        final class DiagBox { var list: [CheckDiagnostic] = [] }
        let diagBox = DiagBox()
        let exprRewriter = ExprRewriter { expr in
            expandFreestandingExpr(expr, userMacros: userMacros, diagnostics: &diagBox.list)
        }
        let finalDecls = expandedDecls.map { exprRewriter.decl($0) }
        diagnostics.append(contentsOf: diagBox.list)
        return ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: finalDecls,
            syntax: module.syntax,
            localDeclStartIndex: max(0, module.localDeclStartIndex - removedBeforeLocal),
            isTrustedStdlib: module.isTrustedStdlib
        )
    }

    private static func expandStructMacros(
        _ s: StructDecl,
        propertyWrappers: [String: StructDecl],
        resultBuilders: Set<String>,
        diagnostics: inout [CheckDiagnostic]
    ) -> StructDecl {
        var fields = s.fields
        var methods = s.methods.map { expandFunctionResultBuilder($0, resultBuilders: resultBuilders) }
        var conformances = s.conformances

        // Tier-0 @propertyWrapper expansion (`_prop` backing + `prop` get/set + optional projected accessor).
        (fields, methods) = expandPropertyWrappers(
            structName: s.name,
            fields: fields,
            methods: methods,
            propertyWrappers: propertyWrappers
        )

        // Tier-0 @Equatable / @Hashable / @OptionSet / @Codable protocol synthesis!
        (fields, methods, conformances) = expandSynthesizedProtocolMacros(
            s,
            fields: fields,
            methods: methods,
            conformances: conformances
        )

        // Tier-0 @Observable / @Observable(.notifying) expansion!
        if let obsAttr = s.attributes.first(where: { $0.name == "Observable" }) {
            let isNotifying = obsAttr.args.contains { arg in
                if case .contextualMember(let name, _) = arg.value { return name == "notifying" }
                return false
            }
            (fields, methods) = expandObservableStruct(
                s,
                fields: fields,
                methods: methods,
                isNotifying: isNotifying,
                diagnostics: &diagnostics
            )
        }

        return StructDecl(
            visibility: s.visibility,
            isLinear: s.isLinear,
            isPacked: s.isPacked,
            isLocal: s.isLocal,
            isImportedSpecialization: s.isImportedSpecialization,
            isolation: s.isolation,
            name: s.name,
            genericParams: s.genericParams,
            conformances: conformances,
            typeAliases: s.typeAliases,
            fields: fields,
            methods: methods,
            invariants: s.invariants,
            attributes: s.attributes
        )
    }

    /// Expands `@Observable` and `@Observable(.notifying)` via Tier-0 macro rules:
    /// tracked stored `var` fields become private `_field` backing storage + inline `get`/`set` accessors
    /// updating `__obs_version`, `__obs_dirty_mask` (and optional `__obs_notify_count`) branchlessly,
    /// while `@ObservationIgnored` fields stay direct stored fields with zero overhead.
    private static func expandObservableStruct(
        _ s: StructDecl,
        fields: [FieldDecl],
        methods: [FunctionDecl],
        isNotifying: Bool,
        diagnostics: inout [CheckDiagnostic]
    ) -> ([FieldDecl], [FunctionDecl]) {
        let u64Ty = TypeExpr.named(name: "u64", args: [])
        let boolTy = TypeExpr.named(name: "bool", args: [])
        var newFields: [FieldDecl] = []
        var newMethods = methods
        var trackedIndex = 0

        for f in fields {
            let isIgnored = f.attributes.contains { $0.name == "ObservationIgnored" }
            if !f.isMutable || isIgnored || f.name.hasPrefix("__obs_") {
                newFields.append(f)
                continue
            }
            if trackedIndex >= 64 {
                diagnostics.append(
                    CheckDiagnostic(
                        message:
                            "@Observable struct '\(s.name)' has more than 64 tracked stored fields, exceeding the 64-bit dirty-tracking limit",
                        functionName: s.name
                    )
                )
                newFields.append(f)
                continue
            }
            let backingName = "__obs_backing_\(f.name)"
            newFields.append(
                FieldDecl(
                    visibility: f.visibility,
                    isMutable: true,
                    name: backingName,
                    type: f.type,
                    defaultValue: f.defaultValue
                )
            )
            let bitMask = Int64(1) << trackedIndex
            newMethods.append(
                contentsOf: buildObservableFieldAccessors(
                    structName: s.name,
                    field: f,
                    backingName: backingName,
                    bitMask: bitMask,
                    isNotifying: isNotifying,
                    isolation: s.isolation
                )
            )
            trackedIndex += 1
        }

        newFields.append(contentsOf: observableTrackingFields(u64Ty: u64Ty, isNotifying: isNotifying))
        newMethods.append(
            contentsOf: buildObservableUtilityMethods(
                structName: s.name,
                visibility: s.visibility,
                isolation: s.isolation,
                u64Ty: u64Ty,
                boolTy: boolTy,
                isNotifying: isNotifying
            )
        )
        if let initFn = buildObservableMemberwiseInit(
            structDecl: s,
            originalFields: fields,
            existingMethods: methods,
            isNotifying: isNotifying
        ) {
            newMethods.append(initFn)
        }
        return (newFields, newMethods)
    }

    private static func buildObservableMemberwiseInit(
        structDecl s: StructDecl,
        originalFields: [FieldDecl],
        existingMethods: [FunctionDecl],
        isNotifying: Bool
    ) -> FunctionDecl? {
        guard !existingMethods.contains(where: { $0.name == "init" }) else { return nil }
        var params: [ParamDecl] = []
        var backingArgs: [CallArg] = []
        for f in originalFields where !f.name.hasPrefix("__obs_") {
            let isTracked = f.isMutable && !f.attributes.contains { $0.name == "ObservationIgnored" }
            params.append(
                ParamDecl(
                    externalLabel: f.name,
                    name: f.name,
                    mode: .borrow,
                    type: f.type,
                    defaultValue: f.defaultValue
                )
            )
            let fieldTarget = isTracked ? "__obs_backing_\(f.name)" : f.name
            backingArgs.append(CallArg(label: fieldTarget, mode: .borrow, value: .ident(f.name)))
        }
        guard !params.isEmpty else { return nil }
        backingArgs.append(CallArg(label: "__obs_version", mode: .borrow, value: .intLit(0)))
        backingArgs.append(CallArg(label: "__obs_dirty_mask", mode: .borrow, value: .intLit(0)))
        if isNotifying { backingArgs.append(CallArg(label: "__obs_notify_count", mode: .borrow, value: .intLit(0))) }
        let spec = SpecBlock(
            effects: [.noAlloc, .noRecursion],
            requires: [],
            ensures: [],
            invariants: [],
            limits: [],
            proves: []
        )
        return FunctionDecl(
            visibility: s.visibility,
            isolation: s.isolation,
            target: nil,
            name: "init",
            genericParams: [],
            params: params,
            returnType: .named(name: s.name, args: []),
            spec: spec,
            body: BlockExpr(
                statements: [],
                trailingExpr: .call(callee: .ident(s.name), genericArgs: [], args: backingArgs)
            )
        )
    }

    private static func observableTrackingFields(u64Ty: TypeExpr, isNotifying: Bool) -> [FieldDecl] {
        var out = [
            FieldDecl(
                visibility: .internal,
                isMutable: true,
                name: "__obs_version",
                type: u64Ty,
                defaultValue: .intLit(0)
            ),
            FieldDecl(
                visibility: .internal,
                isMutable: true,
                name: "__obs_dirty_mask",
                type: u64Ty,
                defaultValue: .intLit(0)
            )
        ]
        if isNotifying {
            out.append(
                FieldDecl(
                    visibility: .internal,
                    isMutable: true,
                    name: "__obs_notify_count",
                    type: u64Ty,
                    defaultValue: .intLit(0)
                )
            )
        }
        return out
    }

    private static func buildObservableFieldAccessors(
        structName: String,
        field: FieldDecl,
        backingName: String,
        bitMask: Int64,
        isNotifying: Bool,
        isolation: ActorIsolation
    ) -> [FunctionDecl] {
        let selfTy = TypeExpr.named(name: structName, args: [])
        let spec = SpecBlock(
            effects: [.noAlloc, .noRecursion],
            requires: [],
            ensures: [],
            invariants: [],
            limits: [],
            proves: []
        )
        let getter = FunctionDecl(
            visibility: field.visibility,
            isolation: isolation,
            target: nil,
            name: "__get_\(field.name)",
            genericParams: [],
            params: [ParamDecl(externalLabel: nil, name: "self", mode: .borrow, type: selfTy, defaultValue: nil)],
            returnType: field.type,
            spec: spec,
            body: BlockExpr(statements: [], trailingExpr: .member(base: .ident("self"), name: backingName))
        )
        let isScalarField: Bool
        if case .named(let tn, let args) = field.type, args.isEmpty, primitiveTypeNames.contains(tn) {
            isScalarField = true
        } else {
            isScalarField = false
        }
        let changedExpr: Expr =
            isScalarField
            ? .binary(.ne, .ident("newValue"), .member(base: .ident("self"), name: backingName))
            : .boolLit(true)
        let setStmts = observableSetterStatements(
            backingName: backingName,
            bitMask: bitMask,
            changedExpr: changedExpr,
            isNotifying: isNotifying
        )
        let setter = FunctionDecl(
            visibility: field.visibility,
            isolation: isolation,
            target: nil,
            name: "__set_\(field.name)",
            genericParams: [],
            params: [
                ParamDecl(externalLabel: nil, name: "self", mode: .mut, type: selfTy, defaultValue: nil),
                ParamDecl(externalLabel: "_", name: "newValue", mode: .borrow, type: field.type, defaultValue: nil)
            ],
            returnType: nil,
            spec: spec,
            body: BlockExpr(statements: setStmts, trailingExpr: nil)
        )
        return [getter, setter]
    }

    private static func observableSetterStatements(
        backingName: String,
        bitMask: Int64,
        changedExpr: Expr,
        isNotifying: Bool
    ) -> [Stmt] {
        let deltaExpr = Expr.ifExpr(
            cond: .ident("__obs_changed"),
            thenBranch: BlockExpr(statements: [], trailingExpr: .intLit(1)),
            elseBranch: BlockExpr(statements: [], trailingExpr: .intLit(0))
        )
        let bitExpr = Expr.ifExpr(
            cond: .ident("__obs_changed"),
            thenBranch: BlockExpr(statements: [], trailingExpr: .intLit(bitMask)),
            elseBranch: BlockExpr(statements: [], trailingExpr: .intLit(0))
        )
        var stmts: [Stmt] = [
            .letBind(name: "__obs_changed", type: .named(name: "bool", args: []), value: changedExpr),
            .memberAssign(target: "self", field: backingName, op: .set, value: .ident("newValue")),
            .memberAssign(
                target: "self",
                field: "__obs_version",
                op: .set,
                value: .binary(.addWrap, .member(base: .ident("self"), name: "__obs_version"), deltaExpr)
            ),
            .memberAssign(
                target: "self",
                field: "__obs_dirty_mask",
                op: .set,
                value: .binary(.bitOr, .member(base: .ident("self"), name: "__obs_dirty_mask"), bitExpr)
            )
        ]
        if isNotifying {
            stmts.append(
                .memberAssign(
                    target: "self",
                    field: "__obs_notify_count",
                    op: .set,
                    value: .binary(.addWrap, .member(base: .ident("self"), name: "__obs_notify_count"), deltaExpr)
                )
            )
        }
        return stmts
    }
}
