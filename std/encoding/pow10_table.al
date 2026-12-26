/// Compact `.rodata`-backed 128-bit power-of-10 cache (`808 B`, zero stack copy) and exact
/// 0-ULP IEEE-754 decimal/binary float algorithms (`Eisel-Lemire`, `Schubfach`, exact decimal fallback).
///
/// ```al
/// expect(Pow10Table.pow5U64(3) == 125 && Pow10Table.floorLog2Pow5(0) == 0)
/// ```
proven mod al.std.encoding.pow10_table

use al.std.intrinsics.simd

/// Shortest exact decimal representation `digits * 10^exp10` of a finite non-zero IEEE-754 float.
pub struct DecimalRep: Sendable {
    /// Positive decimal significand (trailing zeros trimmed).
    pub let digits: u64
    /// Base-10 exponent.
    pub let exp10: i64
}

/// Exact 2-level compressed 128-bit power-of-10 cache (`[-348..347]`, `808 B` `.rodata`, `0 B` stack).
pub struct Pow10Table: Sendable {
    private static fun coarseHi(_ b: u32) -> u64 spec { effects no_alloc, no_recursion } {
        switch b {
            case 0 { 0x8049A4AC0C5811AE } case 1 { 0xCF42894A5DCE35EA } case 2 { 0xA76C582338ED2621 }
            case 3 { 0x873E4F75E2224E68 } case 4 { 0xDA7F5BF590966848 } case 5 { 0xB080392CC4349DEC }
            case 6 { 0x8E938662882AF53E } case 7 { 0xE65829B3046B0AFA } case 8 { 0xBA121A4650E4DDEB }
            case 9 { 0x964E858C91BA2655 } case 10 { 0xF2D56790AB41C2A2 } case 11 { 0xC428D05AA4751E4C }
            case 12 { 0x9E74D1B791E07E48 } case 13 { 0x8000000000000000 } case 14 { 0xCECB8F27F4200F3A }
            case 15 { 0xA70C3C40A64E6C51 } case 16 { 0x86F0AC99B4E8DAFD } case 17 { 0xDA01EE641A708DE9 }
            case 18 { 0xB01AE745B101E9E4 } case 19 { 0x8E41ADE9FBEBC27D } case 20 { 0xE5D3EF282A242E81 }
            case 21 { 0xB9A74A0637CE2EE1 } case 22 { 0x95F83D0A1FB69CD9 } case 23 { 0xF24A01A73CF2DCCF }
            case 24 { 0xC3B8358109E84F07 } default { 0x9E19DB92B4E31BA9 }
        }
    }

    private static fun coarseLo(_ b: u32) -> u64 spec { effects no_alloc, no_recursion } {
        switch b {
            case 0 { 0x205B896D777D6278 } case 1 { 0x52064CAC828675B9 } case 2 { 0xAF2AF2B80AF6F24E }
            case 3 { 0x5A7744A6E804A291 } case 4 { 0xAF39A475506A899E } case 5 { 0xBD8D794D96AACFB3 }
            case 6 { 0x547EB47B7282EE9C } case 7 { 0x0CB4A5A3112A5112 } case 8 { 0x92F34D62616CE413 }
            case 9 { 0x3A6A07F8D510F86F } case 10 { 0xFAE27299423FB9C3 } case 11 { 0xAA97E14C3C26B886 }
            case 12 { 0x775EA264CF55347D } case 13 { 0x0000000000000000 } case 14 { 0x0000000000000000 }
            case 15 { 0x999090B65F67D924 } case 16 { 0x69A028BB3DED71A3 } case 17 { 0xE80E6F4820CC9495 }
            case 18 { 0x5EC05DCFF72E7F8F } case 19 { 0x14588F13BE847307 } case 20 { 0x8F1668C8A86DA5FA }
            case 21 { 0x6D953E2BD7173692 } case 22 { 0x4ABDAF101564F98E } case 23 { 0xBC633B39673C8CEC }
            case 24 { 0x0A862F80EC4700C8 } default { 0x6C07A2C26A8346D1 }
        }
    }

