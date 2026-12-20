/// GenMC-style stateless axiomatic model checker for ARMv8 / RC11 weak memory (CAV 2021).
///
/// Explores all consistent reads-from (`rf`) and coherence (`co`) execution graphs for a concurrent
/// litmus program, checking no-thin-air (`po ∪ rf` acyclic), coherence (WW/WR/RW/RR per location),
/// and RC11 `seq_cst` acyclicity (`hb|_sc ∪ co|_sc ∪ fr|_sc`).
public enum ARMv8WeakMemoryChecker {
    private struct Event {
        let id: Int
        let thread: Int
        let index: Int
        let op: MemoryOp

        var location: String? {
            switch op {
                case .load(let loc, _, _), .store(let loc, _, _): return loc
                case .fence: return nil
            }
        }
        var isLoad: Bool {
            if case .load = op { return true }
            return false
        }
        var isStore: Bool {
            if case .store = op { return true }
            return false
        }
        var storeValue: Int {
            if case .store(_, let v, _) = op { return v }
            return 0
        }
        var ordering: WeakMemoryOrdering {
            switch op {
                case .load(_, _, let o), .store(_, _, let o), .fence(let o): return o
            }
        }
    }

    public static func explore(_ program: WeakMemoryProgram) -> WeakMemoryReport {
        let (events, locations, initWriteByLoc) = buildEvents(program)
        let loads = events.filter(\.isLoad)
        var writesByLoc: [String: [Int]] = [:]
        for ev in events where ev.isStore {
            if let loc = ev.location { writesByLoc[loc, default: []].append(ev.id) }
        }
        var coOrdersByLoc: [String: [[Int]]] = [:]
        for loc in locations {
            let nonInit = (writesByLoc[loc] ?? []).filter { $0 != initWriteByLoc[loc] }
            coOrdersByLoc[loc] = permutations(nonInit)
        }

        var consistentCount = 0
        var outcomes: Set<[String: Int]> = []
        var rf: [Int: Int] = [:]

        func enumerateCO(locIdx: Int, co: inout [String: [Int]]) {
            if locIdx == locations.count {
                if isConsistent(events: events, initWriteByLoc: initWriteByLoc, rf: rf, co: co) {
                    consistentCount += 1
                    outcomes.insert(extractOutcome(loads: loads, rf: rf, events: events))
                }
                return
            }
            let loc = locations[locIdx]
            for order in coOrdersByLoc[loc] ?? [[]] {
                co[loc] = order
                enumerateCO(locIdx: locIdx + 1, co: &co)
            }
        }

        func enumerateRF(loadIdx: Int) {
            if loadIdx == loads.count {
                var co: [String: [Int]] = [:]
                enumerateCO(locIdx: 0, co: &co)
                return
            }
            let load = loads[loadIdx]
            guard let loc = load.location, let candidates = writesByLoc[loc] else { return }
            for wID in candidates {
                rf[load.id] = wID
                enumerateRF(loadIdx: loadIdx + 1)
            }
        }

        enumerateRF(loadIdx: 0)
        return WeakMemoryReport(
            programName: program.name,
            consistentExecutions: consistentCount,
            reachableOutcomes: outcomes
        )
    }

    private static func buildEvents(_ program: WeakMemoryProgram) -> ([Event], [String], [String: Int]) {
        var events: [Event] = []
        var locations: [String] = []
        var locSet: Set<String> = []
        for thread in program.threads {
            for op in thread {
                if case .load(let loc, _, _) = op, locSet.insert(loc).inserted { locations.append(loc) }
                if case .store(let loc, _, _) = op, locSet.insert(loc).inserted { locations.append(loc) }
            }
        }
        locations.sort()
        var initWriteByLoc: [String: Int] = [:]
        for loc in locations {
            let id = events.count
            initWriteByLoc[loc] = id
            events.append(Event(id: id, thread: -1, index: 0, op: .store(location: loc, value: 0, ordering: .relaxed)))
        }
        for (tid, thread) in program.threads.enumerated() {
            for (idx, op) in thread.enumerated() {
                events.append(Event(id: events.count, thread: tid, index: idx, op: op))
            }
        }
        return (events, locations, initWriteByLoc)
    }

    private static func extractOutcome(loads: [Event], rf: [Int: Int], events: [Event]) -> [String: Int] {
        var regMap: [String: Int] = [:]
        for load in loads {
            if case .load(_, let reg, _) = load.op, let wID = rf[load.id] {
                regMap[reg] = events[wID].storeValue
            }
        }
        return regMap
    }

    private static func isConsistent(
        events: [Event],
        initWriteByLoc: [String: Int],
        rf: [Int: Int],
        co: [String: [Int]]
    ) -> Bool {
        let (hbAdj, poRfAdj) = buildProgramAndSyncGraphs(events: events, rf: rf)
        if hasCycle(poRfAdj) { return false }
        guard let hb = transitiveClosureAcyclic(hbAdj) else { return false }
        guard
            let (coEdges, frEdges) = checkCoherence(
                events: events,
                initWriteByLoc: initWriteByLoc,
                rf: rf,
                co: co,
                hb: hb
            )
        else { return false }
        return checkSeqCstAcyclic(events: events, hb: hb, coEdges: coEdges, frEdges: frEdges)
    }

