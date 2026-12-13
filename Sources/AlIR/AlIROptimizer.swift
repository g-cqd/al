/// Deterministic, ordered `AlIR` optimization pipeline driven by `FormalSAT` proof facts
/// and declarative `TargetProfile` hardware specs (zero build-time autotuning, zero unbounded e-graphs).
public enum AlIROptimizer {
    public struct Stats: Sendable, Equatable {
        public var fusedEpilogueOps: Int = 0
        public var fusedQuantDeqOps: Int = 0
        public var cancelledTransposes: Int = 0
        public var eliminatedBoundsChecks: Int = 0
        public var promotedStaticSlices: Int = 0
        public var rejectedGPUOverflow32: Int = 0
    }

    /// Runs all three deterministic passes in canonical order:
    /// 1. Producer-consumer fusion (dequant + contraction + bias + activation epilogue)
    /// 2. Redundant transpose / layout cancellation
    /// 3. Proof-driven bounds-check elimination, post-tiling 32-bit overflow verification & static-extent slicing
    public static func optimize(
        _ module: AlIRModule,
        for profile: TargetProfile
    ) -> (module: AlIRModule, stats: Stats) {
        var out = module
        var stats = Stats()
        for idx in out.functions.indices {
            out.functions[idx] = fuseProducerConsumer(out.functions[idx], profile: profile, stats: &stats)
            out.functions[idx] = cancelRedundantTransposes(out.functions[idx], stats: &stats)
            out.functions[idx] = applyProofOptimizations(out.functions[idx], profile: profile, stats: &stats)
        }
        return (out, stats)
    }

    // MARK: - Pass 1: Producer-Consumer Fusion

    private static func fuseProducerConsumer(
        _ fn: AlIRFunction,
        profile: TargetProfile,
        stats: inout Stats
    ) -> AlIRFunction {
        var insts = fn.instructions
        let useCounts = computeUseCounts(insts)
        var byID: [AlIRValueID: Int] = [:]
        for (i, inst) in insts.enumerated() { byID[inst.id] = i }

        var dead: Set<AlIRValueID> = []
        var remapped: [AlIRValueID: AlIRValueID] = [:]

        // 1a. Fold single-use `quantDequant` on RHS weight into `contract` when supported by TargetProfile.
        for i in insts.indices {
            guard case .contract(let lhs, let rhs, let m, let n, let k, nil, let epi, let sliced) = insts[i].op,
                let qIdx = byID[rhs],
                case .quantDequant(let rawW, let spec) = insts[qIdx].op,
                profile.supportedQuantTypes.contains(spec.dtype),
                (useCounts[rhs] ?? 0) == 1
            else { continue }
            insts[i].op = .contract(
                lhs: lhs,
                rhs: rawW,
                m: m,
                n: n,
                k: k,
                rhsQuant: spec,
                epilogue: epi,
                staticExtentSliced: sliced
            )
            dead.insert(rhs)
            stats.fusedQuantDeqOps += 1
        }

        // 1b. Fold single-use consumer bias-add & activations (relu/silu/gelu/sigmoid/tanh) into `contract` epilogue.
        for i in insts.indices {
            guard case .tensorElem(let op, let inputs) = insts[i].op else { continue }
            let resolvedInputs = inputs.map { resolve($0, remapped) }
            if op == .add, resolvedInputs.count == 2,
                let cIdx = findSingleUseContract(resolvedInputs[0], byID: byID, insts: insts, uses: useCounts)
            {
                appendEpilogue(.biasAdd(resolvedInputs[1]), to: &insts[cIdx])
                remapped[insts[i].id] = insts[cIdx].id
                dead.insert(insts[i].id)
                stats.fusedEpilogueOps += 1
            } else if isFusableActivation(op), resolvedInputs.count == 1,
                let cIdx = findSingleUseContract(resolvedInputs[0], byID: byID, insts: insts, uses: useCounts)
            {
                appendEpilogue(.activation(op), to: &insts[cIdx])
                remapped[insts[i].id] = insts[cIdx].id
                dead.insert(insts[i].id)
                stats.fusedEpilogueOps += 1
            }
        }

        var updated = fn
        updated.instructions =
            insts
            .filter { !dead.contains($0.id) }
            .map { rewriteRefs($0, remapped: remapped) }
        return updated
    }

    // MARK: - Pass 2: Transpose / Layout Cancellation

