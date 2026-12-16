internal import AlCheck
internal import AlParse
internal import Foundation
internal import Synchronization

/// Parallel topological-wave function verification and parallel per-obligation SMT dispatch.
/// Preserves 100% deterministic receipt order, deterministic first-failing obligation reporting,
/// and strict call-dependency soundness (wave `k` only sees `verifiedFunctions` from waves `< k`).
extension Verifier {
    /// Lowers a function's `requires` clauses into `ctx.assumptions` WITHOUT emitting overflow safety
    /// obligations on the precondition expressions themselves (preserving the exact pre-condition semantics
    /// where `requires start + prefix + hashes < src.count` is an assumed constraint, not a body VC!).
    static func lowerRequiresClauses(_ reqs: [Expr]?, env: [String: SMTBinding], ctx: inout SMTContext) -> Int {
        if let reqs {
            let savedObs = ctx.safetyObligations.count
            for r in reqs {
                ctx.assumptions.append("(assert \(lowerExpr(r, env: env, ctx: &ctx, hint: .bool)))")
            }
            if ctx.safetyObligations.count > savedObs {
                ctx.safetyObligations.removeSubrange(savedObs ..< ctx.safetyObligations.count)
            }
        }
        return ctx.assumptions.count
    }

    /// Computes the transitive call-dependency closure starting from `localNames` so verifying a
    /// module never wastes time re-verifying unreferenced declarations from imported modules while
    /// STILL proving every imported free function, static method, AND instance method (`b.guaranteed()`)
    /// that local functions actually call!
    static func filterReachableFromLocal(
        _ ordered: [(qualified: String, enclosing: String?, fn: FunctionDecl)],
        localNames: Set<String>
    ) -> [(qualified: String, enclosing: String?, fn: FunctionDecl)] {
        guard !localNames.isEmpty, localNames.count < ordered.count else { return ordered }
        var byName: [String: (qualified: String, enclosing: String?, fn: FunctionDecl)] = [:]
        var byBareMethod: [String: [String]] = [:]
        byName.reserveCapacity(ordered.count)
        for item in ordered {
            byName[item.qualified] = item
            if item.enclosing != nil {
                byBareMethod[item.fn.name, default: []].append(item.qualified)
            }
        }
        var reachable = localNames
        var worklist = Array(localNames)
        var cursor = 0
        while cursor < worklist.count {
            let name = worklist[cursor]
            cursor += 1
            guard let item = byName[name] else { continue }
            for callee in collectDirectCallees(in: item.fn.body, enclosing: item.enclosing) {
                if byName[callee] != nil && !reachable.contains(callee) {
                    reachable.insert(callee)
                    worklist.append(callee)
                }
                if let matches = byBareMethod[callee] {
                    for qual in matches where !reachable.contains(qual) {
                        reachable.insert(qual)
                        worklist.append(qual)
                    }
                }
            }
        }
        return ordered.filter { reachable.contains($0.qualified) }
    }

    /// Partitions topologically ordered functions into dependency-free parallel waves.
    static func groupIntoDependencyWaves(
        _ ordered: [(qualified: String, enclosing: String?, fn: FunctionDecl)]
    ) -> [[(qualified: String, enclosing: String?, fn: FunctionDecl)]] {
        guard ordered.count > 1 else { return ordered.isEmpty ? [] : [ordered] }
        let known = Set(ordered.map(\.qualified))
        var byBareMethod: [String: [String]] = [:]
        for item in ordered where item.enclosing != nil {
            byBareMethod[item.fn.name, default: []].append(item.qualified)
        }
        var waveOf: [String: Int] = [:]
        waveOf.reserveCapacity(ordered.count)
        var maxWave = 0
        for item in ordered {
            var depth = 0
            for callee in collectDirectCallees(in: item.fn.body, enclosing: item.enclosing) {
                if known.contains(callee) && callee != item.qualified, let cw = waveOf[callee] {
                    depth = max(depth, cw + 1)
                }
                if let matches = byBareMethod[callee] {
                    for qual in matches where qual != item.qualified {
                        if let cw = waveOf[qual] { depth = max(depth, cw + 1) }
                    }
                }
            }
            waveOf[item.qualified] = depth
            if depth > maxWave { maxWave = depth }
        }
        var waves = Array(
            repeating: [(qualified: String, enclosing: String?, fn: FunctionDecl)](),
            count: maxWave + 1
        )
        for item in ordered {
            waves[waveOf[item.qualified] ?? 0].append(item)
        }
        return waves.filter { !$0.isEmpty }
    }