    /// Exact `5^r` for `r <= 27`.
    pub static fun pow5U64(_ r: u32) -> u64 spec { effects no_alloc, no_recursion } {
        switch r {
            case 0 { 0x0000000000000001 } case 1 { 0x0000000000000005 } case 2 { 0x0000000000000019 }
            case 3 { 0x000000000000007D } case 4 { 0x0000000000000271 } case 5 { 0x0000000000000C35 }
            case 6 { 0x0000000000003D09 } case 7 { 0x000000000001312D } case 8 { 0x000000000005F5E1 }
            case 9 { 0x00000000001DCD65 } case 10 { 0x00000000009502F9 } case 11 { 0x0000000002E90EDD }
            case 12 { 0x000000000E8D4A51 } case 13 { 0x0000000048C27395 } case 14 { 0x000000016BCC41E9 }
            case 15 { 0x000000071AFD498D } case 16 { 0x0000002386F26FC1 } case 17 { 0x000000B1A2BC2EC5 }
            case 18 { 0x000003782DACE9D9 } case 19 { 0x00001158E460913D } case 20 { 0x000056BC75E2D631 }
            case 21 { 0x0001B1AE4D6E2EF5 } case 22 { 0x000878678326EAC9 } case 23 { 0x002A5A058FC295ED }
            case 24 { 0x00D3C21BCECCEDA1 } case 25 { 0x0422CA8B0A00A425 } case 26 { 0x14ADF4B7320334B9 }
            default { 0x6765C793FA10079D }
        }
    }

    private static fun deltaWord(_ w: u32) -> u64 spec { effects no_alloc, no_recursion } {
        switch w {
            case 0 { 0x1000455555551555 } case 1 { 0x1400041450500150 } case 2 { 0x5555944541005000 }
            case 3 { 0x5540544544116956 } case 4 { 0x1551596525555410 } case 5 { 0x0404441054005104 }
            case 6 { 0x0000010040015401 } case 7 { 0x1556955400000000 } case 8 { 0x0000050401165955 }
            case 9 { 0x5544115051554001 } case 10 { 0x0045451055195451 } case 11 { 0x0000000000000000 }
            case 12 { 0x0000000000000000 } case 13 { 0x965A555590000000 } case 14 { 0x0155555455505969 }
            case 15 { 0x0555514545511505 } case 16 { 0x5541000110100001 } case 17 { 0x5050445545455551 }
            case 18 { 0x0000000015414441 } case 19 { 0x0000400400000001 } case 20 { 0x0000000000000000 }
            default { 0x0000014500500410 }
        }
    }

    /// Exact `floor(q * log2(5))` for `q` in `-351..350`.
    pub static fun floorLog2Pow5(_ q: i64) -> i64
    spec { effects no_alloc, no_recursion; requires q >= -351 && q <= 350 } { (q * 152_170) >> 16 }

    /// Exact `floor(q * log2(10))` for `q` in `-351..350`.
    pub static fun floorLog2Pow10(_ q: i64) -> i64
    spec { effects no_alloc, no_recursion; requires q >= -351 && q <= 350 } { q + Pow10Table.floorLog2Pow5(q) }

    /// Exact `floor(e * log10(2))` for `e` in `-1700..1700`.
    pub static fun floorLog10Pow2(_ e: i64) -> i64
    spec { effects no_alloc, no_recursion; requires e >= -1_700 && e <= 1_700 } { (e * 1_262_611) >> 22 }

    /// Exact `floor(e * log10(2) - log10(4/3))` for `e` in `-1700..1700`.
    pub static fun floorLog10Pow2Minus43(_ e: i64) -> i64
    spec { effects no_alloc, no_recursion; requires e >= -1_700 && e <= 1_700 } { (e * 1_262_611 - 524_031) >> 22 }

