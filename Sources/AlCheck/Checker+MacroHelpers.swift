internal import AlParse

/// Tier-0 macro expansion helpers for `@Observable` utility methods, `@propertyWrapper`,
/// `@resultBuilder`, and freestanding `@macro(...)` expressions.
extension Checker {
    static func buildObservableUtilityMethods(
        structName: String,
        visibility: Visibility,
        isolation: ActorIsolation,
        u64Ty: TypeExpr,
        boolTy: TypeExpr,
        isNotifying: Bool
    ) -> [FunctionDecl] {
        let selfTy = TypeExpr.named(name: structName, args: [])
        let selfBorrow = ParamDecl(externalLabel: nil, name: "self", mode: .borrow, type: selfTy, defaultValue: nil)
        let selfMut = ParamDecl(externalLabel: nil, name: "self", mode: .mut, type: selfTy, defaultValue: nil)
        let pureSpec = SpecBlock(
            effects: [.noAlloc, .noRecursion],
            requires: [],
            ensures: [],
            invariants: [],
            limits: [],
            proves: []
        )

        func fieldGetter(_ prop: String, backing: String, rawName: Bool = false) -> FunctionDecl {
            FunctionDecl(
                visibility: visibility,
                isolation: isolation,
                target: nil,
                name: rawName ? prop : "__get_\(prop)",
                genericParams: [],
                params: [selfBorrow],
                returnType: u64Ty,
                spec: pureSpec,
                body: BlockExpr(statements: [], trailingExpr: .member(base: .ident("self"), name: backing))
            )
        }

        let clearDirty = FunctionDecl(
            visibility: visibility,
            isolation: isolation,
            target: nil,
            name: "__obs_clear_dirty",
            genericParams: [],
            params: [selfMut],
            returnType: nil,
            spec: pureSpec,
            body: BlockExpr(
                statements: [.memberAssign(target: "self", field: "__obs_dirty_mask", op: .set, value: .intLit(0))],
                trailingExpr: nil
            )
        )
        let fieldChanged = FunctionDecl(
            visibility: visibility,
            isolation: isolation,
            target: nil,
            name: "__obs_field_changed",
            genericParams: [],
            params: [
                selfBorrow,
                ParamDecl(externalLabel: "_", name: "bit", mode: .borrow, type: u64Ty, defaultValue: nil)
            ],
            returnType: boolTy,
            spec: SpecBlock(
                effects: [.noAlloc, .noRecursion],
                requires: [.binary(.lt, .ident("bit"), .intLit(64))],
                ensures: [],
                invariants: [],
                limits: [],
                proves: []
            ),
            body: BlockExpr(
                statements: [],
                trailingExpr: .binary(
                    .ne,
                    .binary(
                        .bitAnd,
                        .member(base: .ident("self"), name: "__obs_dirty_mask"),
                        .binary(.shl, .intLit(1), .ident("bit"))
                    ),
                    .intLit(0)
                )
            )
        )
        var out = [
            fieldGetter("obs_revision", backing: "__obs_version"),
            fieldGetter("obs_dirty", backing: "__obs_dirty_mask"),
            fieldGetter("__obs_revision", backing: "__obs_version", rawName: true),
            fieldGetter("__obs_dirty", backing: "__obs_dirty_mask", rawName: true),
            clearDirty,
            fieldChanged
        ]
        if isNotifying { out.append(fieldGetter("notificationCount", backing: "__obs_notify_count")) }
        return out
    }

    /// Lowers `@Wrapper(args...) var prop: T = initVal` via Tier-0 peer + accessor expansion.
    static func expandPropertyWrappers(
        structName: String,
        fields: [FieldDecl],
        methods: [FunctionDecl],
        propertyWrappers: [String: StructDecl]
    ) -> ([FieldDecl], [FunctionDecl]) {
        guard !propertyWrappers.isEmpty else { return (fields, methods) }
        var outFields: [FieldDecl] = []
        var outMethods = methods
        let selfTy = TypeExpr.named(name: structName, args: [])

        for f in fields {
            guard let attr = f.attributes.first(where: { propertyWrappers[$0.name] != nil }),
                let wrapperDecl = propertyWrappers[attr.name]
            else {
                outFields.append(f)
                continue
            }
            let (backingField, accessors) = buildWrappedProperty(
                field: f,
                attr: attr,
                wrapperDecl: wrapperDecl,
                selfTy: selfTy
            )
            outFields.append(backingField)
            outMethods.append(contentsOf: accessors)
        }
        return (outFields, outMethods)
    }

