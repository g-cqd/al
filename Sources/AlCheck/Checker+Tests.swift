internal import AlParse

extension Checker {
    struct TestCheckState {
        var seenNames: Set<String> = []
        var paramTypes: [Int: AlType] = [:]
        var voidOrdinals: Set<Int> = []
        var diagnostics: [CheckDiagnostic] = []
    }

    /// Checks a single `test` declaration (standalone or inside a `suite`) once:
    /// - rejects duplicate test names within the same scope (`duplicate-test-name`),
    /// - rejects empty parameterized case lists (`empty-test-cases`),
    /// - infers and unifies parameterized test case types (`f32`/`f64`/`bool`/`Str`/`enum`/`struct`/`i64`/…),
    /// - type-checks the test body under `testFunctionName` and accepts either a `bool` exit OR a `void` body
    ///   containing at least one `expect(...)` / `require(...)` / `expectTrap { ... }` assertion.
    static func checkAndCollectTest(
        _ td: TestDecl,
        suiteName: String?,
        ordinal: Int,
        isLocal: Bool,
        env: (module: ModuleFile, tables: ModuleTables),
        state: inout TestCheckState
    ) -> Set<String> {
        let displayName = suiteName.map { "\($0) :: \(td.name)" } ?? td.name
        let diagFnName = "test \(td.name)"
        if isLocal, !state.seenNames.insert(displayName).inserted {
            state.diagnostics.append(
                CheckDiagnostic(
                    message: "duplicate test name '\(displayName)' in the same scope",
                    functionName: diagFnName,
                    code: "duplicate-test-name"
                )
            )
        }

        let fn = FunctionDecl(
            isAsync: td.isAsync,
            isThrows: td.isThrows,
            target: nil,
            name: testFunctionName,
            genericParams: [],
            params: [],
            returnType: .named(name: "bool", args: []),
            spec: nil,
            body: td.body
        )
        var ctx = makeContext(
            fn: fn,
            qualifiedName: fn.name,
            enclosingType: nil,
            policy: env.module.policy,
            tables: env.tables
        )
        checkFunctionHeader(fn, module: env.module, ctx: &ctx)
        // The test runner drives each test: it may loop without a `limit` (a hang is a failing test, bounded by
        // the runner) and call actor-isolated code synchronously (the harness serializes tests).
        ctx.allowsDiv = true

        if let paramName = td.paramName {
            if td.paramCases.isEmpty {
                if isLocal {
                    ctx.diagnostics.append(
                        CheckDiagnostic(
                            message: "parameterized test '\(displayName)' must provide at least one case",
                            functionName: diagFnName,
                            code: "empty-test-cases"
                        )
                    )
                }
            } else if let inferred = inferParameterizedCaseType(
                td.paramCases,
                displayName: displayName,
                ctx: &ctx
            ) {
                state.paramTypes[ordinal] = inferred
                ctx.env[paramName] = inferred
                ctx.immutableBindings.insert(paramName)
            }
        }

        let bodyTy = checkBlock(fn.body, ctx: &ctx)
        // A test owns what it creates, like any function.
        for leaked in ctx.unconsumedLinear.sorted() {
            ctx.error("linear value '\(leaked)' is never consumed before the test ends")
        }
        let explicitReturn = td.body.trailingExpr == nil && blockAlwaysReturns(td.body)
        if bodyTy == .void && !explicitReturn {
            state.voidOrdinals.insert(ordinal)
        }
        if isLocal {
            let hasValidExit =
                (td.body.trailingExpr != nil && bodyTy == .bool)
                || explicitReturn
                || (bodyTy == .void && blockContainsTestAssertion(td.body))
            if !hasValidExit {
                ctx.diagnostics.append(
                    CheckDiagnostic(
                        message:
                            "test '\(displayName)' must evaluate to 'bool' or contain 'expect'/'require'/'expectTrap', got '\(bodyTy)'",
                        functionName: diagFnName,
                        code: "invalid-test-return-type"
                    )
                )
            }
            state.diagnostics += ctx.diagnostics.map {
                CheckDiagnostic(message: $0.message, functionName: diagFnName, code: $0.code)
            }
        }
        return ctx.resolvedCallees
    }

