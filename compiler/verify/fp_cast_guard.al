/// Exact IEEE-754 Float-to-Integer Range-Guard Verifier (`E0212`, `proven mod`, C11-seed-safe).
///
/// Prevents `R6-CONF-P0-1` (`ScalarCodec.putF64` silent saturation) and IEEE-754 `2^63 - 1` rounding-up UB:
/// inside `proven mod`, every `f64`/`f32 as <int>` cast requires a dominating finiteness and exact
/// power-of-two range guard (rejecting `x <= 9223372036854775807.0` / `x <= 18446744073709551615.0`
/// because those literals round UP to `2^63` / `2^64` in IEEE-754 `f64`).
///
/// Strictly C11-seed-safe (`pub static fun`, zero `use al.std.*`, zero `Span=[...]`, `no_alloc`, `no_recursion`).
proven mod compiler.verify.fp_cast_guard

use compiler.ast.tok_hash
use compiler.parser.cursor

/// Exact IEEE-754 float-to-integer range-guard checker (`E0212`).
pub struct FpCastGuard {
    pub static fun targetU64() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun targetI64() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun targetU32() -> u32 spec { effects no_alloc, no_recursion } { 3 }
    pub static fun targetI32() -> u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static fun targetU16() -> u32 spec { effects no_alloc, no_recursion } { 5 }
    pub static fun targetI16() -> u32 spec { effects no_alloc, no_recursion } { 6 }
    pub static fun targetU8() -> u32 spec { effects no_alloc, no_recursion } { 7 }
    pub static fun targetI8() -> u32 spec { effects no_alloc, no_recursion } { 8 }

    private static fun isFiniteF64(_ x: f64) -> bool spec { effects no_alloc, no_recursion } { (x - x) == 0.0 }

    private static fun isExactSmallIntSafe(targetKind: u32, lo: f64, hi: f64, strictHi: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        switch targetKind {
            case 5 { lo >= 0.0 && (strictHi ? (hi <= 65536.0) : (hi <= 65535.0)) }
            case 6 { lo >= -32768.0 && (strictHi ? (hi <= 32768.0) : (hi <= 32767.0)) }
            case 7 { lo >= 0.0 && (strictHi ? (hi <= 256.0) : (hi <= 255.0)) }
            case 8 { lo >= -128.0 && (strictHi ? (hi <= 128.0) : (hi <= 127.0)) }
            default { false }
        }
    }

    private static fun powTwo31() -> f64 spec { effects no_alloc, no_recursion } { 32768.0 * 65536.0 }
    private static fun powTwo32() -> f64 spec { effects no_alloc, no_recursion } { 65536.0 * 65536.0 }
    private static fun powTwo63() -> f64 spec { effects no_alloc, no_recursion } { FpCastGuard.powTwo31() * FpCastGuard.powTwo32() }
    private static fun powTwo64() -> f64 spec { effects no_alloc, no_recursion } { FpCastGuard.powTwo32() * FpCastGuard.powTwo32() }

    private static fun isExact32IntSafe(targetKind: u32, isF32: bool, lo: f64, hi: f64, strictHi: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        let p32: f64 = FpCastGuard.powTwo32()
        let p31: f64 = FpCastGuard.powTwo31()
        if targetKind == 3 {
            if lo < 0.0 { return false }
            return strictHi ? (hi <= p32) : (isF32 ? (hi <= p32 - 256.0) : (hi <= p32 - 1.0))
        }
        if lo < 0.0 - p31 { return false }
        strictHi ? (hi <= p31) : (isF32 ? (hi <= p31 - 128.0) : (hi <= p31 - 1.0))
    }