    private static func buildWrappedProperty(
        field f: FieldDecl,
        attr: AttributeDecl,
        wrapperDecl: StructDecl,
        selfTy: TypeExpr
    ) -> (FieldDecl, [FunctionDecl]) {
        let spec = SpecBlock(
            effects: [.noAlloc, .noRecursion],
            requires: [],
            ensures: [],
            invariants: [],
            limits: [],
            proves: []
        )
        let backingName = "_\(f.name)"
        var initArgs: [CallArg] = []
        if let defVal = f.defaultValue {
            initArgs.append(CallArg(label: "wrappedValue", mode: .borrow, value: defVal))
        }
        initArgs.append(contentsOf: attr.args)
        var genericArgs = attr.genericArgs
        if genericArgs.isEmpty && !wrapperDecl.genericParams.isEmpty {
            genericArgs = [f.type]
        }
        let wrapperType = TypeExpr.named(name: wrapperDecl.name, args: genericArgs)
        let backingField = FieldDecl(
            visibility: .private,
            isMutable: true,
            name: backingName,
            type: wrapperType,
            defaultValue: .call(callee: .ident(wrapperDecl.name), genericArgs: genericArgs, args: initArgs)
        )
        let selfBorrow = ParamDecl(externalLabel: nil, name: "self", mode: .borrow, type: selfTy, defaultValue: nil)
        var accessors: [FunctionDecl] = [
            FunctionDecl(
                visibility: f.visibility,
                target: nil,
                name: "__get_\(f.name)",
                genericParams: [],
                params: [selfBorrow],
                returnType: f.type,
                spec: spec,
                body: BlockExpr(
                    statements: [],
                    trailingExpr: .member(base: .member(base: .ident("self"), name: backingName), name: "wrappedValue")
                )
            )
        ]
        if f.isMutable {
            accessors.append(
                buildWrappedSetter(field: f, backingName: backingName, selfTy: selfTy, spec: spec)
            )
        }
        if let projGetter = wrapperDecl.methods.first(where: { $0.name == "__get_projectedValue" }),
            let rawProjType = projGetter.returnType
        {
            var projType = rawProjType
            if !wrapperDecl.genericParams.isEmpty && genericArgs.count == wrapperDecl.genericParams.count {
                let subst = Dictionary(uniqueKeysWithValues: zip(wrapperDecl.genericParams.map(\.name), genericArgs))
                if case .named(let pn, let pa) = rawProjType, pa.isEmpty, let rep = subst[pn] {
                    projType = rep
                }
            }
            accessors.append(
                FunctionDecl(
                    visibility: f.visibility,
                    target: nil,
                    name: "__get_projected_\(f.name)",
                    genericParams: [],
                    params: [selfBorrow],
                    returnType: projType,
                    spec: spec,
                    body: BlockExpr(
                        statements: [],
                        trailingExpr: .member(
                            base: .member(base: .ident("self"), name: backingName),
                            name: "projectedValue"
                        )
                    )
                )
            )
        }
        return (backingField, accessors)
    }

    private static func buildWrappedSetter(
        field f: FieldDecl,
        backingName: String,
        selfTy: TypeExpr,
        spec: SpecBlock
    ) -> FunctionDecl {
        FunctionDecl(
            visibility: f.visibility,
            target: nil,
            name: "__set_\(f.name)",
            genericParams: [],
            params: [
                ParamDecl(externalLabel: nil, name: "self", mode: .mut, type: selfTy, defaultValue: nil),
                ParamDecl(externalLabel: "_", name: "newValue", mode: .borrow, type: f.type, defaultValue: nil)
            ],
            returnType: nil,
            spec: spec,
            body: BlockExpr(
                statements: [
                    .memberAssign(
                        target: "self",
                        field: "\(backingName).wrappedValue",
                        op: .set,
                        value: .ident("newValue")
                    )
                ],
                trailingExpr: nil
            )
        )
    }

