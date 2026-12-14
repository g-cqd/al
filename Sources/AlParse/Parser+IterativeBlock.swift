internal import AlLex

/// Fully iterative (heap-stack, ZERO Swift call-stack recursion) block, `if`/`else if`/`else`,
/// `for`, and `defer` parser. Handles 1,500+ nested `if` / `{ ... }` / `for` / `defer` blocks
/// safely on 512 KB cooperative/LSP worker thread stacks.
extension Parser {
    enum BlockContainer {
        case root
        case blockExpr
        case deferStmt(onError: Bool)
        case forRange(binding: String, start: Expr, end: Expr, inclusive: Bool, invariant: Expr?, limit: Expr?)
        case forIn(binding: String, collection: Expr, invariant: Expr?, limit: Expr?)
        case forCond(cond: Expr, invariant: Expr?, limit: Expr?)
        case ifThen(cond: Expr, chain: [(cond: Expr, thenBranch: BlockExpr)], isExprRoot: Bool)
        case ifElse(cond: Expr, thenBranch: BlockExpr, chain: [(cond: Expr, thenBranch: BlockExpr)], isExprRoot: Bool)
        case guardElse(cond: Expr, offset: Int)
    }

    struct BlockFrame {
        let nodeID: NodeID
        var stmts: [Stmt]
        var activeStmtNode: NodeID?
        let kind: BlockContainer
    }

    enum BlockMachineResult {
        case block(BlockExpr)
        case expr(Expr)
    }

    mutating func parseBlockIterative() throws(ParseError) -> BlockExpr {
        let node = syntaxBuilder.beginNode(.block, startToken: cursor)
        try expect(.lBrace, "'{'")
        let initial = BlockFrame(nodeID: node, stmts: [], activeStmtNode: nil, kind: .root)
        let res = try runBlockMachine(initialFrame: initial)
        if case .block(let b) = res { return b }
        return BlockExpr(statements: [], trailingExpr: nil)
    }

    mutating func parseBlockBodyUntilBraceIterative() throws(ParseError) -> BlockExpr {
        let initial = BlockFrame(nodeID: .invalid, stmts: [], activeStmtNode: nil, kind: .root)
        let res = try runBlockMachine(initialFrame: initial)
        if case .block(let b) = res { return b }
        return BlockExpr(statements: [], trailingExpr: nil)
    }

    mutating func parseIfExprIterative() throws(ParseError) -> Expr {
        try expect(.kwIf, "'if'")
        let saved = disallowTrailingBlock
        disallowTrailingBlock = true
        let cond = try parseExpr()
        disallowTrailingBlock = saved
        let node = syntaxBuilder.beginNode(.block, startToken: cursor)
        try expect(.lBrace, "'{'")
        let initial = BlockFrame(
            nodeID: node,
            stmts: [],
            activeStmtNode: nil,
            kind: .ifThen(cond: cond, chain: [], isExprRoot: true)
        )
        let res = try runBlockMachine(initialFrame: initial)
        if case .expr(let e) = res { return e }
        return .boolLit(false)
    }

    private mutating func runBlockMachine(initialFrame: BlockFrame) throws(ParseError) -> BlockMachineResult {
        var frames: [BlockFrame] = [initialFrame]
        while !frames.isEmpty {
            if current.kind == .rBrace || current.kind == .eof {
                let completed = try closeTopBlockFrame(&frames)
                if let result = try attachCompletedBlock(completed.block, kind: completed.kind, frames: &frames) {
                    return result
                }
                continue
            }
            try stepBlockStatement(&frames)
        }
        return .block(BlockExpr(statements: [], trailingExpr: nil))
    }

    private mutating func closeTopBlockFrame(
        _ frames: inout [BlockFrame]
    ) throws(ParseError) -> (block: BlockExpr, kind: BlockContainer) {
        var frame = frames.removeLast()
        try expect(.rBrace, "'}'")
        if frame.nodeID.isValid {
            syntaxBuilder.endNode(frame.nodeID, endTokenExclusive: cursor)
        }
        var trailing: Expr?
        if let last = frame.stmts.last, case .expr(let t) = last {
            frame.stmts.removeLast()
            trailing = t
        }
        return (BlockExpr(statements: frame.stmts, trailingExpr: trailing), frame.kind)
    }

