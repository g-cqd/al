// style:disable:file lint file_length -- multiline formatted pure-al SMT-LIB2 QF_ABV + EUF parser
/// Zero-dependency arena-backed SMT-LIB2 parser (`al.std.formal.smt_parser`).
///
/// Parses `QF_BV`, `QF_ABV` (`select`/`store`), and `EUF` (`declare-fun`) SMT-LIB2 scripts into a
/// compact 6-word-per-node DAG arena (`nodes`) suitable for direct bit-blasting by `SmtSolver`.
///
/// Node layout (`nodes[id * 6 + 0..5]`):
/// - `[0]`: `kind` (`1`=BoolConst, `2`=BvConst, `3`=Var, `4..11`=Bool/Eq/Ite, `12..38`=BV ops,
///          `39`=Select, `40`=Store, `41`=UfApp)
/// - `[1]`: `sort` (`0`=Bool, `1..128`=BitVec width, `(1<<16)|(idxW<<8)|elemW`=Array)
/// - `[2..5]`: operands / literal halves / extract `(hi, lo)` / `argStart, argCount`.
safe mod al.std.formal.smt_parser

/// Flat arena-based SMT-LIB2 parser for `QF_BV`, `QF_ABV`, and `EUF`.
pub struct SmtParser: Sendable {
    /// Parses a byte-slice equality test against a byte span literal.
    private static fun sliceEq(_ src: Span<u8>, off: usize, len: usize, _ bytes: Span<u8>) -> bool {
        if len != bytes.count || off +% len > src.count {
            return false
        }
        for i in 0..len {
            if src[off +% i] != bytes[i] {
                return false
            }
        }
        true
    }

    private static fun isSpace(_ b: u8) -> bool {
        b == 32 || b == 9 || b == 10 || b == 13
    }

    private static fun isAtomChar(_ b: u8) -> bool {
        !SmtParser.isSpace(b) && b != 40 && b != 41 && b != 59
    }

    /// Skips whitespace and `; ... \n` line comments.
    private static fun skipWs(_ src: Span<u8>, srcLen: usize, p: inout Span<usize>) {
        var pos: usize = p[0]
        for _w in 0..1_048_576 {
            if pos >= srcLen || pos >= src.count {
                break
            }
            let b: u8 = src[pos]
            if SmtParser.isSpace(b) {
                pos = pos +% 1
            } else if b == 59 {
                for _c in 0..65_536 {
                    if pos >= srcLen || pos >= src.count {
                        break
                    }
                    let cb: u8 = src[pos]
                    pos = pos +% 1
                    if cb == 10 {
                        break
                    }
                }
            } else {
                break
            }
        }
        p[0] = pos
    }

    private static fun scanQuotedAtom(_ src: Span<u8>, srcLen: usize, pos: usize) -> usize {
        var cur: usize = pos +% 1
        for _q in 0..4096 {
            if cur >= srcLen || cur >= src.count {
                break
            }
            if src[cur] == 124 {
                return cur +% 1
            }
            cur = cur +% 1
        }
        cur
    }

    private static fun scanPlainAtom(_ src: Span<u8>, srcLen: usize, pos: usize) -> usize {
        var cur: usize = pos
        for _a in 0..4096 {
            if cur >= srcLen || cur >= src.count || !SmtParser.isAtomChar(src[cur]) {
                break
            }
            cur = cur +% 1
        }
        cur
    }

    /// Reads the next SMT-LIB2 token span `(tokOff, tokLen)`. Returns `0`=EOF, `1`=`(`, `2`=`)`, `3`=atom.
    private static fun nextTok(
        _ src: Span<u8>,
        srcLen: usize,
        p: inout Span<usize>,
        tok: inout Span<usize>
    ) -> u32 {
        SmtParser.skipWs(src, srcLen: srcLen, &p)
        let pos: usize = p[0]
        if pos >= srcLen || pos >= src.count {
            tok[0] = pos
            tok[1] = 0
            return 0
        }
        let b: u8 = src[pos]
        if b == 40 || b == 41 {
            tok[0] = pos
            tok[1] = 1
            p[0] = pos +% 1
            return b == 40 ? 1 : 2
        }
        let end: usize = b == 124
        ? SmtParser.scanQuotedAtom(src, srcLen: srcLen, pos: pos)
        : SmtParser.scanPlainAtom(src, srcLen: srcLen, pos: pos)
        tok[0] = pos
        tok[1] = end -% pos
        p[0] = end
        3
    }

    private static fun peekKind(_ src: Span<u8>, srcLen: usize, _ p: Span<usize>) -> u32 {
        var tmpP: Span<usize> = [p[0]]
        var tmpT: Span<usize> = [0, 0]
        SmtParser.nextTok(src, srcLen: srcLen, &tmpP, &tmpT)
    }

