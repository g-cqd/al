internal import AlLex

extension Parser {
    enum ExprOpFrame {
        case lparen(elements: [TupleExprElement], currentLabel: String?)
        case unary(UnaryOp)
        case mutWrap
        case moveWrap
        case awaitWrap
        case tryWrap
        case binary(op: BinaryOp, prec: Int, lhs: Expr)
        case range(inclusive: Bool, lhs: Expr)
        case ternaryThen(cond: Expr)
        case ternaryElse(cond: Expr, thenExpr: Expr)
    }

    /// Fully iterative (heap-stack, ZERO Swift call-stack recursion) Pratt expression parser!
    /// Handles arbitrarily nested parentheses `((((...))))`, unary chains `----x`, ternary ladders
    /// `c ? 1 : c ? 1 : ...`, and binary precedence ladders without overflowing 512 KB cooperative
    /// or LSP worker thread stacks.
    mutating func parseExpr(minPrec: Int = 1) throws(ParseError) -> Expr {
        exprDepth += 1
        if exprDepth > 96 {
            throw ParseError(message: "maximum expression nesting depth (96) exceeded", offset: current.offset)
        }
        defer { exprDepth -= 1 }
        var opStack: [ExprOpFrame] = []
        var lhs: Expr
        var binarySteps = 0

        parseOperand: while true {
            try pushPrefixFrames(into: &opStack)
            lhs = try parsePostfix()

            while true {
                foldPrefixFrames(into: &lhs, opStack: &opStack)
                let levelMinPrec = frameMinPrec(in: opStack, defaultMinPrec: minPrec)

                if !(current.newlineBefore && !continuesPreviousLine()) {
                    let step = try stepInfixOperator(
                        lhs: &lhs,
                        opStack: &opStack,
                        levelMinPrec: levelMinPrec,
                        binarySteps: &binarySteps
                    )
                    switch step {
                        case .continueOperand: continue parseOperand
                        case .continueInfix: continue
                        case .done: break
                    }
                }

                foldBinaryOps(into: &lhs, opStack: &opStack, minPrec: 0)
                if let top = opStack.last {
                    switch top {
                        case .lparen(let elements, let currentLabel):
                            opStack.removeLast()
                            if let nextFrame = try advanceParenFrame(
                                elements: elements,
                                currentLabel: currentLabel,
                                lhs: &lhs
                            ) {
                                opStack.append(nextFrame)
                                continue parseOperand
                            }
                            continue
                        case .ternaryThen(let cond):
                            opStack.removeLast()
                            try expect(.colon, "':' in ternary expression")
                            opStack.append(.ternaryElse(cond: cond, thenExpr: lhs))
                            continue parseOperand
                        case .ternaryElse(let cond, let thenExpr):
                            opStack.removeLast()
                            lhs = .ifExpr(
                                cond: cond,
                                thenBranch: BlockExpr(statements: [], trailingExpr: thenExpr),
                                elseBranch: BlockExpr(statements: [], trailingExpr: lhs)
                            )
                            continue
                        default:
                            break
                    }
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
        exprDepth += 1
        if exprDepth > 96 {
            throw ParseError(message: "maximum expression nesting depth (96) exceeded", offset: current.offset)
        }
        defer { exprDepth -= 1 }
        var opStack: [ExprOpFrame] = []
        var lhs = initialLHS
        var needOperand = false
        var binarySteps = 0

        while true {
            if needOperand {
                try pushPrefixFrames(into: &opStack)
                lhs = try parsePostfix()
                needOperand = false
            }

            foldPrefixFrames(into: &lhs, opStack: &opStack)
            let levelMinPrec = frameMinPrec(in: opStack, defaultMinPrec: minPrec)

            if !(current.newlineBefore && !continuesPreviousLine()) {
                let step = try stepInfixOperator(
                    lhs: &lhs,
                    opStack: &opStack,
                    levelMinPrec: levelMinPrec,
                    binarySteps: &binarySteps
                )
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
            if let top = opStack.last {
                switch top {
                    case .lparen:
                        opStack.removeLast()
                        try expect(.rParen, "')'")
                        lhs = try parsePostfixSuffix(startingWith: lhs)
                        continue
                    case .ternaryThen(let cond):
                        opStack.removeLast()
                        try expect(.colon, "':' in ternary expression")
                        opStack.append(.ternaryElse(cond: cond, thenExpr: lhs))
                        needOperand = true
                        continue
                    case .ternaryElse(let cond, let thenExpr):
                        opStack.removeLast()
                        lhs = .ifExpr(
                            cond: cond,
                            thenBranch: BlockExpr(statements: [], trailingExpr: thenExpr),
                            elseBranch: BlockExpr(statements: [], trailingExpr: lhs)
                        )
                        continue
                    default:
                        break
                }
            }
            return lhs
        }
    }

    private mutating func advanceParenFrame(
        elements: [TupleExprElement],
        currentLabel: String?,
        lhs: inout Expr
    ) throws(ParseError) -> ExprOpFrame? {
        var elems = elements
        if current.kind == .comma {
            advance()
            elems.append(TupleExprElement(label: currentLabel, value: lhs))
            if current.kind == .rParen {
                advance()
                if elems.count < 2 {
                    throw ParseError(message: "tuple literal requires at least two elements", offset: current.offset)
                }
                lhs = try parsePostfixSuffix(startingWith: .tupleLit(elems))
                return nil
            }
            var nextLabel: String?
            if current.kind == .ident, peek().kind == .colon {
                nextLabel = text(advance())
                advance()
            }
            return .lparen(elements: elems, currentLabel: nextLabel)
        }
        try expect(.rParen, "')'")
        if !elems.isEmpty {
            elems.append(TupleExprElement(label: currentLabel, value: lhs))
            lhs = .tupleLit(elems)
        } else if currentLabel != nil {
            throw ParseError(message: "tuple literal requires at least two elements", offset: current.offset)
        }
        lhs = try parsePostfixSuffix(startingWith: lhs)
        return nil
    }

    private mutating func pushPrefixFrames(into opStack: inout [ExprOpFrame]) throws(ParseError) {
        while true {
            if current.kind == .lParen {
                advance()
                var lbl: String?
                if current.kind == .ident, peek().kind == .colon {
                    lbl = text(advance())
                    advance()
                }
                opStack.append(.lparen(elements: [], currentLabel: lbl))
                continue
            }
            if let frame = try nextPrefixOpFrame() {
                opStack.append(frame)
                continue
            }
            break
        }
    }

    private mutating func nextPrefixOpFrame() throws(ParseError) -> ExprOpFrame? {
        switch current.kind {
            case .minus:
                advance()
                return .unary(.neg)
            case .bang:
                advance()
                return .unary(.not)
            case .tilde:
                advance()
                return .unary(.bitNot)
            case .amp:
                advance()
                return .mutWrap
            default:
                if isOwnershipPrefix("inout") {
                    throw ParseError(
                        message: "'inout' at call sites was replaced by '&': write '&x'",
                        offset: current.offset
                    )
                }
                if isOwnershipPrefix("consume") {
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
                case .lparen, .binary, .range, .ternaryThen, .ternaryElse:
                    return
            }
        }
    }

    private func frameMinPrec(in opStack: [ExprOpFrame], defaultMinPrec: Int) -> Int {
        for frame in opStack.reversed() {
            switch frame {
                case .lparen, .ternaryThen: return 1
                case .ternaryElse: return 2
                default: continue
            }
        }
        return defaultMinPrec
    }

    private mutating func stepInfixOperator(
        lhs: inout Expr,
        opStack: inout [ExprOpFrame],
        levelMinPrec: Int,
        binarySteps: inout Int
    ) throws(ParseError) -> InfixStep {
        binarySteps += 1
        if binarySteps > 512 {
            throw ParseError(
                message: "maximum binary/infix expression chain depth (512) exceeded",
                offset: current.offset
            )
        }
        if current.kind == .kwAs, 11 >= levelMinPrec {
            advance()
            lhs = .cast(lhs, try parseType())
            return .continueInfix
        }
        if current.kind == .question, !current.adjacentPrev, 2 >= levelMinPrec {
            foldBinaryOps(into: &lhs, opStack: &opStack, minPrec: 3)
            advance()
            opStack.append(.ternaryThen(cond: lhs))
            return .continueOperand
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
