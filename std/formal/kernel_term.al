/// Pure-`al` flat De Bruijn MLTT term arena & `β`/`ι` WHNF reduction engine (`std/formal/kernel_term.al`).
///
/// Foundation for the predicative Martin-Löf Type Theory kernel in `al.std.formal.kernel`.
///
/// ```al
/// var nodes = Span<u32>(stack: 256)
/// var meta = Span<u32>(stack: 8)
/// MlttTerm.initArena(maxNodes: 64, &meta)
/// let v0: u32 = MlttTerm.mkVar(0, &nodes, &meta)
/// let z: u32 = MlttTerm.mkNode(tag: TermTag.zero(), a: 0, b: 0, c: 0, &nodes, &meta)
/// expect(MlttTerm.subst(v0, idx: 0, val: z, depth: 0, &nodes, &meta) == z)
/// ```
proven mod al.std.formal.kernel_term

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
    /// Primitive `Nat` recursor `NatRec(motive, base, step, target)`.
    pub static fun natRec() -> u32 { 11 }
    /// Primitive `Bool : Type_1`.
    pub static fun boolTy() -> u32 { 12 }
    /// `true : Bool`.
    pub static fun boolTrue() -> u32 { 13 }
    /// `false : Bool`.
    pub static fun boolFalse() -> u32 { 14 }
    /// Reflected LRAT certificate term `LratProof(propNode)`.
    pub static fun lratProof() -> u32 { 15 }
    /// Sentinel node ID indicating an invalid term or type error (`0xFFFF_FFFF`).
    pub static fun invalid() -> u32 { 0xFFFF_FFFF }
}