    /// Exact IEEE-754 range safety oracle (`E0212`): returns `true` iff every finite float in `[lo, hi)` (if `strictHi`)
    /// or `[lo, hi]` (if `!strictHi`) fits in `targetKind` without LLVM `fptosi`/`fptoui` poison or C11 UB.
    pub static fun isExactRangeSafe(targetKind: u32, isF32: bool, lo: f64, hi: f64, strictHi: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        if !FpCastGuard.isFiniteF64(lo) || !FpCastGuard.isFiniteF64(hi) || lo > hi { return false }
        if targetKind == 1 {
            let p64: f64 = FpCastGuard.powTwo64()
            return lo >= 0.0 && (strictHi ? (hi <= p64) : (hi < p64))
        }
        if targetKind == 2 {
            let p63: f64 = FpCastGuard.powTwo63()
            return lo >= 0.0 - p63 && (strictHi ? (hi <= p63) : (hi < p63))
        }
        if targetKind == 3 || targetKind == 4 {
            return FpCastGuard.isExact32IntSafe(targetKind: targetKind, isF32: isF32, lo: lo, hi: hi, strictHi: strictHi)
        }
        FpCastGuard.isExactSmallIntSafe(targetKind: targetKind, lo: lo, hi: hi, strictHi: strictHi)
    }

    private static fun tokEq(_ src: Span<u8>, _ tok: u64, _ pat: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        let len: usize = tokenLength(tok)
        let off: usize = tokenOffset(tok)
        if len != pat.count || off > src.count || len > src.count -% off { return false }
        for i in 0..pat.count {
            if src[off +% i] != pat[i] { return false }
        }
        true
    }

    private static fun hashTok(_ src: Span<u8>, _ tok: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if off > src.count || len > src.count -% off { return 0 }
        let h: u64 = TokHash.fnv64Slice(src, off: off, len: len)
        h == 0 ? 1 : h
    }

    private static fun isProvenModule(_ src: Span<u8>, _ tokens: Span<u64>) -> bool
    spec { effects no_alloc, no_recursion } {
        var i: usize = 0
        while i < tokens.count limit 32 {
            if tokenKind(tokens[i]) == 1 {
                return i > 0 && FpCastGuard.tokEq(src, tokens[i -% 1], b"proven")
            }
            i +%= 1
        }
        false
    }

    private static fun intTargetKind(_ src: Span<u8>, _ tok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if tokenKind(tok) != 25 { return 0 }
        if FpCastGuard.tokEq(src, tok, b"u64") || FpCastGuard.tokEq(src, tok, b"usize") { return 1 }
        if FpCastGuard.tokEq(src, tok, b"i64") || FpCastGuard.tokEq(src, tok, b"isize") { return 2 }
        if FpCastGuard.tokEq(src, tok, b"u32") { return 3 }
        if FpCastGuard.tokEq(src, tok, b"i32") { return 4 }
        if FpCastGuard.tokEq(src, tok, b"u16") { return 5 }
        if FpCastGuard.tokEq(src, tok, b"i16") { return 6 }
        if FpCastGuard.tokEq(src, tok, b"u8") { return 7 }
        if FpCastGuard.tokEq(src, tok, b"i8") { return 8 }
        0
    }

    private static fun isFloatTypeTok(_ src: Span<u8>, _ tok: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        tokenKind(tok) == 25 && (FpCastGuard.tokEq(src, tok, b"f64") || FpCastGuard.tokEq(src, tok, b"f32"))
    }

    private static fun findOrAddFloatVar(_ h: u64, vars: inout Span<u64>, countBox: inout Span<usize>, add: bool) -> usize
    spec { effects no_alloc, no_recursion; requires countBox.count >= 1 } {
        let cnt: usize = countBox[0]
        for i in 0..cnt {
            if i < vars.count && vars[i] == h { return i }
        }
        if add && cnt < vars.count {
            vars[cnt] = h
            countBox[0] = cnt +% 1
            return cnt
        }
        vars.count
    }

