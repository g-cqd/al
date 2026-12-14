internal import AlLex

extension Parser {
    enum ExprOpFrame {
        case lparen
        case unary(UnaryOp)
        case mutWrap
        case moveWrap
        case awaitWrap
        case tryWrap
        case binary(op: BinaryOp, prec: Int, lhs: Expr)
        case range(inclusive: Bool, lhs: Expr)
    }

    /// Fully iterative (heap-stack, ZERO Swift call-stack recursion) Pratt expression parser!
    /// Handles arbitrarily nested parentheses `((((...))))`, unary chains `----x`, and binary
    /// precedence ladders without overflowing 512 KB cooperative/LSP worker thread stacks.
    mutating func parseExpr(minPrec: Int = 1) throws(ParseError) -> Expr {
        var opStack: [ExprOpFrame] = []
        var lhs: Expr

        parseOperand: while true {
            pushPrefixFrames(into: &opStack)
            lhs = try parsePostfix()

            while true {
                foldPrefixFrames(into: &lhs, opStack: &opStack)
                let levelMinPrec = hasOpenParen(in: opStack) ? 1 : minPrec

                if !(current.newlineBefore && !isContinuationToken(current.kind)) {
                    let step = try stepInfixOperator(lhs: &lhs, opStack: &opStack, levelMinPrec: levelMinPrec)
                    switch step {
                        case .continueOperand: continue parseOperand
                        case .continueInfix: continue
                        case .done: break
                    }
                }

                foldBinaryOps(into: &lhs, opStack: &opStack, minPrec: 0)
                if let top = opStack.last, case .lparen = top {
                    opStack.removeLast()
                    try expect(.rParen, "')'")
                    lhs = try parsePostfixSuffix(startingWith: lhs)
                    continue
                }
                return lhs
            }
        }
    }

    private enum InfixStep {
        case continueOperand
        case continueInfix
        case done
    }

    mutating func parsePrattContinuation(initialLHS: Expr, minPrec: Int = 1) throws(ParseError) -> Expr {
        var opStack: [ExprOpFrame] = []
        var lhs = initialLHS
        var needOperand = false

        while true {
            if needOperand {
                pushPrefixFrames(into: &opStack)
                lhs = try parsePostfix()
                needOperand = false
            }
            foldPrefixFrames(into: &lhs, opStack: &opStack)
            let levelMinPrec = hasOpenParen(in: opStack) ? 1 : minPrec

            if !(current.newlineBefore && !isContinuationToken(current.kind)) {
                let step = try stepInfixOperator(lhs: &lhs, opStack: &opStack, levelMinPrec: levelMinPrec)
                switch step {
                    case .continueOperand:
                        needOperand = true
                        continue
                    case .continueInfix:
                        continue
                    case .done:
                        break
                }
            }

            foldBinaryOps(into: &lhs, opStack: &opStack, minPrec: 0)
            if let top = opStack.last, case .lparen = top {
                opStack.removeLast()
                try expect(.rParen, "')'")
                lhs = try parsePostfixSuffix(startingWith: lhs)
                continue
            }
            return lhs
        }
    }

    private mutating func pushPrefixFrames(into opStack: inout [ExprOpFrame]) {
        while let frame = nextPrefixFrame() {
            opStack.append(frame)
        }
    }

    private mutating func nextPrefixFrame() -> ExprOpFrame? {
        switch current.kind {
            case .lParen:
                advance()
                return .lparen
            case .minus:
                advance()
                return .unary(.neg)
            case .bang:
                advance()
                return .unary(.not)
            case .tilde:
                advance()
                return .unary(.bitNot)
            case .kwMut:
                advance()
                return .mutWrap
            default:
                if isIdent("move") {
                    advance()
                    return .moveWrap
                }
                if isIdent("await") {
                    advance()
                    return .awaitWrap
                }
                if isIdent("try") {
                    advance()
                    return .tryWrap
                }
                return nil
        }
    }

    private func foldPrefixFrames(into lhs: inout Expr, opStack: inout [ExprOpFrame]) {
        while let top = opStack.last {
            switch top {
                case .unary(let u):
                    opStack.removeLast()
                    lhs = .unary(u, lhs)
                case .mutWrap:
                    opStack.removeLast()
                    lhs = .mutExpr(lhs)
                case .moveWrap:
                    opStack.removeLast()
                    lhs = .moveExpr(lhs)
                case .awaitWrap:
                    opStack.removeLast()
                    lhs = .awaitExpr(lhs)
                case .tryWrap:
                    opStack.removeLast()
                    lhs = .tryExpr(lhs)
                case .lparen, .binary, .range:
                    return
            }
        }
    }

    private func hasOpenParen(in opStack: [ExprOpFrame]) -> Bool {
        opStack.contains {
            if case .lparen = $0 { return true }
            return false
        }
    }

    private mutating func stepInfixOperator(
        lhs: inout Expr,
        opStack: inout [ExprOpFrame],
        levelMinPrec: Int
    ) throws(ParseError) -> InfixStep {
        if current.kind == .kwAs, 11 >= levelMinPrec {
            advance()
            lhs = .cast(lhs, try parseType())
            return .continueInfix
        }
        if current.kind == .question, !current.adjacentPrev, 2 >= levelMinPrec {
            foldBinaryOps(into: &lhs, opStack: &opStack, minPrec: 3)
            advance()
            let thenExpr = try parseExpr(minPrec: 1)
            try expect(.colon, "':' in ternary expression")
            let elseExpr = try parseExpr(minPrec: 2)
            lhs = .ifExpr(
                cond: lhs,
                thenBranch: BlockExpr(statements: [], trailingExpr: thenExpr),
                elseBranch: BlockExpr(statements: [], trailingExpr: elseExpr)
            )
            return .continueInfix
        }
        if current.kind == .dotDot || current.kind == .dotDotEq, peek().kind != .rBracket, 6 >= levelMinPrec {
            foldBinaryOps(into: &lhs, opStack: &opStack, minPrec: 7)
            let inclusive = current.kind == .dotDotEq
            advance()
            opStack.append(.range(inclusive: inclusive, lhs: lhs))
            return .continueOperand
        }
        if let info = binaryOpInfo(), info.prec >= levelMinPrec {
            foldBinaryOps(into: &lhs, opStack: &opStack, minPrec: info.prec)
            for _ in 0 ..< info.tokenCount { advance() }
            opStack.append(.binary(op: info.op, prec: info.prec, lhs: lhs))
            return .continueOperand
        }
        return .done
    }

    private func foldBinaryOps(into lhs: inout Expr, opStack: inout [ExprOpFrame], minPrec: Int) {
        while let top = opStack.last {
            switch top {
                case .binary(let op, let prec, let prevLhs)
                where AlParseContracts.shouldFoldBinaryOp(topPrec: prec, nextPrec: minPrec, minPrec: minPrec):
                    opStack.removeLast()
                    lhs = .binary(op, prevLhs, lhs)
                case .range(let inc, let start)
                where AlParseContracts.shouldFoldBinaryOp(topPrec: 6, nextPrec: minPrec, minPrec: minPrec):
                    opStack.removeLast()
                    lhs = .range(start: start, end: lhs, inclusive: inc)
                default:
                    return
            }
        }
    }
}