    private static fun skipSexpr(_ src: Span<u8>, srcLen: usize, p: inout Span<usize>) -> bool {
        var tok: Span<usize> = [0, 0]
        let k: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        if k == 0 || k == 2 {
            return false
        }
        if k == 3 {
            return true
        }
        var depth: u32 = 1
        for _s in 0..1_048_576 {
            let nk: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
            if nk == 0 {
                return false
            }
            if nk == 1 {
                depth = depth +% 1
            } else if nk == 2 {
                depth = depth -% 1
                if depth == 0 {
                    return true
                }
            }
        }
        false
    }

    private static fun parseDecU64(_ src: Span<u8>, off: usize, len: usize) -> u64 {
        var v: u64 = 0
        for i in 0..len {
            if off +% i >= src.count {
                break
            }
            let b: u8 = src[off +% i]
            if b >= 48 && b <= 57 {
                v = v *% 10 +% ((b -% 48) as u64)
            }
        }
        v
    }

    private static fun hexNibble(_ b: u8) -> u64 {
        if b >= 48 && b <= 57 {
            return (b -% 48) as u64
        }
        if b >= 97 && b <= 102 {
            return (b -% 87) as u64
        }
        if b >= 65 && b <= 70 {
            return (b -% 55) as u64
        }
        0
    }

    private static fun parseHexU64(_ src: Span<u8>, off: usize, len: usize) -> u64 {
        var v: u64 = 0
        for i in 0..len {
            if off +% i >= src.count {
                break
            }
            v = (v << 4) | SmtParser.hexNibble(src[off +% i])
        }
        v
    }

