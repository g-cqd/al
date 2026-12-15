internal import AlCheck
internal import AlParse
internal import Foundation
internal import Synchronization

/// Parallel topological-wave function verification and parallel per-obligation SMT dispatch.
/// Preserves 100% deterministic receipt order, deterministic first-failing obligation reporting,
/// and strict call-dependency soundness (wave `k` only sees `verifiedFunctions` from waves `< k`).
extension Verifier {
    /// Partitions topologically ordered functions into dependency-free parallel waves.
    static func groupIntoDependencyWaves(
        _ ordered: [(qualified: String, enclosing: String?, fn: FunctionDecl)]
    ) -> [[(qualified: String, enclosing: String?, fn: FunctionDecl)]] {
        guard ordered.count > 1 else { return ordered.isEmpty ? [] : [ordered] }
        let known = Set(ordered.map(\.qualified))
        var waveOf: [String: Int] = [:]
        waveOf.reserveCapacity(ordered.count)
        var maxWave = 0
        for item in ordered {
            var depth = 0
            for callee in collectDirectCallees(in: item.fn.body, enclosing: item.enclosing)
            where known.contains(callee) && callee != item.qualified {
                if let calleeWave = waveOf[callee] {
                    depth = max(depth, calleeWave + 1)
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
        certifyRUP: Bool
    ) -> (firstFailure: VerificationStatus?, rupCertCount: Int) {
        if smtPending.isEmpty { return (nil, 0) }
        if smtPending.count == 1 {
            let item = smtPending[0]
            let rawNeg = "(not \(item.ob.formula))"
            let sliced = sliceIndex.slice(negatedFormula: rawNeg)
            let (rwSliced, rwNeg) = rewriteConstUnsignedDivMod(sliced: sliced, negatedFormula: rawNeg)
            let script = renderScript(sliced: rwSliced, negatedFormula: SMTTermGraph.compactFormula(rwNeg))
            let (st, certified) = runSMT(script: script, obligationName: item.ob.name, certifyRUP: certifyRUP)
            return (st == .proven ? nil : st, certified ? 1 : 0)
        }
        let count = smtPending.count
        let lock = Mutex<[(status: VerificationStatus, certified: Bool)]>(
            Array(repeating: (.proven, false), count: count)
        )
        let earliestFail = Atomic<Int>(Int.max)
        DispatchQueue.concurrentPerform(iterations: count) { i in
            if i >= earliestFail.load(ordering: .relaxed) { return }
            let item = smtPending[i]
            let rawNeg = "(not \(item.ob.formula))"
            let sliced = sliceIndex.slice(negatedFormula: rawNeg)
            let (rwSliced, rwNeg) = rewriteConstUnsignedDivMod(sliced: sliced, negatedFormula: rawNeg)
            let script = renderScript(sliced: rwSliced, negatedFormula: SMTTermGraph.compactFormula(rwNeg))
            let (st, certified) = runSMT(script: script, obligationName: item.ob.name, certifyRUP: certifyRUP)
            lock.withLock { $0[i] = (st, certified) }
            if st != .proven {
                var cur = earliestFail.load(ordering: .relaxed)
                while i < cur {
                    let (exchanged, prev) = earliestFail.compareExchange(
                        expected: cur,
                        desired: i,
                        ordering: .relaxed
                    )
                    if exchanged { break }
                    cur = prev
                }
            }
        }
        let results = lock.withLock { $0 }
        var rupCerts = 0
        for r in results {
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
