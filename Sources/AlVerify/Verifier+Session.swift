internal import AlParse
internal import CAlBootstrap

/// Verifies `al` actor `session` state machines unboundedly using our FormalSAT-proven pure-`al`
/// fixed-point / IC3 safety checker (`bootstrap/verify/session_ic3.al` via `CAlBootstrap.al_session_verify_safety`).
/// Zero `AemiFormal.Symbolic` or `TLACore` dependency!
extension Verifier {
    private struct SessionGraph {
        let stateCount: Int
        var rowPtr: [UInt32]
        var colIdx: [UInt32]
        var forbiddenMask: [UInt8]
        let fingerprint: String
    }

    static func verifySession(
        _ session: SessionDecl,
        targetCacheKey: String = TargetFacts.host.cacheKey
    ) -> FunctionProofReceipt {
        guard !session.states.isEmpty else {
            return FunctionProofReceipt(
                functionName: "session.\(session.name)",
                obligationsChecked: 0,
                status: .proven,
                smtHash: "ic3:empty"
            )
        }
        var graph = buildSessionGraph(session)
        let key = "\(ProofCache.schemaVersion)::pure-ic3::\(targetCacheKey)::\(fnv1aHex(graph.fingerprint))"
        let obligations = max(1, session.forbiddenStates.count + 1)
        if let cached = ProofCache.shared.lookup(key) {
            return FunctionProofReceipt(
                functionName: "session.\(session.name)",
                obligationsChecked: obligations,
                status: cached,
                smtHash: "ic3:cached:\(fnv1aHex(graph.fingerprint).prefix(8))"
            )
        }
        var outMeta: [UInt32] = [0, 0]
        let code = runPureSessionSafety(&graph, outMeta: &outMeta)
        if code == 0 {
            ProofCache.shared.store(.proven, for: key)
            return FunctionProofReceipt(
                functionName: "session.\(session.name)",
                obligationsChecked: obligations,
                status: .proven,
                smtHash: "ic3:pure-lfp:d\(outMeta[0]):r\(outMeta[1])"
            )
        }
        let depth = Int(code - 1)
        let status = VerificationStatus.counterexampleFound(
            obligation: "session_forbidden_reachable_at_depth_\(depth)"
        )
        ProofCache.shared.store(status, for: key)
        return FunctionProofReceipt(
            functionName: "session.\(session.name)",
            obligationsChecked: obligations,
            status: status,
            smtHash: "ic3:cex:d\(depth)"
        )
    }

    private static func buildSessionGraph(_ session: SessionDecl) -> SessionGraph {
        let stateCount = session.states.count
        var stateIds: [String: Int] = [:]
        for (idx, s) in session.states.enumerated() { stateIds[s] = idx }
        var adjacency = [[Int]](repeating: [], count: stateCount)
        for tr in session.transitions {
            guard let fromId = stateIds[tr.from] else { continue }
            if tr.targets.isEmpty {
                adjacency[fromId].append(fromId)
            } else {
                for dst in tr.targets {
                    if let dstId = stateIds[dst] { adjacency[fromId].append(dstId) }
                }
            }
        }
        var rowPtr: [UInt32] = []
        rowPtr.reserveCapacity(stateCount + 1)
        var colIdx: [UInt32] = []
        for list in adjacency {
            rowPtr.append(UInt32(colIdx.count))
            for dst in list { colIdx.append(UInt32(dst)) }
        }
        rowPtr.append(UInt32(colIdx.count))
        if colIdx.isEmpty { colIdx.append(0) }
        var forbiddenMask = [UInt8](repeating: 0, count: stateCount)
        for bad in session.forbiddenStates {
            if let badId = stateIds[bad] { forbiddenMask[badId] = 1 }
        }
        let fp = "\(session.name)|\(stateCount)|\(rowPtr)|\(colIdx)|\(forbiddenMask)"
        return SessionGraph(
            stateCount: stateCount,
            rowPtr: rowPtr,
            colIdx: colIdx,
            forbiddenMask: forbiddenMask,
            fingerprint: fp
        )
    }

    private static func runPureSessionSafety(_ graph: inout SessionGraph, outMeta: inout [UInt32]) -> UInt32 {
        var dist = [UInt32](repeating: 0, count: graph.stateCount)
        let n = graph.stateCount
        return graph.rowPtr.withUnsafeMutableBufferPointer { rBuf in
            graph.colIdx.withUnsafeMutableBufferPointer { cBuf in
                graph.forbiddenMask.withUnsafeMutableBufferPointer { fBuf in
                    dist.withUnsafeMutableBufferPointer { dBuf in
                        outMeta.withUnsafeMutableBufferPointer { mBuf in
                            al_session_verify_safety(
                                n,
                                al_span_u32(ptr: rBuf.baseAddress, count: rBuf.count),
                                al_span_u32(ptr: cBuf.baseAddress, count: cBuf.count),
                                al_span_u8(ptr: fBuf.baseAddress, count: fBuf.count),
                                al_span_u32(ptr: dBuf.baseAddress, count: dBuf.count),
                                al_span_u32(ptr: mBuf.baseAddress, count: mBuf.count)
                            )
                        }
                    }
                }
            }
        }
    }
}