    private static fun parseBinU64(_ src: Span<u8>, off: usize, len: usize) -> u64 {
        var v: u64 = 0
        for i in 0..len {
            if off +% i >= src.count {
                break
            }
            v = (v << 1) | (src[off +% i] == 49 ? 1 : 0)
        }
        v
    }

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
    /// inequalities share the exact same SAT literal via hash-consing!
    private static fun canonicalizeOrder(
        nodes: inout Span<u32>,
        st: inout Span<u32>,
        kind: u32,
        a: u32,
        b: u32
    ) -> u32 {
        if kind == 28 || kind == 32 {
            // bvule(a, b) == !bvult(b, a); bvsle(a, b) == !bvslt(b, a)
            let inner: u32 = SmtParser.addNode(&nodes, &st, kind: kind -% 1, sort: 0, a: b, b: a, c: 0, d: 0)
            return SmtParser.addNode(&nodes, &st, kind: 4, sort: 0, a: inner, b: 0, c: 0, d: 0)
        }
        if kind == 29 || kind == 33 {
            // bvugt(a, b) == bvult(b, a); bvsgt(a, b) == bvslt(b, a)
            return SmtParser.addNode(&nodes, &st, kind: kind -% 2, sort: 0, a: b, b: a, c: 0, d: 0)
        }
        // bvuge(a, b) == !bvult(a, b); bvsge(a, b) == !bvslt(a, b)
        let inner: u32 = SmtParser.addNode(&nodes, &st, kind: kind -% 3, sort: 0, a: a, b: b, c: 0, d: 0)
        SmtParser.addNode(&nodes, &st, kind: 4, sort: 0, a: inner, b: 0, c: 0, d: 0)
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
            return SmtParser.canonicalizeOrder(&nodes, &st, kind: kind, a: a, b: b)
        }
        var na: u32 = a
        var nb: u32 = b
        if SmtParser.isCommutativeKind(kind) && na > nb {
            na = b
            nb = a
        }
        let id: usize = st[0] as usize
        let existing: u32 = SmtParser.findExistingNode(nodes, count: id, kind: kind, sort: sort, a: na, b: nb, c: c, d: d)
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
        let lo: u32 = (val & 0xFFFF_FFFF) as u32
        let hi: u32 = ((val >> 32) & 0xFFFF_FFFF) as u32
        SmtParser.addNode(&nodes, &st, kind: 2, sort: width, a: lo, b: hi, c: 0, d: 0)
    }

    private static fun addSymbol(
        syms: inout Span<u32>,
        st: inout Span<u32>,
        off: usize,
        len: usize,
        sort: u32,
        flags: u32
    ) -> u32 {
        let id: usize = st[1] as usize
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

    private static fun lookupSymbol(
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
            i = i -% 1
            let base: usize = i *% 4
            if base +% 4 <= syms.count && (syms[base +% 1] as usize) == len {
                let sOff: usize = syms[base] as usize
                var same: bool = true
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
    private static fun parseSort(_ src: Span<u8>, srcLen: usize, p: inout Span<usize>) -> u32 {
        var tok: Span<usize> = [0, 0]
        let k: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        if k == 3 {
            if SmtParser.sliceEq(src, off: tok[0], len: tok[1], "Bool") {
                return 0
            }
            return 0xFFFF_FFFF
        }
        if k != 1 {
            return 0xFFFF_FFFF
        }
        let hk: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        if hk != 3 {
            return 0xFFFF_FFFF
        }
        if SmtParser.sliceEq(src, off: tok[0], len: tok[1], "_") {
            let _bv: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
            let _wk: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
            let w: u32 = SmtParser.parseDecU64(src, off: tok[0], len: tok[1]) as u32
            let _rp: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
            return w
        }
        if SmtParser.sliceEq(src, off: tok[0], len: tok[1], "Array") {
            let idxSort: u32 = SmtParser.parseSort(src, srcLen: srcLen, &p)
            let elemSort: u32 = SmtParser.parseSort(src, srcLen: srcLen, &p)
            let _rp: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
            if idxSort == 0xFFFF_FFFF || elemSort == 0xFFFF_FFFF {
                return 0xFFFF_FFFF
            }
            return 0x10000 | ((idxSort & 0xFF) << 8) | (elemSort & 0xFF)
        }
        0xFFFF_FFFF
    }

    private static fun opCodeBool(_ src: Span<u8>, off: usize, len: usize) -> u32 {
        if SmtParser.sliceEq(src, off: off, len: len, "not") { return 4 }
        if SmtParser.sliceEq(src, off: off, len: len, "and") { return 5 }
        if SmtParser.sliceEq(src, off: off, len: len, "or") { return 6 }
        if SmtParser.sliceEq(src, off: off, len: len, "xor") { return 7 }
        if SmtParser.sliceEq(src, off: off, len: len, "=>") { return 8 }
        if SmtParser.sliceEq(src, off: off, len: len, "=") { return 9 }
        if SmtParser.sliceEq(src, off: off, len: len, "distinct") { return 10 }
        if SmtParser.sliceEq(src, off: off, len: len, "ite") { return 11 }
        0
    }

    private static fun opCodeBvBit(_ src: Span<u8>, off: usize, len: usize) -> u32 {
        if SmtParser.sliceEq(src, off: off, len: len, "bvnot") { return 12 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvneg") { return 13 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvand") { return 14 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvor") { return 15 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvxor") { return 16 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvshl") { return 24 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvlshr") { return 25 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvashr") { return 26 }
        0
    }

    private static fun opCodeBvArith(_ src: Span<u8>, off: usize, len: usize) -> u32 {
        if SmtParser.sliceEq(src, off: off, len: len, "bvadd") { return 17 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvsub") { return 18 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvmul") { return 19 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvudiv") { return 20 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvurem") { return 21 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvsdiv") { return 22 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvsrem") { return 23 }
        0
    }

    private static fun opCodeBvCmp(_ src: Span<u8>, off: usize, len: usize) -> u32 {
        if SmtParser.sliceEq(src, off: off, len: len, "bvult") { return 27 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvule") { return 28 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvugt") { return 29 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvuge") { return 30 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvslt") { return 31 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvsle") { return 32 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvsgt") { return 33 }
        if SmtParser.sliceEq(src, off: off, len: len, "bvsge") { return 34 }
        0
    }

    private static fun opCodeArr(_ src: Span<u8>, off: usize, len: usize) -> u32 {
        if SmtParser.sliceEq(src, off: off, len: len, "concat") { return 35 }
        if SmtParser.sliceEq(src, off: off, len: len, "select") { return 39 }
        if SmtParser.sliceEq(src, off: off, len: len, "store") { return 40 }
        0
    }

    private static fun matchOpCode(_ src: Span<u8>, off: usize, len: usize) -> u32 {
        let a: u32 = SmtParser.opCodeBool(src, off: off, len: len)
        if a != 0 { return a }
        let b: u32 = SmtParser.opCodeBvBit(src, off: off, len: len)
        if b != 0 { return b }
        let c: u32 = SmtParser.opCodeBvArith(src, off: off, len: len)
        if c != 0 { return c }
        let d: u32 = SmtParser.opCodeBvCmp(src, off: off, len: len)
        d != 0 ? d : SmtParser.opCodeArr(src, off: off, len: len)
    }

    private static fun parseBitLiteral(
        _ src: Span<u8>,
        off: usize,
        len: usize,
        nodes: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        if len >= 2 && src[off] == 35 {
            if src[off +% 1] == 98 {
                let bits: usize = len -% 2
                if bits <= 64 {
                    let v: u64 = SmtParser.parseBinU64(src, off: off +% 2, len: bits)
                    return SmtParser.addBvConst64(&nodes, &st, width: bits as u32, val: v)
                }
                let hiBits: usize = bits -% 64
                let hiN: u32 = SmtParser.addBvConst64(&nodes, &st, width: hiBits as u32, val: SmtParser.parseBinU64(src, off: off +% 2, len: hiBits))
                let loN: u32 = SmtParser.addBvConst64(&nodes, &st, width: 64, val: SmtParser.parseBinU64(src, off: off +% 2 +% hiBits, len: 64))
                return SmtParser.addNode(&nodes, &st, kind: 35, sort: bits as u32, a: hiN, b: loN, c: 0, d: 0)
            }
            if src[off +% 1] == 120 {
                let nibs: usize = len -% 2
                let bits: usize = nibs *% 4
                if bits <= 64 {
                    let v: u64 = SmtParser.parseHexU64(src, off: off +% 2, len: nibs)
                    return SmtParser.addBvConst64(&nodes, &st, width: bits as u32, val: v)
                }
                let hiNibs: usize = nibs -% 16
                let hiN: u32 = SmtParser.addBvConst64(&nodes, &st, width: (hiNibs *% 4) as u32, val: SmtParser.parseHexU64(src, off: off +% 2, len: hiNibs))
                let loN: u32 = SmtParser.addBvConst64(&nodes, &st, width: 64, val: SmtParser.parseHexU64(src, off: off +% 2 +% hiNibs, len: 16))
                return SmtParser.addNode(&nodes, &st, kind: 35, sort: bits as u32, a: hiN, b: loN, c: 0, d: 0)
            }
        }
        0xFFFF_FFFF
    }

    private static fun parseAtomExpr(
        _ src: Span<u8>,
        off: usize,
        len: usize,
        _ syms: Span<u32>,
        _ symVal: Span<u32>,
        nodes: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        if SmtParser.sliceEq(src, off: off, len: len, "true") {
            return SmtParser.addNode(&nodes, &st, kind: 1, sort: 0, a: 1, b: 0, c: 0, d: 0)
        }
        if SmtParser.sliceEq(src, off: off, len: len, "false") {
            return SmtParser.addNode(&nodes, &st, kind: 1, sort: 0, a: 0, b: 0, c: 0, d: 0)
        }
        let litNode: u32 = SmtParser.parseBitLiteral(src, off: off, len: len, &nodes, &st)
        if litNode != 0xFFFF_FFFF {
            return litNode
        }
        let sid: u32 = SmtParser.lookupSymbol(src, syms, symCount: st[1] as usize, off: off, len: len)
        if sid == 0xFFFF_FFFF {
            st[4] = 1
            return 0xFFFF_FFFF
        }
        let base: usize = (sid as usize) *% 4
        if syms[base +% 3] == 1 {
            return symVal[sid as usize]
        }
        SmtParser.addNode(&nodes, &st, kind: 3, sort: syms[base +% 2], a: sid, b: 0, c: 0, d: 0)
    }

    private static fun nodeSort(_ nodes: Span<u32>, _ id: u32) -> u32 {
        let idx: usize = (id as usize) *% 6 +% 1
        idx < nodes.count ? nodes[idx] : 0
    }

    private static fun resultSortOf(op: u32, _ nodes: Span<u32>, a: u32, b: u32) -> u32 {
        if op <= 10 || (op >= 27 && op <= 34) {
            return 0
        }
        if op == 11 {
            return SmtParser.nodeSort(nodes, b)
        }
        if op == 35 {
            return SmtParser.nodeSort(nodes, a) +% SmtParser.nodeSort(nodes, b)
        }
        if op == 39 {
            return SmtParser.nodeSort(nodes, a) & 0xFF
        }
        SmtParser.nodeSort(nodes, a)
    }

    private static fun parseAsConst(
        _ src: Span<u8>,
        srcLen: usize,
        p: inout Span<usize>,
        syms: inout Span<u32>,
        symVal: inout Span<u32>,
        nodes: inout Span<u32>,
        argsPool: inout Span<u32>,
        st: inout Span<u32>,
        depth: u32
    ) -> u32 {
        // Already consumed `(` `(` `as`; expect `const <ArraySort> ) <defaultVal> )`
        var tok: Span<usize> = [0, 0]
        let _ck: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        if !SmtParser.sliceEq(src, off: tok[0], len: tok[1], "const") {
            st[4] = 1
            return 0xFFFF_FFFF
        }
        let arrSort: u32 = SmtParser.parseSort(src, srcLen: srcLen, &p)
        let _rp1: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        let defVal: u32 = SmtParser.parseExpr(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: depth +% 1)
        let _rp2: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        if arrSort == 0xFFFF_FFFF || defVal == 0xFFFF_FFFF {
            st[4] = 1
            return 0xFFFF_FFFF
        }
        SmtParser.addNode(&nodes, &st, kind: 42, sort: arrSort, a: defVal, b: 0, c: 0, d: 0)
    }

    private static fun parseIndexedOp(
        _ src: Span<u8>,
        srcLen: usize,
        p: inout Span<usize>,
        syms: inout Span<u32>,
        symVal: inout Span<u32>,
        nodes: inout Span<u32>,
        argsPool: inout Span<u32>,
        st: inout Span<u32>,
        depth: u32
    ) -> u32 {
        // Already consumed `(` and `(`; expect `_ <op> <n1> [n2] ) <arg> )` OR `as const <sort> ) <val> )`
        var tok: Span<usize> = [0, 0]
        let _u: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        if SmtParser.sliceEq(src, off: tok[0], len: tok[1], "as") {
            return SmtParser.parseAsConst(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: depth)
        }
        if !SmtParser.sliceEq(src, off: tok[0], len: tok[1], "_") {
            st[4] = 1
            return 0xFFFF_FFFF
        }
        let _ok: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        let opOff: usize = tok[0]
        let opLen: usize = tok[1]
        let _n1k: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        let n1: u32 = SmtParser.parseDecU64(src, off: tok[0], len: tok[1]) as u32
        var n2: u32 = 0
        if SmtParser.sliceEq(src, off: opOff, len: opLen, "extract") {
            let _n2k: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
            n2 = SmtParser.parseDecU64(src, off: tok[0], len: tok[1]) as u32
        }
        let _rp1: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        let arg: u32 = SmtParser.parseExpr(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: depth +% 1)
        let _rp2: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        if arg == 0xFFFF_FFFF {
            return 0xFFFF_FFFF
        }
        let argW: u32 = nodes[(arg as usize) *% 6 +% 1]
        if SmtParser.sliceEq(src, off: opOff, len: opLen, "extract") {
            let outW: u32 = n1 >= n2 ? (n1 -% n2 +% 1) : 1
            return SmtParser.addNode(&nodes, &st, kind: 36, sort: outW, a: arg, b: 0, c: n1, d: n2)
        }
        if SmtParser.sliceEq(src, off: opOff, len: opLen, "zero_extend") {
            return SmtParser.addNode(&nodes, &st, kind: 37, sort: argW +% n1, a: arg, b: 0, c: n1, d: 0)
        }
        if SmtParser.sliceEq(src, off: opOff, len: opLen, "sign_extend") {
            return SmtParser.addNode(&nodes, &st, kind: 38, sort: argW +% n1, a: arg, b: 0, c: n1, d: 0)
        }
        st[4] = 1
        0xFFFF_FFFF
    }

    private static fun parseDecU128(_ src: Span<u8>, off: usize, len: usize, outHiLo: inout Span<u64>) {
        var lo: u64 = 0
        var hi: u64 = 0
        for i in 0..len {
            if off +% i >= src.count {
                break
            }
            let b: u8 = src[off +% i]
            if b >= 48 && b <= 57 {
                // (hi, lo) = (hi, lo) * 10 + digit via exact 64-bit split multiplication
                let lo2: u64 = lo << 1
                let c2: u64 = lo >> 63
                let lo8: u64 = lo << 3
                let c8: u64 = lo >> 61
                let sumLo: u64 = lo8 +% lo2
                let cSum: u64 = sumLo < lo8 ? 1 : 0
                let d: u64 = (b -% 48) as u64
                let newLo: u64 = sumLo +% d
                let cD: u64 = newLo < sumLo ? 1 : 0
                hi = (hi *% 10) +% c8 +% c2 +% cSum +% cD
                lo = newLo
            }
        }
        outHiLo[0] = hi
        outHiLo[1] = lo
    }

    private static fun parseBvIndexedConst(
        _ src: Span<u8>,
        srcLen: usize,
        p: inout Span<usize>,
        nodes: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        var tok: Span<usize> = [0, 0]
        let _bvk: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        let bvOff: usize = tok[0]
        let bvLen: usize = tok[1]
        let _wk: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        let w: u32 = SmtParser.parseDecU64(src, off: tok[0], len: tok[1]) as u32
        let _rp: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        if bvLen < 3 || src[bvOff] != 98 || src[bvOff +% 1] != 118 {
            st[4] = 1
            return 0xFFFF_FFFF
        }
        if w <= 64 {
            let val: u64 = SmtParser.parseDecU64(src, off: bvOff +% 2, len: bvLen -% 2)
            return SmtParser.addBvConst64(&nodes, &st, width: w, val: val)
        }
        var hl: Span<u64> = [0, 0]
        SmtParser.parseDecU128(src, off: bvOff +% 2, len: bvLen -% 2, &hl)
        let loN: u32 = SmtParser.addBvConst64(&nodes, &st, width: 64, val: hl[1])
        if w <= 128 {
            let hiN: u32 = SmtParser.addBvConst64(&nodes, &st, width: w -% 64, val: hl[0])
            return SmtParser.addNode(&nodes, &st, kind: 35, sort: w, a: hiN, b: loN, c: 0, d: 0)
        }
        let midN: u32 = SmtParser.addBvConst64(&nodes, &st, width: 64, val: hl[0])
        let lo128: u32 = SmtParser.addNode(&nodes, &st, kind: 35, sort: 128, a: midN, b: loN, c: 0, d: 0)
        let topN: u32 = SmtParser.addBvConst64(&nodes, &st, width: w -% 128, val: 0)
        SmtParser.addNode(&nodes, &st, kind: 35, sort: w, a: topN, b: lo128, c: 0, d: 0)
    }

    private static fun parseLetExpr(
        _ src: Span<u8>,
        srcLen: usize,
        p: inout Span<usize>,
        syms: inout Span<u32>,
        symVal: inout Span<u32>,
        nodes: inout Span<u32>,
        argsPool: inout Span<u32>,
        st: inout Span<u32>,
        depth: u32
    ) -> u32 {
        var tok: Span<usize> = [0, 0]
        let savedSyms: u32 = st[1]
        let _lp: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        for _b in 0..256 {
            let pk: u32 = SmtParser.peekKind(src, srcLen: srcLen, p)
            if pk == 2 || pk == 0 {
                let _rp: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
                break
            }
            let _blp: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
            let _nk: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
            let nOff: usize = tok[0]
            let nLen: usize = tok[1]
            let valNode: u32 = SmtParser.parseExpr(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: depth +% 1)
            let _brp: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
            if valNode == 0xFFFF_FFFF {
                return 0xFFFF_FFFF
            }
            let vSort: u32 = nodes[(valNode as usize) *% 6 +% 1]
            let sid: u32 = SmtParser.addSymbol(&syms, &st, off: nOff, len: nLen, sort: vSort, flags: 1)
            if sid != 0xFFFF_FFFF && (sid as usize) < symVal.count {
                symVal[sid as usize] = valNode
            }
        }
        let body: u32 = SmtParser.parseExpr(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: depth +% 1)
        let _rp: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        st[1] = savedSyms
        body
    }

    private static fun foldNaryOp(
        op: u32,
        _ argIds: Span<u32>,
        argc: usize,
        nodes: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        if argc == 0 {
            return SmtParser.addNode(&nodes, &st, kind: 1, sort: 0, a: op == 5 ? 1 : 0, b: 0, c: 0, d: 0)
        }
        if argc == 1 {
            if op != 4 && op != 12 && op != 13 {
                return argIds[0]
            }
            let s: u32 = SmtParser.resultSortOf(op: op, nodes, a: argIds[0], b: 0)
            return SmtParser.addNode(&nodes, &st, kind: op, sort: s, a: argIds[0], b: 0, c: 0, d: 0)
        }
        if op == 11 || op == 40 {
            let s: u32 = SmtParser.resultSortOf(op: op, nodes, a: argIds[0], b: argIds[1])
            return SmtParser.addNode(&nodes, &st, kind: op, sort: s, a: argIds[0], b: argIds[1], c: argc >= 3 ? argIds[2] : 0, d: 0)
        }
        var acc: u32 = argIds[0]
        for i in 1..argc {
            let s: u32 = SmtParser.resultSortOf(op: op, nodes, a: acc, b: argIds[i])
            acc = SmtParser.addNode(&nodes, &st, kind: op, sort: s, a: acc, b: argIds[i], c: 0, d: 0)
            if acc == 0xFFFF_FFFF {
                return 0xFFFF_FFFF
            }
        }
        acc
    }

    private static fun parseUfCall(
        _ src: Span<u8>,
        hOff: usize,
        hLen: usize,
        _ argIds: Span<u32>,
        argc: usize,
        _ syms: Span<u32>,
        nodes: inout Span<u32>,
        argsPool: inout Span<u32>,
        st: inout Span<u32>
    ) -> u32 {
        let sid: u32 = SmtParser.lookupSymbol(src, syms, symCount: st[1] as usize, off: hOff, len: hLen)
        let argStart: usize = st[3] as usize
        if sid == 0xFFFF_FFFF || argStart +% argc > argsPool.count {
            st[4] = 1
            return 0xFFFF_FFFF
        }
        for i in 0..argc {
            argsPool[argStart +% i] = argIds[i]
        }
        st[3] = (argStart +% argc) as u32
        let retSort: u32 = syms[(sid as usize) *% 4 +% 2]
        SmtParser.addNode(&nodes, &st, kind: 41, sort: retSort, a: sid, b: argStart as u32, c: argc as u32, d: 0)
    }

    private static fun parseCallArgs(
        _ src: Span<u8>,
        srcLen: usize,
        p: inout Span<usize>,
        syms: inout Span<u32>,
        symVal: inout Span<u32>,
        nodes: inout Span<u32>,
        argsPool: inout Span<u32>,
        argIds: inout Span<u32>,
        st: inout Span<u32>,
        depth: u32
    ) -> usize {
        var tok: Span<usize> = [0, 0]
        var argc: usize = 0
        for _a in 0..64 {
            let npk: u32 = SmtParser.peekKind(src, srcLen: srcLen, p)
            if npk == 2 || npk == 0 {
                let _rp: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
                break
            }
            let ch: u32 = SmtParser.parseExpr(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: depth +% 1)
            if ch == 0xFFFF_FFFF {
                return 0xFFFF_FFFF
            }
            if argc < argIds.count {
                argIds[argc] = ch
                argc = argc +% 1
            }
        }
        argc
    }

    private static fun parseCallList(
        _ src: Span<u8>,
        srcLen: usize,
        p: inout Span<usize>,
        syms: inout Span<u32>,
        symVal: inout Span<u32>,
        nodes: inout Span<u32>,
        argsPool: inout Span<u32>,
        st: inout Span<u32>,
        depth: u32
    ) -> u32 {
        var tok: Span<usize> = [0, 0]
        if SmtParser.peekKind(src, srcLen: srcLen, p) == 1 {
            let _lp2: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
            return SmtParser.parseIndexedOp(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: depth)
        }
        if SmtParser.nextTok(src, srcLen: srcLen, &p, &tok) != 3 {
            st[4] = 1
            return 0xFFFF_FFFF
        }
        let hOff: usize = tok[0]
        let hLen: usize = tok[1]
        if SmtParser.sliceEq(src, off: hOff, len: hLen, "_") {
            return SmtParser.parseBvIndexedConst(src, srcLen: srcLen, &p, &nodes, &st)
        }
        if SmtParser.sliceEq(src, off: hOff, len: hLen, "let") {
            return SmtParser.parseLetExpr(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: depth)
        }
        var argIds: Span<u32> = Span<u32>(stack: 64)
        let argc: usize = SmtParser.parseCallArgs(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &argIds, &st, depth: depth)
        if argc == 0xFFFF_FFFF {
            return 0xFFFF_FFFF
        }
        let op: u32 = SmtParser.matchOpCode(src, off: hOff, len: hLen)
        op != 0
        ? SmtParser.foldNaryOp(op: op, argIds, argc: argc, &nodes, &st)
        : SmtParser.parseUfCall(src, hOff: hOff, hLen: hLen, argIds, argc: argc, syms, &nodes, &argsPool, &st)
    }

    private static fun parseExpr(
        _ src: Span<u8>,
        srcLen: usize,
        p: inout Span<usize>,
        syms: inout Span<u32>,
        symVal: inout Span<u32>,
        nodes: inout Span<u32>,
        argsPool: inout Span<u32>,
        st: inout Span<u32>,
        depth: u32
    ) -> u32 {
        if depth > 256 || st[4] != 0 {
            st[4] = 1
            return 0xFFFF_FFFF
        }
        var tok: Span<usize> = [0, 0]
        let k: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        if k == 3 {
            return SmtParser.parseAtomExpr(src, off: tok[0], len: tok[1], syms, symVal, &nodes, &st)
        }
        if k == 1 {
            return SmtParser.parseCallList(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: depth)
        }
        st[4] = 1
        0xFFFF_FFFF
    }

    private static fun skipCommandRest(_ src: Span<u8>, srcLen: usize, p: inout Span<usize>) -> bool {
        var tok: Span<usize> = [0, 0]
        for _sk in 0..256 {
            let pk: u32 = SmtParser.peekKind(src, srcLen: srcLen, p)
            if pk == 2 {
                let _rp: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
                return true
            }
            if pk == 0 || !SmtParser.skipSexpr(src, srcLen: srcLen, &p) {
                return false
            }
        }
        false
    }

    private static fun parseDeclareCmd(
        _ src: Span<u8>,
        srcLen: usize,
        isFun: bool,
        p: inout Span<usize>,
        syms: inout Span<u32>,
        st: inout Span<u32>
    ) -> bool {
        var tok: Span<usize> = [0, 0]
        let _nk: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        let nOff: usize = tok[0]
        let nLen: usize = tok[1]
        if isFun && !SmtParser.skipSexpr(src, srcLen: srcLen, &p) {
            return false
        }
        let sort: u32 = SmtParser.parseSort(src, srcLen: srcLen, &p)
        let _rp: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
        if sort == 0xFFFF_FFFF {
            return false
        }
        let _s: u32 = SmtParser.addSymbol(&syms, &st, off: nOff, len: nLen, sort: sort, flags: isFun ? 2 : 0)
        st[4] == 0
    }

    private static fun parseCommand(
        _ src: Span<u8>,
        srcLen: usize,
        p: inout Span<usize>,
        syms: inout Span<u32>,
        symVal: inout Span<u32>,
        nodes: inout Span<u32>,
        argsPool: inout Span<u32>,
        asserts: inout Span<u32>,
        st: inout Span<u32>
    ) -> bool {
        var tok: Span<usize> = [0, 0]
        if SmtParser.nextTok(src, srcLen: srcLen, &p, &tok) != 3 {
            return false
        }
        let hOff: usize = tok[0]
        let hLen: usize = tok[1]
        if SmtParser.sliceEq(src, off: hOff, len: hLen, "declare-const") {
            return SmtParser.parseDeclareCmd(src, srcLen: srcLen, isFun: false, &p, &syms, &st)
        }
        if SmtParser.sliceEq(src, off: hOff, len: hLen, "declare-fun") {
            return SmtParser.parseDeclareCmd(src, srcLen: srcLen, isFun: true, &p, &syms, &st)
        }
        if SmtParser.sliceEq(src, off: hOff, len: hLen, "assert") {
            let root: u32 = SmtParser.parseExpr(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: 0)
            let _rp: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
            let ac: usize = st[2] as usize
            if root == 0xFFFF_FFFF || ac >= asserts.count {
                return false
            }
            asserts[ac] = root
            st[2] = (ac +% 1) as u32
            return st[4] == 0
        }
        SmtParser.skipCommandRest(src, srcLen: srcLen, &p)
    }

    /// Parses an SMT-LIB2 script `src[0..srcLen)` into flat arenas.
    /// `st`: `[0]=nodeCount, [1]=symCount, [2]=assertCount, [3]=argsCount, [4]=errorFlag`.
    pub static fun parseScript(
        _ src: Span<u8>,
        srcLen: usize,
        syms: inout Span<u32>,
        symVal: inout Span<u32>,
        nodes: inout Span<u32>,
        argsPool: inout Span<u32>,
        asserts: inout Span<u32>,
        st: inout Span<u32>
    ) -> bool {
        var p: Span<usize> = [0]
        var tok: Span<usize> = [0, 0]
        for _cmd in 0..8192 {
            let k: u32 = SmtParser.nextTok(src, srcLen: srcLen, &p, &tok)
            if k == 0 {
                return st[4] == 0
            }
            if k != 1 {
                st[4] = 1
                return false
            }
            if !SmtParser.parseCommand(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &asserts, &st) {
                st[4] = 1
                return false
            }
        }
        st[4] == 0
    }
}

suite "std.formal.smt_parser — SMT-LIB2 QF_ABV + EUF Parser" {
    test "parses QF_ABV declarations, bitvectors, extract/extend, select/store, let & asserts" {
        let bytes: Span<u8> = "(set-logic QF_ABV)\n(declare-const x (_ BitVec 8))\n(declare-const a (Array (_ BitVec 8) (_ BitVec 8)))\n(assert (let ((y (bvadd x (_ bv1 8)))) (= (select (store a x y) x) ((_ extract 7 0) ((_ zero_extend 8) y)))))\n(check-sat)\n"
        var syms: Span<u32> = Span<u32>(stack: 128)
        var symVal: Span<u32> = Span<u32>(stack: 32)
        var nodes: Span<u32> = Span<u32>(stack: 512)
        var argsPool: Span<u32> = Span<u32>(stack: 64)
        var asserts: Span<u32> = Span<u32>(stack: 32)
        var st: Span<u32> = [0, 0, 0, 0, 0]
        let ok: bool = SmtParser.parseScript(bytes, srcLen: bytes.count, &syms, &symVal, &nodes, &argsPool, &asserts, &st)
        ok && st[1] == 2 && st[2] == 1 && st[0] >= 10
    }
}
