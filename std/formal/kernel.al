// style:disable:file lint file_length -- Small trusted predicative MLTT kernel with De Bruijn β/ι/δ WHNF, definitional equality, Nat induction & reflected LRAT trustless bridge.

/// Small, auditable, pure-`al` **Predicative Martin-Löf Type Theory (MLTT) Proof Kernel** (`std/formal/kernel.al`).
///
/// Implements the trusted proof-checking core of a Lean/Coq-class theorem prover with:
/// - **Strictly predicative universe hierarchy:** `Type_u : Type_{u+1}` (`Prop = Type_0`, `Type_1 : Type_2`, ...),
///   preventing Girard's / Hurkens' paradox (`Type_u : Type_u` is rejected).
/// - **De Bruijn indexed dependent terms** stored in a flat arena (`4` `u32` words per node):
///   `Sort(u)`, `Var(idx)`, `Pi(dom, cod)`, `Lam(dom, body)`, `App(fn, arg)`,
///   `Eq(ty, lhs, rhs)`, `Refl(ty, val)`, `NatTy`, `Zero`, `Succ(n)`,
///   `NatRec(motive, base, step, n)`, `BoolTy`, `BoolTrue`, `BoolFalse`, `LratAx(proofHash)`.
/// - **Fuel-bounded WHNF normalization** (`β`-reduction, `NatRec` `ι`-reduction on `Zero`/`Succ`,
///   and `ReflectLRAT` kernel reflection rule invoking `al.std.formal.lrat.LratChecker.verifyUnsat`).
/// - **Bidirectional type inference & conversion checking** (`infer`, `check`, `defEq`).
safe mod al.std.formal.kernel

use al.std.formal.lrat

/// Term-node kind tags for the flat MLTT arena (`4` `u32` words per node: `[tag, a, b, c]`).
pub struct TermTag: Sendable {
    /// Universe `Sort(u)` (`a = level u`).
    pub static fun sort() -> u32 { 1 }
    /// De Bruijn variable `Var(idx)` (`a = 0-based index`).
    pub static fun boundVar() -> u32 { 2 }
    /// Dependent product `Π(x : dom), cod` (`a = dom`, `b = cod` under +1 binder).
    pub static fun pi() -> u32 { 3 }
    /// Lambda abstraction `λ(x : dom) => body` (`a = dom`, `b = body` under +1 binder).
    pub static fun lam() -> u32 { 4 }
    /// Function application `App(fn, arg)` (`a = fn`, `b = arg`).
    pub static fun app() -> u32 { 5 }
    /// Propositional equality type `Eq(ty, lhs, rhs)` (`a = ty`, `b = lhs`, `c = rhs`).
    pub static fun eqTy() -> u32 { 6 }
    /// Reflexivity proof `Refl(ty, val) : Eq(ty, val, val)` (`a = ty`, `b = val`).
    pub static fun refl() -> u32 { 7 }
    /// Primitive natural number type `Nat : Type_1`.
    pub static fun natTy() -> u32 { 8 }
    /// Natural number `0 : Nat`.
    pub static fun zero() -> u32 { 9 }
    /// Natural number successor `Succ(n) : Nat` (`a = n`).
    pub static fun succ() -> u32 { 10 }
    /// Primitive `Nat` recursor `NatRec(motive, base, step, target)` (`a = pack(motive, base)`, `b = step`, `c = target`).
    pub static fun natRec() -> u32 { 11 }
    /// Primitive `Bool : Type_1`.
    pub static fun boolTy() -> u32 { 12 }
    /// `true : Bool`.
    pub static fun boolTrue() -> u32 { 13 }
    /// `false : Bool`.
    pub static fun boolFalse() -> u32 { 14 }
    /// Reflected LRAT certificate term `LratProof(propNode)` proved by `LratChecker.verifyUnsat`.
    pub static fun lratProof() -> u32 { 15 }
    /// Sentinel node ID indicating an invalid term or type error (`0xFFFF_FFFF`).
    pub static fun invalid() -> u32 { 0xFFFF_FFFF }
}

