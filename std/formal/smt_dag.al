/// Pure-`al` hash-consed SMT-LIB2 term DAG & symbol table (`std/formal/smt_dag.al`).
///
/// ```al
/// var nodes = Span<u32>(stack: 256)
/// var st: Span<u32> = [0, 0, 0, 0, 0, 0, 0, 0]
/// let c1: u32 = SmtDag.addBvConst64(&nodes, &st, width: 8, val: 5)
/// let c2: u32 = SmtDag.addBvConst64(&nodes, &st, width: 8, val: 7)
/// expect(SmtDag.foldNaryOp(op: 17, [c1, c2], argc: 2, &nodes, &st) == 2)
/// ```
proven mod al.std.formal.smt_dag

use al.std.formal.smt_lexer

/// Structural hash-consing DAG, canonical commutative ordering, and symbol table for [[SmtParser]].
pub struct SmtDag: Sendable {
    private static fun isCommutativeKind(_ k: u32) -> bool {
        k == 5 || k == 6 || k == 7 || k == 9 || k == 10 || k == 14 || k == 15 || k == 16 || k == 17 || k == 19
    }

    private static fun findExistingNode(
        _ nodes: Span<u32>,
        count: usize,
        kind: u32,
        sort: u32,
        a: u32,
        b: u32,
        c: u32,
        d: u32
    ) -> u32 {
        let scanStart: usize = count > 1024 ? (count -% 1024) : 0
        for i in scanStart..count {
            let base: usize = i *% 6
            if nodes[base] == kind && nodes[base +% 1] == sort && nodes[base +% 2] == a
                && nodes[base +% 3] == b && nodes[base +% 4] == c && nodes[base +% 5] == d
            {
                return i as u32
            }
        }
        0xFFFF_FFFF
    }

    /// Canonicalizes `bvugt`/`bvuge`/`bvsgt`/`bvsge` -> `bvult`/`bvule`/`bvslt`/`bvsle` with swapped operands,
    /// AND rewrites `bvule(a, b)` -> `not(bvult(b, a))`, `bvsle(a, b)` -> `not(bvslt(b, a))` so equivalent
    /// inequalities share the exact same SAT literal via hash-consing.
    private static fun canonicalizeOrder(
        nodes: inout Span<u32>,
        st: inout Span<u32>,
        kind: u32,
        a: u32,
        b: u32
    ) -> u32 {
        if kind == 28 || kind == 32 {
            // bvule(a, b) == !bvult(b, a); bvsle(a, b) == !bvslt(b, a)
            let inner: u32 = SmtDag.addNode(&nodes, &st, kind: kind -% 1, sort: 0, a: b, b: a, c: 0, d: 0)
            return SmtDag.addNode(&nodes, &st, kind: 4, sort: 0, a: inner, b: 0, c: 0, d: 0)
        }
        if kind == 29 || kind == 33 {
            // bvugt(a, b) == bvult(b, a); bvsgt(a, b) == bvslt(b, a)
            return SmtDag.addNode(&nodes, &st, kind: kind -% 2, sort: 0, a: b, b: a, c: 0, d: 0)
        }
        // bvuge(a, b) == !bvult(a, b); bvsge(a, b) == !bvslt(a, b)
        let inner: u32 = SmtDag.addNode(&nodes, &st, kind: kind -% 3, sort: 0, a: a, b: b, c: 0, d: 0)
        SmtDag.addNode(&nodes, &st, kind: 4, sort: 0, a: inner, b: 0, c: 0, d: 0)
    }