    /// Bit-exact 128-bit `floor(5^q * 2^(127 - floor(q * log2(5))))` for `q` in `-348..347`.
    pub static fun floor128(_ q: i64) -> u128
    spec { effects no_alloc, no_recursion; requires q >= -348 && q <= 347 } {
        let idx: i64 = q + 351
        let b = (idx / 27) as u32
        let r = (idx % 27) as u32
        let cHi: u64 = Pow10Table.coarseHi(b)
        let cLo: u64 = Pow10Table.coarseLo(b)
        var rec: u128 = ((cHi as u128) << 64) | (cLo as u128)
        if r != 0 {
            let p5 = Pow10Table.pow5U64(r) as u128
            let loP: u128 = (cLo as u128) * p5
            let hiP: u128 = (cHi as u128) * p5 + (loP >> 64)
            let shI: i64 = Pow10Table.floorLog2Pow5(q) - Pow10Table.floorLog2Pow5(((b as i64) - 13) * 27)
            let sh: u128 = (shI >= 1 && shI <= 63) ? (shI as u128) : 1
            rec = (hiP << (64 - sh)) | ((loP & 0xFFFF_FFFF_FFFF_FFFF) >> sh)
        }
        let qi = (q + 348) as u32
        let dWord: u64 = Pow10Table.deltaWord(qi >> 5)
        let delta: u64 = (dWord >> (((qi & 31) * 2) as u64)) & 3
        rec + (delta as u128)
    }

    /// Bit-exact 128-bit `ceil(5^q * 2^(127 - floor(q * log2(5))))` for `q` in `-348..347`.
    pub static fun ceil128(_ q: i64) -> u128
    spec { effects no_alloc, no_recursion; requires q >= -348 && q <= 347 } {
        let base: u128 = Pow10Table.floor128(q)
        (q >= 0 && q <= 55) ? base : (base + 1)
    }
}

/// Exact 0-ULP IEEE-754 decimal-to-binary (`Eisel-Lemire` + exact fallback) and binary-to-decimal (`Schubfach`).
pub struct FloatCodec: Sendable {
    /// Sentinel returned when `Eisel-Lemire` needs exact decimal fallback or when input overflows.
    pub static let fallbackSentinel: u64 = 0xFFFF_FFFF_FFFF_FFFF

    /// Eisel-Lemire 128-bit fast path for `f64` (`sigBits = 53`) and `f32` (`sigBits = 24`).
    pub static fun eiselLemire(_ w: u64, exp10 q: i64, isF32: bool) -> u64
    spec { effects no_alloc, no_recursion; requires w > 0 } {
        if q < -342 || q > 308 { return FloatCodec.fallbackSentinel }
        let sigBits: i64 = isF32 ? 24 : 53
        let expBias: i64 = isF32 ? 127 : 1023
        let maxBiased: i64 = isF32 ? 255 : 2047
        let lz: u64 = Bits.leadingZeros64(w)
        let wNorm = (w << lz) as u128
        let p128: u128 = Pow10Table.floor128(q)
        let prod: u128 = wNorm * (p128 >> 64)
        var hi = (prod >> 64) as u64
        var lo = prod as u64
        let checkMask: u64 = isF32 ? 0x0000_003F_FFFF_FFFF : 0x1FF
        if (hi & checkMask) == checkMask {
            let prod2: u128 = wNorm * (p128 & 0xFFFF_FFFF_FFFF_FFFF)
            let loSum: u128 = (lo as u128) + (prod2 >> 64)
            hi = hi +% ((loSum >> 64) as u64)
            lo = loSum as u64
            if (hi & checkMask) == checkMask && lo == 0xFFFF_FFFF_FFFF_FFFF {
                return FloatCodec.fallbackSentinel
            }
        }
        let upperBit = (hi >> 63) as i64
        let exp2: i64 = Pow10Table.floorLog2Pow10(q) + 63 + upperBit - (lz as i64) + expBias
        FloatCodec.roundEisel(hi: hi, exp2: exp2, upperBit: upperBit, sigBits: sigBits, maxBiased: maxBiased)
    }

    private static fun roundEiselSubnormal(hi: u64, exp2: i64, upperBit: i64, sigBits: i64) -> u64
    spec { effects no_alloc, no_recursion; requires (sigBits == 24 || sigBits == 53) && (upperBit == 0 || upperBit == 1) } {
        let extra: i64 = 1 - exp2
        if extra > sigBits + 1 { return 0 }
        let sh: i64 = (62 - sigBits) + upperBit + extra
        if sh < 1 || sh >= 64 { return FloatCodec.fallbackSentinel }
        let remMask: u64 = (1 << (sh as u64)) - 1
        let remBits: u64 = hi & remMask
        if remBits == 0 || remBits == remMask { return FloatCodec.fallbackSentinel }
        var m: u64 = hi >> (sh as u64)
        if (m & 1) == 1 { m = m +% 2 }
        m = m >> 1
        let minNorm: u64 = 1 << ((sigBits - 1) as u64)
        m >= minNorm ? minNorm : m
    }

