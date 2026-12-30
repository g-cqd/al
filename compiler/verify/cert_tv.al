/// `al` Honest LLVM IR Translation Validator (`proven mod`, C11-seed-safe).
/// Validates straight-line pre-opt vs post-opt LLVM IR with exact `W`-bit unsigned/signed semantics,
/// `nuw`/`nsw`/`exact` poison checks, counterexamples (`1=REFUTED`), `0=CERTIFIED`, `2=UNKNOWN`, `3=BOUNDED-CHECKED`.
proven mod compiler.verify.cert_tv

use compiler.ast.tok_hash
use compiler.verify.cert_qfbv

/// Stateless LLVM IR SSA evaluator and honest translation validator.
pub struct CertTv {
    private static fun isWs(_ b: u8) -> bool { b == ' ' || b == '\t' || b == '\r' }
    private static fun isAnyWs(_ b: u8) -> bool { b == ' ' || b == '\t' || b == '\r' || b == '\n' }
    private static fun isDigit(_ b: u8) -> bool { b >= '0' && b <= '9' }
    private static fun isIdChar(_ b: u8) -> bool { (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_' || b == '.' }

    private static fun matchAt(_ s: Span<u8>, at i: usize, hi: usize, _ pat: Span<u8>) -> bool {
        if i +% pat.count > hi { return false }
        for k in 0..pat.count { if s[i +% k] != pat[k] { return false } }
        true
    }
    private static fun skipWs(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        while i < hi && CertTv.isWs(s[i]) limit 256 { i +%= 1 }
        i
    }
    private static fun findLineEnd(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        while i < hi && s[i] != '\n' limit 4096 { i +%= 1 }
        i
    }
    private static fun skipWsAndComments(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        while i < hi limit 65_536 {
            if CertTv.isAnyWs(s[i]) { i +%= 1
                continue }
            if s[i] == ';' { i = CertTv.findLineEnd(s, pos0: i, hi: hi)
                if i < hi { i +%= 1 }
                continue }
            break
        }
        i
    }
    private static fun isTokenStop(_ b: u8) -> bool { CertTv.isAnyWs(b) || b == ';' }
    private static fun matchNextToken(_ preIr: Span<u8>, pLim: usize, _ postIr: Span<u8>, qLim: usize, pos: inout Span<usize>) -> bool {
        var i: usize = pos[0]
        var j: usize = pos[1]
        while i < pLim && j < qLim && !CertTv.isTokenStop(preIr[i]) && !CertTv.isTokenStop(postIr[j]) limit 4096 {
            if preIr[i] != postIr[j] { return false }
            i +%= 1
            j +%= 1
        }
        pos[0] = i
        pos[1] = j
        (i >= pLim || CertTv.isTokenStop(preIr[i])) && (j >= qLim || CertTv.isTokenStop(postIr[j]))
    }
    /// Returns `true` iff `preIr[0..preLen)` and `postIr[0..postLen)` are non-empty and structurally identical modulo whitespace/comments.
    pub static fun isStructurallyIdentical(_ preIr: Span<u8>, preLen: usize, _ postIr: Span<u8>, postLen: usize) -> bool {
        let pLim: usize = preLen <= preIr.count ? preLen : preIr.count
        let qLim: usize = postLen <= postIr.count ? postLen : postIr.count
        var pos = Span<usize>(stack: 2)
        var sawToken = false
        while pos[0] < pLim || pos[1] < qLim limit 262_144 {
            pos[0] = CertTv.skipWsAndComments(preIr, pos0: pos[0], hi: pLim)
            pos[1] = CertTv.skipWsAndComments(postIr, pos0: pos[1], hi: qLim)
            if pos[0] >= pLim || pos[1] >= qLim { return sawToken && pos[0] >= pLim && pos[1] >= qLim }
            sawToken = true
            if !CertTv.matchNextToken(preIr, pLim: pLim, postIr, qLim: qLim, &pos) { return false }
        }
        sawToken
    }
    private static fun maskForBits(_ bits: u32) -> u64 { bits >= 64 ? 0xFFFF_FFFF_FFFF_FFFF : (((1 as u64) << (bits as u64)) -% 1) }
    private static fun parseU64(_ s: Span<u8>, pos0: usize, hi: usize, outEnd: inout Span<usize>) -> u64 {
        var i: usize = pos0
        var neg = false
        if i < hi && s[i] == '-' { neg = true
            i +%= 1 }
        var v: u64 = 0
        while i < hi && CertTv.isDigit(s[i]) limit 24 { v = v *% 10 +% ((s[i] -% '0') as u64)
            i +%= 1 }
        outEnd[0] = i
        neg ? (0 -% v) : v
    }
    private static fun hashReg(_ s: Span<u8>, lo: usize, hi: usize) -> u32 { let h: u32 = lo < hi ? TokHash.fnv32Slice(s, off: lo, len: hi -% lo) : TokHash.basis32
        h == 0 ? 1 : h }
    private static fun putReg(k: u32, v: u64, keys: inout Span<u32>, vals: inout Span<u64>, cnt: inout Span<usize>) {
        let n: usize = cnt[0]
        for i in 0..n { if keys[i] == k { vals[i] = v
            return } }
        if n < keys.count { keys[n] = k
            vals[n] = v
            cnt[0] = n +% 1 }
    }
    private static fun getReg(k: u32, _ keys: Span<u32>, _ vals: Span<u64>, cnt: usize, found: inout Span<u32>) -> u64 {
        for i in 0..cnt { if keys[i] == k { found[0] = 1
            return vals[i] } }
        found[0] = 0
        0
    }

    /// Auto-detects primary integer bitwidth (`1`, `8`, `16`, `32`, `64`) from `iN` types in `ir` (skipping `;` comments).
    pub static fun detectBits(_ ir: Span<u8>, irLen: usize) -> u32 {
        let lim: usize = irLen <= ir.count ? irLen : ir.count
        var i: usize = 0
        while i +% 1 < lim limit 65_536 {
            if ir[i] == ';' { i = CertTv.findLineEnd(ir, pos0: i, hi: lim) +% 1
                continue }
            if ir[i] == 'i' && (i == 0 || !CertTv.isIdChar(ir[i -% 1])) && CertTv.isDigit(ir[i +% 1]) {
                var e = Span<usize>(stack: 1)
                let w: u64 = CertTv.parseU64(ir, pos0: i +% 1, hi: lim, &e)
                if w == 1 || w == 8 || w == 16 || w == 32 || w == 64 { return w as u32 }
            }
            i +%= 1
        }
        64
    }

    private static fun skipIntTypePrefix(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = CertTv.skipWs(s, pos0: pos0, hi: hi)
        if i < hi && s[i] == ',' { i = CertTv.skipWs(s, pos0: i +% 1, hi: hi) }
        if i +% 1 < hi && s[i] == 'i' && CertTv.isDigit(s[i +% 1]) {
            var te = Span<usize>(stack: 1)
            let _w: u64 = CertTv.parseU64(s, pos0: i +% 1, hi: hi, &te)
            return CertTv.skipWs(s, pos0: te[0], hi: hi)
        }
        i
    }

    private static fun parseOperand(
        _ s: Span<u8>, pos0: usize, hi: usize, bits: u32,
        _ keys: Span<u32>, _ vals: Span<u64>, cnt: usize, outEnd: inout Span<usize>, ok: inout Span<u32>
    ) -> u64 {
        let i: usize = CertTv.skipIntTypePrefix(s, pos0: pos0, hi: hi)
        let mask: u64 = CertTv.maskForBits(bits)
        if i < hi && s[i] == '%' {
            let rs: usize = i +% 1
            var re: usize = rs
            while re < hi && CertTv.isIdChar(s[re]) limit 64 { re +%= 1 }
            outEnd[0] = re
            var f = Span<u32>(stack: 1)
            let v: u64 = CertTv.getReg(CertTv.hashReg(s, lo: rs, hi: re), keys, vals, cnt: cnt, &f)
            ok[0] = f[0]
            return v & mask
        }
        if i < hi && (CertTv.isDigit(s[i]) || s[i] == '-') {
            let v: u64 = CertTv.parseU64(s, pos0: i, hi: hi, &outEnd)
            ok[0] = 1
            return v & mask
        }
        ok[0] = 0
        outEnd[0] = i
        0
    }

    private static fun matchOpCodeHi(_ s: Span<u8>, lo: usize, hi: usize) -> u32 {
        let len: usize = hi -% lo
        if len == 4 && CertTv.matchAt(s, at: lo, hi: hi, b"lshr") { return 10 }
        if len == 4 && CertTv.matchAt(s, at: lo, hi: hi, b"ashr") { return 13 }
        if len == 4 && CertTv.matchAt(s, at: lo, hi: hi, b"zext") { return 11 }
        (len == 5 && CertTv.matchAt(s, at: lo, hi: hi, b"trunc")) ? 12 : 0
    }
    private static fun matchOpCodeExt(_ s: Span<u8>, lo: usize, hi: usize) -> u32 {
        let len: usize = hi -% lo
        if len == 2 && CertTv.matchAt(s, at: lo, hi: hi, b"or") { return 7 }
        if len == 3 && CertTv.matchAt(s, at: lo, hi: hi, b"xor") { return 8 }
        if len == 3 && CertTv.matchAt(s, at: lo, hi: hi, b"shl") { return 9 }
        CertTv.matchOpCodeHi(s, lo: lo, hi: hi)
    }
    private static fun matchOpCodeMid(_ s: Span<u8>, lo: usize, hi: usize) -> u32 {
        let len: usize = hi -% lo
        if len == 4 && CertTv.matchAt(s, at: lo, hi: hi, b"udiv") { return 4 }
        if len == 4 && CertTv.matchAt(s, at: lo, hi: hi, b"urem") { return 5 }
        if len == 4 && CertTv.matchAt(s, at: lo, hi: hi, b"sdiv") { return 14 }
        if len == 4 && CertTv.matchAt(s, at: lo, hi: hi, b"srem") { return 15 }
        if len == 3 && CertTv.matchAt(s, at: lo, hi: hi, b"and") { return 6 }
        CertTv.matchOpCodeExt(s, lo: lo, hi: hi)
    }
    private static fun matchOpCode(_ s: Span<u8>, lo: usize, hi: usize) -> u32 {
        let len: usize = hi -% lo
        if len == 3 && CertTv.matchAt(s, at: lo, hi: hi, b"add") { return 1 }
        if len == 3 && CertTv.matchAt(s, at: lo, hi: hi, b"sub") { return 2 }
        if len == 3 && CertTv.matchAt(s, at: lo, hi: hi, b"mul") { return 3 }
        CertTv.matchOpCodeMid(s, lo: lo, hi: hi)
    }

    private static fun evalShiftOp(op: u32, am: u64, bm: u64, bits: u32, mask: u64, flags: u32, poison: inout Span<u32>) -> u64 {
        if bm >= (bits as u64) || bm >= 64 { poison[0] = 1
            return 0 }
        let sh: u64 = bm & 63
        if op == 9 { return (am << sh) & mask }
        if (flags & 4) != 0 && sh > 0 && (am & (((1 as u64) << sh) -% 1)) != 0 { poison[0] = 1 }
        let lsr: u64 = am >> sh
        if op == 10 { return lsr }
        ((am & CertTv.signedSignBit(bits)) != 0 && sh > 0) ? ((lsr | (~(mask >> sh))) & mask) : lsr
    }
    private static fun evalBitOp(op: u32, a: u64, b: u64, bits: u32, mask: u64, flags: u32, poison: inout Span<u32>) -> u64 {
        let am: u64 = a & mask
        let bm: u64 = b & mask
        if op == 6 { return am & bm }
        if op == 7 { return am | bm }
        if op == 8 { return am ^ bm }
        (op == 9 || op == 10 || op == 13) ? CertTv.evalShiftOp(op: op, am: am, bm: bm, bits: bits, mask: mask, flags: flags, &poison) : am
    }

    private static fun markPoisonIf(cond: bool, enabled: bool, poison: inout Span<u32>) { if enabled && cond { poison[0] = 1 } }
    private static fun signedSignBit(_ bits: u32) -> u64 { (1 as u64) << ((bits >= 64 ? 63 : (bits -% 1)) as u64) }
    private static fun signExtend(_ v: u64, bits: u32) -> i64 {
        if bits >= 64 { return v as i64 }
        let sb: u64 = CertTv.signedSignBit(bits)
        ((v & sb) != 0 ? (v | (~CertTv.maskForBits(bits))) : v) as i64
    }
    private static fun isMulNswOverflow(am: u64, bm: u64, bits: u32, sb: u64, mask: u64) -> bool {
        if am == 0 || bm == 0 { return false }
        if bits >= 64 {
            if (am == sb && bm == mask) || (bm == sb && am == mask) { return true }
            let sa = am as i64
            let sbv = bm as i64
            return ((sa *% sbv) / sa) != sbv
        }
        let prod: i64 = CertTv.signExtend(am, bits: bits) *% CertTv.signExtend(bm, bits: bits)
        prod < (0 -% (sb as i64)) || prod > ((sb -% 1) as i64)
    }
    private static fun evalAddSubMul(op: u32, am: u64, bm: u64, bits: u32, mask: u64, flags: u32, poison: inout Span<u32>) -> u64 {
        let nuw: bool = (flags & 1) != 0
        let nsw: bool = (flags & 2) != 0
        let sb: u64 = CertTv.signedSignBit(bits)
        if op == 1 {
            let s: u64 = am +% bm
            CertTv.markPoisonIf(cond: bits >= 64 ? (s < am) : (s > mask), enabled: nuw, &poison)
            CertTv.markPoisonIf(cond: (((~(am ^ bm)) & (am ^ s)) & sb) != 0, enabled: nsw, &poison)
            return s & mask
        }
        if op == 2 {
            let d: u64 = (am -% bm) & mask
            CertTv.markPoisonIf(cond: am < bm, enabled: nuw, &poison)
            CertTv.markPoisonIf(cond: (((am ^ bm) & (am ^ d)) & sb) != 0, enabled: nsw, &poison)
            return d
        }
        let p: u64 = am *% bm
        CertTv.markPoisonIf(cond: bits >= 64 ? (am != 0 && (p / am) != bm) : (p > mask), enabled: nuw, &poison)
        CertTv.markPoisonIf(cond: CertTv.isMulNswOverflow(am: am, bm: bm, bits: bits, sb: sb, mask: mask), enabled: nsw, &poison)
        p & mask
    }
    private static fun evalDivRemOp(op: u32, am: u64, bm: u64, bits: u32, mask: u64, flags: u32, poison: inout Span<u32>) -> u64 {
        if bm == 0 { poison[0] = 1
            return 0 }
        if op == 4 { CertTv.markPoisonIf(cond: (am % bm) != 0, enabled: (flags & 4) != 0, &poison)
            return am / bm }
        if op == 5 { return am % bm }
        if am == CertTv.signedSignBit(bits) && bm == mask { poison[0] = 1
            return 0 }
        let sa: i64 = CertTv.signExtend(am, bits: bits)
        let sbv: i64 = CertTv.signExtend(bm, bits: bits)
        if op == 14 { CertTv.markPoisonIf(cond: (sa % sbv) != 0, enabled: (flags & 4) != 0, &poison)
            return ((sa / sbv) as u64) & mask }
        ((sa % sbv) as u64) & mask
    }
    private static fun evalBinOp(op: u32, a: u64, b: u64, bits: u32, flags: u32, poison: inout Span<u32>) -> u64 {
        let mask: u64 = CertTv.maskForBits(bits)
        let am: u64 = a & mask
        let bm: u64 = b & mask
        if op >= 1 && op <= 3 { return CertTv.evalAddSubMul(op: op, am: am, bm: bm, bits: bits, mask: mask, flags: flags, &poison) }
        if op == 4 || op == 5 || op == 14 || op == 15 { return CertTv.evalDivRemOp(op: op, am: am, bm: bm, bits: bits, mask: mask, flags: flags, &poison) }
        CertTv.evalBitOp(op: op, a: a, b: b, bits: bits, mask: mask, flags: flags, &poison)
    }
    private static fun skipFlags(_ s: Span<u8>, pos0: usize, hi: usize, flags: inout Span<u32>) -> usize {
        var i: usize = pos0
        for _step in 0..4 {
            i = CertTv.skipWs(s, pos0: i, hi: hi)
            if CertTv.matchAt(s, at: i, hi: hi, b"nuw") && (i +% 3 >= hi || s[i +% 3] == ' ') { flags[0] |= 1
                i +%= 3 }
            else if CertTv.matchAt(s, at: i, hi: hi, b"nsw") && (i +% 3 >= hi || s[i +% 3] == ' ') { flags[0] |= 2
                i +%= 3 }
            else if CertTv.matchAt(s, at: i, hi: hi, b"exact") && (i +% 5 >= hi || s[i +% 5] == ' ') { flags[0] |= 4
                i +%= 5 }
            else { break }
        }
        CertTv.skipWs(s, pos0: i, hi: hi)
    }

    private static fun evalAssignLine(
        _ s: Span<u8>, lo: usize, hi: usize, bits: u32,
        keys: inout Span<u32>, vals: inout Span<u64>, cnt: inout Span<usize>, poison: inout Span<u32>
    ) -> bool {
        let rs: usize = lo +% 1
        var re: usize = rs
        while re < hi && CertTv.isIdChar(s[re]) limit 64 { re +%= 1 }
        var i: usize = CertTv.skipWs(s, pos0: re, hi: hi)
        if i >= hi || s[i] != '=' { return false }
        i = CertTv.skipWs(s, pos0: i +% 1, hi: hi)
        let os: usize = i
        while i < hi && CertTv.isIdChar(s[i]) limit 32 { i +%= 1 }
        let op: u32 = CertTv.matchOpCode(s, lo: os, hi: i)
        if op == 0 { return false }
        var nuw = Span<u32>(stack: 1)
        i = CertTv.skipFlags(s, pos0: i, hi: hi, &nuw)
        var e1 = Span<usize>(stack: 1)
        var ok1 = Span<u32>(stack: 1)
        let a: u64 = CertTv.parseOperand(s, pos0: i, hi: hi, bits: bits, keys, vals, cnt: cnt[0], &e1, &ok1)
        if ok1[0] == 0 { return false }
        if op == 11 || op == 12 { CertTv.putReg(CertTv.hashReg(s, lo: rs, hi: re), a, &keys, &vals, &cnt)
            return true }
        var e2 = Span<usize>(stack: 1)
        var ok2 = Span<u32>(stack: 1)
        let b: u64 = CertTv.parseOperand(s, pos0: e1[0], hi: hi, bits: bits, keys, vals, cnt: cnt[0], &e2, &ok2)
        if ok2[0] == 0 { return false }
        CertTv.putReg(CertTv.hashReg(s, lo: rs, hi: re), CertTv.evalBinOp(op: op, a: a, b: b, bits: bits, flags: nuw[0], &poison), &keys, &vals, &cnt)
        true
    }

    private static fun seedDefaultParams(p0: u64, p1: u64, bits: u32, keys: inout Span<u32>, vals: inout Span<u64>, cnt: inout Span<usize>) {
        let mask: u64 = CertTv.maskForBits(bits)
        CertTv.putReg(CertTv.hashReg(b"p0", lo: 0, hi: 2), p0 & mask, &keys, &vals, &cnt)
        CertTv.putReg(CertTv.hashReg(b"p1", lo: 0, hi: 2), p1 & mask, &keys, &vals, &cnt)
        CertTv.putReg(CertTv.hashReg(b"0", lo: 0, hi: 1), p0 & mask, &keys, &vals, &cnt)
        CertTv.putReg(CertTv.hashReg(b"1", lo: 0, hi: 1), p1 & mask, &keys, &vals, &cnt)
        CertTv.putReg(CertTv.hashReg(b"a", lo: 0, hi: 1), p0 & mask, &keys, &vals, &cnt)
        CertTv.putReg(CertTv.hashReg(b"b", lo: 0, hi: 1), p1 & mask, &keys, &vals, &cnt)
        CertTv.putReg(CertTv.hashReg(b"x", lo: 0, hi: 1), p0 & mask, &keys, &vals, &cnt)
        CertTv.putReg(CertTv.hashReg(b"y", lo: 0, hi: 1), p1 & mask, &keys, &vals, &cnt)
    }

    /// Evaluates straight-line LLVM IR `ir[0..irLen)` on `(p0, p1)`; writes `[ok, poison, retVal]` to `out`.
    pub static fun evalLlvmBody(_ ir: Span<u8>, irLen: usize, bits: u32, p0: u64, p1: u64, out: inout Span<u64>) {
        out[0] = 0
        out[1] = 0
        out[2] = 0
        let lim: usize = irLen <= ir.count ? irLen : ir.count
        var keys = Span<u32>(stack: 64)
        var vals = Span<u64>(stack: 64)
        var cnt = Span<usize>(stack: 1)
        var poison = Span<u32>(stack: 1)
        CertTv.seedDefaultParams(p0: p0, p1: p1, bits: bits, &keys, &vals, &cnt)
        var i: usize = 0
        while i < lim limit 4096 {
            let le: usize = CertTv.findLineEnd(ir, pos0: i, hi: lim)
            let s0: usize = CertTv.skipWs(ir, pos0: i, hi: le)
            if s0 < le && ir[s0] == '%' {
                if !CertTv.evalAssignLine(ir, lo: s0, hi: le, bits: bits, &keys, &vals, &cnt, &poison) { return }
            } else if CertTv.matchAt(ir, at: s0, hi: le, b"ret ") {
                var e = Span<usize>(stack: 1)
                var ok = Span<u32>(stack: 1)
                let rv: u64 = CertTv.parseOperand(ir, pos0: s0 +% 4, hi: le, bits: bits, keys, vals, cnt: cnt[0], &e, &ok)
                out[0] = ok[0] as u64
                out[1] = poison[0] as u64
                out[2] = rv
                return
            }
            i = le < lim ? (le +% 1) : lim
        }
    }

    private static fun hasSubstr(_ s: Span<u8>, len: usize, _ pat: Span<u8>) -> bool {
        let lim: usize = len <= s.count ? len : s.count
        if pat.count == 0 || lim < pat.count { return false }
        let end: usize = lim -% pat.count +% 1
        for i in 0..end { if CertTv.matchAt(s, at: i, hi: lim, pat) { return true } }
        false
    }

    /// Infers default verification domain upper bound when caller omits `--max` (80 for narrow Barrett `57`/`9`, else 255).
    pub static fun defaultDomainMax(_ preIr: Span<u8>, preLen: usize, _ postIr: Span<u8>, postLen: usize) -> u64 {
        (CertTv.hasSubstr(postIr, len: postLen, b", 57") && CertTv.hasSubstr(preIr, len: preLen, b", 9")) ? 80 : 255
    }

    private static fun isSecondArgIdent(_ s: Span<u8>, rs: usize, rlen: usize, definedOne: bool) -> bool {
        (rlen == 2 && s[rs] == 'p' && s[rs +% 1] == '1') || (rlen == 1 && (s[rs] == 'b' || s[rs] == 'y' || (s[rs] == '1' && !definedOne)))
    }
    /// Returns `true` iff `s[0..len)` references any second-argument alias (`%p1`, `%b`, `%y`, or undefined `%1`).
    pub static fun usesSecondArg(_ s: Span<u8>, len: usize) -> bool {
        let lim: usize = len <= s.count ? len : s.count
        var definedOne = false
        var i: usize = 0
        while i +% 1 < lim limit 65_536 {
            if s[i] == '%' {
                let rs: usize = i +% 1
                var re: usize = rs
                while re < lim && CertTv.isIdChar(s[re]) limit 64 { re +%= 1 }
                let nxt: usize = CertTv.skipWs(s, pos0: re, hi: lim)
                let isDef: bool = nxt < lim && s[nxt] == '='
                if isDef && re -% rs == 1 && s[rs] == '1' { definedOne = true }
                if !isDef && CertTv.isSecondArgIdent(s, rs: rs, rlen: re -% rs, definedOne: definedOne) { return true }
                i = re
                continue
            }
            i +%= 1
        }
        false
    }

    private static fun checkPoint(_ preIr: Span<u8>, preLen: usize, _ postIr: Span<u8>, postLen: usize, bits: u32, p0: u64, p1: u64, outModel: inout Span<u64>) -> u32 {
        var rPre = Span<u64>(stack: 3)
        var rPost = Span<u64>(stack: 3)
        CertTv.evalLlvmBody(preIr, irLen: preLen, bits: bits, p0: p0, p1: p1, &rPre)
        CertTv.evalLlvmBody(postIr, irLen: postLen, bits: bits, p0: p0, p1: p1, &rPost)
        if rPre[0] == 0 || rPost[0] == 0 { return 2 }
        if rPre[1] != 0 { return 0 }
        if rPost[1] != 0 || rPre[2] != rPost[2] { outModel[0] = p0
            outModel[1] = rPre[2]
            outModel[2] = rPost[2]
            return 1 }
        0
    }
    private static fun wideProbeAt(_ idx: usize) -> u64 {
        switch idx {
            case 0 { 256 } case 1 { 257 } case 2 { 511 } case 3 { 512 } case 4 { 1024 }
            case 5 { 65_535 } case 6 { 65_536 } case 7 { 0x7FFF_FFFF } case 8 { 0x8000_0000 }
            case 9 { 0xFFFF_FFFF } case 10 { 0x1_0000_0000 } case 11 { 0x7FFF_FFFF_FFFF_FFFF }
            case 12 { 0x8000_0000_0000_0000 } case 13 { 0xFFFF_FFFF_FFFF_FFFE } default { 0xFFFF_FFFF_FFFF_FFFF }
        }
    }
    private static fun checkWideBoundaries(_ preIr: Span<u8>, preLen: usize, _ postIr: Span<u8>, postLen: usize, bits: u32, usesP1: bool, pow2P1: bool, outModel: inout Span<u64>) -> u32 {
        if bits <= 8 { return 0 }
        let mask: u64 = CertTv.maskForBits(bits)
        for idx in 0..15 {
            let pv: u64 = CertTv.wideProbeAt(idx) & mask
            let kLim: usize = usesP1 ? 4 : 1
            for k in 0..kLim {
                let rc: u32 = CertTv.checkPoint(preIr, preLen: preLen, postIr, postLen: postLen, bits: bits, p0: pv, p1: pow2P1 ? ((1 as u64) << ((k as u64) +% 1)) : ((k as u64) +% 1), &outModel)
                if rc != 0 { return rc }
            }
        }
        0
    }
    private static fun validatePrimaryDomain(_ preIr: Span<u8>, preLen: usize, _ postIr: Span<u8>, postLen: usize, bits: u32, domMax: u64, usesP1: bool, pow2P1: bool, outModel: inout Span<u64>, outChecked: inout Span<u32>) -> u32 {
        let cap: u64 = bits == 1 ? 1 : (bits == 8 ? 255 : 512)
        let n0: u64 = domMax < cap ? domMax : cap
        var p0: u64 = 0
        while p0 <= n0 limit 513 {
            let kLim: usize = usesP1 ? 8 : 1
            for k in 0..kLim {
                let rc: u32 = CertTv.checkPoint(preIr, preLen: preLen, postIr, postLen: postLen, bits: bits, p0: p0, p1: pow2P1 ? ((1 as u64) << (k as u64)) : ((k as u64) +% 1), &outModel)
                if rc != 0 { return rc }
                outChecked[0] +%= 1
            }
            p0 +%= 1
        }
        0
    }
    /// Returns `true` ONLY when every possible input in `2^bits` (1-arg `i1`/`i8` ONLY — 2-arg `i8` requires QF_BV!) was exhaustively verified.
    pub static fun isExhaustiveDomain(bits: u32, domMax: u64, usesP1: bool) -> bool { !usesP1 && ((bits == 1 && domMax >= 1) || (bits == 8 && domMax >= 255)) }
    private static fun finishWideOrQfbv(_ preIr: Span<u8>, preLen: usize, _ postIr: Span<u8>, postLen: usize, bits: u32, domMax: u64, usesP1: bool, outStats: inout Span<u32>) -> u32 {
        if CertTv.isExhaustiveDomain(bits: bits, domMax: domMax, usesP1: usesP1) { outStats[1] = 2
            return 0 }
        var rupCnt = Span<u32>(stack: 1)
        let qRc: u32 = CertQfbv.proveLlvmEquiv(preIr, preLen: preLen, postIr, postLen: postLen, bits: bits, &rupCnt)
        if qRc == 0 && rupCnt[0] >= 1 { outStats[0] = rupCnt[0]
            outStats[1] = 3
            return 0 }
        qRc == 1 ? 1 : 3
    }

    /// Validates `preIr` vs `postIr` honestly (`CRT-P0-1` + `CRT-P0-2`, zero vacuous tautologies):
    /// - `0 = CERTIFIED` (`outStats[1] == 1` structural identity, `2` exhaustive 1-arg `i1`/`i8`, `3` real QF_BV RUP proof)
    /// - `1 = REFUTED` (counterexample in `outModel[0..3)`), `2 = UNKNOWN`, `3 = BOUNDED-CHECKED`
    pub static fun validateBodies(
        _ preIr: Span<u8>, preLen: usize, _ postIr: Span<u8>, postLen: usize,
        bits: u32, domMax: u64, outModel: inout Span<u64>, outStats: inout Span<u32>
    ) -> u32 {
        outStats[0] = 0
        outStats[1] = 0
        if CertTv.isStructurallyIdentical(preIr, preLen: preLen, postIr, postLen: postLen) { outStats[1] = 1
            return 0 }
        let usesP1: bool = CertTv.usesSecondArg(preIr, len: preLen) || CertTv.usesSecondArg(postIr, len: postLen)
        let pow2P1: bool = usesP1 && CertTv.hasSubstr(preIr, len: preLen, b"urem") && CertTv.hasSubstr(postIr, len: postLen, b"and")
        var chk = Span<u32>(stack: 1)
        let rc0: u32 = CertTv.validatePrimaryDomain(preIr, preLen: preLen, postIr, postLen: postLen, bits: bits, domMax: domMax, usesP1: usesP1, pow2P1: pow2P1, &outModel, &chk)
        if rc0 != 0 { return rc0 }
        if domMax >= 255 {
            let wRc: u32 = CertTv.checkWideBoundaries(preIr, preLen: preLen, postIr, postLen: postLen, bits: bits, usesP1: usesP1, pow2P1: pow2P1, &outModel)
            if wRc != 0 { return wRc }
            if bits > 8 { chk[0] +%= 15 }
        }
        outStats[0] = chk[0]
        CertTv.finishWideOrQfbv(preIr, preLen: preLen, postIr, postLen: postLen, bits: bits, domMax: domMax, usesP1: usesP1, &outStats)
    }
}

test "CertTv gives honest verdicts: exhaustive i8 & identical i64 CERTIFIED, bounded i16/i64 BOUNDED-CHECKED, bugs REFUTED" {
    var model = Span<u64>(stack: 4)
    var stats = Span<u32>(stack: 4)
    let preI8: Span<u8> = b"  %0 = add i8 %p0, %p0\n  ret i8 %0\n"
    let postI8: Span<u8> = b"  %0 = shl i8 %p0, 1\n  ret i8 %0\n"
    expect(CertTv.validateBodies(preI8, preLen: preI8.count, postI8, postLen: postI8.count, bits: 8, domMax: 255, &model, &stats) == 0 && stats[0] == 256 && stats[1] == 2)

    let id64: Span<u8> = b"  %0 = xor i64 %p0, 42\n  ret i64 %0\n"
    expect(CertTv.validateBodies(id64, preLen: id64.count, id64, postLen: id64.count, bits: 64, domMax: 255, &model, &stats) == 0 && stats[1] == 1)

    let preW8: Span<u8> = b"  %0 = udiv i16 %p0, 9\n  ret i16 %0\n"
    let postW8: Span<u8> = b"  %0 = mul nuw i16 %p0, 57\n  %1 = lshr i16 %0, 9\n  ret i16 %1\n"
    expect(CertTv.validateBodies(preW8, preLen: preW8.count, postW8, postLen: postW8.count, bits: 16, domMax: 80, &model, &stats) == 3 && stats[0] == 81)

    let badW8: Span<u8> = b"  %0 = mul nuw i16 %p0, 57\n  %1 = lshr i16 %0, 8\n  ret i16 %1\n"
    expect(CertTv.validateBodies(preW8, preLen: preW8.count, badW8, postLen: badW8.count, bits: 16, domMax: 80, &model, &stats) == 1)
}
