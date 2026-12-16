internal import AlLex

/// Fully iterative (heap-stack, ZERO Swift call-stack recursion) block, `if`/`else if`/`else`,
/// `for`, and `defer` parser. Handles 1,500+ nested `if` / `{ ... }` / `for` / `defer` blocks
/// safely on 512 KB cooperative/LSP worker thread stacks.
extension Parser {
    enum BlockContainer {
        case root
        case blockExpr(isUnsafe: Bool)
        case deferStmt(onError: Bool, errorBinding: String?)
        case forRange(binding: String, start: Expr, end: Expr, inclusive: Bool, invariant: Expr?, limit: Expr?)
        case forIn(binding: String, collection: Expr, invariant: Expr?, limit: Expr?)
        case forCond(cond: Expr, invariant: Expr?, limit: Expr?)
        case ifThen(cond: Expr, chain: [(cond: Expr, thenBranch: BlockExpr)], isExprRoot: Bool)
        case ifElse(cond: Expr, thenBranch: BlockExpr, chain: [(cond: Expr, thenBranch: BlockExpr)], isExprRoot: Bool)
        case ifLetThen(binding: String, subject: Expr, isExprRoot: Bool)
        case ifLetElse(binding: String, subject: Expr, thenBranch: BlockExpr, isExprRoot: Bool)
        case guardElse(cond: Expr, offset: Int)
        case guardLetElse(binding: String, subject: Expr, offset: Int)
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
        let kind: BlockContainer
        if current.kind == .kwLet {
            advance()
            let binding = try expectIdent("optional binding name")
            let subject: Expr
            if current.kind == .eq {
                advance()
                let saved = disallowTrailingBlock
                disallowTrailingBlock = true
                subject = try parseExpr()
                disallowTrailingBlock = saved
            } else {
                subject = .ident(binding)
            }
            kind = .ifLetThen(binding: binding, subject: subject, isExprRoot: true)
        } else {
            let saved = disallowTrailingBlock
            disallowTrailingBlock = true
            let cond = try parseExpr()
            disallowTrailingBlock = saved
            kind = .ifThen(cond: cond, chain: [], isExprRoot: true)
        }
        let node = syntaxBuilder.beginNode(.block, startToken: cursor)
        try expect(.lBrace, "'{'")
        let initial = BlockFrame(nodeID: node, stmts: [], activeStmtNode: nil, kind: kind)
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
        if let child = try tryBeginCompoundBlockStmt() {
            frames[parentIdx].activeStmtNode = stmtNode
            frames.append(child)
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
        try endStatement()
    }

    /// A statement ends at a line break, a `;`, or the closing `}`. Two statements on one line with nothing
    /// between them (`let x = a let y = b`) are an error rather than silently two statements.
    mutating func endStatement() throws(ParseError) {
        if current.kind == .semicolon {
            consumeOptionalSemicolons()
            return
        }
        if current.kind == .rBrace || current.kind == .eof || current.newlineBefore { return }
        throw ParseError(
            message: "expected a line break after the statement, found '\(text(current))'",
            offset: current.offset
        )
    }

    private mutating func parseOptionalBindingHeader() throws(ParseError) -> (binding: String, subject: Expr) {
        advance()
        let binding = try expectIdent("optional binding name")
        if current.kind == .eq {
            advance()
            let saved = disallowTrailingBlock
            disallowTrailingBlock = true
            let subject = try parseExpr()
            disallowTrailingBlock = saved
            return (binding, subject)
        }
        return (binding, .ident(binding))
    }

    private mutating func tryBeginCompoundBlockStmt() throws(ParseError) -> BlockFrame? {
        let container: BlockContainer
        if isIdent("guard") {
            let guardOffset = current.offset
            advance()
            if current.kind == .kwLet {
                let (binding, subject) = try parseOptionalBindingHeader()
                try expect(.kwElse, "'else'")
                container = .guardLetElse(binding: binding, subject: subject, offset: guardOffset)
            } else {
                let saved = disallowTrailingBlock
                disallowTrailingBlock = true
                let cond = try parseExpr()
                disallowTrailingBlock = saved
                try expect(.kwElse, "'else'")
                container = .guardElse(cond: cond, offset: guardOffset)
            }
        } else if current.kind == .kwIf {
            advance()
            if current.kind == .kwLet {
                let (binding, subject) = try parseOptionalBindingHeader()
                container = .ifLetThen(binding: binding, subject: subject, isExprRoot: false)
            } else {
                let saved = disallowTrailingBlock
                disallowTrailingBlock = true
                let cond = try parseExpr()
                disallowTrailingBlock = saved
                container = .ifThen(cond: cond, chain: [], isExprRoot: false)
            }
        } else if isIdent("while") {
            advance()
            let savedDisallow = disallowTrailingBlock
            disallowTrailingBlock = true
            let cond = try parseExpr()
            let (inv, lim) = try parseLoopClauses()
            disallowTrailingBlock = savedDisallow
            container = .forCond(cond: cond, invariant: inv, limit: lim)
        } else if current.kind == .kwFor {
            container = try parseForHeaderIterative()
        } else if current.kind == .kwDefer {
            let onErr = try parseDeferHeader()
            let bNode = syntaxBuilder.beginNode(.block, startToken: cursor)
            try expect(.lBrace, "'{'")
            var errBinding: String? = nil
            if current.kind == .ident, peek().kind == .kwIn {
                errBinding = text(advance())
                advance()
            }
            return BlockFrame(
                nodeID: bNode,
                stmts: [],
                activeStmtNode: nil,
                kind: .deferStmt(onError: onErr, errorBinding: errBinding)
            )
        } else if isIdent("unsafe") && peek().kind == .lBrace {
            advance()
            container = .blockExpr(isUnsafe: true)
        } else if current.kind == .lBrace && !isClosureHeader() {
            container = .blockExpr(isUnsafe: false)
        } else {
            return nil
        }
        let bNode = syntaxBuilder.beginNode(.block, startToken: cursor)
        try expect(.lBrace, "'{'")
        return BlockFrame(nodeID: bNode, stmts: [], activeStmtNode: nil, kind: container)
    }

