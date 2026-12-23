/// Pure-`al` SMT-LIB2 S-expression lexer, numeral decoders, sort & opcode recognizers (`std/formal/smt_lexer.al`).
///
/// ```al
/// expect(SmtLexer.matchOpCode(b"bvadd", off: 0, len: 5) == 17)
/// expect(SmtLexer.matchOpCode(b"bvult", off: 0, len: 5) == 27)
/// ```
proven mod al.std.formal.smt_lexer

/// Zero-allocation SMT-LIB2 tokenizer, 64/128-bit literal decoders, and opcode tables for [[SmtParser]].
pub struct SmtLexer: Sendable {
    /// Public fun `sliceEq`.
    pub static fun sliceEq(_ src: Span<u8>, off: usize, len: usize, _ bytes: Span<u8>) -> bool {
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
        b == ' ' || b == '\t' || b == '\n' || b == '\r'
    }

    private static fun isAtomChar(_ b: u8) -> bool {
        !SmtLexer.isSpace(b) && b != '(' && b != ')' && b != ';'
    }

    /// Skips whitespace and `; ... \n` line comments.
    private static fun skipWs(_ src: Span<u8>, srcLen: usize, p: inout Span<usize>) {
        var pos: usize = p[0]
        for _w in 0..1_048_576 {
            if pos >= srcLen || pos >= src.count {
                break
            }
            let b: u8 = src[pos]
            if SmtLexer.isSpace(b) {
                pos +%= 1
            } else if b == ';' {
                for _c in 0..65_536 {
                    if pos >= srcLen || pos >= src.count {
                        break
                    }
                    let cb: u8 = src[pos]
                    pos +%= 1
                    if cb == '\n' {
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
            if src[cur] == '|' {
                return cur +% 1
            }
            cur +%= 1
        }
        cur
    }

    private static fun scanPlainAtom(_ src: Span<u8>, srcLen: usize, pos: usize) -> usize {
        var cur: usize = pos
        for _a in 0..4096 {
            if cur >= srcLen || cur >= src.count || !SmtLexer.isAtomChar(src[cur]) {
                break
            }
            cur +%= 1
        }
        cur
    }

    /// Reads the next SMT-LIB2 token span `(tokOff, tokLen)`. Returns `0`=EOF, `1`=`(`, `2`=`)`, `3`=atom.
    pub static fun nextTok(
        _ src: Span<u8>,
        srcLen: usize,
        p: inout Span<usize>,
        tok: inout Span<usize>
    ) -> u32 {
        SmtLexer.skipWs(src, srcLen: srcLen, &p)
        let pos: usize = p[0]
        if pos >= srcLen || pos >= src.count {
            tok[0] = pos
            tok[1] = 0
            return 0
        }
        let b: u8 = src[pos]
        if b == '(' || b == ')' {
            tok[0] = pos
            tok[1] = 1
            p[0] = pos +% 1
            return b == '(' ? 1 : 2
        }
        let end: usize = b == '|'
        ? SmtLexer.scanQuotedAtom(src, srcLen: srcLen, pos: pos)
        : SmtLexer.scanPlainAtom(src, srcLen: srcLen, pos: pos)
        tok[0] = pos
        tok[1] = end -% pos
        p[0] = end
        3
    }

    /// Public fun `peekKind`.
    pub static fun peekKind(_ src: Span<u8>, srcLen: usize, _ p: Span<usize>) -> u32 {
        var tmpP: Span<usize> = [p[0]]
        var tmpT: Span<usize> = [0, 0]
        SmtLexer.nextTok(src, srcLen: srcLen, &tmpP, &tmpT)
    }

    /// Public fun `skipSexpr`.
    pub static fun skipSexpr(_ src: Span<u8>, srcLen: usize, p: inout Span<usize>) -> bool {
        var tok: Span<usize> = [0, 0]
        let k: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        if k == 0 || k == 2 {
            return false
        }
        if k == 3 {
            return true
        }
        var depth: u32 = 1
        for _s in 0..1_048_576 {
            let nk: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
            if nk == 0 {
                return false
            }
            if nk == 1 {
                depth +%= 1
            } else if nk == 2 {
                depth -%= 1
                if depth == 0 {
                    return true
                }
            }
        }
        false
    }

    /// Public fun `parseDecU64`.
    pub static fun parseDecU64(_ src: Span<u8>, off: usize, len: usize) -> u64 {
        var v: u64 = 0
        for i in 0..len {
            if off +% i >= src.count {
                break
            }
            let b: u8 = src[off +% i]
            if b >= '0' && b <= '9' {
                v = v *% 10 +% ((b -% '0') as u64)
            }
        }
        v
    }

    private static fun hexNibble(_ b: u8) -> u64 {
        if b >= '0' && b <= '9' {
            return (b -% '0') as u64
        }
        if b >= 'a' && b <= 'f' {
            return ((b -% 'a') as u64) +% 10
        }
        if b >= 'A' && b <= 'F' {
            return ((b -% 'A') as u64) +% 10
        }
        0
    }

    /// Public fun `parseHexU64`.
    pub static fun parseHexU64(_ src: Span<u8>, off: usize, len: usize) -> u64 {
        var v: u64 = 0
        for i in 0..len {
            if off +% i >= src.count {
                break
            }
            v = (v << 4) | SmtLexer.hexNibble(src[off +% i])
        }
        v
    }

    /// Public fun `parseBinU64`.
    pub static fun parseBinU64(_ src: Span<u8>, off: usize, len: usize) -> u64 {
        var v: u64 = 0
        for i in 0..len {
            if off +% i >= src.count {
                break
            }
            v = (v << 1) | (src[off +% i] == '1' ? 1 : 0)
        }
        v
    }

    /// Public fun `parseSort`.
    pub static fun parseSort(_ src: Span<u8>, srcLen: usize, p: inout Span<usize>) -> u32 {
        var tok: Span<usize> = [0, 0]
        let k: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        if k == 3 {
            if SmtLexer.sliceEq(src, off: tok[0], len: tok[1], "Bool") {
                return 0
            }
            return 0xFFFF_FFFF
        }
        if k != 1 {
            return 0xFFFF_FFFF
        }
        let hk: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
        if hk != 3 {
            return 0xFFFF_FFFF
        }
        if SmtLexer.sliceEq(src, off: tok[0], len: tok[1], "_") {
            let _bv: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
            let _wk: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
            let w = SmtLexer.parseDecU64(src, off: tok[0], len: tok[1]) as u32
            let _rp: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
            return w
        }
        if SmtLexer.sliceEq(src, off: tok[0], len: tok[1], "Array") {
            let idxSort: u32 = SmtLexer.parseSort(src, srcLen: srcLen, &p)
            let elemSort: u32 = SmtLexer.parseSort(src, srcLen: srcLen, &p)
            let _rp: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
            if idxSort == 0xFFFF_FFFF || elemSort == 0xFFFF_FFFF {
                return 0xFFFF_FFFF
            }
            return 0x10000 | ((idxSort & 0xFF) << 8) | (elemSort & 0xFF)
        }
        0xFFFF_FFFF
    }

    private static fun opCodeBool(_ src: Span<u8>, off: usize, len: usize) -> u32 {
        if SmtLexer.sliceEq(src, off: off, len: len, "not") {
            return 4
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "and") {
            return 5
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "or") {
            return 6
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "xor") {
            return 7
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "=>") {
            return 8
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "=") {
            return 9
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "distinct") {
            return 10
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "ite") {
            return 11
        }
        0
    }

    private static fun opCodeBvBit(_ src: Span<u8>, off: usize, len: usize) -> u32 {
        if SmtLexer.sliceEq(src, off: off, len: len, "bvnot") {
            return 12
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvneg") {
            return 13
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvand") {
            return 14
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvor") {
            return 15
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvxor") {
            return 16
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvshl") {
            return 24
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvlshr") {
            return 25
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvashr") {
            return 26
        }
        0
    }

    private static fun opCodeBvArith(_ src: Span<u8>, off: usize, len: usize) -> u32 {
        if SmtLexer.sliceEq(src, off: off, len: len, "bvadd") {
            return 17
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvsub") {
            return 18
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvmul") {
            return 19
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvudiv") {
            return 20
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvurem") {
            return 21
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvsdiv") {
            return 22
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvsrem") {
            return 23
        }
        0
    }

    private static fun opCodeBvCmp(_ src: Span<u8>, off: usize, len: usize) -> u32 {
        if SmtLexer.sliceEq(src, off: off, len: len, "bvult") {
            return 27
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvule") {
            return 28
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvugt") {
            return 29
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvuge") {
            return 30
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvslt") {
            return 31
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvsle") {
            return 32
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvsgt") {
            return 33
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "bvsge") {
            return 34
        }
        0
    }

    private static fun opCodeArr(_ src: Span<u8>, off: usize, len: usize) -> u32 {
        if SmtLexer.sliceEq(src, off: off, len: len, "concat") {
            return 35
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "select") {
            return 39
        }
        if SmtLexer.sliceEq(src, off: off, len: len, "store") {
            return 40
        }
        0
    }

    /// Public fun `matchOpCode`.
    pub static fun matchOpCode(_ src: Span<u8>, off: usize, len: usize) -> u32 {
        let a: u32 = SmtLexer.opCodeBool(src, off: off, len: len)
        if a != 0 {
            return a
        }
        let b: u32 = SmtLexer.opCodeBvBit(src, off: off, len: len)
        if b != 0 {
            return b
        }
        let c: u32 = SmtLexer.opCodeBvArith(src, off: off, len: len)
        if c != 0 {
            return c
        }
        let d: u32 = SmtLexer.opCodeBvCmp(src, off: off, len: len)
        d != 0 ? d : SmtLexer.opCodeArr(src, off: off, len: len)
    }

    /// Public fun `parseDecU128`.
    pub static fun parseDecU128(_ src: Span<u8>, off: usize, len: usize, outHiLo: inout Span<u64>) {
        var lo: u64 = 0
        var hi: u64 = 0
        for i in 0..len {
            if off +% i >= src.count {
                break
            }
            let b: u8 = src[off +% i]
            if b >= '0' && b <= '9' {
                // (hi, lo) = (hi, lo) * 10 + digit via exact 64-bit split multiplication
                let lo2: u64 = lo << 1
                let c2: u64 = lo >> 63
                let lo8: u64 = lo << 3
                let c8: u64 = lo >> 61
                let sumLo: u64 = lo8 +% lo2
                let cSum: u64 = sumLo < lo8 ? 1 : 0
                let d = (b -% '0') as u64
                let newLo: u64 = sumLo +% d
                let cD: u64 = newLo < sumLo ? 1 : 0
                hi = (hi *% 10) +% c8 +% c2 +% cSum +% cD
                lo = newLo
            }
        }
        outHiLo[0] = hi
        outHiLo[1] = lo
    }

    /// Public fun `skipCommandRest`.
    pub static fun skipCommandRest(_ src: Span<u8>, srcLen: usize, p: inout Span<usize>) -> bool {
        var tok: Span<usize> = [0, 0]
        for _sk in 0..256 {
            let pk: u32 = SmtLexer.peekKind(src, srcLen: srcLen, p)
            if pk == 2 {
                let _rp: u32 = SmtLexer.nextTok(src, srcLen: srcLen, &p, &tok)
                return true
            }
            if pk == 0 || !SmtLexer.skipSexpr(src, srcLen: srcLen, &p) {
                return false
            }
        }
        false
    }
}

suite "SmtLexer Operator Dispatch & Exact u128 Decimal Parsing" {
    test "matchOpCode recognizes SMT-LIB2 bitvector and array operators and parseDecU128 parses wide literals" {
        let bvadd: Span<u8> = "bvadd"
        let bvult: Span<u8> = "bvult"
        let sel: Span<u8> = "select"
        let unk: Span<u8> = "unknown_op"
        expect(SmtLexer.matchOpCode(bvadd, off: 0, len: 5) == 17)
        expect(SmtLexer.matchOpCode(bvult, off: 0, len: 5) == 27)
        expect(SmtLexer.matchOpCode(sel, off: 0, len: 6) == 39)
        expect(SmtLexer.matchOpCode(unk, off: 0, len: 10) == 0)

        let num: Span<u8> = "18446744073709551617" // 2^64 + 1
        var hiLo = Span<u64>(stack: 2)
        SmtLexer.parseDecU128(num, off: 0, len: num.count, &hiLo)
        expect(hiLo[0] == 1 && hiLo[1] == 1)
    }
}