    private static fun isRounded32Literal(_ src: Span<u8>, _ tokens: Span<u64>, rhsIdx: usize, isF32: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        let t: u64 = tokens[rhsIdx]
        if FpCastGuard.tokEq(src, t, b"2147483648.0") || FpCastGuard.tokEq(src, t, b"4294967296.0") { return true }
        if !isF32 { return false }
        if FpCastGuard.tokEq(src, t, b"2147483647.0") || FpCastGuard.tokEq(src, t, b"4294967295.0") { return true }
        rhsIdx +% 2 < tokens.count && FpCastGuard.tokEq(src, tokens[rhsIdx +% 2], b"max")
            && (FpCastGuard.tokEq(src, t, b"i32") || FpCastGuard.tokEq(src, t, b"u32"))
    }

    /// Rejects non-strict `<= 9223372036854775807.0` / `<= 18446744073709551615.0` / `<= 2147483648.0` /
    /// `<= 4294967296.0` (and `f32` `<= 2147483647.0` / `<= 4294967295.0` / `i32.max` / `u32.max`) that round UP!
    private static fun isRoundedUpMaxLiteral(_ src: Span<u8>, _ tokens: Span<u64>, rhsIdx: usize, isF32: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        if rhsIdx >= tokens.count { return true }
        let t: u64 = tokens[rhsIdx]
        if FpCastGuard.tokEq(src, t, b"9223372036854775807.0")
            || FpCastGuard.tokEq(src, t, b"18446744073709551615.0")
            || FpCastGuard.tokEq(src, t, b"9223372036854775808.0")
            || FpCastGuard.tokEq(src, t, b"18446744073709551616.0") {
            return true
        }
        if rhsIdx +% 2 < tokens.count && FpCastGuard.tokEq(src, tokens[rhsIdx +% 2], b"max")
            && (FpCastGuard.tokEq(src, t, b"i64") || FpCastGuard.tokEq(src, t, b"u64")) {
            return true
        }
        FpCastGuard.isRounded32Literal(src, tokens, rhsIdx: rhsIdx, isF32: isF32)
    }

    private static fun recordGuardOnVar(
        _ src: Span<u8>, _ tokens: Span<u64>, at i: usize,
        _ vars: Span<u64>, vCnt: usize, masks: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion } {
        if i +% 2 >= tokens.count || tokenKind(tokens[i]) != 25 { return }
        let h: u64 = FpCastGuard.hashTok(src, tokens[i])
        var slot: usize = vars.count
        for k in 0..vCnt {
            if k < vars.count && vars[k] == h {
                slot = k
                break
            }
        }
        if slot >= masks.count { return }
        let op: u64 = tokens[i +% 1]
        if FpCastGuard.tokEq(src, op, b">=") || FpCastGuard.tokEq(src, op, b">") {
            masks[slot] |= 1
            return
        }
        if FpCastGuard.tokEq(src, op, b"<") {
            masks[slot] |= 2
            return
        }
        if FpCastGuard.tokEq(src, op, b"<=") && !FpCastGuard.isRoundedUpMaxLiteral(src, tokens, rhsIdx: i +% 2, isF32: (masks[slot] & 4) != 0) {
            masks[slot] |= 2
        }
    }

    private static fun resetScope(countBox: inout Span<usize>, masks: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires countBox.count >= 1 } {
        countBox[0] = 0
        for i in 0..masks.count {
            masks[i] = 0
        }
    }

    private static fun isLocalIdentBeforeAs(_ tokens: Span<u64>, at i: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        i > 0 && i +% 1 < tokens.count && tokenKind(tokens[i]) == 21
            && tokenKind(tokens[i -% 1]) == 25 && !(i >= 2 && tokenKind(tokens[i -% 2]) == 42)
    }

    private static fun auditCastAt(
        _ src: Span<u8>, _ tokens: Span<u64>, at i: usize,
        _ vars: Span<u64>, vCnt: usize, _ masks: Span<u32>, outFirstOff: inout Span<usize>
    ) -> u32
    spec { effects no_alloc, no_recursion } {
        if !FpCastGuard.isLocalIdentBeforeAs(tokens, at: i) || FpCastGuard.intTargetKind(src, tokens[i +% 1]) == 0 { return 0 }
        let h: u64 = FpCastGuard.hashTok(src, tokens[i -% 1])
        for k in 0..vCnt {
            if k < vars.count && vars[k] == h {
                if (masks[k] & 3) == 3 { return 0 }
                if outFirstOff.count >= 1 && outFirstOff[0] == 0 {
                    outFirstOff[0] = tokenOffset(tokens[i])
                }
                return 1
            }
        }
        0
    }