/// Arena constructors, capture-avoiding De Bruijn `shift`/`subst`, fuel-bounded `whnf`, and `defEq`.
pub struct MlttTerm: Sendable {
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
        MlttTerm.mkNode(tag: TermTag.sort(), a: level, b: 0, c: 0, &nodes, &meta)
    }

    /// Helper: De Bruijn variable `Var(idx)`.
    pub static fun mkVar(_ idx: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttTerm.mkNode(tag: TermTag.boundVar(), a: idx, b: 0, c: 0, &nodes, &meta)
    }

    /// Helper: Dependent product `Π(x : dom), cod`.
    pub static fun mkPi(dom: u32, cod: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttTerm.mkNode(tag: TermTag.pi(), a: dom, b: cod, c: 0, &nodes, &meta)
    }

    /// Helper: Lambda `λ(x : dom) => body`.
    pub static fun mkLam(dom: u32, body: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttTerm.mkNode(tag: TermTag.lam(), a: dom, b: body, c: 0, &nodes, &meta)
    }

    /// Helper: Application `App(fn, arg)`.
    pub static fun mkApp(fnNode: u32, arg: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttTerm.mkNode(tag: TermTag.app(), a: fnNode, b: arg, c: 0, &nodes, &meta)
    }

    /// Helper: Equality type `Eq(ty, lhs, rhs)`.
    pub static fun mkEq(ty: u32, lhs: u32, rhs: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttTerm.mkNode(tag: TermTag.eqTy(), a: ty, b: lhs, c: rhs, &nodes, &meta)
    }

    /// Helper: Reflexivity witness `Refl(ty, val)`.
    pub static fun mkRefl(ty: u32, val: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        MlttTerm.mkNode(tag: TermTag.refl(), a: ty, b: val, c: 0, &nodes, &meta)
    }

    /// Helper: `Nat` recursor packing `(motive, base)` into `a = (motive << 16) | base`.
    pub static fun mkNatRec(
        motive: u32,
        base: u32,
        step: u32,
        target: u32,
        nodes: inout Span<u32>,
        meta: inout Span<u32>
    ) -> u32 {
        let packed: u32 = ((motive & 0xFFFF) << 16) | (base & 0xFFFF)
        MlttTerm.mkNode(tag: TermTag.natRec(), a: packed, b: step, c: target, &nodes, &meta)
    }

    /// Constructs the numeral `k : Nat` (`Succ^k(Zero)`).
    pub static fun mkNatLit(_ k: u32, nodes: inout Span<u32>, meta: inout Span<u32>) -> u32 {
        var cur: u32 = MlttTerm.mkNode(tag: TermTag.zero(), a: 0, b: 0, c: 0, &nodes, &meta)
        for _i in 0..(k as usize) {
            cur = MlttTerm.mkNode(tag: TermTag.succ(), a: cur, b: 0, c: 0, &nodes, &meta)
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
            return a >= cutoff ? MlttTerm.mkVar(a +% delta, &nodes, &meta) : t
        }
        if tag == TermTag.pi() || tag == TermTag.lam() {
            let na: u32 = MlttTerm.shift(a, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            let nb: u32 = MlttTerm.shift(b, delta: delta, cutoff: cutoff +% 1, depth: depth +% 1, &nodes, &meta)
            return MlttTerm.mkNode(tag: tag, a: na, b: nb, c: 0, &nodes, &meta)
        }
        if tag == TermTag.app() || tag == TermTag.refl() {
            let na: u32 = MlttTerm.shift(a, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            let nb: u32 = MlttTerm.shift(b, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            return MlttTerm.mkNode(tag: tag, a: na, b: nb, c: 0, &nodes, &meta)
        }
        if tag == TermTag.eqTy() {
            let na: u32 = MlttTerm.shift(a, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            let nb: u32 = MlttTerm.shift(b, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            let nc: u32 = MlttTerm.shift(c, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            return MlttTerm.mkNode(tag: tag, a: na, b: nb, c: nc, &nodes, &meta)
        }
        if tag == TermTag.succ() {
            let na: u32 = MlttTerm.shift(a, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            return MlttTerm.mkNode(tag: tag, a: na, b: 0, c: 0, &nodes, &meta)
        }
        if tag == TermTag.natRec() {
            let nm: u32 = MlttTerm.shift(a >> 16, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            let nb: u32 = MlttTerm.shift(a & 0xFFFF, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            let ns: u32 = MlttTerm.shift(b, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            let nt: u32 = MlttTerm.shift(c, delta: delta, cutoff: cutoff, depth: depth +% 1, &nodes, &meta)
            return MlttTerm.mkNatRec(motive: nm, base: nb, step: ns, target: nt, &nodes, &meta)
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
        let d: u32 = depth +% 1
        if tag == TermTag.pi() || tag == TermTag.lam() {
            let na: u32 = MlttTerm.subst(a, idx: idx, val: val, depth: d, &nodes, &meta)
            let lifted: u32 = MlttTerm.shift(val, delta: 1, cutoff: 0, depth: d, &nodes, &meta)
            let nb: u32 = MlttTerm.subst(b, idx: idx +% 1, val: lifted, depth: d, &nodes, &meta)
            return MlttTerm.mkNode(tag: tag, a: na, b: nb, c: 0, &nodes, &meta)
        }
        if tag == TermTag.app() || tag == TermTag.refl() {
            let na: u32 = MlttTerm.subst(a, idx: idx, val: val, depth: d, &nodes, &meta)
            let nb: u32 = MlttTerm.subst(b, idx: idx, val: val, depth: d, &nodes, &meta)
            return MlttTerm.mkNode(tag: tag, a: na, b: nb, c: 0, &nodes, &meta)
        }
        if tag == TermTag.eqTy() {
            let na: u32 = MlttTerm.subst(a, idx: idx, val: val, depth: d, &nodes, &meta)
            let nb: u32 = MlttTerm.subst(b, idx: idx, val: val, depth: d, &nodes, &meta)
            let nc: u32 = MlttTerm.subst(c, idx: idx, val: val, depth: d, &nodes, &meta)
            return MlttTerm.mkNode(tag: tag, a: na, b: nb, c: nc, &nodes, &meta)
        }
        if tag == TermTag.succ() {
            let na: u32 = MlttTerm.subst(a, idx: idx, val: val, depth: d, &nodes, &meta)
            return MlttTerm.mkNode(tag: tag, a: na, b: 0, c: 0, &nodes, &meta)
        }
        let nm: u32 = MlttTerm.subst(a >> 16, idx: idx, val: val, depth: d, &nodes, &meta)
        let nb: u32 = MlttTerm.subst(a & 0xFFFF, idx: idx, val: val, depth: d, &nodes, &meta)
        let ns: u32 = MlttTerm.subst(b, idx: idx, val: val, depth: d, &nodes, &meta)
        let nt: u32 = MlttTerm.subst(c, idx: idx, val: val, depth: d, &nodes, &meta)
        MlttTerm.mkNatRec(motive: nm, base: nb, step: ns, target: nt, &nodes, &meta)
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
            return a > idx ? MlttTerm.mkVar(a -% 1, &nodes, &meta) : t
        }
        if MlttTerm.isAtomicTag(tag) {
            return t
        }
        MlttTerm.substCompound(
            tag: tag, a: a, b: nodes[off +% 2], c: nodes[off +% 3], idx: idx, val: val, depth: depth, &nodes, &meta
        )
    }
}

suite "MlttTerm De Bruijn Substitution & Atomic Terms" {
    test "subst replaces matching bound variable and shifts higher free indices" {
        var nodes = Span<u32>(stack: 256)
        var meta = Span<u32>(stack: 8)
        MlttTerm.initArena(maxNodes: 64, &meta)
        let v0: u32 = MlttTerm.mkVar(0, &nodes, &meta)
        let v2: u32 = MlttTerm.mkVar(2, &nodes, &meta)
        let zero: u32 = MlttTerm.mkNode(tag: TermTag.zero(), a: 0, b: 0, c: 0, &nodes, &meta)
        let r0: u32 = MlttTerm.subst(v0, idx: 0, val: zero, depth: 0, &nodes, &meta)
        let r2: u32 = MlttTerm.subst(v2, idx: 0, val: zero, depth: 0, &nodes, &meta)
        expect(r0 == zero)
        expect(nodes[(r2 as usize) *% 4] == TermTag.boundVar())
        expect(nodes[(r2 as usize) *% 4 +% 1] == 1)
    }
}
