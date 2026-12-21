internal import CAlBootstrap

/// Canonical graph analysis powered 100% by FormalSAT-proven pure-`al` algorithms
/// (`bootstrap/graph/scc.al` via `CAlBootstrap`: Kahn DAG fast-path + strictly iterative `al_graph_tarjan_scc`)
/// plus deterministic BFS shortest-cycle extraction. Zero `AemiFormal.TLC` dependency!
public enum DirectedGraphAnalyzer {
    public struct Result: Sendable, Equatable {
        /// Every node in reverse topological order (dependencies/sinks before dependents) when acyclic.
        public let topologicalOrder: [String]
        /// Canonical shortest elementary cycle (`[a, b, ..., a]`) for every non-trivial SCC.
        public let shortestCycles: [[String]]

        public var isAcyclic: Bool { shortestCycles.isEmpty }
    }

    public static func analyze(nodes rawNodes: [String], edges: [String: [String]]) -> Result {
        let sortedNodes = Array(Set(rawNodes)).sorted()
        let indexByName = Dictionary(uniqueKeysWithValues: sortedNodes.enumerated().map { ($1, $0) })
        let count = sortedNodes.count

        var adjacency = [[Int]](repeating: [], count: count)
        for (idx, name) in sortedNodes.enumerated() {
            let targets = (edges[name] ?? []).compactMap { indexByName[$0] }
            adjacency[idx] = Array(Set(targets)).sorted()
        }

        // Pure-al Kahn topological sort fast-path: certifies DAG acyclicity & order in O(V+E) zero-alloc al code.
        if count > 0, let pureAlTopo = pureAlKahnDAGOrder(adjacency: adjacency) {
            return Result(topologicalOrder: pureAlTopo.reversed().map { sortedNodes[$0] }, shortestCycles: [])
        }

        let sccs = pureAlTarjanSCCs(adjacency: adjacency)

        var topoOrder: [String] = []
        topoOrder.reserveCapacity(count)
        var cycles: [[String]] = []

        for scc in sccs {
            let isCyclic =
                scc.count > 1
                || (scc.count == 1 && adjacency[scc[0]].contains(scc[0]))
            if isCyclic {
                let cycleIndices = shortestCycle(in: scc, adjacency: adjacency)
                cycles.append(cycleIndices.map { sortedNodes[$0] })
            }
            for nodeIdx in scc.sorted() {
                topoOrder.append(sortedNodes[nodeIdx])
            }
        }

        return Result(topologicalOrder: topoOrder, shortestCycles: cycles)
    }