    private static fun isTopTestTok(_ src: Span<u8>, _ tok: u64, depth: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        depth == 0 && tokenKind(tok) == 25 && (FpCastGuard.tokEq(src, tok, b"test") || FpCastGuard.tokEq(src, tok, b"suite"))
    }

    private static fun isClampedFloatInit(_ src: Span<u8>, _ tokens: Span<u64>, at i: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if i +% 6 >= tokens.count || !FpCastGuard.tokEq(src, tokens[i +% 2], b"=") { return false }
        let modOk: bool = FpCastGuard.tokEq(src, tokens[i +% 3], b"FloatMath") || FpCastGuard.tokEq(src, tokens[i +% 3], b"Float64Math")
        modOk && tokenKind(tokens[i +% 4]) == 42 && FpCastGuard.tokEq(src, tokens[i +% 5], b"clamp") && tokenKind(tokens[i +% 6]) == 35
    }

    private static fun maybeTrackFloatDecl(
        _ src: Span<u8>, _ tokens: Span<u64>, at i: usize, vars: inout Span<u64>, countBox: inout Span<usize>, masks: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires countBox.count >= 1 } {
        if i > 0 && i +% 1 < tokens.count && tokenKind(tokens[i]) == 41
            && tokenKind(tokens[i -% 1]) == 25 && FpCastGuard.isFloatTypeTok(src, tokens[i +% 1]) {
            let s: usize = FpCastGuard.findOrAddFloatVar(FpCastGuard.hashTok(src, tokens[i -% 1]), &vars, &countBox, add: true)
            if s < masks.count {
                if FpCastGuard.tokEq(src, tokens[i +% 1], b"f32") { masks[s] |= 4 }
                if FpCastGuard.isClampedFloatInit(src, tokens, at: i) { masks[s] |= 3 }
            }
        }
    }

    /// Audits a `proven mod` token stream for unguarded or IEEE-754-rounded float-to-integer casts (`E0212`).
    /// Returns the number of unguarded casts (`0` if clean or non-`proven` module) and stores the first offset in `outFirstOff[0]`.
    pub static fun checkModuleFpCasts(_ src: Span<u8>, _ tokens: Span<u64>, outFirstOff: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion } {
        if outFirstOff.count >= 1 { outFirstOff[0] = 0 }
        if !FpCastGuard.isProvenModule(src, tokens) { return 0 }
        var vars = Span<u64>(stack: 64)
        var masks = Span<u32>(stack: 64)
        var countBox = Span<usize>(stack: 1)
        countBox[0] = 0
        var violations: u32 = 0
        var depth: u32 = 0
        for i in 0..tokens.count {
            let tk: u8 = tokenKind(tokens[i])
            if FpCastGuard.isTopTestTok(src, tokens[i], depth: depth) { break }
            if tk == 33 { depth +%= 1 }
            else if tk == 34 && depth > 0 { depth -%= 1 }
            if tk == 4 { FpCastGuard.resetScope(&countBox, &masks) }
            FpCastGuard.maybeTrackFloatDecl(src, tokens, at: i, &vars, &countBox, &masks)
            FpCastGuard.recordGuardOnVar(src, tokens, at: i, vars, vCnt: countBox[0], &masks)
            violations +%= FpCastGuard.auditCastAt(src, tokens, at: i, vars, vCnt: countBox[0], masks, &outFirstOff)
        }
        violations
    }
}

