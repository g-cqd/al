internal import AlLex

/// Iterative `if let` / `guard` / `guard let` block completion helpers.
extension Parser {
    mutating func finishGuardElse(
        cond: Expr,
        offset: Int,
        completed: BlockExpr,
        frames: inout [BlockFrame]
    ) throws(ParseError) {
        guard Self.blockExitsScope(completed) else {
            throw ParseError(
                message: "'guard' body must exit the current scope via 'return', 'throw', 'break', or 'continue'",
                offset: offset
            )
        }
        try finishChildStmt(
            .expr(.ifExpr(cond: .unary(.not, cond), thenBranch: completed, elseBranch: nil)),
            into: &frames
        )
    }

    mutating func completeIfLetThen(
        binding: String,
        subject: Expr,
        thenBlock: BlockExpr,
        isExprRoot: Bool,
        frames: inout [BlockFrame]
    ) throws(ParseError) -> BlockMachineResult? {
        if current.kind == .kwElse {
            advance()
            let bNode = syntaxBuilder.beginNode(.block, startToken: cursor)
            try expect(.lBrace, "'{'")
            frames.append(
                BlockFrame(
                    nodeID: bNode,
                    stmts: [],
                    activeStmtNode: nil,
                    kind: .ifLetElse(binding: binding, subject: subject, thenBranch: thenBlock, isExprRoot: isExprRoot)
                )
            )
            return nil
        }
        return try completeIfLetElse(
            binding: binding,
            subject: subject,
            thenBlock: thenBlock,
            elseBlock: BlockExpr(statements: [], trailingExpr: nil),
            isExprRoot: isExprRoot,
            frames: &frames
        )
    }

    mutating func completeIfLetElse(
        binding: String,
        subject: Expr,
        thenBlock: BlockExpr,
        elseBlock: BlockExpr,
        isExprRoot: Bool,
        frames: inout [BlockFrame]
    ) throws(ParseError) -> BlockMachineResult? {
        let sw = Expr.switchExpr(
            subject: subject,
            arms: [
                SwitchArm(
                    patterns: [.enumCase(name: "some", bindings: [binding])],
                    guardExpr: nil,
                    isDefault: false,
                    body: thenBlock
                ),
                SwitchArm(
                    patterns: [.enumCase(name: "none", bindings: [])],
                    guardExpr: nil,
                    isDefault: false,
                    body: elseBlock
                )
            ]
        )
        if isExprRoot { return .expr(sw) }
        let fullExpr = try maybeContinueInfix(sw)
        try finishChildStmt(.expr(fullExpr), into: &frames)
        return nil
    }

    mutating func finishGuardLetElse(
        binding: String,
        subject: Expr,
        offset: Int,
        completed: BlockExpr,
        frames: inout [BlockFrame]
    ) throws(ParseError) {
        guard Self.blockExitsScope(completed) else {
            throw ParseError(
                message: "'guard let' body must exit the current scope via 'return', 'throw', 'break', or 'continue'",
                offset: offset
            )
        }
        let tmpBind = "__al_gl_\(binding)"
        let sw = Expr.switchExpr(
            subject: subject,
            arms: [
                SwitchArm(
                    patterns: [.enumCase(name: "some", bindings: [tmpBind])],
                    guardExpr: nil,
                    isDefault: false,
                    body: BlockExpr(statements: [], trailingExpr: .ident(tmpBind))
                ),
                SwitchArm(
                    patterns: [.enumCase(name: "none", bindings: [])],
                    guardExpr: nil,
                    isDefault: false,
                    body: completed
                )
            ]
        )
        try finishChildStmt(.letBind(name: binding, type: nil, value: sw), into: &frames)
    }
}