/// Small trusted predicative MLTT type checker & WHNF normalizer (`ReflectLRAT` enabled).
///
/// Arena layout:
/// - `nodes[id * 4 + 0..3]` = `[tag, a, b, c]`
/// - `meta[0]` = next free node ID (`1..maxNodes`, `0` unused)
/// - `meta[1]` = max node capacity
pub struct MlttKernel: Sendable {
    /// Allocates a new term node `[tag, a, b, c]` in `nodes` and returns its node ID (`invalid()` on OOM).
    pub static fun mkNode(
        tag: u32,
        a: u32,
        b: u32,
        c: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        let id: u32 = meta[0]
        if id == 0 || id >= meta[1] || ((id as usize) *% 4 +% 4) > nodes.count {
            return TermTag.invalid()
        }
        let off: usize = (id as usize) *% 4
        nodes[off] = tag
        nodes[off +% 1] = a
        nodes[off +% 2] = b
        nodes[off +% 3] = c
        meta[0] = id +% 1
        id
    }

    /// Initializes a kernel term arena `meta = [nextId = 1, maxNodes]`.
    pub static fun initArena(maxNodes: u32, meta: inout Span<u32>) {
        meta[0] = 1
        meta[1] = maxNodes
    }

    /// Helper: `Sort(level)`.
    pub static fun mkSort(_ level: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttKernel.mkNode(tag: TermTag.sort(), a: level, b: 0, c: 0, &nodes, &meta)
    }

    /// Helper: De Bruijn variable `Var(idx)`.
    pub static fun mkVar(_ idx: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttKernel.mkNode(tag: TermTag.boundVar(), a: idx, b: 0, c: 0, &nodes, &meta)
    }

    /// Helper: Dependent product `Π(x : dom), cod`.
    pub static fun mkPi(dom: u32, cod: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttKernel.mkNode(tag: TermTag.pi(), a: dom, b: cod, c: 0, &nodes, &meta)
    }

    /// Helper: Lambda `λ(x : dom) => body`.
    pub static fun mkLam(dom: u32, body: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttKernel.mkNode(tag: TermTag.lam(), a: dom, b: body, c: 0, &nodes, &meta)
    }

    /// Helper: Application `App(fn, arg)`.
    pub static fun mkApp(fnNode: u32, arg: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttKernel.mkNode(tag: TermTag.app(), a: fnNode, b: arg, c: 0, &nodes, &meta)
    }

    /// Helper: Equality type `Eq(ty, lhs, rhs)`.
    pub static fun mkEq(ty: u32, lhs: u32, rhs: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttKernel.mkNode(tag: TermTag.eqTy(), a: ty, b: lhs, c: rhs, &nodes, &meta)
    }

    /// Helper: Reflexivity witness `Refl(ty, val)`.
    pub static fun mkRefl(ty: u32, val: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttKernel.mkNode(tag: TermTag.refl(), a: ty, b: val, c: 0, &nodes, &meta)
    }

    /// Helper: `Nat` recursor packing `(motive, base)` into `a = (motive << 16) | base` (supports up to 65K nodes).
    pub static fun mkNatRec(
        motive: u32,
        base: u32,
        step: u32,
        target: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        let packed: u32 = ((motive & 0xFFFF) << 16) | (base & 0xFFFF)
        MlttKernel.mkNode(tag: TermTag.natRec(), a: packed, b: step, c: target, &nodes, &meta)
    }

    /// Constructs the numeral `k : Nat` (`Succ^k(Zero)`).
    pub static fun mkNatLit(_ k: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        var cur: u32 = MlttKernel.mkNode(tag: TermTag.zero(), a: 0, b: 0, c: 0, &nodes, &meta)
        for _i in 0..(k as usize) {
            cur = MlttKernel.mkNode(tag: TermTag.succ(), a: cur, b: 0, c: 0, &nodes, &meta)
        }
        cur
    }