suite "compiler.verify.fp_cast_guard — E0212 Exact IEEE-754 Float-to-Int Range Guards" {
    test "isExactRangeSafe enforces exact power-of-two bounds and rejects IEEE-754 2^63-1 / 2^64-1 round-up UB" {
        expect(FpCastGuard.isExactRangeSafe(targetKind: FpCastGuard.targetU64(), isF32: false, lo: 0.0, hi: 18446744073709551616.0, strictHi: true))
        expect(!FpCastGuard.isExactRangeSafe(targetKind: FpCastGuard.targetU64(), isF32: false, lo: 0.0, hi: 18446744073709551615.0, strictHi: false))
        expect(!FpCastGuard.isExactRangeSafe(targetKind: FpCastGuard.targetU64(), isF32: false, lo: -1.0, hi: 100.0, strictHi: true))
        expect(FpCastGuard.isExactRangeSafe(targetKind: FpCastGuard.targetI64(), isF32: false, lo: -9223372036854775808.0, hi: 9223372036854775808.0, strictHi: true))
        expect(!FpCastGuard.isExactRangeSafe(targetKind: FpCastGuard.targetI64(), isF32: false, lo: -9223372036854775808.0, hi: 9223372036854775807.0, strictHi: false))
        expect(FpCastGuard.isExactRangeSafe(targetKind: FpCastGuard.targetI32(), isF32: true, lo: -2147483648.0, hi: 2147483648.0, strictHi: true))
        expect(!FpCastGuard.isExactRangeSafe(targetKind: FpCastGuard.targetI32(), isF32: true, lo: -2147483648.0, hi: 2147483647.0, strictHi: false))
        let nanVal: f64 = 0.0 / 0.0
        expect(!FpCastGuard.isExactRangeSafe(targetKind: FpCastGuard.targetU64(), isF32: false, lo: nanVal, hi: 10.0, strictHi: true))
    }

    test "checkModuleFpCasts rejects unguarded and rounded-up <= 2^63-1 casts while accepting exact guards" {
        let badSrc: Span<u8> = "proven mod m fun f(x: f64) { if x >= 0.0 && x <= 9223372036854775807.0 { x as i64 } }"
        var badToks = Span<u64>(stack: 16)
        badToks[0] = ((25 as u64) << 56) | ((6 as u64) << 32) | 0
        badToks[1] = ((1 as u64) << 56) | ((3 as u64) << 32) | 7
        badToks[2] = ((25 as u64) << 56) | ((1 as u64) << 32) | 11
        badToks[3] = ((4 as u64) << 56) | ((3 as u64) << 32) | 13
        badToks[4] = ((25 as u64) << 56) | ((1 as u64) << 32) | 19
        badToks[5] = ((41 as u64) << 56) | ((1 as u64) << 32) | 20
        badToks[6] = ((25 as u64) << 56) | ((3 as u64) << 32) | 22
        badToks[7] = ((25 as u64) << 56) | ((1 as u64) << 32) | 32
        badToks[8] = ((62 as u64) << 56) | ((2 as u64) << 32) | 34
        badToks[9] = ((26 as u64) << 56) | ((3 as u64) << 32) | 37
        badToks[10] = ((25 as u64) << 56) | ((1 as u64) << 32) | 44
        badToks[11] = ((60 as u64) << 56) | ((2 as u64) << 32) | 46
        badToks[12] = ((26 as u64) << 56) | ((21 as u64) << 32) | 49
        badToks[13] = ((25 as u64) << 56) | ((1 as u64) << 32) | 73
        badToks[14] = ((21 as u64) << 56) | ((2 as u64) << 32) | 75
        badToks[15] = ((25 as u64) << 56) | ((3 as u64) << 32) | 78
        var off = Span<usize>(stack: 1)
        expect(FpCastGuard.checkModuleFpCasts(badSrc, badToks, &off) == 1 && off[0] == 75)

        // Exact strict `<` guard MUST pass with 0 violations!
        let okSrc: Span<u8> = "proven mod m fun f(x: f64) { if x >= 0.0 && x <  9223372036854775808.0 { x as i64 } }"
        badToks[11] = ((45 as u64) << 56) | ((1 as u64) << 32) | 46
        expect(FpCastGuard.checkModuleFpCasts(okSrc, badToks, &off) == 0)
    }
}