    private static fun roundEisel(hi: u64, exp2: i64, upperBit: i64, sigBits: i64, maxBiased: i64) -> u64
    spec { effects no_alloc, no_recursion; requires (sigBits == 24 || sigBits == 53) && (upperBit == 0 || upperBit == 1) } {
        if exp2 <= 0 {
            return FloatCodec.roundEiselSubnormal(hi: hi, exp2: exp2, upperBit: upperBit, sigBits: sigBits)
        }
        let sh: i64 = (62 - sigBits) + upperBit
        let lowMask: u64 = (1 << (sh as u64)) - 1
        let lowBits: u64 = hi & lowMask
        var m: u64 = hi >> (sh as u64)
        if lowBits == lowMask || (lowBits == 0 && (m & 1) == 1) { return FloatCodec.fallbackSentinel }
        m = (m +% (m & 1)) >> 1
        var eOut: i64 = exp2
        if m >= (1 << (sigBits as u64)) {
            m = m >> 1
            eOut += 1
        }
        if eOut >= maxBiased { return FloatCodec.fallbackSentinel }
        let mantMask: u64 = (1 << ((sigBits - 1) as u64)) - 1
        ((eOut as u64) << ((sigBits - 1) as u64)) | (m & mantMask)
    }

    private static fun decTrim(_ digs: Span<u8>, count nIn: usize) -> usize
    spec { effects no_alloc, no_recursion; requires nIn <= digs.count && digs.count <= 1024; ensures result <= nIn } {
        var n: usize = nIn
        while n > 0 && digs[n - 1] == 0 limit n + 1 { n -= 1 }
        n
    }

    private static fun decRightShift(digs: inout Span<u8>, meta: inout Span<i64>, bits k: u32)
    spec { effects no_alloc, no_recursion; requires digs.count == 768 && meta.count >= 3 && k >= 1 && k <= 28 } {
        let nIn: usize = (meta[0] >= 0 && meta[0] <= 768) ? (meta[0] as usize) : 0
        var dp: i64 = meta[1]
        var trunc: i64 = meta[2]
        let lim: u64 = 1 << (k as u64)
        var r: usize = 0
        var w: usize = 0
        var acc: u64 = 0
        while acc < lim limit 12 {
            acc = acc *% 10 +% (r < nIn ? (digs[r] as u64) : 0)
            r +%= 1
            dp -%= 1
        }
        dp +%= 1
        while r < nIn limit 769 {
            let q: u64 = acc >> (k as u64)
            acc = (acc -% (q << (k as u64))) *% 10 +% (digs[r] as u64)
            if w < 768 {
                digs[w] = q as u8
                w += 1
            } else if q != 0 { trunc = 1 }
            r += 1
        }
        while acc > 0 limit 12 {
            let q: u64 = acc >> (k as u64)
            acc = (acc -% (q << (k as u64))) *% 10
            if w < 768 {
                digs[w] = q as u8
                w += 1
            } else if q != 0 { trunc = 1 }
        }
        meta[0] = FloatCodec.decTrim(digs, count: w) as i64
        meta[1] = dp
        meta[2] = trunc
    }

    private static fun decLeftShift(digs: inout Span<u8>, meta: inout Span<i64>, bits k: u32)
    spec { effects no_alloc, no_recursion; requires digs.count == 768 && meta.count >= 3 && k >= 1 && k <= 28 } {
        let nIn: usize = (meta[0] >= 0 && meta[0] <= 768) ? (meta[0] as usize) : 0
        if nIn == 0 { return }
        var c: u64 = 0
        var idx: usize = nIn
        while idx > 0 limit 769 {
            idx -= 1
            c = (((digs[idx] as u64) << (k as u64)) +% c) / 10
        }
        var delta: usize = 0
        var tc: u64 = c
        while tc > 0 limit 12 {
            tc = tc / 10
            delta += 1
        }
        c = 0
        var trunc: i64 = meta[2]
        idx = nIn
        while idx > 0 limit 769 {
            idx -= 1
            let v: u64 = ((digs[idx] as u64) << (k as u64)) +% c
            c = v / 10
            let d = (v -% c *% 10) as u8
            if idx + delta < 768 {
                digs[idx + delta] = d
            } else if d != 0 { trunc = 1 }
        }
        var dIdx: usize = delta
        while dIdx > 0 limit 12 {
            dIdx -= 1
            if dIdx < 768 { digs[dIdx] = (c % 10) as u8 }
            c = c / 10
        }
        let rawN: usize = (nIn + delta) < 768 ? (nIn + delta) : 768
        meta[0] = FloatCodec.decTrim(digs, count: rawN) as i64
        meta[1] = meta[1] +% (delta as i64)
        meta[2] = trunc
    }

