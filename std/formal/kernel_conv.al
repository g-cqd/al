/// `al` `β`/`ι` WHNF reduction and definitional equality (`defEq`) for [[MlttKernel]].
///
/// ```al
/// var nodes = Span<u32>(stack: 256)
/// var meta = Span<u32>(stack: 8)
/// MlttTerm.initArena(maxNodes: 64, &meta)
/// let s0: u32 = MlttTerm.mkNode(tag: TermTag.sort(), a: 0, b: 0, c: 0, &nodes, &meta)
/// let s1: u32 = MlttTerm.mkNode(tag: TermTag.sort(), a: 0, b: 0, c: 0, &nodes, &meta)
/// expect(MlttConv.defEq(s0, s1, depth: 0, &nodes, &meta))
/// ```
proven mod al.std.formal.kernel_conv

use al.std.formal.kernel_term

/// Fuel-bounded weak-head normal form (`whnf`) and conversion (`defEq`) over the MLTT term arena.
pub struct MlttConv: Sendable {
    /// Weak-head normal form (`WHNF`) reduction (`β`-reduction + `NatRec` `ι`-reduction, fuel-bounded).
    pub static fun whnf(_ t0: u32, fuel: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        var cur: u32 = t0
        for _step in 0..(fuel as usize) {
            if cur == TermTag.invalid() {
                return TermTag.invalid()
            }
            let off: usize = (cur as usize) *% 4
            let tag: u32 = nodes[off]
            if tag == TermTag.app() {
                let fnW: u32 = MlttConv.whnf(nodes[off +% 1], fuel: fuel / 2 +% 1, &nodes, &meta)
                if fnW == TermTag.invalid() {
                    return TermTag.invalid()
                }
                let fOff: usize = (fnW as usize) *% 4
                if nodes[fOff] == TermTag.lam() {
                    cur = MlttTerm.subst(nodes[fOff +% 2], idx: 0, val: nodes[off +% 2], depth: 0, &nodes, &meta)
                    continue
                }
                return MlttTerm.mkApp(fnNode: fnW, arg: nodes[off +% 2], &nodes, &meta)
            }
            if tag == TermTag.natRec() {
                let targetW: u32 = MlttConv.whnf(nodes[off +% 3], fuel: fuel / 2 +% 1, &nodes, &meta)
                if targetW == TermTag.invalid() {
                    return TermTag.invalid()
                }
                let tTag: u32 = nodes[(targetW as usize) *% 4]
                if tTag == TermTag.zero() {
                    cur = nodes[off +% 1] & 0xFFFF
                    continue
                }
                if tTag == TermTag.succ() {
                    let pred: u32 = nodes[(targetW as usize) *% 4 +% 1]
                    let recCall: u32 = MlttTerm.mkNatRec(
                        motive: nodes[off +% 1] >> 16, base: nodes[off +% 1] & 0xFFFF,
                        step: nodes[off +% 2], target: pred, &nodes, &meta
                    )
                    let s1: u32 = MlttTerm.mkApp(fnNode: nodes[off +% 2], arg: pred, &nodes, &meta)
                    cur = MlttTerm.mkApp(fnNode: s1, arg: recCall, &nodes, &meta)
                    continue
                }
                return cur
            }
            return cur
        }
        cur
    }

