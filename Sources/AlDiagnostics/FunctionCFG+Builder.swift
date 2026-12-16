internal import AlCheck
internal import AlParse

/// Lowers an `al` `BlockExpr` AST into `FunctionCFG` basic blocks with `try`/throw and `defer` edges.
struct CFGBuilder {
    var blocks: [FunctionCFG.Block] = []
    let entry: Int = 0
    let normalExit: Int = 1
    let errorExit: Int = 2
    var deferScopes: [[(onError: Bool, body: BlockExpr)]] = []
    var deferExitStack: [Int] = []
    var loopStack: [(head: Int, exit: Int)] = []
    var catchStack: [Int] = []

    init() {
        blocks = [
            FunctionCFG.Block(),
            FunctionCFG.Block(isExit: true, isErrorExit: false),
            FunctionCFG.Block(isExit: true, isErrorExit: true)
        ]
    }

    mutating func newBlock() -> Int {
        let id = blocks.count
        blocks.append(FunctionCFG.Block())
        return id
    }

    mutating func connect(_ from: Int, _ to: Int) {
        if !blocks[from].successors.contains(to) {
            blocks[from].successors.append(to)
        }
    }

    mutating func emitDefers(from bb: Int, isError: Bool, to target: Int) {
        var cur: Int? = bb
        for scope in deferScopes.reversed() {
            for item in scope.reversed() where !item.onError || isError {
                guard let c = cur else { break }
                cur = lowerDeferBody(item.body, from: c)
            }
        }
        if let c = cur { connect(c, target) }
    }

    mutating func lowerDeferBody(_ body: BlockExpr, from start: Int) -> Int {
        let defBB = newBlock()
        let defEnd = newBlock()
        connect(start, defBB)
        deferExitStack.append(defEnd)
        let end = lowerBlock(body, from: defBB)
        _ = deferExitStack.popLast()
        if let end { connect(end, defEnd) }
        return defEnd
    }

    mutating func lowerBlockNoDefer(_ block: BlockExpr, from start: Int) -> Int? {
        var cur: Int? = start
        for stmt in block.statements {
            guard let c = cur else { break }
            cur = lowerStmt(stmt, in: c)
        }
        if let c = cur, let expr = block.trailingExpr {
            blocks[c].trailingExpr = expr
            if containsTry(expr) {
                emitDefers(from: c, isError: true, to: catchStack.last ?? errorExit)
            }
        }
        return cur
    }

    mutating func lowerBlock(_ block: BlockExpr, from start: Int) -> Int? {
        deferScopes.append([])
        defer { _ = deferScopes.popLast() }
        var cur: Int? = start
        for stmt in block.statements {
            guard let c = cur else { break }
            cur = lowerStmt(stmt, in: c)
        }
        if let c = cur, let expr = block.trailingExpr {
            blocks[c].trailingExpr = expr
            if containsTry(expr) {
                emitDefers(from: c, isError: true, to: catchStack.last ?? errorExit)
            }
        }
        if let c = cur, let top = deferScopes.last, !top.isEmpty {
            var run: Int? = c
            for item in top.reversed() where !item.onError {
                guard let r = run else { break }
                run = lowerDeferBody(item.body, from: r)
            }
            return run
        }
        return cur
    }