    private static fun loadExactDigits(_ buf: Span<u8>, start: usize, end limit: usize, exp10: i64, digs: inout Span<u8>, meta: inout Span<i64>)
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
        requires digs.count == 768 && meta.count >= 3
    } {
        var n: usize = 0
        var dp: i64 = exp10
        var trunc: i64 = 0
        var sawNonZero = false
        for i in start..limit {
            let c: u8 = buf[i]
            if c == '.' || c == '_' { continue }
            if c < '0' || c > '9' { break }
            let d: u8 = c -% '0'
            if !sawNonZero && d == 0 { continue }
            sawNonZero = true
            dp +%= 1
            if n < 768 {
                digs[n] = d
                n += 1
            } else if d != 0 { trunc = 1 }
        }
        meta[0] = FloatCodec.decTrim(digs, count: n) as i64
        meta[1] = dp
        meta[2] = trunc
    }

    private static fun shouldRoundUp(_ digs: Span<u8>, _ n: usize, _ dp: usize, _ trunc: i64, _ mant: u64) -> bool
    spec { effects no_alloc, no_recursion; requires digs.count == 768 && n <= 768 } {
        if dp >= n { return false }
        if digs[dp] > 5 { return true }
        if digs[dp] < 5 { return false }
        if trunc != 0 || (mant & 1) == 1 { return true }
        for i in (dp + 1)..n {
            if digs[i] != 0 { return true }
        }
        false
    }

    private static fun applyExactCarry(mantIn: u64, biasedIn: i64, sigBits: i64, maxBiased: i64) -> u64
    spec { effects no_alloc, no_recursion; requires sigBits == 24 || sigBits == 53 } {
        var mant: u64 = mantIn +% 1
        var biased: i64 = biasedIn
        if biased == 0 {
            let minNorm: u64 = 1 << ((sigBits - 1) as u64)
            return mant == minNorm ? minNorm : mant
        }
        if mant == (1 << (sigBits as u64)) {
            mant = mant >> 1
            biased += 1
            if biased >= maxBiased { return FloatCodec.fallbackSentinel }
        }
        let mantMask: u64 = (1 << ((sigBits - 1) as u64)) - 1
        ((biased as u64) << ((sigBits - 1) as u64)) | (mant & mantMask)
    }

    private static fun finishExactRound(_ digs: Span<u8>, _ meta: Span<i64>, biasedIn: i64, sigBits: i64, maxBiased: i64) -> u64
    spec { effects no_alloc, no_recursion; requires digs.count == 768 && meta.count >= 3 && (sigBits == 24 || sigBits == 53) } {
        let n: usize = (meta[0] >= 0 && meta[0] <= 768) ? (meta[0] as usize) : 0
        let dp: usize = (meta[1] >= 0 && meta[1] <= 32) ? (meta[1] as usize) : 0
        var mant: u64 = 0
        for i in 0..dp { mant = mant *% 10 +% (i < n ? (digs[i] as u64) : 0) }
        if FloatCodec.shouldRoundUp(digs, n, dp, meta[2], mant) {
            return FloatCodec.applyExactCarry(mantIn: mant, biasedIn: biasedIn, sigBits: sigBits, maxBiased: maxBiased)
        }
        if biasedIn == 0 { return mant }
        let mantMask: u64 = (1 << ((sigBits - 1) as u64)) - 1
        ((biasedIn as u64) << ((sigBits - 1) as u64)) | (mant & mantMask)
    }

    private static fun normalizeToUnit(digs: inout Span<u8>, meta: inout Span<i64>) -> i64
    spec { effects no_alloc, no_recursion; requires digs.count == 768 && meta.count >= 3 } {
        var exp2: i64 = 0
        while meta[1] > 1 limit 64 {
            let step: i64 = (meta[1] - 1) * 3
            let k = (step > 28 ? 28 : (step < 1 ? 1 : step)) as u32
            FloatCodec.decRightShift(&digs, &meta, bits: k)
            exp2 += k as i64
        }
        while meta[1] <= 0 limit 64 {
            let step: i64 = (1 - meta[1]) * 3
            let k = (step > 28 ? 28 : (step < 1 ? 1 : step)) as u32
            FloatCodec.decLeftShift(&digs, &meta, bits: k)
            exp2 -= k as i64
        }
        while (meta[1] > 1 || (meta[0] > 0 && digs[0] >= 2)) limit 8 {
            FloatCodec.decRightShift(&digs, &meta, bits: 1)
            exp2 += 1
        }
        exp2
    }

    private static fun scaleAndRoundExact(digs: inout Span<u8>, meta: inout Span<i64>, biasedIn: i64, sigBits: i64, maxBiased: i64) -> u64
    spec { effects no_alloc, no_recursion; requires digs.count == 768 && meta.count >= 3 && (sigBits == 24 || sigBits == 53) } {
        if biasedIn >= maxBiased { return FloatCodec.fallbackSentinel }
        var biased: i64 = biasedIn
        var shiftLeft: i64 = sigBits - 1
        if biased <= 0 {
            shiftLeft = sigBits - 2 + biased
            if shiftLeft < -1 { return 0 }
            if shiftLeft == -1 { return (meta[0] == 1 && digs[0] == 1 && meta[2] == 0) ? 0 : 1 }
            biased = 0
        }
        while shiftLeft > 0 limit 4 {
            let k = (shiftLeft > 28 ? 28 : shiftLeft) as u32
            FloatCodec.decLeftShift(&digs, &meta, bits: k)
            shiftLeft -= k as i64
        }
        FloatCodec.finishExactRound(digs, meta, biasedIn: biased, sigBits: sigBits, maxBiased: maxBiased)
    }

    /// Cold `@inline(never)` exact 768-digit decimal shift-and-round fallback (`0 ULP` for `f64` & `f32`).
    @inline(never)
    pub static fun parseExactDecimal(_ buf: Span<u8>, start: usize, end limit: usize, exp10: i64, isF32: bool) -> u64
    spec {
        effects no_alloc, no_recursion
        requires start <= limit && limit <= buf.count && buf.count <= 1_000_000_000
    } {
        var digs = Span<u8>(stack: 768)
        var meta = Span<i64>(stack: 3)
        FloatCodec.loadExactDigits(buf, start: start, end: limit, exp10: exp10, &digs, &meta)
        if meta[0] == 0 { return 0 }
        if meta[1] > (isF32 ? 40 : 310) { return FloatCodec.fallbackSentinel }
        if meta[1] < (isF32 ? -46 : -325) { return 0 }
        let exp2: i64 = FloatCodec.normalizeToUnit(&digs, &meta)
        let sigBits: i64 = isF32 ? 24 : 53
        let expBias: i64 = isF32 ? 127 : 1023
        let maxBiased: i64 = isF32 ? 255 : 2047
        FloatCodec.scaleAndRoundExact(&digs, &meta, biasedIn: exp2 + expBias, sigBits: sigBits, maxBiased: maxBiased)
    }

    private static fun schubfachRop(gHi: u64, gLo: u64, _ x: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let x1: u128 = ((gLo as u128) * (x as u128)) >> 64
        let p: u128 = (gHi as u128) * (x as u128)
        let z: u128 = (p & 0xFFFF_FFFF_FFFF_FFFF) + x1
        let vbp = ((p >> 64) + (z >> 64)) as u64
        vbp | (((z & 0xFFFF_FFFF_FFFF_FFFF) != 0) ? 1 : 0)
    }

    private static fun pickSchubfachDigits(vb: u64, vbl: u64, vbr: u64, out: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let s: u64 = vb >> 2
        if s >= 10 {
            let sp10: u64 = (s / 10) * 10
            let tp10: u64 = sp10 + 10
            let upin: bool = (vbl + out) <= (sp10 << 2)
            let wpin: bool = ((tp10 << 2) + out) <= vbr
            if upin != wpin { return upin ? sp10 : tp10 }
        }
        let t: u64 = s + 1
        let uin: bool = (vbl + out) <= (s << 2)
        let win: bool = ((t << 2) + out) <= vbr
        if uin != win { return uin ? s : t }
        let mid2: u64 = (s + t) << 1
        (vb < mid2 || (vb == mid2 && (s & 1) == 0)) ? s : t
    }

    /// Giulietti's Schubfach exact shortest-round-trip decimal decomposition for finite non-zero `f64` magnitude bits.
    /// Pure 128-bit integer arithmetic — ZERO floating-point operations and ZERO `f64 as u64` casts.
    pub static fun schubfachF64(_ magBits: u64) -> DecimalRep
    spec { effects no_alloc, no_recursion; requires magBits > 0 && magBits < 0x7FF0_0000_0000_0000 } {
        let rawExp = ((magBits >> 52) & 0x7FF) as i64
        let rawMant: u64 = magBits & 0x000F_FFFF_FFFF_FFFF
        let q: i64 = rawExp != 0 ? (rawExp - 1075) : -1074
        let c: u64 = rawExp != 0 ? (0x0010_0000_0000_0000 | rawMant) : rawMant
        let regular: bool = rawExp == 0 || rawMant != 0 || rawExp == 1
        let k: i64 = regular ? Pow10Table.floorLog10Pow2(q) : Pow10Table.floorLog10Pow2Minus43(q)
        let shI: i64 = q + Pow10Table.floorLog2Pow10(0 - k) + 1
        let sh: u64 = (shI >= 0 && shI <= 4) ? (shI as u64) : 0
        let g: u128 = Pow10Table.ceil128(0 - k)
        let gHi = (g >> 64) as u64
        let gLo = g as u64
        let vb4: u64 = c << 2
        let vb: u64 = FloatCodec.schubfachRop(gHi: gHi, gLo: gLo, vb4 << sh)
        let vbl: u64 = FloatCodec.schubfachRop(gHi: gHi, gLo: gLo, (vb4 - (regular ? 2 : 1)) << sh)
        let vbr: u64 = FloatCodec.schubfachRop(gHi: gHi, gLo: gLo, (vb4 + 2) << sh)
        var dOut: u64 = FloatCodec.pickSchubfachDigits(vb: vb, vbl: vbl, vbr: vbr, out: c & 1)
        var expOut: i64 = k
        while dOut >= 10 && (dOut % 10) == 0 limit 18 {
            dOut = dOut / 10
            expOut += 1
        }
        DecimalRep(digits: dOut, exp10: expOut)
    }
}