    static func checkReflectCall(callee: Expr, args: [CallArg], ctx: inout FunctionContext) -> AlType? {
        guard case .member(.ident("reflect"), let name) = callee,
            name == "endorse" || name == "declassify"
        else { return nil }
        if name == "declassify", ctx.fnName != testFunctionName {
            ctx.error("'reflect.declassify' is only allowed inside 'spec' or 'proof' blocks, never in runtime code")
        }
        guard let first = args.first else {
            ctx.error("'reflect.\(name)' requires an argument")
            return .void
        }
        let inner = checkExpr(first.value, ctx: &ctx)
        return name == "endorse" ? inner.unwrappedUntrusted : inner.unwrappedSecret
    }

    static func checkTestAssertionCall(callee: Expr, args: [CallArg], ctx: inout FunctionContext) -> AlType? {
        guard case .ident(let name) = callee,
            name == "expect" || name == "require" || name == "expectTrap",
            ctx.fnSigs[name] == nil
        else { return nil }
        if ctx.fnName != testFunctionName {
            ctx.diagnostics.append(
                CheckDiagnostic(
                    message: "'\(name)' can only be called inside a 'test' or 'suite' body",
                    functionName: ctx.fnName,
                    code: "test-assertion-outside-test"
                )
            )
            return .void
        }
        if name == "require", let detached = ctx.detachedCode {
            let msg = "'require' cannot abort from inside \(detached.description); use 'expect' instead"
            if !ctx.diagnostics.contains(where: { $0.code == "require-in-detached-code" && $0.message == msg }) {
                ctx.diagnostics.append(
                    CheckDiagnostic(
                        message: msg,
                        functionName: ctx.fnName,
                        code: "require-in-detached-code"
                    )
                )
            }
            return .void
        }
        if name == "expectTrap" {
            checkExpectTrapCall(args: args, ctx: &ctx)
            return .void
        }
        guard args.count == 1 || args.count == 2 else {
            ctx.diagnostics.append(
                CheckDiagnostic(
                    message: "'\(name)' expects 1 or 2 arguments (condition[, message]), got \(args.count)",
                    functionName: ctx.fnName,
                    code: "invalid-assertion-arity"
                )
            )
            return .void
        }
        let condTy = checkExpr(args[0].value, ctx: &ctx)
        if condTy != .bool {
            ctx.diagnostics.append(
                CheckDiagnostic(
                    message: "'\(name)' condition must be 'bool', got '\(condTy)'",
                    functionName: ctx.fnName,
                    code: "invalid-assertion-condition"
                )
            )
        }
        if args.count == 2 {
            let msgTy = checkExpr(args[1].value, ctx: &ctx)
            if msgTy != .structType("Str") {
                ctx.diagnostics.append(
                    CheckDiagnostic(
                        message: "'\(name)' message must be 'Str', got '\(msgTy)'",
                        functionName: ctx.fnName,
                        code: "invalid-assertion-message"
                    )
                )
            }
        }
        if name == "require" {
            verifyLinearExitSafety(isErrorExit: false, returningName: nil, ctx: &ctx)
        }
        return .void
    }

    private static func checkExpectTrapCall(args: [CallArg], ctx: inout FunctionContext) {
        let blockArg: Expr
        if args.count == 1 {
            blockArg = args[0].value
        } else if args.count == 2 {
            let msgTy = checkExpr(args[0].value, ctx: &ctx)
            if msgTy != .structType("Str") {
                ctx.diagnostics.append(
                    CheckDiagnostic(
                        message: "'expectTrap' message must be 'Str', got '\(msgTy)'",
                        functionName: ctx.fnName,
                        code: "invalid-assertion-message"
                    )
                )
            }
            blockArg = args[1].value
        } else {
            ctx.diagnostics.append(
                CheckDiagnostic(
                    message: "'expectTrap' expects a trailing block closure (and optional 'Str' message)",
                    functionName: ctx.fnName,
                    code: "invalid-assertion-arity"
                )
            )
            return
        }
        let body: BlockExpr
        switch blockArg {
            case .block(let b):
                body = b
            case .closure(let params, let b) where params.isEmpty:
                body = b
            default:
                ctx.diagnostics.append(
                    CheckDiagnostic(
                        message: "'expectTrap' requires a zero-parameter closure block '{ ... }'",
                        functionName: ctx.fnName,
                        code: "invalid-assertion-condition"
                    )
                )
                return
        }
        let savedEnv = ctx.env
        let savedImmutable = ctx.immutableBindings
        let savedDetached = ctx.detachedCode
        ctx.detachedCode = DetachedCode(kind: .closure)
        _ = checkBlock(body, ctx: &ctx)
        ctx.detachedCode = savedDetached
        ctx.env = savedEnv
        ctx.immutableBindings = savedImmutable
    }

