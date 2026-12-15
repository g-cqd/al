internal import AlCheck
internal import AlParse

extension LLVMEmitter {
    static func emitTestFunctions(_ test: TestDecl, ctx: inout EmitContext) -> String {
        var out = ""
        let sig = FunctionSignature(params: [], returnType: .bool)
        let bodies: [BlockExpr]
        if let paramName = test.paramName, !test.paramCases.isEmpty {
            bodies = test.paramCases.map { caseExpr in
                let pTy: TypeExpr =
                    if case .boolLit = caseExpr { .named(name: "bool", args: []) } else {
                        .named(name: "i64", args: [])
                    }
                return BlockExpr(
                    statements: [.letBind(name: paramName, type: pTy, value: caseExpr)] + test.body.statements,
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
}
