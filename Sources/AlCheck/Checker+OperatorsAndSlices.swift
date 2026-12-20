internal import AlParse

extension Checker {
    struct VariadicInfo {
        let paramIndex: Int
        let elemType: AlType
    }

    struct RangeBinding {
        let start: Expr
        let end: Expr
        let inclusive: Bool
    }

    struct SugarRewriteContext {
        let fnSigs: [String: FunctionSignature]
        let structLayouts: [String: StructLayout]
        let enumLayouts: [String: EnumLayout]
        let linearTypes: Set<String>
        let enumNames: Set<String>
        let staticMethods: Set<String>
        let variadicParams: [String: VariadicInfo]
        /// Argument labels (`nil` for `_`) of each type's un-overloaded `init`, by `Type.init`.
        var singleInitLabels: [String: [String?]] = [:]
        var rangeBindings: [String: RangeBinding] = [:]
        var currentReturnType: AlType?
        var nextTempId: Int = 0
        var pendingPreStmts: [Stmt] = []

        mutating func freshTemp(_ prefix: String) -> String {
            nextTempId += 1
            return "__al_\(prefix)_\(nextTempId)"
        }

        mutating func flushPreStmts(into out: inout [Stmt]) {
            if !pendingPreStmts.isEmpty {
                out.append(contentsOf: pendingPreStmts)
                pendingPreStmts.removeAll(keepingCapacity: true)
            }
        }

        func hasMethod(_ typeName: String, _ method: String) -> Bool {
            fnSigs["\(typeName).\(method)"] != nil
        }

        /// The static constructor that sugar (literals, `.(…)`, interpolation) calls on `typeName` with these
        /// argument labels: the type's `init` overload with exactly these labels, as overload normalization named
        /// it; else the legacy static function `legacy` (`empty`, `create`) when the type still declares it.
        func constructorName(_ typeName: String, labels: [String?], legacy: String? = nil) -> String? {
            let mangled = "init__ov\(labels.count)_" + labels.map { $0 ?? "x" }.joined(separator: "_")
            if hasMethod(typeName, mangled) { return mangled }
            // A type's only initializer keeps the name `init`: it must take exactly these labels.
            if hasMethod(typeName, "init"), let declared = singleInitLabels["\(typeName).init"], declared == labels {
                return "init"
            }
            if let legacy, hasMethod(typeName, legacy) { return legacy }
            return nil
        }

        func isStaticMethod(_ typeName: String, _ method: String) -> Bool {
            staticMethods.contains("\(typeName).\(method)")
        }

        func makeMethodCall(
            typeName: String,
            method: String,
            receiver: Expr,
            args: [CallArg]
        ) -> Expr {
            if isStaticMethod(typeName, method) {
                let allArgs = [CallArg(label: nil, mode: .borrow, value: receiver)] + args
                return .call(callee: .member(base: .ident(typeName), name: method), genericArgs: [], args: allArgs)
            }
            return .call(callee: .member(base: receiver, name: method), genericArgs: [], args: args)
        }
    }

    /// Registers built-in protocol conformances for core value types and built-in collections
    /// (`Span`, `HeapBuf`, `Str`, primitives) so generic bounds like `T: Equatable` or `C: Sequence`
    /// work seamlessly across both built-in and user-defined types.
    static func registerBuiltInConformances(into typeConformances: inout [String: [TypeExpr]]) {
        func add(_ typeName: String, _ protos: [String]) {
            var list = typeConformances[typeName] ?? []
            let existing = Set(
                list.compactMap { expr -> String? in
                    if case .named(let n, _) = expr { return n }
                    return nil
                }
            )
            for p in protos where !existing.contains(p) {
                list.append(.named(name: p, args: []))
            }
            typeConformances[typeName] = list
        }

        let seqProtos = ["Sequence", "Collection", "RandomAccessCollection", "Sliceable"]
        add("Span", seqProtos + ["MutableCollection", "ExpressibleByArrayLiteral"])
        add("HeapBuf", seqProtos + ["MutableCollection"])
        add("Str", seqProtos + ["Equatable", "Comparable", "Hashable", "ExpressibleByStringLiteral"])

        let intProtos = ["Equatable", "Comparable", "Hashable", "ExpressibleByIntegerLiteral"]
        for prim in ["u8", "u16", "u32", "u64", "u128", "i8", "i16", "i32", "i64", "i128", "usize"] {
            add(prim, intProtos)
        }
        let floatProtos = ["Equatable", "Comparable", "ExpressibleByFloatLiteral"]
        for prim in ["f32", "f64"] {
            add(prim, floatProtos)
        }
        add("bool", ["Equatable", "Hashable", "ExpressibleByBooleanLiteral"])
    }