    private static func cancelRedundantTransposes(_ fn: AlIRFunction, stats: inout Stats) -> AlIRFunction {
        let insts = fn.instructions
        var byID: [AlIRValueID: AlIRInst] = [:]
        for inst in insts { byID[inst.id] = inst }

        var remapped: [AlIRValueID: AlIRValueID] = [:]
        var dead: Set<AlIRValueID> = []

        for inst in insts {
            guard case .transpose(let innerID, let permB) = inst.op,
                let prev = byID[resolve(innerID, remapped)],
                case .transpose(let orig, let permA) = prev.op,
                isIdentityComposition(permA, permB)
            else { continue }
            remapped[inst.id] = resolve(orig, remapped)
            dead.insert(inst.id)
            dead.insert(prev.id)
            stats.cancelledTransposes += 1
        }

        var updated = fn
        updated.instructions =
            insts
            .filter { !dead.contains($0.id) }
            .map { rewriteRefs($0, remapped: remapped) }
        return updated
    }

    // MARK: - Pass 3: Proof-Driven Bounds-Check Removal, 32-Bit GPU Overflow Safety & Static-Extent Slicing

    private static func applyProofOptimizations(
        _ fn: AlIRFunction,
        profile: TargetProfile,
        stats: inout Stats
    ) -> AlIRFunction {
        var proofsByID: [AlIRValueID: Set<ProofFact>] = [:]
        for p in fn.params { proofsByID[p.id] = p.proofs }
        for inst in fn.instructions { proofsByID[inst.id] = inst.proofs }

        var outInsts: [AlIRInst] = []
        for var inst in fn.instructions {
            switch inst.op {
                case .boundsCheck(let idx, let bound):
                    if isIndexProvenInBounds(proofs: proofsByID[idx] ?? [], bound: bound) {
                        stats.eliminatedBoundsChecks += 1
                        continue
                    }
                    outInsts.append(inst)
                case .load(let buf, let idx, true):
                    if isIndexNonNegativeAndSafe(proofsByID[idx] ?? [], bufProofs: proofsByID[buf] ?? []) {
                        inst.op = .load(buffer: buf, index: idx, checked: false)
                        stats.eliminatedBoundsChecks += 1
                    }
                    outInsts.append(inst)
                case .store(let buf, let idx, let val, true):
                    if isIndexNonNegativeAndSafe(proofsByID[idx] ?? [], bufProofs: proofsByID[buf] ?? []) {
                        inst.op = .store(buffer: buf, index: idx, value: val, checked: false)
                        stats.eliminatedBoundsChecks += 1
                    }
                    outInsts.append(inst)
                case .contract(let lhs, let rhs, let m, let n, let k, let q, let epi, false):
                    let tileM = profile.preferredTileM
                    let tileN = profile.preferredTileN
                    let safe32 = isPostTiling32BitSafe(m: m, n: n, k: k, engine: profile.engine)
                    if !safe32 { stats.rejectedGPUOverflow32 += 1 }
                    let canStaticSlice =
                        safe32 && tileM > 0 && tileN > 0
                        && m.isProvenDivisible(by: tileM) && n.isProvenDivisible(by: tileN)
                    if canStaticSlice {
                        inst.op = .contract(
                            lhs: lhs,
                            rhs: rhs,
                            m: m,
                            n: n,
                            k: k,
                            rhsQuant: q,
                            epilogue: epi,
                            staticExtentSliced: true
                        )
                        stats.promotedStaticSlices += 1
                    }
                    outInsts.append(inst)
                default:
                    outInsts.append(inst)
            }
        }
        var updated = fn
        updated.instructions = outInsts
        return updated
    }

    // MARK: - Helpers

    private static func isFusableActivation(_ op: AlIRElemOp) -> Bool {
        switch op {
            case .relu, .silu, .gelu, .sigmoid, .tanh: return true
            default: return false
        }
    }

    private static func findSingleUseContract(
        _ id: AlIRValueID,
        byID: [AlIRValueID: Int],
        insts: [AlIRInst],
        uses: [AlIRValueID: Int]
    ) -> Int? {
        guard (uses[id] ?? 0) == 1, let idx = byID[id], case .contract = insts[idx].op else { return nil }
        return idx
    }

    private static func appendEpilogue(_ stage: AlIREpilogueStage, to inst: inout AlIRInst) {
        guard case .contract(let l, let r, let m, let n, let k, let q, var epi, let sliced) = inst.op else { return }
        epi.append(stage)
        inst.op = .contract(lhs: l, rhs: r, m: m, n: n, k: k, rhsQuant: q, epilogue: epi, staticExtentSliced: sliced)
    }

    private static func isIdentityComposition(_ a: [Int], _ b: [Int]) -> Bool {
        guard a.count == b.count, !a.isEmpty else { return false }
        for idx in 0 ..< a.count {
            let mid = b[idx]
            guard mid >= 0, mid < a.count, a[mid] == idx else { return false }
        }
        return true
    }

    private static func isIndexProvenInBounds(proofs: Set<ProofFact>, bound: SymDim) -> Bool {
        guard let maxBound = bound.staticValue else { return false }
        for fact in proofs {
            if case .range(let lo, let hi) = fact, lo >= 0, hi < Int64(maxBound) { return true }
        }
        return false
    }

