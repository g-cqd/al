internal import AlParse

/// Joins, scope ends and exits for `HeapOwnership`.
extension HeapOwnership {
    // MARK: - Joins

    mutating func walkIf(thenB: BlockExpr, elseB: BlockExpr?) -> Bool {
        let before = status
        let thenFalls = walkBlock(thenB, kind: .plain)
        let thenState = status
        status = before
        let elseFalls = elseB.map { walkBlock($0, kind: .plain) } ?? true
        let elseState = status
        return join([(thenFalls, thenState), (elseFalls, elseState)], fallback: before)
    }

    mutating func walkSwitch(_ arms: [SwitchArm]) -> Bool {
        let before = status
        var outcomes: [(Bool, [String: Set<Status>])] = []
        var exhaustive = false
        for arm in arms {
            status = before
            if let guardExpr = arm.guardExpr { _ = walkExpr(guardExpr) }
            let falls = walkBlock(arm.body, kind: .plain)
            outcomes.append((falls, status))
            let isWildcard = arm.patterns.contains {
                if case .wildcard = $0 { return true }
                return false
            }
            if (arm.isDefault || isWildcard) && arm.guardExpr == nil { exhaustive = true }
        }
        // Enum switches are exhaustive by construction; integer switches without a default may skip every arm.
        let enumOnly = arms.allSatisfy { arm in
            arm.patterns.allSatisfy {
                if case .enumCase = $0 { return true }
                return false
            }
        }
        if !exhaustive && !enumOnly { outcomes.append((true, before)) }
        return join(outcomes, fallback: before)
    }

    mutating func walkDoCatch(body: BlockExpr, handler: BlockExpr) -> Bool {
        let before = status
        catchFrames.append(CatchFrame(scopeIndex: scopes.count))
        let bodyFalls = walkBlock(body, kind: .catchBody)
        let bodyState = status
        let frame = catchFrames.removeLast()
        guard !frame.states.isEmpty else {
            status = bodyFalls ? bodyState : before
            return bodyFalls
        }
        status = Self.union(frame.states)
        let handlerFalls = walkBlock(handler, kind: .plain)
        let handlerState = status
        return join([(bodyFalls, bodyState), (handlerFalls, handlerState)], fallback: before)
    }

    private mutating func join(_ outcomes: [(Bool, [String: Set<Status>])], fallback: [String: Set<Status>]) -> Bool {
        let live = outcomes.filter(\.0).map(\.1)
        guard !live.isEmpty else {
            status = fallback
            return false
        }
        status = Self.union(live)
        return true
    }

    static func union(_ states: [[String: Set<Status>]]) -> [String: Set<Status>] {
        var merged: [String: Set<Status>] = [:]
        for state in states {
            for (name, set) in state { merged[name, default: []].formUnion(set) }
        }
        return merged
    }

    // MARK: - Closures

    /// Closures get their own ownership check and may not capture this function's heap spans or borrows.
    /// Closure parameters shadow outer names, so `{ w in w +% 1 }` does not capture an outer `w`.
    mutating func checkClosure(params: [String], body: BlockExpr) {
        let shadowed = Set(params)
        for name in ExprWalker.identifiers(in: body).sorted() where !shadowed.contains(name) {
            if isTracked(name) {
                report("heap span '\(name)' cannot be captured by a closure")
            } else if let owners = borrows[name], !owners.isEmpty {
                let ownerList = owners.sorted().joined(separator: ", ")
                report("borrow '\(name)' of heap span '\(ownerList)' cannot be captured by a closure")
            }
        }
        var inner = HeapOwnership(functionName: functionName)
        inner.viewReturning = viewReturning
        _ = inner.walkBlock(body, kind: .function)
        messages.append(contentsOf: inner.messages)
    }

    // MARK: - Scope ends and exits

    /// Normal end of the innermost scope: runs its `defer` bodies, then requires its buffers to be freed.
    mutating func closeScope() {
        let scope = scopes[scopes.count - 1]
        runDefers(of: scope, thrown: false)
        requireFreed(
            scope.owned,
            context: scope.kind == .function ? "when the function returns" : "at the end of its scope"
        )
        popScope()
    }

    /// Drops the innermost scope after a path that already left it (its exits were checked there).
    mutating func discardScope() {
        popScope()
    }

    private mutating func popScope() {
        let scope = scopes.removeLast()
        for name in scope.owned {
            owned[name] = nil
            status[name] = nil
            shadowCount[name] = nil
        }
        for name in scope.shadowed { shadowCount[name, default: 1] -= 1 }
        restoreBorrows(of: scope)
    }

    mutating func leaveFunction(thrown: Bool) {
        // An exit written inside a `defer` body is rejected by the checker; it must not run the defers again.
        guard deferDepth == 0 else { return }
        var sim = self
        for scope in scopes.reversed() { sim.runDefers(of: scope, thrown: thrown) }
        let names = scopes.flatMap(\.owned)
        sim.requireFreed(names, context: thrown ? "when the function throws" : "when the function returns")
        messages = sim.messages
    }

    /// A `throw`, or a `try` that fails: jumps to the innermost `catch`, or leaves the function.
    mutating func leaveByError(fallsThrough: Bool = false) {
        guard let frame = catchFrames.last else {
            leaveFunction(thrown: true)
            return
        }
        guard deferDepth == 0 else { return }
        var sim = self
        let inner = Array(scopes[frame.scopeIndex...])
        for scope in inner.reversed() { sim.runDefers(of: scope, thrown: true) }
        sim.requireFreed(inner.flatMap(\.owned), context: "when an error is thrown")
        messages = sim.messages
        let leftNames = Set(inner.flatMap(\.owned))
        catchFrames[catchFrames.count - 1].states.append(sim.status.filter { !leftNames.contains($0.key) })
    }

    mutating func leaveLoopIteration(isBreak: Bool) {
        guard deferDepth == 0, let loopIdx = scopes.lastIndex(where: { $0.kind == .loopBody }) else { return }
        var sim = self
        let inner = Array(scopes[loopIdx...])
        for scope in inner.reversed() { sim.runDefers(of: scope, thrown: false) }
        sim.requireFreed(inner.flatMap(\.owned), context: isBreak ? "on 'break'" : "on 'continue'")
        sim.rejectLoopFrees(in: sim.status)
        messages = sim.messages
    }

    /// An outer buffer freed in this loop iteration must not reach the next iteration or the code after the loop.
    mutating func rejectLoopFrees(in state: [String: Set<Status>]) {
        for (name, st) in state.sorted(by: { $0.key < $1.key }) where st.contains(.freedInLoop) {
            report("heap span '\(name)' \(Self.loopFreeMessage)")
        }
    }

    /// Runs a scope's `defer` bodies in LIFO order (`defer(on_error)` only when leaving by error).
    mutating func runDefers(of scope: Scope, thrown: Bool) {
        let savedLoopDepth = loopDepth
        loopDepth = scope.loopDepth
        deferDepth += 1
        for entry in scope.defers.reversed() where !entry.onError || thrown {
            _ = walkBlock(entry.body, kind: .plain)
        }
        deferDepth -= 1
        loopDepth = savedLoopDepth
    }

    mutating func requireFreed(_ names: [String], context: String) {
        for name in names {
            let state = status[name] ?? [.live]
            if state == [.live] {
                report("heap span '\(name)' is not freed \(context) (free it or add a 'defer')")
            } else if state.contains(.live) {
                report("heap span '\(name)' may not be freed \(context)")
            }
        }
    }
}