    private static func blockContainsTestAssertion(_ block: BlockExpr) -> Bool {
        for stmt in block.statements {
            switch stmt {
                case .expr(let e), .letBind(_, _, let e), .varBind(_, _, let e), .asyncLetBind(_, _, let e):
                    if exprContainsTestAssertion(e) { return true }
                case .forRange(let l):
                    if blockContainsTestAssertion(l.body) { return true }
                case .forIn(let l):
                    if blockContainsTestAssertion(l.body) { return true }
                case .forCond(let l):
                    if blockContainsTestAssertion(l.body) { return true }
                case .deferStmt(_, _, let b):
                    if blockContainsTestAssertion(b) { return true }
                default:
                    break
            }
        }
        return block.trailingExpr.map(exprContainsTestAssertion) ?? false
    }

    private static func exprContainsTestAssertion(_ expr: Expr) -> Bool {
        switch expr {
            case .call(.ident(let n), _, _) where n == "expect" || n == "require" || n == "expectTrap":
                return true
            case .call(_, _, let args):
                return args.contains { exprContainsTestAssertion($0.value) }
            case .closure(_, let b), .block(let b):
                return blockContainsTestAssertion(b)
            case .awaitExpr(let inner), .tryExpr(let inner), .tryPropagate(let inner):
                return exprContainsTestAssertion(inner)
            case .ifExpr(_, let thenB, let elseB):
                return blockContainsTestAssertion(thenB) || (elseB.map(blockContainsTestAssertion) ?? false)
            case .doCatch(let body, _, let catchB):
                return blockContainsTestAssertion(body) || blockContainsTestAssertion(catchB)
            case .switchExpr(_, let arms):
                return arms.contains { blockContainsTestAssertion($0.body) }
            default:
                return false
        }
    }

    private static func blockAlwaysReturns(_ block: BlockExpr) -> Bool {
        if let last = block.statements.last {
            switch last {
                case .returnStmt(let expr):
                    return expr != nil
                case .expr(.ifExpr(cond: _, thenBranch: let thenB, elseBranch: let elseB?)):
                    return blockAlwaysReturns(thenB) && blockAlwaysReturns(elseB)
                default:
                    break
            }
        }
        return false
    }

    private static func inferParameterizedCaseType(
        _ cases: [Expr],
        displayName: String,
        ctx: inout FunctionContext
    ) -> AlType? {
        var common: AlType?
        var allPlainIntLits = true
        for expr in cases {
            if !isPlainIntegerLiteral(expr) { allPlainIntLits = false }
            let ty = checkExpr(expr, ctx: &ctx)
            if let existing = common {
                if let unified = unifyCaseTypes(existing, ty, expr: expr) {
                    common = unified
                } else {
                    ctx.diagnostics.append(
                        CheckDiagnostic(
                            message:
                                "incompatible case type '\(ty)' in parameterized test '\(displayName)' (expected '\(existing)')",
                            functionName: ctx.fnName,
                            code: "incompatible-test-case-type"
                        )
                    )
                }
            } else {
                common = ty
            }
        }
        if allPlainIntLits { return .i64 }
        return common
    }

    private static func isPlainIntegerLiteral(_ expr: Expr) -> Bool {
        switch expr {
            case .intLit, .bigIntLit: return true
            case .unary(.neg, let inner): return isPlainIntegerLiteral(inner)
            default: return false
        }
    }

    private static func unifyCaseTypes(_ a: AlType, _ b: AlType, expr: Expr) -> AlType? {
        if a == b { return a }
        if a.isInt && b.isInt { return .i64 }
        if (a == .f64 || a == .f32) && isPlainIntegerLiteral(expr) { return a }
        if a.isInt && (b == .f64 || b == .f32) { return b }
        if (a == .f32 && b == .f64) || (a == .f64 && b == .f32) { return .f64 }
        return nil
    }
}
