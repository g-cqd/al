/// `al` SMT-LIB2 `QF_ABV` + `EUF` S-expression & command parser (`std/formal/smt_parser.al`).
///
/// ```al
/// let s: Span<u8> = b"(set-logic QF_BV)\n(declare-const x (_ BitVec 8))\n(assert (= x x))\n(check-sat)\n"
/// var syms = Span<u32>(stack: 64)
/// var symVal = Span<u32>(stack: 16)
/// var nodes = Span<u32>(stack: 256)
/// var args = Span<u32>(stack: 32)
/// var asserts = Span<u32>(stack: 16)
/// var st = Span<u32>(stack: 16)
/// expect(SmtParser.parseScript(s, srcLen: s.count, &syms, &symVal, &nodes, &args, &asserts, &st))
/// ```
proven mod al.std.formal.smt_parser

use al.std.formal.smt_dag
use al.std.formal.smt_lexer

/// SMT-LIB2 `QF_ABV` + `EUF` script parser building a hash-consed flat term DAG.
pub struct SmtParser: Sendable {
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
        let _ck: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        if !SmtLexer.sliceEq(src, off: tok[0], len: tok[1], "const") {
            st[4] = 1
            return 0xFFFF_FFFF
        }
        let arrSort: u32 = SmtLexer.parseSort(src, srcLen: srcLen, &p)
        let _rp1: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        let defVal: u32 = SmtParser.parseExpr(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: depth +% 1)
        let _rp2: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        if arrSort == 0xFFFF_FFFF || defVal == 0xFFFF_FFFF {
            st[4] = 1
            return 0xFFFF_FFFF
        }
        SmtDag.addNode(&nodes, &st, kind: 42, sort: arrSort, a: defVal, b: 0, c: 0, d: 0)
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
        let _u: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        if SmtLexer.sliceEq(src, off: tok[0], len: tok[1], "as") {
            return SmtParser.parseAsConst(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: depth)
        }
        if !SmtLexer.sliceEq(src, off: tok[0], len: tok[1], "_") {
            st[4] = 1
            return 0xFFFF_FFFF
        }
        let _ok: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        let opOff: usize = tok[0]
        let opLen: usize = tok[1]
        let _n1k: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        let n1 = SmtLexer.parseDecU64(src, off: tok[0], len: tok[1]) as u32
        var n2: u32 = 0
        if SmtLexer.sliceEq(src, off: opOff, len: opLen, "extract") {
            let _n2k: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
            n2 = SmtLexer.parseDecU64(src, off: tok[0], len: tok[1]) as u32
        }
        let _rp1: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        let arg: u32 = SmtParser.parseExpr(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: depth +% 1)
        let _rp2: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        if arg == 0xFFFF_FFFF {
            return 0xFFFF_FFFF
        }
        let argW: u32 = nodes[(arg as usize) *% 6 +% 1]
        if SmtLexer.sliceEq(src, off: opOff, len: opLen, "extract") {
            if argW == 0 || argW >= 0x10000 || n1 < n2 || n1 >= argW {
                st[4] = 1
                return 0xFFFF_FFFF
            }
            let outW: u32 = n1 -% n2 +% 1
            return SmtDag.addNode(&nodes, &st, kind: 36, sort: outW, a: arg, b: 0, c: n1, d: n2)
        }
        if SmtLexer.sliceEq(src, off: opOff, len: opLen, "zero_extend") {
            return SmtDag.addNode(&nodes, &st, kind: 37, sort: argW +% n1, a: arg, b: 0, c: n1, d: 0)
        }
        if SmtLexer.sliceEq(src, off: opOff, len: opLen, "sign_extend") {
            return SmtDag.addNode(&nodes, &st, kind: 38, sort: argW +% n1, a: arg, b: 0, c: n1, d: 0)
        }
        st[4] = 1
        0xFFFF_FFFF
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
        let _lp: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        for _b in 0..256 {
            let pk: u32 = SmtLexer.peekKind(src, srcLen: srcLen, p)
            if pk == 2 || pk == 0 {
                let _rp: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
                break
            }
            let _blp: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
            let _nk: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
            let nOff: usize = tok[0]
            let nLen: usize = tok[1]
            let valNode: u32 = SmtParser.parseExpr(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: depth +% 1)
            let _brp: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
            if valNode == 0xFFFF_FFFF {
                return 0xFFFF_FFFF
            }
            let vSort: u32 = nodes[(valNode as usize) *% 6 +% 1]
            let sid: u32 = SmtDag.addSymbol(&syms, &st, off: nOff, len: nLen, sort: vSort, flags: 1)
            if sid != 0xFFFF_FFFF && (sid as usize) < symVal.count {
                symVal[sid as usize] = valNode
            }
        }
        let body: u32 = SmtParser.parseExpr(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: depth +% 1)
        let _rp: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        st[1] = savedSyms
        body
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
        let sid: u32 = SmtDag.lookupSymbol(src, syms, symCount: st[1] as usize, off: hOff, len: hLen)
        let argStart = st[3] as usize
        if sid == 0xFFFF_FFFF || argStart +% argc > argsPool.count {
            st[4] = 1
            return 0xFFFF_FFFF
        }
        for i in 0..argc {
            argsPool[argStart +% i] = argIds[i]
        }
        st[3] = (argStart +% argc) as u32
        let retSort: u32 = syms[(sid as usize) *% 4 +% 2]
        SmtDag.addNode(&nodes, &st, kind: 41, sort: retSort, a: sid, b: argStart as u32, c: argc as u32, d: 0)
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
        var closed: bool = false
        for _a in 0..64 {
            let npk: u32 = SmtLexer.peekKind(src, srcLen: srcLen, p)
            if npk == 2 || npk == 0 {
                let _rp: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
                closed = true
                break
            }
            let ch: u32 = SmtParser.parseExpr(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: depth +% 1)
            if ch == 0xFFFF_FFFF || argc >= argIds.count {
                st[4] = 1
                return 0xFFFF_FFFF
            }
            argIds[argc] = ch
            argc +%= 1
        }
        if !closed {
            st[4] = 1
            return 0xFFFF_FFFF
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
        if SmtLexer.peekKind(src, srcLen: srcLen, p) == 1 {
            let _lp2: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
            return SmtParser.parseIndexedOp(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: depth)
        }
        if SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok) != 3 {
            st[4] = 1
            return 0xFFFF_FFFF
        }
        let hOff: usize = tok[0]
        let hLen: usize = tok[1]
        if SmtLexer.sliceEq(src, off: hOff, len: hLen, "_") {
            return SmtDag.parseBvIndexedConst(src, srcLen: srcLen, &p, &nodes, &st)
        }
        if SmtLexer.sliceEq(src, off: hOff, len: hLen, "let") {
            return SmtParser.parseLetExpr(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: depth)
        }
        var argIds = Span<u32>(stack: 64)
        let argc: usize = SmtParser.parseCallArgs(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &argIds, &st, depth: depth)
        if argc == 0xFFFF_FFFF {
            return 0xFFFF_FFFF
        }
        let op: u32 = SmtLexer.matchOpCode(src, off: hOff, len: hLen)
        op != 0
        ? SmtDag.foldNaryOp(op: op, argIds, argc: argc, &nodes, &st)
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
        let k: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        if k == 3 {
            return SmtDag.parseAtomExpr(src, off: tok[0], len: tok[1], syms, symVal, &nodes, &st)
        }
        if k == 1 {
            return SmtParser.parseCallList(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: depth)
        }
        st[4] = 1
        0xFFFF_FFFF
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
        if SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok) != 3 {
            return false
        }
        let hOff: usize = tok[0]
        let hLen: usize = tok[1]
        if SmtLexer.sliceEq(src, off: hOff, len: hLen, "declare-const") {
            return SmtDag.parseDeclareCmd(src, srcLen: srcLen, isFun: false, &p, &syms, &st)
        }
        if SmtLexer.sliceEq(src, off: hOff, len: hLen, "declare-fun") {
            return SmtDag.parseDeclareCmd(src, srcLen: srcLen, isFun: true, &p, &syms, &st)
        }
        if SmtLexer.sliceEq(src, off: hOff, len: hLen, "assert") {
            let root: u32 = SmtParser.parseExpr(src, srcLen: srcLen, &p, &syms, &symVal, &nodes, &argsPool, &st, depth: 0)
            let _rp: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
            let ac = st[2] as usize
            if root == 0xFFFF_FFFF || ac >= asserts.count {
                return false
            }
            asserts[ac] = root
            st[2] = (ac +% 1) as u32
            return st[4] == 0
        }
        SmtLexer.skipCommandRest(src, srcLen: srcLen, &p)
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
            let k: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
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
        var syms = Span<u32>(stack: 128)
        var symVal = Span<u32>(stack: 32)
        var nodes = Span<u32>(stack: 512)
        var argsPool = Span<u32>(stack: 64)
        var asserts = Span<u32>(stack: 32)
        var st: Span<u32> = [0, 0, 0, 0, 0]
        let ok: bool = SmtParser.parseScript(bytes, srcLen: bytes.count, &syms, &symVal, &nodes, &argsPool, &asserts, &st)
        expect(ok)
        expect(st[1] == 2)
        expect(st[2] == 1)
        expect(st[0] >= 8)
    }
}
