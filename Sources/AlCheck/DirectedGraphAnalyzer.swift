internal import FormalSupport
internal import TLC

/// Canonical graph analysis built on `AemiFormal`'s strictly iterative `TLC.TarjanSCC`
/// (zero recursion, `Budget`-bounded `O(V + E)`) paired with deterministic BFS shortest-cycle
/// extraction (following `arcleak`'s `OwnershipGraph.shortestCycle(in:)`).
public enum DirectedGraphAnalyzer {
    public struct Result: Sendable, Equatable {
        /// Every node in reverse topological order (dependencies/sinks before dependents) when acyclic.
        public let topologicalOrder: [String]
        /// Canonical shortest elementary cycle (`[a, b, ..., a]`) for every non-trivial SCC.
        public let shortestCycles: [[String]]

        public var isAcyclic: Bool { shortestCycles.isEmpty }
    }

    /// Analyzes a directed graph (`edges[u]` lists outgoing neighbors of `u`) deterministically:
    /// 1. Canonicalizes node indices sorted by name and deduplicated sorted adjacency lists.
    /// 2. Runs iterative `TLC.TarjanSCC.components(adjacency:budget:)` in reverse topological order.
    /// 3. Extracts the canonical shortest elementary cycle via BFS from `component.min()` for every cyclic SCC.
    public static func analyze(nodes rawNodes: [String], edges: [String: [String]]) -> Result {
        let sortedNodes = Array(Set(rawNodes)).sorted()
        let indexByName = Dictionary(uniqueKeysWithValues: sortedNodes.enumerated().map { ($1, $0) })
        let count = sortedNodes.count

        var adjacency = [[Int]](repeating: [], count: count)
        for (idx, name) in sortedNodes.enumerated() {
            let targets = (edges[name] ?? []).compactMap { indexByName[$0] }
            adjacency[idx] = Array(Set(targets)).sorted()
        }

        var budget = Budget(maxSteps: max(10_000, count * 64 + 1_000))
        let sccs = (try? TarjanSCC.components(adjacency: adjacency, budget: &budget)) ?? []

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