    private mutating func stepBlockStatement(_ frames: inout [BlockFrame]) throws(ParseError) {
        let parentIdx = frames.count - 1
        let stmtNode = syntaxBuilder.beginNode(.stmt, startToken: cursor)
        if isIdent("guard") {
            frames[parentIdx].activeStmtNode = stmtNode
            let guardOffset = current.offset
            advance()
            let saved = disallowTrailingBlock
            disallowTrailingBlock = true
            let cond = try parseExpr()
            disallowTrailingBlock = saved
            try expect(.kwElse, "'else'")
            let bNode = syntaxBuilder.beginNode(.block, startToken: cursor)
            try expect(.lBrace, "'{'")
            frames.append(
                BlockFrame(
                    nodeID: bNode,
                    stmts: [],
                    activeStmtNode: nil,
                    kind: .guardElse(cond: cond, offset: guardOffset)
                )
            )
            return
        }
        if current.kind == .kwIf {
            frames[parentIdx].activeStmtNode = stmtNode
            advance()
            let saved = disallowTrailingBlock
            disallowTrailingBlock = true
            let cond = try parseExpr()
            disallowTrailingBlock = saved
            let bNode = syntaxBuilder.beginNode(.block, startToken: cursor)
            try expect(.lBrace, "'{'")
            frames.append(
                BlockFrame(
                    nodeID: bNode,
                    stmts: [],
                    activeStmtNode: nil,
                    kind: .ifThen(cond: cond, chain: [], isExprRoot: false)
                )
            )
            return
        }
        if current.kind == .kwFor {
            frames[parentIdx].activeStmtNode = stmtNode
            let container = try parseForHeaderIterative()
            let bNode = syntaxBuilder.beginNode(.block, startToken: cursor)
            try expect(.lBrace, "'{'")
            frames.append(BlockFrame(nodeID: bNode, stmts: [], activeStmtNode: nil, kind: container))
            return
        }
        if current.kind == .kwDefer {
            frames[parentIdx].activeStmtNode = stmtNode
            let onErr = try parseDeferHeader()
            let bNode = syntaxBuilder.beginNode(.block, startToken: cursor)
            try expect(.lBrace, "'{'")
            frames.append(BlockFrame(nodeID: bNode, stmts: [], activeStmtNode: nil, kind: .deferStmt(onError: onErr)))
            return
        }
        if current.kind == .lBrace && !isClosureHeader() {
            frames[parentIdx].activeStmtNode = stmtNode
            let bNode = syntaxBuilder.beginNode(.block, startToken: cursor)
            try expect(.lBrace, "'{'")
            frames.append(BlockFrame(nodeID: bNode, stmts: [], activeStmtNode: nil, kind: .blockExpr))
            return
        }
        if (current.kind == .kwLet || current.kind == .kwVar)
            && (peek().kind == .lBracket || peek().kind == .lParen)
        {
            frames[parentIdx].stmts.append(contentsOf: try parseDestructuringBindingStmts())
        } else {
            frames[parentIdx].stmts.append(try parseStmt())
        }
        syntaxBuilder.endNode(stmtNode, endTokenExclusive: cursor)
        consumeOptionalSemicolons()
    }

    private mutating func attachCompletedBlock(
        _ completed: BlockExpr,
        kind: BlockContainer,
        frames: inout [BlockFrame]
    ) throws(ParseError) -> BlockMachineResult? {
        switch kind {
            case .root:
                return .block(completed)
            case .blockExpr:
                try finishChildStmt(.expr(.block(completed)), into: &frames)
                return nil
            case .deferStmt(let onErr):
                try finishChildStmt(.deferStmt(onError: onErr, body: completed), into: &frames)
                return nil
            case .forRange(let b, let s, let e, let inc, let inv, let lim):
                let stmt = Stmt.forRange(
                    ForRangeStmt(
                        binding: b,
                        start: s,
                        end: e,
                        inclusive: inc,
                        invariant: inv,
                        limit: lim,
                        body: completed
                    )
                )
                try finishChildStmt(stmt, into: &frames)
                return nil
            case .forIn(let b, let coll, let inv, let lim):
                let stmt = Stmt.forIn(
                    ForInStmt(binding: b, collection: coll, invariant: inv, limit: lim, body: completed)
                )
                try finishChildStmt(stmt, into: &frames)
                return nil
            case .forCond(let cond, let inv, let lim):
                let stmt = Stmt.forCond(ForCondStmt(cond: cond, invariant: inv, limit: lim, body: completed))
                try finishChildStmt(stmt, into: &frames)
                return nil
            case .ifThen(let cond, let chain, let isExprRoot):
                return try completeIfThen(
                    cond: cond,
                    thenBlock: completed,
                    chain: chain,
                    isExprRoot: isExprRoot,
                    frames: &frames
                )
            case .ifElse(let cond, let thenBlock, let chain, let isExprRoot):
                var expr = Expr.ifExpr(cond: cond, thenBranch: thenBlock, elseBranch: completed)
                for (c, t) in chain.reversed() {
                    expr = .ifExpr(cond: c, thenBranch: t, elseBranch: BlockExpr(statements: [], trailingExpr: expr))
                }
                if isExprRoot { return .expr(expr) }
                let fullExpr = try maybeContinueInfix(expr)
                try finishChildStmt(.expr(fullExpr), into: &frames)
                return nil
            case .guardElse(let cond, let offset):
                guard Self.blockExitsScope(completed) else {
                    throw ParseError(
                        message:
                            "'guard' body must exit the current scope via 'return', 'throw', 'break', or 'continue'",
                        offset: offset
                    )
                }
                try finishChildStmt(
                    .expr(.ifExpr(cond: .unary(.not, cond), thenBranch: completed, elseBranch: nil)),
                    into: &frames
                )
                return nil
        }
    }