    /// Allocates (or structurally hash-conses) one 6-word node in `nodes`, returning its DAG ID (`0xFFFF_FFFF` on overflow).
    pub static fun addNode(
        nodes: inout Span<u32>,
        st: inout Span<u32>,
        kind: u32,
        sort: u32,
        a: u32,
        b: u32,
        c: u32,
        d: u32
    ) -> u32 {
        if kind == 28 || kind == 29 || kind == 30 || kind == 32 || kind == 33 || kind == 34 {
            return SmtDag.canonicalizeOrder(&nodes, &st, kind: kind, a: a, b: b)
        }
        var na: u32 = a
        var nb: u32 = b
        if SmtDag.isCommutativeKind(kind) && na > nb {
            na = b
            nb = a
        }
        let id = st[0] as usize
        let existing: u32 = SmtDag.findExistingNode(nodes, count: id, kind: kind, sort: sort, a: na, b: nb, c: c, d: d)
        if existing != 0xFFFF_FFFF {
            return existing
        }
        let base: usize = id *% 6
        if base +% 6 > nodes.count {
            st[4] = 1
            return 0xFFFF_FFFF
        }
        nodes[base] = kind
        nodes[base +% 1] = sort
        nodes[base +% 2] = na
        nodes[base +% 3] = nb
        nodes[base +% 4] = c
        nodes[base +% 5] = d
        st[0] = (id +% 1) as u32
        id as u32
    }

    private static fun addBvConst64(
        nodes: inout Span<u32>,
        st: inout Span<u32>,
        width: u32,
        val: u64
    ) -> u32 {
        let lo = (val & 0xFFFF_FFFF) as u32
        let hi = ((val >> 32) & 0xFFFF_FFFF) as u32
        SmtDag.addNode(&nodes, &st, kind: 2, sort: width, a: lo, b: hi, c: 0, d: 0)
    }

    /// Public fun `addSymbol`.
    pub static fun addSymbol(
        syms: inout Span<u32>,
        st: inout Span<u32>,
        off: usize,
        len: usize,
        sort: u32,
        flags: u32
    ) -> u32 {
        let id = st[1] as usize
        let base: usize = id *% 4
        if base +% 4 > syms.count {
            st[4] = 1
            return 0xFFFF_FFFF
        }
        syms[base] = off as u32
        syms[base +% 1] = len as u32
        syms[base +% 2] = sort
        syms[base +% 3] = flags
        st[1] = (id +% 1) as u32
        id as u32
    }

    /// Public fun `lookupSymbol`.
    pub static fun lookupSymbol(
        _ src: Span<u8>,
        _ syms: Span<u32>,
        symCount: usize,
        off: usize,
        len: usize
    ) -> u32 {
        var i: usize = symCount
        for _s in 0..8192 {
            if i == 0 {
                break
            }
            i -%= 1
            let base: usize = i *% 4
            if base +% 4 <= syms.count && (syms[base +% 1] as usize) == len {
                let sOff = syms[base] as usize
                var same = true
                for k in 0..len {
                    if sOff +% k >= src.count || off +% k >= src.count || src[sOff +% k] != src[off +% k] {
                        same = false
                        break
                    }
                }
                if same {
                    return i as u32
                }
            }
        }
        0xFFFF_FFFF
    }

    /// Parses a sort: `Bool` -> `0`, `(_ BitVec W)` -> `W`, `(Array (_ BitVec I) (_ BitVec E))` -> `(1<<16)|(I<<8)|E`.

    private static fun nodeSort(_ nodes: Span<u32>, _ id: u32) -> u32 {
        let idx: usize = (id as usize) *% 6 +% 1
        idx < nodes.count ? nodes[idx] : 0
    }

    private static fun resultSortOf(op: u32, _ nodes: Span<u32>, a: u32, b: u32) -> u32 {
        if op <= 10 || (op >= 27 && op <= 34) {
            return 0
        }
        if op == 11 {
            return SmtDag.nodeSort(nodes, b)
        }
        if op == 35 {
            return SmtDag.nodeSort(nodes, a) +% SmtDag.nodeSort(nodes, b)
        }
        if op == 39 {
            return SmtDag.nodeSort(nodes, a) & 0xFF
        }
        SmtDag.nodeSort(nodes, a)
    }

