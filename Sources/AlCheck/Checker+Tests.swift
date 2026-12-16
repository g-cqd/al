internal import AlParse

extension Checker {
    struct TestCheckState {
        var seenNames: Set<String> = []
        var paramTypes: [Int: AlType] = [:]
        var diagnostics: [CheckDiagnostic] = []
    }

    /// Checks a single `test` declaration (standalone or inside a `suite`) once:
    /// - rejects duplicate test names within the same scope (`duplicate-test-name`),
    /// - rejects empty parameterized case lists (`empty-test-cases`),
    /// - infers and unifies parameterized test case types (`f32`/`f64`/`bool`/`Str`/`enum`/`struct`/`i64`/…),
    /// - type-checks the test body under `testFunctionName` (preserving `reflect.declassify`, implicit `await`,
    ///   untyped `throws`, and sync actor calls) and enforces `bool` return type (`invalid-test-return-type`).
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
        if isLocal {
            let hasValidBoolExit =
                (td.body.trailingExpr != nil && bodyTy == .bool)
                || (td.body.trailingExpr == nil && blockAlwaysReturns(td.body))
            if !hasValidBoolExit {
                ctx.diagnostics.append(
                    CheckDiagnostic(
                        message: "test '\(displayName)' must evaluate to 'bool', got '\(bodyTy)'",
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