    private static func blockExitsScope(_ block: BlockExpr) -> Bool {
        for stmt in block.statements {
            switch stmt {
                case .returnStmt, .throwStmt, .breakStmt, .continueStmt:
                    return true
                case .expr(.ifExpr(_, let thenB, let elseB?)):
                    if blockExitsScope(thenB) && blockExitsScope(elseB) { return true }
                default:
                    continue
            }
        }
        if case .ifExpr(_, let thenB, let elseB?)? = block.trailingExpr {
            return blockExitsScope(thenB) && blockExitsScope(elseB)
        }
        return false
    }

    private mutating func completeIfThen(
        cond: Expr,
        thenBlock: BlockExpr,
        chain: [(cond: Expr, thenBranch: BlockExpr)],
        isExprRoot: Bool,
        frames: inout [BlockFrame]
    ) throws(ParseError) -> BlockMachineResult? {
        if current.kind == .kwElse {
            advance()
            if current.kind == .kwIf {
                advance()
                let saved = disallowTrailingBlock
                disallowTrailingBlock = true
                let nextCond = try parseExpr()
                disallowTrailingBlock = saved
                var nextChain = chain
                nextChain.append((cond, thenBlock))
                let bNode = syntaxBuilder.beginNode(.block, startToken: cursor)
                try expect(.lBrace, "'{'")
                frames.append(
                    BlockFrame(
                        nodeID: bNode,
                        stmts: [],
                        activeStmtNode: nil,
                        kind: .ifThen(cond: nextCond, chain: nextChain, isExprRoot: isExprRoot)
                    )
                )
                return nil
            }
            let bNode = syntaxBuilder.beginNode(.block, startToken: cursor)
            try expect(.lBrace, "'{'")
            frames.append(
                BlockFrame(
                    nodeID: bNode,
                    stmts: [],
                    activeStmtNode: nil,
                    kind: .ifElse(cond: cond, thenBranch: thenBlock, chain: chain, isExprRoot: isExprRoot)
                )
            )
            return nil
        }
        var expr = Expr.ifExpr(cond: cond, thenBranch: thenBlock, elseBranch: nil)
        for (c, t) in chain.reversed() {
            expr = .ifExpr(cond: c, thenBranch: t, elseBranch: BlockExpr(statements: [], trailingExpr: expr))
        }
        if isExprRoot { return .expr(expr) }
        let fullExpr = try maybeContinueInfix(expr)
        try finishChildStmt(.expr(fullExpr), into: &frames)
        return nil
    }

    private mutating func maybeContinueInfix(_ expr: Expr) throws(ParseError) -> Expr {
        if !(current.newlineBefore && !isContinuationToken(current.kind)),
            binaryOpInfo() != nil || current.kind == .question || current.kind == .kwAs
                || current.kind == .dotDot || current.kind == .dotDotEq
        {
            return try parsePrattContinuation(initialLHS: expr)
        }
        return expr
    }

    private mutating func finishChildStmt(_ stmt: Stmt, into frames: inout [BlockFrame]) throws(ParseError) {
        guard !frames.isEmpty else { return }
        let parentIdx = frames.count - 1
        if let stmtNode = frames[parentIdx].activeStmtNode {
            syntaxBuilder.endNode(stmtNode, endTokenExclusive: cursor)
            frames[parentIdx].activeStmtNode = nil
        }
        frames[parentIdx].stmts.append(stmt)
        consumeOptionalSemicolons()
    }

    private mutating func parseDeferHeader() throws(ParseError) -> Bool {
        advance()
        var onErr = isIdent("on_err") || isIdent("on_error")
        if onErr {
            advance()
        } else if current.kind == .lParen {
            advance()
            onErr = isIdent("on_err") || isIdent("on_error")
            if onErr { advance() }
            try expect(.rParen, "')'")
        }
        return onErr
    }

    private mutating func parseForHeaderIterative() throws(ParseError) -> BlockContainer {
        try expect(.kwFor, "'for'")
        let savedDisallow = disallowTrailingBlock
        disallowTrailingBlock = true
        if current.kind == .ident, peek().kind == .kwIn {
            let binding = text(advance())
            advance()
            let start = try parseExpr()
            if case .range(let lo, let hi, let inclusive) = start {
                let (inv, lim) = try parseLoopClauses()
                disallowTrailingBlock = savedDisallow
                return .forRange(binding: binding, start: lo, end: hi, inclusive: inclusive, invariant: inv, limit: lim)
            }
            if current.kind == .dotDot || current.kind == .dotDotEq {
                let inclusive = current.kind == .dotDotEq
                advance()
                let end = try parseExpr()
                let (inv, lim) = try parseLoopClauses()
                disallowTrailingBlock = savedDisallow
                return .forRange(
                    binding: binding,
                    start: start,
                    end: end,
                    inclusive: inclusive,
                    invariant: inv,
                    limit: lim
                )
            }
            let (inv, lim) = try parseLoopClauses()
            disallowTrailingBlock = savedDisallow
            return .forIn(binding: binding, collection: start, invariant: inv, limit: lim)
        }
        let cond = try parseExpr()
        let (inv, lim) = try parseLoopClauses()
        disallowTrailingBlock = savedDisallow
        return .forCond(cond: cond, invariant: inv, limit: lim)
    }
}