    private static fun parseBitLiteral(
        _ src: Span<u8>,
        off: usize,
        len: usize,
        nodes: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        if len >= 2 && src[off] == '#' {
            if src[off +% 1] == 'b' {
                let bits: usize = len -% 2
                if bits <= 64 {
                    let v: u64 = SmtLexer.parseBinU64(src, off: off +% 2, len: bits)
                    return SmtDag.addBvConst64(&nodes, &st, width: bits as u32, val: v)
                }
                let hiBits: usize = bits -% 64
                let hiN: u32 = SmtDag.addBvConst64(&nodes, &st, width: hiBits as u32, val: SmtLexer.parseBinU64(src, off: off +% 2, len: hiBits))
                let loN: u32 = SmtDag.addBvConst64(&nodes, &st, width: 64, val: SmtLexer.parseBinU64(src, off: off +% 2 +% hiBits, len: 64))
                return SmtDag.addNode(&nodes, &st, kind: 35, sort: bits as u32, a: hiN, b: loN, c: 0, d: 0)
            }
            if src[off +% 1] == 'x' {
                let nibs: usize = len -% 2
                let bits: usize = nibs *% 4
                if bits <= 64 {
                    let v: u64 = SmtLexer.parseHexU64(src, off: off +% 2, len: nibs)
                    return SmtDag.addBvConst64(&nodes, &st, width: bits as u32, val: v)
                }
                let hiNibs: usize = nibs -% 16
                let hiN: u32 = SmtDag.addBvConst64(&nodes, &st, width: (hiNibs *% 4) as u32, val: SmtLexer.parseHexU64(src, off: off +% 2, len: hiNibs))
                let loN: u32 = SmtDag.addBvConst64(&nodes, &st, width: 64, val: SmtLexer.parseHexU64(src, off: off +% 2 +% hiNibs, len: 16))
                return SmtDag.addNode(&nodes, &st, kind: 35, sort: bits as u32, a: hiN, b: loN, c: 0, d: 0)
            }
        }
        0xFFFF_FFFF
    }

    /// Public fun `parseAtomExpr`.
    pub static fun parseAtomExpr(
        _ src: Span<u8>,
        off: usize,
        len: usize,
        _ syms: Span<u32>,
        _ symVal: Span<u32>,
        nodes: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        if SmtLexer.sliceEq(src, off: off, len: len, "true") {
            return SmtDag.addNode(&nodes, &st, kind: 1, sort: 0, a: 1, b: 0, c: 0, d: 0)
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "false") {
            return SmtDag.addNode(&nodes, &st, kind: 1, sort: 0, a: 0, b: 0, c: 0, d: 0)
        }
        let litNode: u32 = SmtDag.parseBitLiteral(src, off: off, len: len, &nodes, &st)
        if litNode != 0xFFFF_FFFF {
            return litNode
        }
        let sid: u32 = SmtDag.lookupSymbol(src, syms, symCount: st[1] as usize, off: off, len: len)
        if sid == 0xFFFF_FFFF {
            st[4] = 1
            return 0xFFFF_FFFF
        }
        let base: usize = (sid as usize) *% 4
        if syms[base +% 3] == 1 {
            return symVal[sid as usize]
        }
        SmtDag.addNode(&nodes, &st, kind: 3, sort: syms[base +% 2], a: sid, b: 0, c: 0, d: 0)
    }

    /// Public fun `parseBvIndexedConst`.
    pub static fun parseBvIndexedConst(
        _ src: Span<u8>,
        srcLen: usize,
        p: inout Span<usize>,
        nodes: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        var tok: Span<usize> = [0, 0]
        let _bvk: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        let bvOff: usize = tok[0]
        let bvLen: usize = tok[1]
        let _wk: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        let w = SmtLexer.parseDecU64(src, off: tok[0], len: tok[1]) as u32
        let _rp: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        if bvLen < 3 || src[bvOff] != 98 || src[bvOff +% 1] != 118 {
            st[4] = 1
            return 0xFFFF_FFFF
        }
        if w <= 64 {
            let val: u64 = SmtLexer.parseDecU64(src, off: bvOff +% 2, len: bvLen -% 2)
            return SmtDag.addBvConst64(&nodes, &st, width: w, val: val)
        }
        var hl: Span<u64> = [0, 0]
        SmtLexer.parseDecU128(src, off: bvOff +% 2, len: bvLen -% 2, &hl)
        let loN: u32 = SmtDag.addBvConst64(&nodes, &st, width: 64, val: hl[1])
        if w <= 128 {
            let hiN: u32 = SmtDag.addBvConst64(&nodes, &st, width: w -% 64, val: hl[0])
            return SmtDag.addNode(&nodes, &st, kind: 35, sort: w, a: hiN, b: loN, c: 0, d: 0)
        }
        let midN: u32 = SmtDag.addBvConst64(&nodes, &st, width: 64, val: hl[0])
        let lo128: u32 = SmtDag.addNode(&nodes, &st, kind: 35, sort: 128, a: midN, b: loN, c: 0, d: 0)
        let topN: u32 = SmtDag.addBvConst64(&nodes, &st, width: w -% 128, val: 0)
        SmtDag.addNode(&nodes, &st, kind: 35, sort: w, a: topN, b: lo128, c: 0, d: 0)
    }