    /// Rewrites `@BuilderName fun f() -> T { e1; e2; e3 }` into `BuilderName.buildBlock(e1, e2, e3)`.
    static func expandFunctionResultBuilder(
        _ fn: FunctionDecl,
        resultBuilders: Set<String>
    ) -> FunctionDecl {
        guard !resultBuilders.isEmpty,
            let builderAttr = fn.attributes.first(where: { resultBuilders.contains($0.name) })
        else { return fn }
        var callArgs: [CallArg] = []
        var preservedStmts: [Stmt] = []
        for stmt in fn.body.statements {
            if case .expr(let e) = stmt {
                callArgs.append(CallArg(label: nil, mode: .borrow, value: e))
            } else {
                preservedStmts.append(stmt)
            }
        }
        if let trail = fn.body.trailingExpr {
            callArgs.append(CallArg(label: nil, mode: .borrow, value: trail))
        }
        let buildCall = Expr.call(
            callee: .member(base: .ident(builderAttr.name), name: "buildBlock"),
            genericArgs: [],
            args: callArgs
        )
        return fn.with(
            genericParams: fn.genericParams,
            params: fn.params,
            body: BlockExpr(statements: preservedStmts, trailingExpr: buildCall)
        )
    }

    /// Expands freestanding `@name(...)` macro calls (`@expect`, `@require`, `@url`, Tier-0 declarative `macro`,
    /// or Tier-1 procedural `macro fun` evaluated deterministically inside `MacroSandboxVM`).
    static func expandFreestandingExpr(
        _ expr: Expr,
        userMacros: [String: MacroDecl],
        diagnostics: inout [CheckDiagnostic]
    ) -> Expr {
        guard case .call(.ident(let callee), _, let args) = expr,
            callee.hasPrefix("__al_macro_")
        else { return expr }
        let name = String(callee.dropFirst("__al_macro_".count))
        if name == "expect" || name == "require", let first = args.first?.value { return first }
        if name == "url", let first = args.first?.value, case .stringLit(let raw) = first {
            let inner = raw.hasPrefix("\"") && raw.hasSuffix("\"") ? String(raw.dropFirst().dropLast()) : raw
            let valid =
                (inner.hasPrefix("https://") || inner.hasPrefix("http://")) && !inner.contains(" ") && inner.count > 8
            if !valid {
                diagnostics.append(
                    CheckDiagnostic(message: "@url invalid URL literal: '\(inner)'", functionName: "url")
                )
            }
            return first
        }
        if let macro = userMacros[name] {
            guard args.count == macro.params.count else {
                diagnostics.append(
                    CheckDiagnostic(
                        message: "macro '@\(name)' expects \(macro.params.count) argument(s), got \(args.count)",
                        functionName: name
                    )
                )
                return expr
            }
            if let procFn = macro.proceduralFunction {
                return evaluateProceduralMacro(
                    procFn,
                    name: name,
                    args: args,
                    fallback: expr,
                    diagnostics: &diagnostics
                )
            }
            let subst = Dictionary(uniqueKeysWithValues: zip(macro.params, args.map(\.value)))
            let rewriter = ExprRewriter { inner in
                if case .ident(let pName) = inner, let replacement = subst[pName] { return replacement }
                return inner
            }
            return rewriter.expr(macro.body)
        }
        diagnostics.append(CheckDiagnostic(message: "unknown macro '@\(name)'", functionName: name))
        return expr
    }

    private static func evaluateProceduralMacro(
        _ fn: FunctionDecl,
        name: String,
        args: [CallArg],
        fallback: Expr,
        diagnostics: inout [CheckDiagnostic]
    ) -> Expr {
        var vmArgs: [MacroSandboxVM.Value] = []
        for arg in args {
            switch arg.value {
                case .intLit(let n): vmArgs.append(.int(n))
                case .boolLit(let b): vmArgs.append(.bool(b))
                case .stringLit(let raw):
                    let trimmed = raw.hasPrefix("\"") && raw.hasSuffix("\"") ? String(raw.dropFirst().dropLast()) : raw
                    vmArgs.append(.str(trimmed))
                default:
                    diagnostics.append(
                        CheckDiagnostic(
                            message: "procedural macro '@\(name)' requires compile-time literal arguments",
                            functionName: name
                        )
                    )
                    return fallback
            }
        }
        do {
            let result = try MacroSandboxVM.evaluate(function: fn, args: vmArgs)
            return result.toExpr()
        } catch {
            diagnostics.append(
                CheckDiagnostic(message: "procedural macro '@\(name)' sandbox failed: \(error)", functionName: name)
            )
            return fallback
        }
    }
}