    /// Evaluates a list of SMT-requiring obligations concurrently across CPU cores while preserving
    /// deterministic lowest-index failure selection and exact RUP certificate counts.
    static func solveSMTObligationsParallel(
        smtPending: [(index: Int, ob: SMTObligation)],
        sliceIndex: SliceIndex,
        targetCacheKey: String,
        certifyRUP: Bool
    ) -> (firstFailure: VerificationStatus?, rupCertCount: Int) {
        if smtPending.isEmpty { return (nil, 0) }
        // Deduplicate identical `(assumptionPrefix, formula)` obligations in O(N) before solving!
        // Repeated bounds/overflow obligations across the same prefix (e.g. `i < len`, `o + k < out_len`)
        // solve ONCE and fan out their exact status & RUP count.
        var uniqueIndices: [Int] = []
        var uniqueMap: [String: Int] = [:]
        var remap = [Int](repeating: 0, count: smtPending.count)
        uniqueIndices.reserveCapacity(smtPending.count)
        uniqueMap.reserveCapacity(smtPending.count)
        for (i, item) in smtPending.enumerated() {
            let key = "\(item.ob.assumptionPrefix)|\(item.ob.formula)"
            if let existing = uniqueMap[key] {
                remap[i] = existing
            } else {
                let uid = uniqueIndices.count
                uniqueMap[key] = uid
                uniqueIndices.append(i)
                remap[i] = uid
            }
        }
        let uniqueList = uniqueIndices
        let uCount = uniqueList.count
        if uCount == 1 {
            let item = smtPending[uniqueList[0]]
            let rawNeg = "(not \(item.ob.formula))"
            let sliced = sliceIndex.slice(negatedFormula: rawNeg, assumptionPrefix: item.ob.assumptionPrefix)
            let (rwSliced, rwNeg) = rewriteConstUnsignedDivMod(sliced: sliced, negatedFormula: rawNeg)
            let script = renderScript(sliced: rwSliced, negatedFormula: SMTTermGraph.compactFormula(rwNeg))
            let (st, certified) = runSMT(
                script: script,
                obligationName: item.ob.name,
                targetCacheKey: targetCacheKey,
                certifyRUP: certifyRUP
            )
            return (st == .proven ? nil : st, certified ? smtPending.count : 0)
        }
        let lock = Mutex<[(status: VerificationStatus, certified: Bool)]>(
            Array(repeating: (.proven, false), count: uCount)
        )
        let earliestFail = Atomic<Int>(Int.max)
        DispatchQueue.concurrentPerform(iterations: uCount) { u in
            let origIdx = uniqueList[u]
            if origIdx >= earliestFail.load(ordering: .relaxed) { return }
            let item = smtPending[origIdx]
            let rawNeg = "(not \(item.ob.formula))"
            let sliced = sliceIndex.slice(negatedFormula: rawNeg, assumptionPrefix: item.ob.assumptionPrefix)
            let (rwSliced, rwNeg) = rewriteConstUnsignedDivMod(sliced: sliced, negatedFormula: rawNeg)
            let script = renderScript(sliced: rwSliced, negatedFormula: SMTTermGraph.compactFormula(rwNeg))
            let (st, certified) = runSMT(
                script: script,
                obligationName: item.ob.name,
                targetCacheKey: targetCacheKey,
                certifyRUP: certifyRUP
            )
            lock.withLock { $0[u] = (st, certified) }
            if st != .proven {
                var cur = earliestFail.load(ordering: .relaxed)
                while origIdx < cur {
                    let (exchanged, prev) = earliestFail.compareExchange(
                        expected: cur,
                        desired: origIdx,
                        ordering: .relaxed
                    )
                    if exchanged { break }
                    cur = prev
                }
            }
        }
        let uResults = lock.withLock { $0 }
        var rupCerts = 0
        for i in 0 ..< smtPending.count {
            let r = uResults[remap[i]]
            if r.status != .proven { return (r.status, rupCerts) }
            if r.certified { rupCerts += 1 }
        }
        return (nil, rupCerts)
    }

    static func computeReceiptDigest(ctx: SMTContext, obligations: [SMTObligation]) -> String {
        var acc = ""
        acc.reserveCapacity(ctx.decls.count * 32 + ctx.assumptions.count * 48 + obligations.count * 48)
        for d in ctx.decls {
            acc.append(d)
            acc.append("\n")
        }
        for a in ctx.assumptions {
            acc.append(a)
            acc.append("\n")
        }
        for ob in obligations {
            acc.append(ob.formula)
            acc.append("\n")
        }
        return ProofCache.sha256Hex(acc)
    }
}