    /// Public fun `foldNaryOp`.
    pub static fun foldNaryOp(
        op: u32,
        _ argIds: Span<u32>,
        argc: usize,
        nodes: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        if argc == 0 {
            return SmtDag.addNode(&nodes, &st, kind: 1, sort: 0, a: op == 5 ? 1 : 0, b: 0, c: 0, d: 0)
        }
        if argc == 1 {
            if op != 4 && op != 12 && op != 13 {
                return argIds[0]
            }
            let s: u32 = SmtDag.resultSortOf(op: op, nodes, a: argIds[0], b: 0)
            return SmtDag.addNode(&nodes, &st, kind: op, sort: s, a: argIds[0], b: 0, c: 0, d: 0)
        }
        if op == 11 || op == 40 {
            let s: u32 = SmtDag.resultSortOf(op: op, nodes, a: argIds[0], b: argIds[1])
            return SmtDag.addNode(&nodes, &st, kind: op, sort: s, a: argIds[0], b: argIds[1], c: argc >= 3 ? argIds[2] : 0, d: 0)
        }
        var acc: u32 = argIds[0]
        for i in 1..argc {
            let s: u32 = SmtDag.resultSortOf(op: op, nodes, a: acc, b: argIds[i])
            acc = SmtDag.addNode(&nodes, &st, kind: op, sort: s, a: acc, b: argIds[i], c: 0, d: 0)
            if acc == 0xFFFF_FFFF {
                return 0xFFFF_FFFF
            }
        }
        acc
    }

    /// Public fun `parseDeclareCmd`.
    pub static fun parseDeclareCmd(
        _ src: Span<u8>,
        srcLen: usize,
        isFun: bool,
        p: inout Span<usize>,
        syms: inout Span<u32>,
        st: inout Span<u32>
    ) -> bool {
        var tok: Span<usize> = [0, 0]
        let _nk: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        let nOff: usize = tok[0]
        let nLen: usize = tok[1]
        if isFun && !SmtLexer.skipSexpr(src, srcLen: srcLen, &p) {
            return false
        }
        let sort: u32 = SmtLexer.parseSort(src, srcLen: srcLen, &p)
        let _rp: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        if sort == 0xFFFF_FFFF {
            return false
        }
        let _s: u32 = SmtDag.addSymbol(&syms, &st, off: nOff, len: nLen, sort: sort, flags: isFun ? 2 : 0)
        st[4] == 0
    }
}

suite "SmtDag Node Allocation & N-ary Folding" {
    test "addBvConst64 and foldNaryOp construct typed bitvector DAG nodes cleanly" {
        var nodes = Span<u32>(stack: 256)
        var st: Span<u32> = [0, 0, 0, 0, 0, 0, 0, 0]
        let c1: u32 = SmtDag.addBvConst64(&nodes, &st, width: 8, val: 5)
        let c2: u32 = SmtDag.addBvConst64(&nodes, &st, width: 8, val: 7)
        let args: Span<u32> = [c1, c2]
        let sumN: u32 = SmtDag.foldNaryOp(op: 17, args, argc: 2, &nodes, &st)
        expect(st[4] == 0 && c1 == 0 && c2 == 1 && sumN == 2)
        expect(nodes[(sumN as usize) *% 6] == 17 && nodes[(sumN as usize) *% 6 +% 1] == 8)
    }
}
