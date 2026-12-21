public import AlCheck
public import AlParse
internal import AlVerify
internal import Synchronization

/// Query-driven incremental compilation engine with **verifying traces** (`Build Systems à la Carte`,
/// Mokhov et al. JFP 2020) and fuel-bounded monomorphization planner (`The Simple Essence of
/// Monomorphization`, Lutze et al. OOPSLA 2025 + Rattle `passes/quick-specialize/`).
///
/// Tracks per-declaration content digests so editing one function re-checks and re-lowers ONLY
/// the changed function and its transitive dependents — targeting <100ms dev builds and <15ms
/// `seam` hot-reload turnaround!
public final class IncrementalQueryEngine: Sendable {
    public struct QueryStats: Sendable, Equatable {
        public var cacheHits: Int = 0
        public var cacheMisses: Int = 0
        public var recomputedDeclarations: [String] = []
    }

    public struct MonomorphPlan: Sendable, Equatable {
        public let specializedCalls: [String]
        public let sharedWitnessFallbacks: [String]
        public let fuelRemaining: Int
    }

    private struct TraceEntry: Sendable {
        let contentHash: String
        let dependencyHashes: [String: String]
        let artifactHash: String
    }

    private struct State: Sendable {
        var traces: [String: TraceEntry] = [:]
        var stats: QueryStats = QueryStats()
    }

    private let state = Mutex<State>(State())

    public init() {}

    /// Evaluates per-declaration queries for `checked`, reusing verified artifacts whenever both
    /// the declaration's canonical body hash AND every direct callee's hash match the recorded trace.
    @discardableResult
    public func evaluateModule(
        _ checked: CheckedModule,
        compute: (String, FunctionDecl) -> String
    ) -> (artifacts: [String: String], stats: QueryStats) {
        var fnDecls: [String: FunctionDecl] = [:]
        var bodyHashes: [String: String] = [:]
        for decl in checked.module.declarations {
            if case .function(let fn) = decl, fn.genericParams.isEmpty {
                fnDecls[fn.name] = fn
                bodyHashes[fn.name] = canonicalDigest(of: fn)
            }
        }

        var artifacts: [String: String] = [:]
        var roundStats = QueryStats()

        for name in fnDecls.keys.sorted() {
            guard let fn = fnDecls[name], let myHash = bodyHashes[name] else { continue }
            // AL-BUG-15: Collect FULL transitive callee closure (BFS) so modifying a transitive
            // callee `C` in `A -> B -> C` NEVER produces a stale cache hit on `A`!
            var visited: Set<String> = [name]
            var queue = (checked.semantics.directCallees[name] ?? []).sorted()
            var qHead = 0
            while qHead < queue.count {
                let c = queue[qHead]
                qHead += 1
                guard visited.insert(c).inserted else { continue }
                for nxt in (checked.semantics.directCallees[c] ?? []).sorted() where !visited.contains(nxt) {
                    queue.append(nxt)
                }
            }
            visited.remove(name)
            var depHashes: [String: String] = [:]
            for c in visited.sorted() { depHashes[c] = bodyHashes[c] ?? "<external>" }

            let cached: String? = state.withLock { st in
                guard let prev = st.traces[name],
                    prev.contentHash == myHash,
                    prev.dependencyHashes == depHashes
                else { return nil }
                st.stats.cacheHits += 1
                return prev.artifactHash
            }
            if let cached {
                artifacts[name] = cached
                roundStats.cacheHits += 1
            } else {
                let fresh = compute(name, fn)
                artifacts[name] = fresh
                roundStats.cacheMisses += 1
                roundStats.recomputedDeclarations.append(name)
                let entry = TraceEntry(contentHash: myHash, dependencyHashes: depHashes, artifactHash: fresh)
                state.withLock { st in
                    st.traces[name] = entry
                    st.stats.cacheMisses += 1
                    st.stats.recomputedDeclarations.append(name)
                }
            }
        }
        return (artifacts, roundStats)
    }

    /// Fuel-bounded hybrid specialization planner (Rattle `quick-specialize` + OOPSLA 2025):
    /// specializes generic calls up to `fuelBudget` (weighted by callee body size), routing
    /// remaining cold/deep generic instantiations to shared witness-table dispatch so dev rebuilds
    /// never suffer monomorphization explosion or runtime `type_overflow`!
    public static func planHybridSpecialization(
        genericCalls: [(symbol: String, bodyCost: Int)],
        fuelBudget: Int
    ) -> MonomorphPlan {
        var remaining = max(0, fuelBudget)
        var specialized: [String] = []
        var shared: [String] = []
        for item in genericCalls {
            let cost = max(1, item.bodyCost)
            if cost <= remaining {
                remaining -= cost
                specialized.append(item.symbol)
            } else {
                shared.append(item.symbol)
            }
        }
        return MonomorphPlan(
            specializedCalls: specialized,
            sharedWitnessFallbacks: shared,
            fuelRemaining: remaining
        )
    }

    private func canonicalDigest(of fn: FunctionDecl) -> String {
        ProofCache.sha256Hex("\(fn)")
    }
}
