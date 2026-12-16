internal import AlCheck
internal import AlParse

extension LLVMEmitter {
    static func emitTestFunctions(_ test: TestDecl, ctx: inout EmitContext) -> String {
        let declIdx = ctx.testDeclIdx
        ctx.testDeclIdx += 1

        var out = ""
        let sig = FunctionSignature(params: [], returnType: .bool)
        let bodies: [BlockExpr]
        if let paramName = test.paramName {
            guard !test.paramCases.isEmpty else { return "" }
            let resolvedTypeExpr = resolveTestParamTypeExpr(
                declIdx: declIdx,
                cases: test.paramCases,
                checked: ctx.checked
            )
            bodies = test.paramCases.map { caseExpr in
                BlockExpr(
                    statements: [.letBind(name: paramName, type: resolvedTypeExpr, value: caseExpr)]
                        + test.body.statements,
                    trailingExpr: test.body.trailingExpr
                )
            }
        } else {
            bodies = [test.body]
        }
        for body in bodies {
            let effectiveBody: BlockExpr =
                if test.isThrows {
                    BlockExpr(
                        statements: [],
                        trailingExpr: .doCatch(
                            body: body,
                            errorBinding: nil,
                            catchBody: BlockExpr(statements: [], trailingExpr: .boolLit(false))
                        )
                    )
                } else {
                    body
                }
            let synth = FunctionDecl(
                isPublic: true,
                target: nil,
                name: "__al_test_\(ctx.testIdx)",
                genericParams: [],
                params: [],
                returnType: .named(name: "bool", args: []),
                spec: nil,
                body: effectiveBody
            )
            out += emitFunction(synth, symbolName: nil, enclosingType: nil, sig: sig, ctx: &ctx) + "\n"
            ctx.testIdx += 1
        }
        return out
    }

    private static func resolveTestParamTypeExpr(
        declIdx: Int,
        cases: [Expr],
        checked: CheckedModule
    ) -> TypeExpr {
        if let alTy = checked.testParamTypes[declIdx] {
            return typeExpr(from: alTy)
        }
        guard let first = cases.first else { return .named(name: "i64", args: []) }
        switch first {
            case .boolLit: return .named(name: "bool", args: [])
            case .floatLit: return .named(name: "f64", args: [])
            case .stringLit: return .named(name: "Str", args: [])
            case .charLit: return .named(name: "u8", args: [])
            case .member(.ident(let tn), _): return .named(name: tn, args: [])
            case .call(.ident(let tn), let ga, _): return .named(name: tn, args: ga)
            default: return .named(name: "i64", args: [])
        }
    }

    private static func typeExpr(from ty: AlType) -> TypeExpr {
        switch ty {
            case .void: return .named(name: "void", args: [])
            case .bool: return .named(name: "bool", args: [])
            case .u8: return .named(name: "u8", args: [])
            case .u16: return .named(name: "u16", args: [])
            case .u32: return .named(name: "u32", args: [])
            case .u64: return .named(name: "u64", args: [])
            case .usize: return .named(name: "usize", args: [])
            case .u128: return .named(name: "u128", args: [])
            case .i32: return .named(name: "i32", args: [])
            case .i64: return .named(name: "i64", args: [])
            case .i128: return .named(name: "i128", args: [])
            case .f32: return .named(name: "f32", args: [])
            case .f64: return .named(name: "f64", args: [])
            case .span(let elem): return .named(name: "Span", args: [typeExpr(from: elem)])
            case .simd(let lanes, let elem): return .named(name: "Simd\(lanes)", args: [typeExpr(from: elem)])
            case .secret(let inner): return .secret(typeExpr(from: inner))
            case .untrusted(let inner): return .untrusted(typeExpr(from: inner))
            case .linear(let name), .structType(let name), .enumType(let name):
                return .named(name: name, args: [])
            case .fnType(let params, let ret):
                return .fnType(
                    isolation: .nonisolated,
                    isAsync: false,
                    isThrows: false,
                    params: params.map(typeExpr(from:)),
                    result: typeExpr(from: ret)
                )
        }
    }
}