    private static func pureAlTarjanSCCs(adjacency: [[Int]]) -> [[Int]] {
        let n = adjacency.count
        guard n > 0 else { return [] }
        var rowPtr: [UInt32] = []
        rowPtr.reserveCapacity(n + 1)
        var colIdx: [UInt32] = []
        for list in adjacency {
            rowPtr.append(UInt32(colIdx.count))
            for dst in list { colIdx.append(UInt32(dst)) }
        }
        rowPtr.append(UInt32(colIdx.count))
        if colIdx.isEmpty { colIdx.append(0) }

        var work = [UInt32](repeating: 0, count: n * 2)
        var disc = [UInt32](repeating: 0, count: n)
        var low = [UInt32](repeating: 0, count: n)
        var stack = [UInt32](repeating: 0, count: n)
        var onStack = [UInt8](repeating: 0, count: n)
        var outCompId = [UInt32](repeating: 0, count: n)

        let numSCCs = rowPtr.withUnsafeMutableBufferPointer { rBuf in
            colIdx.withUnsafeMutableBufferPointer { cBuf in
                work.withUnsafeMutableBufferPointer { wBuf in
                    disc.withUnsafeMutableBufferPointer { dBuf in
                        low.withUnsafeMutableBufferPointer { lBuf in
                            stack.withUnsafeMutableBufferPointer { sBuf in
                                onStack.withUnsafeMutableBufferPointer { oBuf in
                                    outCompId.withUnsafeMutableBufferPointer { outBuf in
                                        Int(
                                            al_graph_tarjan_scc(
                                                n,
                                                al_span_u32(ptr: rBuf.baseAddress, count: rBuf.count),
                                                al_span_u32(ptr: cBuf.baseAddress, count: cBuf.count),
                                                al_span_u32(ptr: wBuf.baseAddress, count: wBuf.count),
                                                al_span_u32(ptr: dBuf.baseAddress, count: dBuf.count),
                                                al_span_u32(ptr: lBuf.baseAddress, count: lBuf.count),
                                                al_span_u32(ptr: sBuf.baseAddress, count: sBuf.count),
                                                al_span_u8(ptr: oBuf.baseAddress, count: oBuf.count),
                                                al_span_u32(ptr: outBuf.baseAddress, count: outBuf.count)
                                            )
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        guard numSCCs > 0 else { return [] }
        var groups = [[Int]](repeating: [], count: numSCCs)
        for u in 0 ..< n {
            let cid = Int(outCompId[u])
            if cid < numSCCs { groups[cid].append(u) }
        }
        return groups.filter { !$0.isEmpty }
    }

    private static func pureAlKahnDAGOrder(adjacency: [[Int]]) -> [Int]? {
        let n = adjacency.count
        var rowPtr: [UInt32] = []
        rowPtr.reserveCapacity(n + 1)
        var colIdx: [UInt32] = []
        for list in adjacency {
            rowPtr.append(UInt32(colIdx.count))
            for dst in list { colIdx.append(UInt32(dst)) }
        }
        rowPtr.append(UInt32(colIdx.count))
        if colIdx.isEmpty { colIdx.append(0) }

        var indeg = [UInt32](repeating: 0, count: n)
        var visited = [UInt8](repeating: 0, count: n)
        var outOrder = [UInt32](repeating: 0, count: n)

        let processed = rowPtr.withUnsafeMutableBufferPointer { rBuf in
            colIdx.withUnsafeMutableBufferPointer { cBuf in
                indeg.withUnsafeMutableBufferPointer { iBuf in
                    visited.withUnsafeMutableBufferPointer { vBuf in
                        outOrder.withUnsafeMutableBufferPointer { oBuf in
                            Int(
                                al_graph_kahn_sort(
                                    n,
                                    al_span_u32(ptr: rBuf.baseAddress, count: rBuf.count),
                                    al_span_u32(ptr: cBuf.baseAddress, count: cBuf.count),
                                    al_span_u32(ptr: iBuf.baseAddress, count: iBuf.count),
                                    al_span_u8(ptr: vBuf.baseAddress, count: vBuf.count),
                                    al_span_u32(ptr: oBuf.baseAddress, count: oBuf.count)
                                )
                            )
                        }
                    }
                }
            }
        }
        return processed == n ? outOrder.map(Int.init) : nil
    }

    /// Deterministic BFS shortest elementary cycle starting and ending at `component.min()`.
    private static func shortestCycle(in component: [Int], adjacency: [[Int]]) -> [Int] {
        let members = Set(component)
        guard let start = component.min() else { return [] }

        var predecessor: [Int: Int] = [:]
        var visited: Set<Int> = [start]
        var queue: [Int] = [start]
        var head = 0

        while head < queue.count {
            let node = queue[head]
            head += 1
            for next in adjacency[node] where members.contains(next) {
                if next == start {
                    var reversed: [Int] = [start, node]
                    var cur = node
                    while cur != start, let prev = predecessor[cur] {
                        reversed.append(prev)
                        cur = prev
                    }
                    return reversed.reversed()
                }
                if visited.insert(next).inserted {
                    predecessor[next] = node
                    queue.append(next)
                }
            }
        }
        return [start, start]
    }
}