    mutating func lowerStmt(_ stmt: Stmt, in bb: Int) -> Int? {
        switch stmt {
            case .deferStmt(let onError, _, let body):
                if !deferScopes.isEmpty {
                    deferScopes[deferScopes.count - 1].append((onError, body))
                }
                return bb
            case .returnStmt(let expr):
                blocks[bb].stmts.append(stmt)
                if expr == nil, let defEnd = deferExitStack.last {
                    connect(bb, defEnd)
                    return nil
                }
                if let expr, containsTry(expr) {
                    emitDefers(from: bb, isError: true, to: catchStack.last ?? errorExit)
                }
                emitDefers(from: bb, isError: false, to: normalExit)
                return nil
            case .throwStmt:
                blocks[bb].stmts.append(stmt)
                emitDefers(from: bb, isError: true, to: catchStack.last ?? errorExit)
                return nil
            case .breakStmt:
                if let top = loopStack.last { connect(bb, top.exit) }
                return nil
            case .continueStmt:
                if let top = loopStack.last { connect(bb, top.head) }
                return nil
            case .forRange(let loop):
                return lowerLoop(stmt: stmt, body: loop.body, in: bb)
            case .forCond(let loop):
                return lowerLoop(stmt: stmt, body: loop.body, in: bb)
            case .forIn(let loop):
                return lowerLoop(stmt: stmt, body: loop.body, in: bb)
            case .expr(let expr):
                return lowerControlExpr(expr, in: bb)
            case .letBind(_, _, let rhs), .varBind(_, _, let rhs), .asyncLetBind(_, _, let rhs),
                .assign(_, _, let rhs), .memberAssign(_, _, _, let rhs), .indexAssign(_, _, let rhs):
                return appendAndCheckTry(stmt, expr: rhs, in: bb)
            case .ghostBind:
                return bb
        }
    }

    private mutating func appendAndCheckTry(_ stmt: Stmt, expr: Expr, in bb: Int) -> Int {
        blocks[bb].stmts.append(stmt)
        if containsTry(expr) {
            let cont = newBlock()
            emitDefers(from: bb, isError: true, to: catchStack.last ?? errorExit)
            connect(bb, cont)
            return cont
        }
        return bb
    }

    private mutating func lowerLoop(stmt: Stmt, body: BlockExpr, in bb: Int) -> Int? {
        let head = newBlock()
        let bodyBB = newBlock()
        let after = newBlock()
        blocks[bb].stmts.append(stmt)
        connect(bb, head)
        connect(head, bodyBB)
        connect(head, after)
        loopStack.append((head, after))
        let endBody = lowerBlock(body, from: bodyBB)
        _ = loopStack.popLast()
        if let endBody { connect(endBody, head) }
        return after
    }

    mutating func lowerControlExpr(_ expr: Expr, in bb: Int) -> Int? {
        switch expr {
            case .ifExpr(let cond, let thenB, let elseB):
                blocks[bb].stmts.append(.expr(cond))
                let thenBB = newBlock()
                let join = newBlock()
                connect(bb, thenBB)
                var reachable = false
                if let tEnd = lowerBlock(thenB, from: thenBB) {
                    connect(tEnd, join)
                    reachable = true
                }
                if let elseB {
                    let elseBB = newBlock()
                    connect(bb, elseBB)
                    if let eEnd = lowerBlock(elseB, from: elseBB) {
                        connect(eEnd, join)
                        reachable = true
                    }
                } else {
                    connect(bb, join)
                    reachable = true
                }
                return reachable ? join : nil
            case .block(let b):
                return lowerBlock(b, from: bb)
            case .switchExpr(let subj, let arms):
                blocks[bb].stmts.append(.expr(subj))
                let join = newBlock()
                var reachable = false
                for arm in arms {
                    let armBB = newBlock()
                    connect(bb, armBB)
                    if let aEnd = lowerBlock(arm.body, from: armBB) {
                        connect(aEnd, join)
                        reachable = true
                    }
                }
                return reachable ? join : nil
            case .doCatch(let tryB, _, let catchB):
                let tryBB = newBlock()
                let catchBB = newBlock()
                let join = newBlock()
                connect(bb, tryBB)
                catchStack.append(catchBB)
                let tEnd = lowerBlock(tryB, from: tryBB)
                _ = catchStack.popLast()
                var reachable = false
                if let tEnd {
                    connect(tEnd, join)
                    reachable = true
                }
                if let cEnd = lowerBlock(catchB, from: catchBB) {
                    connect(cEnd, join)
                    reachable = true
                }
                return reachable ? join : nil
            default:
                return appendAndCheckTry(.expr(expr), expr: expr, in: bb)
        }
    }

    private func containsTry(_ expr: Expr) -> Bool {
        var found = false
        ExprWalker.visit(expr) { if case .tryExpr = $0 { found = true } }
        return found
    }
}