    private static func isIndexNonNegativeAndSafe(_ idxProofs: Set<ProofFact>, bufProofs: Set<ProofFact>) -> Bool {
        let hasNoAlias = bufProofs.contains(.nonNull)
        let hasSafe32 = idxProofs.contains(.nonOverflow32)
        return hasNoAlias && hasSafe32
    }

    /// Re-verifies 32-bit index non-overflow post-tiling on GPUs (`M * N <= UInt32.max` and `M * K <= UInt32.max`).
    private static func isPostTiling32BitSafe(m: SymDim, n: SymDim, k: SymDim, engine: ComputeEngine) -> Bool {
        guard engine == .gpu else { return true }
        guard let mv = m.staticValue, let nv = n.staticValue, let kv = k.staticValue else { return false }
        let limit = Int64(UInt32.max)
        return Int64(mv) * Int64(nv) <= limit && Int64(mv) * Int64(kv) <= limit && Int64(kv) * Int64(nv) <= limit
    }

    private static func computeUseCounts(_ insts: [AlIRInst]) -> [AlIRValueID: Int] {
        var counts: [AlIRValueID: Int] = [:]
        for inst in insts {
            for ref in referencedIDs(inst.op) { counts[ref, default: 0] += 1 }
        }
        return counts
    }

    private static func resolve(_ id: AlIRValueID, _ map: [AlIRValueID: AlIRValueID]) -> AlIRValueID {
        var cur = id
        while let next = map[cur], next != cur { cur = next }
        return cur
    }

    private static func referencedIDs(_ op: AlIROp) -> [AlIRValueID] {
        switch op {
            case .constFloat, .constInt, .barrier: return []
            case .load(let b, let i, _): return [b, i]
            case .store(let b, let i, let v, _): return [b, i, v]
            case .boundsCheck(let i, _): return [i]
            case .scalarUnary(_, let a), .simdReduce(_, let a), .quantDequant(let a, _),
                .transpose(let a, _), .slice(let a, _, _):
                return [a]
            case .scalarBinary(_, let l, let r): return [l, r]
            case .scalarFMA(let a, let b, let c): return [a, b, c]
            case .contract(let l, let r, _, _, _, _, let epi, _):
                return [l, r]
                    + epi.compactMap {
                        guard case .biasAdd(let id) = $0 else { return nil }
                        return id
                    }
            case .tensorElem(_, let xs): return xs
            case .returnValue(let v): return v.map { [$0] } ?? []
        }
    }

    private static func rewriteRefs(_ inst: AlIRInst, remapped: [AlIRValueID: AlIRValueID]) -> AlIRInst {
        guard !remapped.isEmpty else { return inst }
        func r(_ id: AlIRValueID) -> AlIRValueID { resolve(id, remapped) }
        var copy = inst
        switch inst.op {
            case .load(let b, let i, let c): copy.op = .load(buffer: r(b), index: r(i), checked: c)
            case .store(let b, let i, let v, let c):
                copy.op = .store(buffer: r(b), index: r(i), value: r(v), checked: c)
            case .boundsCheck(let i, let bound): copy.op = .boundsCheck(index: r(i), bound: bound)
            case .scalarUnary(let op, let a): copy.op = .scalarUnary(op: op, operand: r(a))
            case .scalarBinary(let op, let a, let b): copy.op = .scalarBinary(op: op, lhs: r(a), rhs: r(b))
            case .scalarFMA(let a, let b, let c): copy.op = .scalarFMA(a: r(a), b: r(b), c: r(c))
            case .simdReduce(let op, let a): copy.op = .simdReduce(op: op, operand: r(a))
            case .quantDequant(let a, let s): copy.op = .quantDequant(input: r(a), spec: s)
            case .transpose(let a, let p): copy.op = .transpose(input: r(a), perm: p)
            case .slice(let a, let e, let s): copy.op = .slice(input: r(a), tileExtents: e, isStaticExtent: s)
            case .tensorElem(let op, let xs): copy.op = .tensorElem(op: op, inputs: xs.map(r))
            case .contract(let a, let b, let m, let n, let k, let q, let epi, let s):
                let newEpi = epi.map { stage -> AlIREpilogueStage in
                    if case .biasAdd(let id) = stage { return .biasAdd(r(id)) }
                    return stage
                }
                copy.op = .contract(
                    lhs: r(a),
                    rhs: r(b),
                    m: m,
                    n: n,
                    k: k,
                    rhsQuant: q,
                    epilogue: newEpi,
                    staticExtentSliced: s
                )
            case .returnValue(let v): copy.op = .returnValue(v.map(r))
            case .constFloat, .constInt, .barrier: break
        }
        return copy
    }
}