    private static func extractVariadicInfo(
        _ fn: FunctionDecl,
        linearTypes: Set<String>,
        enumNames: Set<String>
    ) -> VariadicInfo? {
        let nonSelfParams = fn.params.filter { $0.name != "self" }
        guard let idx = nonSelfParams.firstIndex(where: \.isVariadic) else { return nil }
        var unused: [CheckDiagnostic] = []
        let resolved = resolveType(
            nonSelfParams[idx].type,
            linearTypes: linearTypes,
            enumNames: enumNames,
            fn: fn.name,
            into: &unused
        )
        let elemTy: AlType = if case .span(let elem) = resolved.unwrappedSecret { elem } else { .u64 }
        return VariadicInfo(paramIndex: idx, elemType: elemTy)
    }

    /// Rewrites custom operators, custom subscripts, collection slicing, variadic calls,
    /// positional struct decomposition, and Swift-style `for elem in coll` loops into core AST.
    static func desugarOperatorsSlicesAndForIn(
        module: ModuleFile,
        specializedStructs: inout [StructDecl],
        specializedFunctions: inout [FunctionDecl],
        tables: ModuleTables
    ) -> ModuleFile {
        var ctx = makeSugarContext(
            module: module,
            specializedStructs: specializedStructs,
            specializedFunctions: specializedFunctions,
            tables: tables
        )
        let newDecls = module.declarations.map { rewriteDeclSugar($0, ctx: &ctx) }
        specializedStructs = specializedStructs.map { rewriteStructDeclSugar($0, ctx: &ctx) }
        specializedFunctions = specializedFunctions.map { rewriteFnSugar($0, enclosingType: nil, ctx: &ctx) }

        return ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: newDecls,
            syntax: module.syntax,
            localDeclStartIndex: module.localDeclStartIndex
        )
    }

    private static func makeSugarContext(
        module: ModuleFile,
        specializedStructs: [StructDecl],
        specializedFunctions: [FunctionDecl],
        tables: ModuleTables
    ) -> SugarRewriteContext {
        var staticMethods: Set<String> = []
        var variadicParams: [String: VariadicInfo] = [:]
        var singleInitLabels: [String: [String?]] = [:]
        func recordFnMeta(_ key: String, _ fn: FunctionDecl) {
            if let vi = extractVariadicInfo(fn, linearTypes: tables.linearTypes, enumNames: tables.enumNames) {
                variadicParams[key] = vi
            }
        }
        func recordStatic(_ owner: String, _ methods: [FunctionDecl]) {
            for m in methods {
                if m.params.first?.name != "self" { staticMethods.insert("\(owner).\(m.name)") }
                if m.name == "init" {
                    singleInitLabels["\(owner).init"] = m.params.map { p in
                        p.externalLabel == "_" ? nil : (p.externalLabel ?? p.name)
                    }
                }
                recordFnMeta("\(owner).\(m.name)", m)
            }
        }
        for decl in module.declarations {
            switch decl {
                case .function(let f):
                    recordFnMeta(f.name, f)
                case .structDecl(let s):
                    recordStatic(s.name, s.methods)
                case .enumDecl(let e):
                    recordStatic(e.name, e.methods)
                case .actorDecl(let actor):
                    recordStatic(actor.name, actor.methods)
                case .extendDecl(let ext):
                    recordStatic(ext.targetTypeName, ext.methods)
                default:
                    break
            }
        }
        for s in specializedStructs { recordStatic(s.name, s.methods) }
        for f in specializedFunctions { recordFnMeta(f.name, f) }

        return SugarRewriteContext(
            fnSigs: tables.fnSigs,
            structLayouts: tables.structLayouts,
            enumLayouts: tables.enumLayouts,
            linearTypes: tables.linearTypes,
            enumNames: tables.enumNames,
            staticMethods: staticMethods,
            variadicParams: variadicParams,
            singleInitLabels: singleInitLabels
        )
    }

    private static func rewriteStructDeclSugar(_ s: StructDecl, ctx: inout SugarRewriteContext) -> StructDecl {
        StructDecl(
            visibility: s.visibility,
            isLinear: s.isLinear,
            isPacked: s.isPacked,
            isObservable: s.isObservable,
            isLocal: s.isLocal,
            isImportedSpecialization: s.isImportedSpecialization,
            isolation: s.isolation,
            name: s.name,
            genericParams: s.genericParams,
            conformances: s.conformances,
            typeAliases: s.typeAliases,
            fields: s.fields,
            methods: s.methods.map { rewriteFnSugar($0, enclosingType: s.name, ctx: &ctx) },
            invariants: s.invariants
        )
    }

    private static func rewriteTestDeclSugar(_ t: TestDecl, ctx: inout SugarRewriteContext) -> TestDecl {
        var env: [String: AlType] = [:]
        if let paramName = t.paramName, let firstCase = t.paramCases.first {
            if let inferred = inferSugarType(firstCase, env: [:], ctx: ctx) {
                env[paramName] = inferred
            }
        }
        return TestDecl(
            name: t.name,
            isSerialized: t.isSerialized,
            isAsync: t.isAsync,
            isThrows: t.isThrows,
            paramName: t.paramName,
            paramCases: t.paramCases,
            body: rewriteBlockSugar(t.body, env: &env, ctx: &ctx)
        )
    }

    private static func rewriteDeclSugar(_ decl: Decl, ctx: inout SugarRewriteContext) -> Decl {
        switch decl {
            case .function(let f):
                return .function(rewriteFnSugar(f, enclosingType: nil, ctx: &ctx))
            case .structDecl(let s):
                guard !requiresSpecialization(s) else { return decl }
                return .structDecl(rewriteStructDeclSugar(s, ctx: &ctx))
            case .enumDecl(let e):
                return .enumDecl(
                    EnumDecl(
                        isPublic: e.isPublic,
                        isLinear: e.isLinear,
                        isPacked: e.isPacked,
                        name: e.name,
                        genericParams: e.genericParams,
                        rawType: e.rawType,
                        cases: e.cases,
                        methods: e.methods.map { rewriteFnSugar($0, enclosingType: e.name, ctx: &ctx) }
                    )
                )
            case .extendDecl(let ext):
                guard ext.genericParams.isEmpty && ext.whereConstraints.isEmpty else { return decl }
                return .extendDecl(
                    ExtendDecl(
                        targetTypeName: ext.targetTypeName,
                        genericParams: ext.genericParams,
                        isolation: ext.isolation,
                        conformances: ext.conformances,
                        whereConstraints: ext.whereConstraints,
                        methods: ext.methods.map { rewriteFnSugar($0, enclosingType: ext.targetTypeName, ctx: &ctx) }
                    )
                )
            case .actorDecl(let actor):
                // An actor's methods are written in the same language as any other method.
                let methods = actor.methods.map { rewriteFnSugar($0, enclosingType: actor.name, ctx: &ctx) }
                return .actorDecl(actor.withMembers(fields: actor.fields, methods: methods))
            case .testDecl(let t):
                return .testDecl(rewriteTestDeclSugar(t, ctx: &ctx))
            case .suiteDecl(let suite):
                return .suiteDecl(
                    SuiteDecl(
                        name: suite.name,
                        isSerialized: suite.isSerialized,
                        tests: suite.tests.map { rewriteTestDeclSugar($0, ctx: &ctx) }
                    )
                )
            default:
                return decl
        }
    }

    private static func rewriteFnSugar(
        _ fn: FunctionDecl,
        enclosingType: String?,
        ctx: inout SugarRewriteContext
    ) -> FunctionDecl {
        guard !fn.isNative else { return fn }
        var env: [String: AlType] = [:]
        var unusedDiags: [CheckDiagnostic] = []
        for param in fn.params {
            if param.name == "self", let enc = enclosingType {
                env["self"] =
                    ctx.enumNames.contains(enc)
                    ? .enumType(enc)
                    : (ctx.linearTypes.contains(enc) ? .linear(enc) : .structType(enc))
            } else {
                env[param.name] = resolveType(
                    param.type,
                    linearTypes: ctx.linearTypes,
                    enumNames: ctx.enumNames,
                    fn: fn.name,
                    into: &unusedDiags
                )
            }
        }
        let prevRet = ctx.currentReturnType
        ctx.currentReturnType = fn.returnType.map {
            resolveType($0, linearTypes: ctx.linearTypes, enumNames: ctx.enumNames, fn: fn.name, into: &unusedDiags)
        }
        let newBody = rewriteBlockSugar(fn.body, env: &env, ctx: &ctx)
        ctx.currentReturnType = prevRet
        return FunctionDecl(
            visibility: fn.visibility,
            isNative: fn.isNative,
            nativeABI: fn.nativeABI,
            isAsync: fn.isAsync,
            isThrows: fn.isThrows,
            thrownType: fn.thrownType,
            isolation: fn.isolation,
            target: fn.target,
            name: fn.name,
            genericParams: fn.genericParams,
            params: fn.params,
            returnType: fn.returnType,
            spec: fn.spec,
            body: newBody
        )
    }

    static func rewriteBlockSugar(
        _ block: BlockExpr,
        env: inout [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> BlockExpr {
        var localEnv = env
        var outStmts: [Stmt] = []
        for stmt in block.statements {
            rewriteStmtSugar(stmt, env: &localEnv, ctx: &ctx, into: &outStmts)
        }
        let trailing = block.trailingExpr.map { expr -> Expr in
            let maybeLit =
                ctx.currentReturnType.flatMap {
                    rewriteScalarOrSpanLiteralForTarget(expr, targetType: $0, env: localEnv, ctx: &ctx)
                }
            let rewritten = maybeLit ?? rewriteExprSugar(expr, env: localEnv, ctx: &ctx)
            ctx.flushPreStmts(into: &outStmts)
            return rewritten
        }
        return BlockExpr(statements: outStmts, trailingExpr: trailing, isUnsafe: block.isUnsafe)
    }

    static func bindInferred(
        name: String,
        type: TypeExpr?,
        value: Expr,
        env: inout [String: AlType],
        ctx: SugarRewriteContext
    ) {
        var unusedDiags: [CheckDiagnostic] = []
        if let type {
            env[name] = resolveType(
                type,
                linearTypes: ctx.linearTypes,
                enumNames: ctx.enumNames,
                fn: "",
                into: &unusedDiags
            )
        } else if let inf = inferSugarType(value, env: env, ctx: ctx) {
            env[name] = inf
        }
    }

    private static func rewriteStmtSugar(
        _ stmt: Stmt,
        env: inout [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) {
        switch stmt {
            case .letBind(let name, let ty, let val):
                let spec = BindingRewriteSpec(name: name, ty: ty, val: val, isVar: false)
                rewriteBindingWithLiteralSugar(spec, env: &env, ctx: &ctx, into: &out)
            case .varBind(let name, let ty, let val):
                let spec = BindingRewriteSpec(name: name, ty: ty, val: val, isVar: true)
                rewriteBindingWithLiteralSugar(spec, env: &env, ctx: &ctx, into: &out)
            case .asyncLetBind(let name, let ty, let val):
                let rv = rewriteExprSugar(val, env: env, ctx: &ctx)
                ctx.flushPreStmts(into: &out)
                bindInferred(name: name, type: ty, value: rv, env: &env, ctx: ctx)
                out.append(.asyncLetBind(name: name, type: ty, value: rv))
            case .ghostBind(let name, let ty, let val):
                let rv = rewriteExprSugar(val, env: env, ctx: &ctx)
                ctx.flushPreStmts(into: &out)
                out.append(.ghostBind(name: name, type: ty, value: rv))
            case .assign(let target, let op, let val):
                let maybeLit =
                    (op == .set)
                    ? env[target]
                        .flatMap {
                            rewriteScalarOrSpanLiteralForTarget(val, targetType: $0, env: env, ctx: &ctx)
                        }
                    : nil
                let rv = maybeLit ?? rewriteExprSugar(val, env: env, ctx: &ctx)
                ctx.flushPreStmts(into: &out)
                out.append(.assign(target: target, op: op, value: rv))
            case .memberAssign(let target, let field, let op, let val):
                let resolvedField = Checker.resolveTupleFieldPath(target: target, fieldPath: field, env: env, ctx: ctx)
                let rv = rewriteExprSugar(val, env: env, ctx: &ctx)
                ctx.flushPreStmts(into: &out)
                out.append(.memberAssign(target: target, field: resolvedField, op: op, value: rv))
            case .indexAssign(let target, let idx, let val):
                rewriteIndexAssignSugar(target: target, idx: idx, val: val, env: env, ctx: &ctx, into: &out)
            case .returnStmt(let v):
                let rv = v.map { expr -> Expr in
                    if let retTy = ctx.currentReturnType,
                        let lit = rewriteScalarOrSpanLiteralForTarget(expr, targetType: retTy, env: env, ctx: &ctx)
                    {
                        return lit
                    }
                    return rewriteExprSugar(expr, env: env, ctx: &ctx)
                }
                ctx.flushPreStmts(into: &out)
                out.append(.returnStmt(rv))
            case .throwStmt(let v):
                let rv = rewriteExprSugar(v, env: env, ctx: &ctx)
                ctx.flushPreStmts(into: &out)
                out.append(.throwStmt(rv))
            case .breakStmt, .continueStmt:
                out.append(stmt)
            case .forRange(let fr):
                rewriteForRangeSugar(fr, env: env, ctx: &ctx, into: &out)
            case .forCond(let fc):
                var loopEnv = env
                out.append(
                    .forCond(
                        ForCondStmt(
                            cond: rewriteExprSugar(fc.cond, env: env, ctx: &ctx),
                            invariant: fc.invariant.map { rewriteExprSugar($0, env: loopEnv, ctx: &ctx) },
                            limit: fc.limit.map { rewriteExprSugar($0, env: env, ctx: &ctx) },
                            body: rewriteBlockSugar(fc.body, env: &loopEnv, ctx: &ctx)
                        )
                    )
                )
            case .forIn(let fi):
                desugarForIn(fi, env: &env, ctx: &ctx, into: &out)
            case .deferStmt(let onErr, let errB, let body):
                var dEnv = env
                out.append(
                    .deferStmt(onError: onErr, errorBinding: errB, body: rewriteBlockSugar(body, env: &dEnv, ctx: &ctx))
                )
            case .expr(let e):
                let re = rewriteExprSugar(e, env: env, ctx: &ctx)
                ctx.flushPreStmts(into: &out)
                out.append(.expr(re))
        }
    }

    private static func rewriteIndexAssignSugar(
        target: String,
        idx: Expr,
        val: Expr,
        env: [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) {
        let rIdx = rewriteExprSugar(idx, env: env, ctx: &ctx)
        let rVal = rewriteExprSugar(val, env: env, ctx: &ctx)
        ctx.flushPreStmts(into: &out)
        if let bt = env[target], let tn = nominalTypeName(bt) {
            let setter: String? =
                ctx.hasMethod(tn, "op_subscript_set")
                ? "op_subscript_set"
                : (ctx.hasMethod(tn, "set_at") ? "set_at" : nil)
            if let setter {
                let idxArg = CallArg(label: nil, mode: .borrow, value: rIdx)
                let valArg = CallArg(label: nil, mode: .borrow, value: rVal)
                let args = [idxArg, valArg]
                out.append(
                    .expr(ctx.makeMethodCall(typeName: tn, method: setter, receiver: .ident(target), args: args))
                )
                return
            }
        }
        out.append(.indexAssign(target: target, index: rIdx, value: rVal))
    }

    private static func rewriteForRangeSugar(
        _ fr: ForRangeStmt,
        env: [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) {
        var loopEnv = env
        loopEnv[fr.binding] = .usize
        out.append(
            .forRange(
                ForRangeStmt(
                    binding: fr.binding,
                    start: rewriteExprSugar(fr.start, env: env, ctx: &ctx),
                    end: rewriteExprSugar(fr.end, env: env, ctx: &ctx),
                    inclusive: fr.inclusive,
                    invariant: fr.invariant.map { rewriteExprSugar($0, env: loopEnv, ctx: &ctx) },
                    limit: fr.limit.map { rewriteExprSugar($0, env: env, ctx: &ctx) },
                    body: rewriteBlockSugar(fr.body, env: &loopEnv, ctx: &ctx)
                )
            )
        )
    }
}