    private static fun defEqNatRec(o1: usize, o2: usize, depth: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> bool {
        let d: u32 = depth +% 1
        MlttConv.defEq(nodes[o1 +% 1] >> 16, nodes[o2 +% 1] >> 16, depth: d, &nodes, &meta)
            && MlttConv.defEq(nodes[o1 +% 1] & 0xFFFF, nodes[o2 +% 1] & 0xFFFF, depth: d, &nodes, &meta)
            && MlttConv.defEq(nodes[o1 +% 2], nodes[o2 +% 2], depth: d, &nodes, &meta)
            && MlttConv.defEq(nodes[o1 +% 3], nodes[o2 +% 3], depth: d, &nodes, &meta)
    }

    private static fun defEqCompound(tag: u32, o1: usize, o2: usize, depth: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> bool {
        let d: u32 = depth +% 1
        if tag == TermTag.pi() || tag == TermTag.lam() || tag == TermTag.app() || tag == TermTag.refl() {
            return MlttConv.defEq(nodes[o1 +% 1], nodes[o2 +% 1], depth: d, &nodes, &meta)
                && MlttConv.defEq(nodes[o1 +% 2], nodes[o2 +% 2], depth: d, &nodes, &meta)
        }
        if tag == TermTag.eqTy() {
            return MlttConv.defEq(nodes[o1 +% 1], nodes[o2 +% 1], depth: d, &nodes, &meta)
                && MlttConv.defEq(nodes[o1 +% 2], nodes[o2 +% 2], depth: d, &nodes, &meta)
                && MlttConv.defEq(nodes[o1 +% 3], nodes[o2 +% 3], depth: d, &nodes, &meta)
        }
        if tag == TermTag.succ() {
            return MlttConv.defEq(nodes[o1 +% 1], nodes[o2 +% 1], depth: d, &nodes, &meta)
        }
        if tag == TermTag.natRec() {
            return MlttConv.defEqNatRec(o1: o1, o2: o2, depth: depth, &nodes, &meta)
        }
        tag == TermTag.natTy() || tag == TermTag.zero()
    }

    /// Definitional equality (`t1 ≡ t2`) up to `β`/`ι`-reduction (`WHNF`).
    pub static fun defEq(_ t1: u32, _ t2: u32, depth: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> bool {
        if t1 == TermTag.invalid() || t2 == TermTag.invalid() || depth > 48 {
            return false
        }
        if t1 == t2 {
            return true
        }
        let w1: u32 = MlttConv.whnf(t1, fuel: 32, &nodes, &meta)
        let w2: u32 = MlttConv.whnf(t2, fuel: 32, &nodes, &meta)
        if w1 == TermTag.invalid() || w2 == TermTag.invalid() {
            return false
        }
        if w1 == w2 {
            return true
        }
        let o1: usize = (w1 as usize) *% 4
        let o2: usize = (w2 as usize) *% 4
        let tag: u32 = nodes[o1]
        if tag != nodes[o2] {
            return false
        }
        if tag == TermTag.sort() || tag == TermTag.boundVar() || tag == TermTag.lratProof() {
            return nodes[o1 +% 1] == nodes[o2 +% 1]
        }
        MlttConv.defEqCompound(tag: tag, o1: o1, o2: o2, depth: depth, &nodes, &meta)
    }

    /// Returns the universe level of `tyNode` after `WHNF`, or `TermTag.invalid()`.
    pub static fun sortLevel(_ tyNode: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        let w: u32 = MlttConv.whnf(tyNode, fuel: 32, &nodes, &meta)
        if w == TermTag.invalid() {
            return TermTag.invalid()
        }
        let off: usize = (w as usize) *% 4
        nodes[off] == TermTag.sort() ? nodes[off +% 1] : TermTag.invalid()
    }
}

suite "MlttConv Definitional Equality & Universe Levels" {
    test "defEq equates identical sorts and beta-reduces identity application to its argument" {
        var nodes = Span<u32>(stack: 256)
        var meta = Span<u32>(stack: 8)
        MlttTerm.initArena(maxNodes: 64, &meta)
        let s0: u32 = MlttTerm.mkNode(tag: TermTag.sort(), a: 0, b: 0, c: 0, &nodes, &meta)
        let s0Copy: u32 = MlttTerm.mkNode(tag: TermTag.sort(), a: 0, b: 0, c: 0, &nodes, &meta)
        let zero: u32 = MlttTerm.mkNode(tag: TermTag.zero(), a: 0, b: 0, c: 0, &nodes, &meta)
        let v0: u32 = MlttTerm.mkVar(0, &nodes, &meta)
        let idLam: u32 = MlttTerm.mkNode(tag: TermTag.lam(), a: s0, b: v0, c: 0, &nodes, &meta)
        let appZero: u32 = MlttTerm.mkNode(tag: TermTag.app(), a: idLam, b: zero, c: 0, &nodes, &meta)
        expect(MlttConv.sortLevel(s0, &nodes, &meta) == 0)
        expect(MlttConv.defEq(s0, s0Copy, depth: 0, &nodes, &meta))
        expect(MlttConv.defEq(appZero, zero, depth: 0, &nodes, &meta))
    }
}