    private static func buildProgramAndSyncGraphs(
        events: [Event],
        rf: [Int: Int]
    ) -> (hbAdj: [Set<Int>], poRfAdj: [Set<Int>]) {
        let n = events.count
        var hbAdj = Array(repeating: Set<Int>(), count: n)
        var poRfAdj = Array(repeating: Set<Int>(), count: n)
        for i in 0 ..< n {
            let isInit = events[i].thread == -1
            for j in 0 ..< n
            where (isInit && events[j].thread >= 0)
                || (!isInit && events[j].thread == events[i].thread && events[j].index > events[i].index)
            {
                hbAdj[i].insert(j)
                poRfAdj[i].insert(j)
            }
        }
        for (rID, wID) in rf {
            poRfAdj[wID].insert(rID)
            let wRel = events[wID].ordering.hasRelease || hasFence(near: events[wID], before: true, in: events)
            let rAcq = events[rID].ordering.hasAcquire || hasFence(near: events[rID], before: false, in: events)
            if wRel && rAcq { hbAdj[wID].insert(rID) }
        }
        return (hbAdj, poRfAdj)
    }

    private static func transitiveClosureAcyclic(_ adj: [Set<Int>]) -> [[Bool]]? {
        let n = adj.count
        var hb = Array(repeating: Array(repeating: false, count: n), count: n)
        for u in 0 ..< n {
            for v in adj[u] { hb[u][v] = true }
        }
        for k in 0 ..< n {
            for i in 0 ..< n where hb[i][k] {
                for j in 0 ..< n where hb[k][j] { hb[i][j] = true }
            }
        }
        for i in 0 ..< n where hb[i][i] { return nil }
        return hb
    }

    private static func checkCoherence(
        events: [Event],
        initWriteByLoc: [String: Int],
        rf: [Int: Int],
        co: [String: [Int]],
        hb: [[Bool]]
    ) -> (coEdges: [(Int, Int)], frEdges: [(Int, Int)])? {
        var coEdges: [(Int, Int)] = []
        var frEdges: [(Int, Int)] = []
        for (loc, order) in co {
            let fullOrder = (initWriteByLoc[loc].map { [$0] } ?? []) + order
            let rank = Dictionary(uniqueKeysWithValues: fullOrder.enumerated().map { ($0.element, $0.offset) })
            for i in 0 ..< fullOrder.count {
                for j in (i + 1) ..< fullOrder.count {
                    coEdges.append((fullOrder[i], fullOrder[j]))
                    if hb[fullOrder[j]][fullOrder[i]] { return nil }
                }
            }
            for (rID, wID) in rf where events[rID].location == loc {
                guard let wRank = rank[wID], !hb[rID][wID] else { return nil }
                for pos in (wRank + 1) ..< fullOrder.count {
                    let w2 = fullOrder[pos]
                    frEdges.append((rID, w2))
                    if hb[w2][rID] { return nil }
                }
                for (r2ID, w2ID) in rf where r2ID != rID && events[r2ID].location == loc && hb[rID][r2ID] {
                    if let r2Rank = rank[w2ID], wRank > r2Rank { return nil }
                }
            }
        }
        return (coEdges, frEdges)
    }

    private static func checkSeqCstAcyclic(
        events: [Event],
        hb: [[Bool]],
        coEdges: [(Int, Int)],
        frEdges: [(Int, Int)]
    ) -> Bool {
        let scSet = Set(events.filter { $0.thread >= 0 && $0.ordering == .seqCst }.map(\.id))
        guard !scSet.isEmpty else { return true }
        var scAdj = Array(repeating: Set<Int>(), count: events.count)
        for u in scSet {
            for v in scSet where u != v && hb[u][v] { scAdj[u].insert(v) }
        }
        for (u, v) in coEdges where scSet.contains(u) && scSet.contains(v) { scAdj[u].insert(v) }
        for (u, v) in frEdges where scSet.contains(u) && scSet.contains(v) { scAdj[u].insert(v) }
        return !hasCycle(scAdj)
    }

    private static func hasFence(near ev: Event, before: Bool, in events: [Event]) -> Bool {
        for other in events where other.thread == ev.thread {
            let ordered = before ? (other.index < ev.index) : (other.index > ev.index)
            if ordered, case .fence(let o) = other.op {
                if before ? o.hasRelease : o.hasAcquire { return true }
            }
        }
        return false
    }

    private static func hasCycle(_ adj: [Set<Int>]) -> Bool {
        var state = Array(repeating: 0, count: adj.count)
        func dfs(_ u: Int) -> Bool {
            state[u] = 1
            for v in adj[u] where state[v] == 1 || (state[v] == 0 && dfs(v)) {
                return true
            }
            state[u] = 2
            return false
        }
        for i in 0 ..< adj.count where state[i] == 0 && dfs(i) { return true }
        return false
    }

    private static func permutations(_ items: [Int]) -> [[Int]] {
        guard items.count > 1 else { return [items] }
        var out: [[Int]] = []
        for (idx, elem) in items.enumerated() {
            var rest = items
            rest.remove(at: idx)
            for sub in permutations(rest) { out.append([elem] + sub) }
        }
        return out
    }
}