    private mutating func attachCompletedBlock(
        _ completed: BlockExpr,
        kind: BlockContainer,
        frames: inout [BlockFrame]
    ) throws(ParseError) -> BlockMachineResult? {
        switch kind {
            case .root:
                return .block(completed)
            case .blockExpr(let isUnsafe):
                let blk =
                    isUnsafe
                    ? BlockExpr(statements: completed.statements, trailingExpr: completed.trailingExpr, isUnsafe: true)
                    : completed
                try finishChildStmt(.expr(.block(blk)), into: &frames)
            case .deferStmt(let onErr, let errBinding):
                try finishChildStmt(
                    .deferStmt(onError: onErr, errorBinding: errBinding, body: completed),
                    into: &frames
                )
            case .forRange(let b, let s, let e, let inc, let inv, let lim):
                let stmt = ForRangeStmt(
                    binding: b,
                    start: s,
                    end: e,
                    inclusive: inc,
                    invariant: inv,
                    limit: lim,
                    body: completed
                )
                try finishChildStmt(.forRange(stmt), into: &frames)
            case .forIn(let b, let coll, let inv, let lim):
                try finishChildStmt(
                    .forIn(ForInStmt(binding: b, collection: coll, invariant: inv, limit: lim, body: completed)),
                    into: &frames
                )
            case .forCond(let cond, let inv, let lim):
                try finishChildStmt(
                    .forCond(ForCondStmt(cond: cond, invariant: inv, limit: lim, body: completed)),
                    into: &frames
                )
            case .ifThen(let c, let ch, let root):
                return try completeIfThen(cond: c, thenBlock: completed, chain: ch, isExprRoot: root, frames: &frames)
            case .ifElse(let c, let tb, let ch, let root):
                return try completeIfElse(
                    cond: c,
                    thenBlock: tb,
                    elseBlock: completed,
                    chain: ch,
                    isExprRoot: root,
                    frames: &frames
                )
            case .ifLetThen(let b, let s, let root):
                return try completeIfLetThen(
                    binding: b,
                    subject: s,
                    thenBlock: completed,
                    isExprRoot: root,
                    frames: &frames
                )
            case .ifLetElse(let b, let s, let tb, let root):
                return try completeIfLetElse(
                    binding: b,
                    subject: s,
                    thenBlock: tb,
                    elseBlock: completed,
                    isExprRoot: root,
                    frames: &frames
                )
            case .guardElse(let c, let off):
                try finishGuardElse(cond: c, offset: off, completed: completed, frames: &frames)
            case .guardLetElse(let b, let s, let off):
                try finishGuardLetElse(binding: b, subject: s, offset: off, completed: completed, frames: &frames)
        }
        return nil
    }

    private mutating func completeIfElse(
        cond: Expr,
        thenBlock: BlockExpr,
        elseBlock: BlockExpr,
        chain: [(cond: Expr, thenBranch: BlockExpr)],
        isExprRoot: Bool,
        frames: inout [BlockFrame]
    ) throws(ParseError) -> BlockMachineResult? {
        var expr = Expr.ifExpr(cond: cond, thenBranch: thenBlock, elseBranch: elseBlock)
        for (c, t) in chain.reversed() {
            expr = .ifExpr(cond: c, thenBranch: t, elseBranch: BlockExpr(statements: [], trailingExpr: expr))
        }
        if isExprRoot { return .expr(expr) }
        let fullExpr = try maybeContinueInfix(expr)
        try finishChildStmt(.expr(fullExpr), into: &frames)
        return nil
    }

    static func blockExitsScope(_ block: BlockExpr) -> Bool {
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
                if chain.count >= 512 {
                    throw ParseError(
                        message: "maximum 'else if' chain depth (512) exceeded",
                        offset: current.offset
                    )
                }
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

    mutating func maybeContinueInfix(_ expr: Expr) throws(ParseError) -> Expr {
        if !(current.newlineBefore && !continuesPreviousLine()),
            binaryOpInfo() != nil || current.kind == .question || current.kind == .kwAs
                || current.kind == .dotDot || current.kind == .dotDotEq
        {
            return try parsePrattContinuation(initialLHS: expr)
        }
        return expr
    }

    mutating func finishChildStmt(_ stmt: Stmt, into frames: inout [BlockFrame]) throws(ParseError) {
        guard !frames.isEmpty else { return }
        let parentIdx = frames.count - 1
        if let stmtNode = frames[parentIdx].activeStmtNode {
            syntaxBuilder.endNode(stmtNode, endTokenExclusive: cursor)
            frames[parentIdx].activeStmtNode = nil
        }
        frames[parentIdx].stmts.append(stmt)
        try endStatement()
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