suite "std.encoding.pow10_table — 808 B .rodata cache, Eisel-Lemire & Schubfach" {
    test "floor128, ceil128, and floorLog2Pow5 match exact boundary values" {
        expect(Pow10Table.floorLog2Pow5(0) == 0 && Pow10Table.floorLog2Pow5(-1) == -3 && Pow10Table.floorLog2Pow5(1) == 2)
        expect(Pow10Table.floor128(0) == (0x8000_0000_0000_0000 as u128) << 64)
        expect(Pow10Table.ceil128(0) == Pow10Table.floor128(0))
        expect(Pow10Table.ceil128(-1) == Pow10Table.floor128(-1) + 1)
        expect(Pow10Table.pow5U64(26) == 0x14ADF4B7320334B9)
    }

    test "Eisel-Lemire, exact fallback, and Schubfach hit exact IEEE-754 bit patterns" {
        expect(FloatCodec.eiselLemire(1, exp10: -1, isF32: false) == 0x3FB9_9999_9999_999A)
        expect(FloatCodec.eiselLemire(17_976_931_348_623_157, exp10: 292, isF32: false) == 0x7FEF_FFFF_FFFF_FFFF)
        let s32: Span<u8> = b"7.038531e-26"
        expect(FloatCodec.parseExactDecimal(s32, start: 0, end: 8, exp10: -32, isF32: true) == 0x15AE_43FD)
        let r: DecimalRep = FloatCodec.schubfachF64(0x7FEF_FFFF_FFFF_FFFF)
        expect(r.digits == 17_976_931_348_623_157 && r.exp10 == 292)
    }
}