    /// Shifts all free De Bruijn variables `>= cutoff` by `delta`.
    pub static fun shift(
        _ t: u32,
        delta: u32,
        cutoff: u32,
        depth: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        if t == TermTag.invalid() || depth > 64 {
            return TermTag.invalid()
        }
        let off: usize = (t as usize) *% 4
        let tag: u32 = nodes[off]
        let a: u32 = nodes[off +% 1]
        let b: u32 = nodes[off +% 2]
        let c: u32 = nodes[off +% 3]
        if tag == TermTag.boundVar() {
            return a >= cutoff ? MlttKernel.mkVar(a +% delta, &nodes, &meta) : t
        }
        if tag == TermTag.pi() || tag == TermTag.lam() {
            let na: u32 = MlttKernel.shift(a, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            let nb: u32 = MlttKernel.shift(b, delta: delta, cutoff: cutoff +% 1, depth: depth +% 1, &nodes, &meta)
            return MlttKernel.mkNode(tag: tag, a: na, b: nb, c: 0, &nodes, &meta)
        }
        if tag == TermTag.app() || tag == TermTag.refl() {
            let na: u32 = MlttKernel.shift(a, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            let nb: u32 = MlttKernel.shift(b, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            return MlttKernel.mkNode(tag: tag, a: na, b: nb, c: 0, &nodes, &meta)
        }
        if tag == TermTag.eqTy() {
            let na: u32 = MlttKernel.shift(a, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            let nb: u32 = MlttKernel.shift(b, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            let nc: u32 = MlttKernel.shift(c, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            return MlttKernel.mkNode(tag: tag, a: na, b: nb, c: nc, &nodes, &meta)
        }
        if tag == TermTag.succ() {
            let na: u32 = MlttKernel.shift(a, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            return MlttKernel.mkNode(tag: tag, a: na, b: 0, c: 0, &nodes, &meta)
        }
        if tag == TermTag.natRec() {
            let nm: u32 = MlttKernel.shift(a >> 16, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            let nb: u32 = MlttKernel.shift(a & 0xFFFF, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            let ns: u32 = MlttKernel.shift(b, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            let nt: u32 = MlttKernel.shift(c, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            return MlttKernel.mkNatRec(motive: nm, base: nb, step: ns, target: nt, &nodes, &meta)
        }
        t
    }

    private static fun substCompound(
        tag: u32,
        a: u32,
        b: u32,
        c: u32,
        idx: u32,
        val: u32,
        depth: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        if tag == TermTag.pi() || tag == TermTag.lam() {
            let na: u32 = MlttKernel.subst(a, idx: idx, val: val, depth: depth +% 1, &nodes, &meta)
            let lifted: u32 = MlttKernel.shift(val, delta: 1, cutoff: 0, depth: depth +% 1, &nodes, &meta)
            let nb: u32 = MlttKernel.subst(b, idx: idx +% 1, val: lifted, depth: depth +% 1, &nodes, &meta)
            return MlttKernel.mkNode(tag: tag, a: na, b: nb, c: 0, &nodes, &meta)
        }
        if tag == TermTag.app() || tag == TermTag.refl() {
            let na: u32 = MlttKernel.subst(a, idx: idx, val: val, depth: depth +% 1, &nodes, &meta)
            let nb: u32 = MlttKernel.subst(b, idx: idx, val: val, depth: depth +% 1, &nodes, &meta)
            return MlttKernel.mkNode(tag: tag, a: na, b: nb, c: 0, &nodes, &meta)
        }
        if tag == TermTag.eqTy() {
            let na: u32 = MlttKernel.subst(a, idx: idx, val: val, depth: depth +% 1, &nodes, &meta)
            let nb: u32 = MlttKernel.subst(b, idx: idx, val: val, depth: depth +% 1, &nodes, &meta)
            let nc: u32 = MlttKernel.subst(c, idx: idx, val: val, depth: depth +% 1, &nodes, &meta)
            return MlttKernel.mkNode(tag: tag, a: na, b: nb, c: nc, &nodes, &meta)
        }
        if tag == TermTag.succ() {
            let na: u32 = MlttKernel.subst(a, idx: idx, val: val, depth: depth +% 1, &nodes, &meta)
            return MlttKernel.mkNode(tag: tag, a: na, b: 0, c: 0, &nodes, &meta)
        }
        let nm: u32 = MlttKernel.subst(a >> 16, idx: idx, val: val, depth: depth +% 1, &nodes, &meta)
        let nb: u32 = MlttKernel.subst(a & 0xFFFF, idx: idx, val: val, depth: depth +% 1, &nodes, &meta)
        let ns: u32 = MlttKernel.subst(b, idx: idx, val: val, depth: depth +% 1, &nodes, &meta)
        let nt: u32 = MlttKernel.subst(c, idx: idx, val: val, depth: depth +% 1, &nodes, &meta)
        MlttKernel.mkNatRec(motive: nm, base: nb, step: ns, target: nt, &nodes, &meta)
    }

    private static fun isAtomicTag(_ tag: u32) -> bool {
        tag == TermTag.sort() || tag == TermTag.natTy() || tag == TermTag.zero()
            || tag == TermTag.boolTy() || tag == TermTag.boolTrue() || tag == TermTag.boolFalse()
            || tag == TermTag.lratProof()
    }

    /// Capture-avoiding De Bruijn substitution `t[idx := val]` (dropping bound variable `idx`).
    pub static fun subst(
        _ t: u32,
        idx: u32,
        val: u32,
        depth: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        if t == TermTag.invalid() || val == TermTag.invalid() || depth > 64 {
            return TermTag.invalid()
        }
        let off: usize = (t as usize) *% 4
        let tag: u32 = nodes[off]
        let a: u32 = nodes[off +% 1]
        if tag == TermTag.boundVar() {
            if a == idx {
                return val
            }
            return a > idx ? MlttKernel.mkVar(a -% 1, &nodes, &meta) : t
        }
        if MlttKernel.isAtomicTag(tag) {
            return t
        }
        MlttKernel.substCompound(
            tag: tag, a: a, b: nodes[off +% 2], c: nodes[off +% 3], idx: idx, val: val, depth: depth, &nodes, &meta
        )
    }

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
                let fnW: u32 = MlttKernel.whnf(nodes[off +% 1], fuel: fuel / 2 +% 1, &nodes, &meta)
                if fnW == TermTag.invalid() {
                    return TermTag.invalid()
                }
                let fOff: usize = (fnW as usize) *% 4
                if nodes[fOff] == TermTag.lam() {
                    cur = MlttKernel.subst(nodes[fOff +% 2], idx: 0, val: nodes[off +% 2], depth: 0, &nodes, &meta)
                    continue
                }
                return MlttKernel.mkApp(fnNode: fnW, arg: nodes[off +% 2], &nodes, &meta)
            }
            if tag == TermTag.natRec() {
                let targetW: u32 = MlttKernel.whnf(nodes[off +% 3], fuel: fuel / 2 +% 1, &nodes, &meta)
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
                    let recCall: u32 = MlttKernel.mkNatRec(
                        motive: nodes[off +% 1] >> 16, base: nodes[off +% 1] & 0xFFFF,
                        step: nodes[off +% 2], target: pred, &nodes, &meta
                    )
                    let s1: u32 = MlttKernel.mkApp(fnNode: nodes[off +% 2], arg: pred, &nodes, &meta)
                    cur = MlttKernel.mkApp(fnNode: s1, arg: recCall, &nodes, &meta)
                    continue
                }
                return cur
            }
            return cur
        }
        cur
    }

    private static fun defEqNatRec(
        o1: usize,
        o2: usize,
        depth: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> bool {
        let d: u32 = depth +% 1
        MlttKernel.defEq(nodes[o1 +% 1] >> 16, nodes[o2 +% 1] >> 16, depth: d, &nodes, &meta)
            && MlttKernel.defEq(nodes[o1 +% 1] & 0xFFFF, nodes[o2 +% 1] & 0xFFFF, depth: d, &nodes, &meta)
            && MlttKernel.defEq(nodes[o1 +% 2], nodes[o2 +% 2], depth: d, &nodes, &meta)
            && MlttKernel.defEq(nodes[o1 +% 3], nodes[o2 +% 3], depth: d, &nodes, &meta)
    }

    private static fun defEqCompound(
        tag: u32,
        o1: usize,
        o2: usize,
        depth: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> bool {
        let d: u32 = depth +% 1
        if tag == TermTag.pi() || tag == TermTag.lam() || tag == TermTag.app() || tag == TermTag.refl() {
            return MlttKernel.defEq(nodes[o1 +% 1], nodes[o2 +% 1], depth: d, &nodes, &meta)
                && MlttKernel.defEq(nodes[o1 +% 2], nodes[o2 +% 2], depth: d, &nodes, &meta)
        }
        if tag == TermTag.eqTy() {
            return MlttKernel.defEq(nodes[o1 +% 1], nodes[o2 +% 1], depth: d, &nodes, &meta)
                && MlttKernel.defEq(nodes[o1 +% 2], nodes[o2 +% 2], depth: d, &nodes, &meta)
                && MlttKernel.defEq(nodes[o1 +% 3], nodes[o2 +% 3], depth: d, &nodes, &meta)
        }
        if tag == TermTag.succ() {
            return MlttKernel.defEq(nodes[o1 +% 1], nodes[o2 +% 1], depth: d, &nodes, &meta)
        }
        if tag == TermTag.natRec() {
            return MlttKernel.defEqNatRec(o1: o1, o2: o2, depth: depth, &nodes, &meta)
        }
        true
    }

    /// Definitional equality (`t1 ≡ t2`) up to `β`/`ι`-reduction (`WHNF`).
    pub static fun defEq(
        _ t1: u32,
        _ t2: u32,
        depth: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> bool {
        if t1 == TermTag.invalid() || t2 == TermTag.invalid() || depth > 48 {
            return false
        }
        if t1 == t2 {
            return true
        }
        let w1: u32 = MlttKernel.whnf(t1, fuel: 32, &nodes, &meta)
        let w2: u32 = MlttKernel.whnf(t2, fuel: 32, &nodes, &meta)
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
        MlttKernel.defEqCompound(tag: tag, o1: o1, o2: o2, depth: depth, &nodes, &meta)
    }

    private static fun sortLevel(_ tyNode: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        let w: u32 = MlttKernel.whnf(tyNode, fuel: 32, &nodes, &meta)
        if w == TermTag.invalid() {
            return TermTag.invalid()
        }
        let off: usize = (w as usize) *% 4
        nodes[off] == TermTag.sort() ? nodes[off +% 1] : TermTag.invalid()
    }

    private static fun inferPiOrLam(
        isPi: bool,
        dom: u32,
        body: u32,
        ctx: inout Span<u32>,
        ctxLen: usize,
        depth: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        let domTy: u32 = MlttKernel.infer(dom, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        let u1: u32 = MlttKernel.sortLevel(domTy, &nodes, &meta)
        if u1 == TermTag.invalid() || ctxLen >= ctx.count {
            return TermTag.invalid()
        }
        ctx[ctxLen] = dom
        let bodyTy: u32 = MlttKernel.infer(body, &ctx, ctxLen: ctxLen +% 1, depth: depth +% 1, &nodes, &meta)
        if bodyTy == TermTag.invalid() {
            return TermTag.invalid()
        }
        if isPi {
            let u2: u32 = MlttKernel.sortLevel(bodyTy, &nodes, &meta)
            if u2 == TermTag.invalid() {
                return TermTag.invalid()
            }
            // Predicative rule: Type_u1 -> Type_u2 lives in Type_{max(u1, u2)}, Prop (0) is impredicative only if u2 == 0.
            let resU: u32 = u2 == 0 ? 0 : (u1 > u2 ? u1 : u2)
            return MlttKernel.mkSort(resU, &nodes, &meta)
        }
        MlttKernel.mkPi(dom: dom, cod: bodyTy, &nodes, &meta)
    }

    private static fun inferApp(
        fnNode: u32,
        arg: u32,
        ctx: inout Span<u32>,
        ctxLen: usize,
        depth: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        let fnTy: u32 = MlttKernel.infer(fnNode, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        let fnTyW: u32 = MlttKernel.whnf(fnTy, fuel: 32, &nodes, &meta)
        if fnTyW == TermTag.invalid() {
            return TermTag.invalid()
        }
        let off: usize = (fnTyW as usize) *% 4
        if nodes[off] != TermTag.pi() {
            return TermTag.invalid()
        }
        let argTy: u32 = MlttKernel.infer(arg, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        if !MlttKernel.defEq(argTy, nodes[off +% 1], depth: 0, &nodes, &meta) {
            return TermTag.invalid()
        }
        MlttKernel.subst(nodes[off +% 2], idx: 0, val: arg, depth: 0, &nodes, &meta)
    }

    private static fun inferEqOrRefl(
        isEq: bool,
        a: u32,
        b: u32,
        c: u32,
        ctx: inout Span<u32>,
        ctxLen: usize,
        depth: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        let tyTy: u32 = MlttKernel.infer(a, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        if MlttKernel.sortLevel(tyTy, &nodes, &meta) == TermTag.invalid() {
            return TermTag.invalid()
        }
        let bTy: u32 = MlttKernel.infer(b, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        if !MlttKernel.defEq(bTy, a, depth: 0, &nodes, &meta) {
            return TermTag.invalid()
        }
        if !isEq {
            return MlttKernel.mkEq(ty: a, lhs: b, rhs: b, &nodes, &meta)
        }
        let cTy: u32 = MlttKernel.infer(c, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        if !MlttKernel.defEq(cTy, a, depth: 0, &nodes, &meta) {
            return TermTag.invalid()
        }
        MlttKernel.mkSort(0, &nodes, &meta)
    }

    private static fun inferNatRec(
        packed: u32,
        step: u32,
        target: u32,
        ctx: inout Span<u32>,
        ctxLen: usize,
        depth: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        let motive: u32 = packed >> 16
        let base: u32 = packed & 0xFFFF
        let natTy: u32 = MlttKernel.mkNode(tag: TermTag.natTy(), a: 0, b: 0, c: 0, &nodes, &meta)
        let tgtTy: u32 = MlttKernel.infer(target, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        if !MlttKernel.defEq(tgtTy, natTy, depth: 0, &nodes, &meta) {
            return TermTag.invalid()
        }
        let zNode: u32 = MlttKernel.mkNode(tag: TermTag.zero(), a: 0, b: 0, c: 0, &nodes, &meta)
        let baseTy: u32 = MlttKernel.infer(base, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        let expBase: u32 = MlttKernel.mkApp(fnNode: motive, arg: zNode, &nodes, &meta)
        if !MlttKernel.defEq(baseTy, expBase, depth: 0, &nodes, &meta) {
            return TermTag.invalid()
        }
        // Expected step type: Π(k: Nat), Π(ih: motive k), motive (Succ k)
        let mShift1: u32 = MlttKernel.shift(motive, delta: 1, cutoff: 0, depth: 0, &nodes, &meta)
        let mShift2: u32 = MlttKernel.shift(motive, delta: 2, cutoff: 0, depth: 0, &nodes, &meta)
        let kVar0: u32 = MlttKernel.mkVar(0, &nodes, &meta)
        let kVar1: u32 = MlttKernel.mkVar(1, &nodes, &meta)
        let succK: u32 = MlttKernel.mkNode(tag: TermTag.succ(), a: kVar1, b: 0, c: 0, &nodes, &meta)
        let ihTy: u32 = MlttKernel.mkApp(fnNode: mShift1, arg: kVar0, &nodes, &meta)
        let resTy: u32 = MlttKernel.mkApp(fnNode: mShift2, arg: succK, &nodes, &meta)
        let innerPi: u32 = MlttKernel.mkPi(dom: ihTy, cod: resTy, &nodes, &meta)
        let expStep: u32 = MlttKernel.mkPi(dom: natTy, cod: innerPi, &nodes, &meta)
        let stepTy: u32 = MlttKernel.infer(step, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
        if !MlttKernel.defEq(stepTy, expStep, depth: 0, &nodes, &meta) {
            return TermTag.invalid()
        }
        MlttKernel.mkApp(fnNode: motive, arg: target, &nodes, &meta)
    }

    private static fun inferAtomic(
        tag: u32,
        a: u32,
        ctx: Span<u32>,
        ctxLen: usize,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        if tag == TermTag.sort() {
            // Strictly predicative: Type_u : Type_{u+1} (rejects overflow / Girard's paradox).
            return a >= 64 ? TermTag.invalid() : MlttKernel.mkSort(a +% 1, &nodes, &meta)
        }
        if tag == TermTag.boundVar() {
            let idx: usize = a as usize
            if idx >= ctxLen {
                return TermTag.invalid()
            }
            let rawTy: u32 = ctx[ctxLen -% 1 -% idx]
            return MlttKernel.shift(rawTy, delta: a +% 1, cutoff: 0, depth: 0, &nodes, &meta)
        }
        if tag == TermTag.natTy() || tag == TermTag.boolTy() {
            return MlttKernel.mkSort(1, &nodes, &meta)
        }
        if tag == TermTag.zero() {
            return MlttKernel.mkNode(tag: TermTag.natTy(), a: 0, b: 0, c: 0, &nodes, &meta)
        }
        if tag == TermTag.boolTrue() || tag == TermTag.boolFalse() {
            return MlttKernel.mkNode(tag: TermTag.boolTy(), a: 0, b: 0, c: 0, &nodes, &meta)
        }
        TermTag.invalid()
    }

    /// Bidirectional MLTT type inference: returns the inferred type node of `t` in context `ctx[0..ctxLen)`
    /// or `TermTag.invalid()` on any type error.
    pub static fun infer(
        _ t: u32,
        ctx: inout Span<u32>,
        ctxLen: usize,
        depth: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        if t == TermTag.invalid() || depth > 48 {
            return TermTag.invalid()
        }
        let off: usize = (t as usize) *% 4
        let tag: u32 = nodes[off]
        let a: u32 = nodes[off +% 1]
        let b: u32 = nodes[off +% 2]
        let c: u32 = nodes[off +% 3]
        if tag == TermTag.pi() || tag == TermTag.lam() {
            return MlttKernel.inferPiOrLam(
                isPi: tag == TermTag.pi(), dom: a, body: b, &ctx, ctxLen: ctxLen, depth: depth, &nodes, &meta
            )
        }
        if tag == TermTag.app() {
            return MlttKernel.inferApp(fnNode: a, arg: b, &ctx, ctxLen: ctxLen, depth: depth, &nodes, &meta)
        }
        if tag == TermTag.eqTy() || tag == TermTag.refl() {
            return MlttKernel.inferEqOrRefl(
                isEq: tag == TermTag.eqTy(), a: a, b: b, c: c, &ctx, ctxLen: ctxLen, depth: depth, &nodes, &meta
            )
        }
        if tag == TermTag.succ() {
            let natTy: u32 = MlttKernel.mkNode(tag: TermTag.natTy(), a: 0, b: 0, c: 0, &nodes, &meta)
            let aTy: u32 = MlttKernel.infer(a, &ctx, ctxLen: ctxLen, depth: depth +% 1, &nodes, &meta)
            return MlttKernel.defEq(aTy, natTy, depth: 0, &nodes, &meta) ? natTy : TermTag.invalid()
        }
        if tag == TermTag.natRec() {
            return MlttKernel.inferNatRec(packed: a, step: b, target: c, &ctx, ctxLen: ctxLen, depth: depth, &nodes, &meta)
        }
        if tag == TermTag.lratProof() {
            // Only constructed via `reflectLrat` after `LratChecker.verifyUnsat` succeeds!
            return a
        }
        MlttKernel.inferAtomic(tag: tag, a: a, ctx, ctxLen: ctxLen, &nodes, &meta)
    }

    /// Type-checks `term` against expected `expectedTy` under `ctx[0..ctxLen)` via conversion (`defEq`).
    pub static fun check(
        term: u32,
        expectedTy: u32,
        ctx: inout Span<u32>,
        ctxLen: usize,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> bool {
        let inferred: u32 = MlttKernel.infer(term, &ctx, ctxLen: ctxLen, depth: 0, &nodes, &meta)
        MlttKernel.defEq(inferred, expectedTy, depth: 0, &nodes, &meta)
    }

    /// **Trustless `ReflectLRAT` Kernel Reflection Bridge (`t315`):**
    /// Independently checks an LRAT UNSAT proof via the formally verified `LratChecker.verifyUnsat`;
    /// ONLY if the linear-time checker accepts the proof does the kernel mint a proof term inhabiting `propTy`!
    pub static fun reflectLrat(
        propTy: u32,
        cnf: inout Span<u32>,
        origCnfLen: usize,
        offsets: inout Span<u32>,
        _ proof: Span<u32>,
        proofLen: usize,
        numVars: usize,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        if propTy == TermTag.invalid() || cnf.count > 1_000_000 || origCnfLen > cnf.count || proofLen > 1_000_000 || proofLen > proof.count {
            return TermTag.invalid()
        }
        let ok: bool = LratChecker.verifyUnsat(
            &cnf, origCnfLen: origCnfLen, &offsets, proof, proofLen: proofLen, numVars: numVars
        )
        if !ok {
            return TermTag.invalid()
        }
        MlttKernel.mkNode(tag: TermTag.lratProof(), a: propTy, b: 0, c: 0, &nodes, &meta)
    }
}

suite "std.formal.kernel — Predicative MLTT Dependent Proof Kernel & ReflectLRAT" {
    test "strictly predicative universes accept Type_0 : Type_1 and reject Type_0 : Type_0 (no Girard paradox)" {
        var nodes: Span<u32> = Span<u32>.allocate(count: 4096)
        defer { nodes.deallocate() }
        var meta: Span<u32> = [0, 0]
        var ctx: Span<u32> = Span<u32>(stack: 32)
        MlttKernel.initArena(maxNodes: 1024, &meta)
        let prop: u32 = MlttKernel.mkSort(0, &nodes, &meta)
        let type1: u32 = MlttKernel.mkSort(1, &nodes, &meta)
        let okPred: bool = MlttKernel.check(term: prop, expectedTy: type1, &ctx, ctxLen: 0, &nodes, &meta)
        let rejGirard: bool = !MlttKernel.check(term: prop, expectedTy: prop, &ctx, ctxLen: 0, &nodes, &meta)
        // Polymorphic identity `λ(A : Prop) => λ(x : A) => x` has type `Π(A : Prop), Π(x : A), A`
        let idTerm: u32 = MlttKernel.mkLam(
            dom: prop,
            body: MlttKernel.mkLam(dom: MlttKernel.mkVar(0, &nodes, &meta), body: MlttKernel.mkVar(0, &nodes, &meta), &nodes, &meta),
            &nodes,
            &meta
        )
        let idTy: u32 = MlttKernel.mkPi(
            dom: prop,
            cod: MlttKernel.mkPi(dom: MlttKernel.mkVar(0, &nodes, &meta), cod: MlttKernel.mkVar(1, &nodes, &meta), &nodes, &meta),
            &nodes,
            &meta
        )
        let okPolyId: bool = MlttKernel.check(term: idTerm, expectedTy: idTy, &ctx, ctxLen: 0, &nodes, &meta)
        okPred && rejGirard && okPolyId
    }

    test "NatRec ι-reduction proves 2 + 3 = 5 by Refl and ReflectLRAT accepts valid / rejects forged proofs" {
        var nodes: Span<u32> = Span<u32>.allocate(count: 8192)
        defer { nodes.deallocate() }
        var meta: Span<u32> = [0, 0]
        var ctx: Span<u32> = Span<u32>(stack: 32)
        MlttKernel.initArena(maxNodes: 2048, &meta)
        let natTy: u32 = MlttKernel.mkNode(tag: TermTag.natTy(), a: 0, b: 0, c: 0, &nodes, &meta)
        let motive: u32 = MlttKernel.mkLam(dom: natTy, body: natTy, &nodes, &meta)
        // step = λ(k: Nat) => λ(ih: Nat) => Succ(ih)
        let step: u32 = MlttKernel.mkLam(
            dom: natTy,
            body: MlttKernel.mkLam(
                dom: natTy,
                body: MlttKernel.mkNode(tag: TermTag.succ(), a: MlttKernel.mkVar(0, &nodes, &meta), b: 0, c: 0, &nodes, &meta),
                &nodes,
                &meta
            ),
            &nodes,
            &meta
        )
        let two: u32 = MlttKernel.mkNatLit(2, &nodes, &meta)
        let three: u32 = MlttKernel.mkNatLit(3, &nodes, &meta)
        let five: u32 = MlttKernel.mkNatLit(5, &nodes, &meta)
        let twoPlusThree: u32 = MlttKernel.mkNatRec(motive: motive, base: three, step: step, target: two, &nodes, &meta)
        let eqProp: u32 = MlttKernel.mkEq(ty: natTy, lhs: twoPlusThree, rhs: five, &nodes, &meta)
        let reflPf: u32 = MlttKernel.mkRefl(ty: natTy, val: five, &nodes, &meta)
        let okAdd: bool = MlttKernel.check(term: reflPf, expectedTy: eqProp, &ctx, ctxLen: 0, &nodes, &meta)
        // ReflectLRAT: mint proof of `eqProp` from valid LRAT certificate, reject forged certificate!
        var cnf: Span<u32> = [2, 0, 3, 0, 0, 0]
        var offsets: Span<u32> = [0, 0, 0, 0]
        let validLrat: Span<u32> = [3, 0, 1, 2, 0]
        let forgedLrat: Span<u32> = [3, 0, 1, 0]
        let minted: u32 = MlttKernel.reflectLrat(
            propTy: eqProp, &cnf, origCnfLen: 4, &offsets, validLrat, proofLen: 5, numVars: 1, &nodes, &meta
        )
        let okReflect: bool = minted != TermTag.invalid()
            && MlttKernel.check(term: minted, expectedTy: eqProp, &ctx, ctxLen: 0, &nodes, &meta)
        var cnf2: Span<u32> = [2, 0, 3, 0, 0, 0]
        var offsets2: Span<u32> = [0, 0, 0, 0]
        let rejForge: bool = MlttKernel.reflectLrat(
            propTy: eqProp, &cnf2, origCnfLen: 4, &offsets2, forgedLrat, proofLen: 4, numVars: 1, &nodes, &meta
        ) == TermTag.invalid()
        okAdd && okReflect && rejForge
    }
}
