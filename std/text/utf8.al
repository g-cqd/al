/// Strict RFC 3629 UTF-8 validator with Keiser-Lemire (2021, `simdutf`) 3-LUT `Simd16<u8>.tbl`
/// SIMD validation for both ASCII and multi-byte UTF-8 streams, plus safe codepoint-boundary truncation.
///
/// ```al
/// let ok: Span<u8> = "hello UTF-8"
/// expect(UTF8.isValid(ok) && UTF8.isASCIIByte('A') && !UTF8.isContinuation('A'))
/// ```
proven mod al.std.text.utf8

use al.std.text.string
use al.std.text.text_stream

/// Strict RFC 3629 UTF-8 byte-stream validator & safe codepoint-boundary truncator (`no_alloc`).
pub struct UTF8: Sendable {
    /// Returns `true` when `byte` is a 7-bit ASCII byte (`0x00..0x7F`).
    pub static fun isASCIIByte(_ byte: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (byte < 0x80)
    } { byte < 0x80 }

    /// Returns `true` when `byte` is a UTF-8 continuation byte (`10xxxxxx`: `0x80..0xBF`).
    pub static fun isContinuation(_ byte: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == ((byte & 0xC0) == 0x80)
    } { (byte & 0xC0) == 0x80 }

    private static fun isValidTwoByte(_ first: u8, _ second: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        first >= 0xC2 && first <= 0xDF && UTF8.isContinuation(second)
    }

    private static fun isValidThreeByte(_ first: u8, _ second: u8, _ third: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        if !UTF8.isContinuation(second) || !UTF8.isContinuation(third) {
            return false
        }
        if first == 0xE0 {
            return second >= 0xA0
        }
        if first == 0xED {
            return second <= 0x9F
        }
        first >= 0xE1 && first <= 0xEF
    }

    private static fun isValidFourByte(_ first: u8, _ second: u8, _ third: u8, _ fourth: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        if !UTF8.isContinuation(second) || !UTF8.isContinuation(third) || !UTF8.isContinuation(fourth) {
            return false
        }
        if first == 0xF0 {
            return second >= 0x90
        }
        if first == 0xF4 {
            return second <= 0x8F
        }
        first >= 0xF1 && first <= 0xF3
    }

    /// Returns the largest byte offset `<= maximumBytes` (and `<= bytes.count`) that lies on a
    /// UTF-8 codepoint boundary (`cut-then-decode` safe truncation primitive).
    pub static fun prefixAtBoundary(_ bytes: Span<u8>, maximumBytes: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= bytes.count && result <= maximumBytes
    } {
        let capacity: usize = maximumBytes <= bytes.count ? maximumBytes : bytes.count
        if capacity == 0 || capacity == bytes.count {
            return capacity
        }
        if !UTF8.isContinuation(bytes[capacity]) {
            return capacity
        }
        var position: usize = capacity
        for _ in 0..4 invariant position <= capacity {
            if position == 0 {
                return 0
            }
            position -= 1
            if !UTF8.isContinuation(bytes[position]) {
                return position
            }
        }
        0
    }

    private static fun validLongSequenceLength(_ bytes: Span<u8>, at index: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires index < bytes.count && index <= 1_000_000_000
        ensures result <= 4
    } {
        let count: usize = bytes.count
        let first: u8 = bytes[index]
        if first >= 0xE0 && first <= 0xEF {
            return (index + 2 < count && UTF8.isValidThreeByte(first, bytes[index + 1], bytes[index + 2])) ? 3 : 0
        }
        if first >= 0xF0 && first <= 0xF4 {
            let valid4: bool = index + 3 < count
                && UTF8.isValidFourByte(first, bytes[index + 1], bytes[index + 2], bytes[index + 3])
            return valid4 ? 4 : 0
        }
        0
    }

    private static fun validSequenceLength(_ bytes: Span<u8>, at index: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires index < bytes.count && index <= 1_000_000_000
        ensures result <= 4
    } {
        let first: u8 = bytes[index]
        if first < 0x80 {
            return 1
        }
        if first >= 0xC2 && first <= 0xDF {
            return (index + 1 < bytes.count && UTF8.isValidTwoByte(first, bytes[index + 1])) ? 2 : 0
        }
        UTF8.validLongSequenceLength(bytes, at: index)
    }

    /// Backtracks up to 3 bytes if the last SIMD block ended inside an incomplete multi-byte sequence.
    private static fun rewindIncomplete(_ bytes: Span<u8>, at index: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires index <= bytes.count
        ensures result <= index
    } {
        if index > 0 && bytes[index - 1] >= 0xC0 {
            return index - 1
        }
        if index >= 2 && bytes[index - 2] >= 0xE0 {
            return index - 2
        }
        if index >= 3 && bytes[index - 3] >= 0xF0 {
            return index - 3
        }
        index
    }

    /// Scalar UTF-8 validation of `bytes[start..bytes.count)`.
    private static fun validateScalarTail(_ bytes: Span<u8>, from start: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start <= bytes.count && bytes.count <= 1_000_000_000
    } {
        var index: usize = start
        let count: usize = bytes.count
        while index < count
        invariant index <= count
        limit count - index {
            let step: usize = UTF8.validSequenceLength(bytes, at: index)
            if step == 0 || step > count - index {
                return false
            }
            index += step
        }
        true
    }

    /// Advances past contiguous 64-byte pure 7-bit ASCII blocks at `bytes[start..count)` (1 branch / 64B).
    @inline(always)
    private static fun skipAscii64(_ bytes: Span<u8>, from start: usize, count: usize, _ highMask: Simd16<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start >= 3 && start <= count && count <= bytes.count && bytes.count <= 1_000_000_000
        ensures result >= start && result <= count
    } {
        var idx: usize = start
        while idx + 64 <= count invariant idx >= start && idx <= count limit count - idx {
            let acc: Simd16<u8> = Simd16<u8>.load(bytes, at: idx)
                | Simd16<u8>.load(bytes, at: idx + 16)
                | Simd16<u8>.load(bytes, at: idx + 32)
                | Simd16<u8>.load(bytes, at: idx + 48)
            if (acc & highMask).anyNonzero() { break }
            idx += 64
        }
        idx
    }

    /// Runs the Keiser-Lemire (2021) 3-LUT `Simd16<u8>.tbl` loop with 64-byte ASCII fast-path skipping
    /// from codepoint boundary `start >= 3` (`@target(simd)` single-proxy).
    /// Returns the ending byte offset (`<= bytes.count`), or `bytes.count + 1` on any UTF-8 violation.
    private @target(simd) static fun validateBlocks(_ bytes: Span<u8>, from start: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start >= 3 && start <= bytes.count && bytes.count <= 1_000_000_000
        ensures result <= bytes.count + 1
    } {
        let count: usize = bytes.count
        let lut1Hi = Simd16<u8>.make(2, 2, 2, 2, 2, 2, 2, 2, 128, 128, 128, 128, 33, 1, 21, 73)
        let lut1Lo = Simd16<u8>.make(
            231, 163, 131, 131, 139, 203, 203, 203, 203, 203, 203, 203, 203, 219, 203, 203
        )
        let lut2Hi = Simd16<u8>.make(1, 1, 1, 1, 1, 1, 1, 1, 230, 174, 186, 186, 1, 1, 1, 1)
        let highMask = Simd16<u8>.splat(0x80)
        let lowNibble = Simd16<u8>.splat(0x0F)
        let mE0 = Simd16<u8>.splat(0xE0)
        let mF0 = Simd16<u8>.splat(0xF0)
        var errAcc = Simd16<u8>.zero()
        var prevNonAscii = false
        var index: usize = start
        while index + 16 <= count
        invariant index >= 3 && index <= count
        limit count - index {
            let curr = Simd16<u8>.load(bytes, at: index)
            if (curr & highMask).allZero() {
                if prevNonAscii {
                    if bytes[index - 1] >= 0xC0 || bytes[index - 2] >= 0xE0 || bytes[index - 3] >= 0xF0 {
                        return count + 1
                    }
                    prevNonAscii = false
                }
                index = UTF8.skipAscii64(bytes, from: index + 16, count: count, highMask)
            } else {
                let prev1 = Simd16<u8>.load(bytes, at: index - 1)
                let prev2 = Simd16<u8>.load(bytes, at: index - 2)
                let prev3 = Simd16<u8>.load(bytes, at: index - 3)
                let sc: Simd16<u8> = lut1Hi.tbl(prev1.shr(4)) & lut1Lo.tbl(prev1 & lowNibble) & lut2Hi.tbl(curr.shr(4))
                let must23: Simd16<u8> = ((prev2 & mE0).eqMask(mE0) | (prev3 & mF0).eqMask(mF0)) & highMask
                errAcc = errAcc | (sc ^ must23)
                prevNonAscii = true
                index += 16
            }
        }
        errAcc.anyNonzero() ? count + 1 : index
    }

    /// Scalar single-proxy fallback for `validateBlocks` (`@target(scalar)`): delegates directly to `validateScalarTail`.
    private @target(scalar) static fun validateBlocks(_ bytes: Span<u8>, from start: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires start >= 3 && start <= bytes.count && bytes.count <= 1_000_000_000
        ensures result <= bytes.count + 1
    } {
        start
    }

    /// Validates an entire byte span as strict RFC 3629 UTF-8 using a single-proxy `@target(simd|scalar)`
    /// 32-byte ASCII fast-path paired with the Keiser-Lemire (2021) 3-LUT SIMD validator (zero allocation).
    pub static fun isValid(_ bytes: Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires bytes.count <= 1_000_000_000
    } {
        let count: usize = bytes.count
        var index: usize = 0
        while index < count && index < 3
        invariant index <= count
        limit 4 {
            let step: usize = UTF8.validSequenceLength(bytes, at: index)
            if step == 0 || step > count - index {
                return false
            }
            index += step
        }
        if index < 3 {
            return true
        }
        let afterSimd: usize = UTF8.validateBlocks(bytes, from: index)
        if afterSimd > count {
            return false
        }
        UTF8.validateScalarTail(bytes, from: UTF8.rewindIncomplete(bytes, at: afterSimd))
    }

    /// Convenience 1-arg alias validating `src` as strict RFC 3629 UTF-8 (`no_alloc`).
    pub static fun isValidSlice(_ src: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 } {
        UTF8.isValid(src)
    }

    /// Encodes a single Unicode scalar `cp` into `out[0..len)` and returns `len` (`1..4`), or `0` on surrogate / `> U+10FFFF`.
    private static fun encodeScalarBytes(_ cp: u32, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires out.count >= 4; ensures result <= 4 } {
        if cp > 0x10_FFFF || (cp >= 0xD800 && cp <= 0xDFFF) { return 0 }
        if cp < 0x80 {
            out[0] = cp as u8
            return 1
        }
        if cp < 0x800 {
            out[0] = (0xC0 | (cp >> 6)) as u8
            out[1] = (0x80 | (cp & 0x3F)) as u8
            return 2
        }
        if cp < 0x10000 {
            out[0] = (0xE0 | (cp >> 12)) as u8
            out[1] = (0x80 | ((cp >> 6) & 0x3F)) as u8
            out[2] = (0x80 | (cp & 0x3F)) as u8
            return 3
        }
        out[0] = (0xF0 | (cp >> 18)) as u8
        out[1] = (0x80 | ((cp >> 12) & 0x3F)) as u8
        out[2] = (0x80 | ((cp >> 6) & 0x3F)) as u8
        out[3] = (0x80 | (cp & 0x3F)) as u8
        4
    }

    /// Streams one Unicode scalar value `cp` as UTF-8 into any `inout some TextOutputStream` (`TextSpanSink` 0-alloc or `String`).
    /// Rejects UTF-16 surrogates (`0xD800..0xDFFF`) and values `> 0x10_FFFF` fail-closed (returns `false`, emits 0 bytes).
    pub static fun writeCodePoint(to stream: inout some TextOutputStream, _ cp: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        var buf = Span<u8>(stack: 4)
        let n: usize = UTF8.encodeScalarBytes(cp, &buf)
        if n == 0 { return false }
        stream.write(text: buf[0..n])
    }

    /// Encodes a single Unicode scalar `cp` into an inline SSO `String` (`<= 4 B`, `0` heap allocs!).
    /// Returns `nil` for surrogates (`0xD800..0xDFFF`) or values `> 0x10_FFFF`.
    pub static fun encodeString(_ cp: u32) -> String? {
        var buf = Span<u8>(stack: 4)
        let n: usize = UTF8.encodeScalarBytes(cp, &buf)
        if n == 0 { return nil }
        var out = String()
        out.appendBytes(buf[0..n])
        out
    }
}

suite "RFC 3629 UTF-8 SIMD Validator" {
    test "UTF8.isValid accepts ASCII + multi-byte SIMD streams and rejects overlong/surrogate/truncated bytes" {
        let ascii: Span<u8> = "Hello, world! 0123456789"
        let validUTF8: Span<u8> = [0xC3, 0xA9, 0xE2, 0x82, 0xAC, 0xF0, 0x9F, 0x9A, 0x80]
        let longMulti: Span<u8> = "Hello 世界 🚀 café résumé naïve — Hello 世界 🚀 café résumé!"
        let surrogate: Span<u8> = [
            'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A',
            0xED, 0xA0, 0x80, 'B', 'B', 'B', 'B', 'B', 'B', 'B', 'B', 'B', 'B', 'B', 'B', 'B'
        ]
        let overlong: Span<u8> = [
            'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A',
            0xC0, 0xAF, 'B', 'B', 'B', 'B', 'B', 'B', 'B', 'B', 'B', 'B', 'B', 'B', 'B', 'B'
        ]
        let overlong4: Span<u8> = [
            'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A',
            0xF0, 0x8F, 0xBF, 0xBF, 'B', 'B', 'B', 'B', 'B', 'B', 'B', 'B', 'B', 'B', 'B', 'B'
        ]
        let truncAtEnd: Span<u8> = [
            'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A',
            'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 'A', 0xE2, 0x82
        ]

        let boundaryValid: bool = UTF8.prefixAtBoundary(validUTF8, maximumBytes: 1) == 0
            && UTF8.prefixAtBoundary(validUTF8, maximumBytes: 2) == 2
            && UTF8.prefixAtBoundary(validUTF8, maximumBytes: 4) == 2
            && UTF8.prefixAtBoundary(validUTF8, maximumBytes: 5) == 5
            && UTF8.prefixAtBoundary(validUTF8, maximumBytes: 7) == 5
            && UTF8.prefixAtBoundary(validUTF8, maximumBytes: 9) == 9

        expect(UTF8.isASCIIByte('A'))
        expect(!UTF8.isASCIIByte(0xC3))
        expect(UTF8.isValid(ascii))
        expect(UTF8.isValid(validUTF8))
        expect(UTF8.isValid(longMulti))
        expect(!UTF8.isValid(surrogate))
        expect(!UTF8.isValid(overlong))
        expect(!UTF8.isValid(overlong4))
        expect(!UTF8.isValid(truncAtEnd))
        expect(boundaryValid)
    }

    test "UTF8.isValid handles empty buffer & rejects >U+10FFFF, stray continuation & invalid lead bytes" {
        let empty: Span<u8> = ""
        let aboveMax: Span<u8> = [0xF4, 0x90, 0x80, 0x80]
        let strayCont: Span<u8> = [0x80]
        let badLeadFE: Span<u8> = [0xFE]
        let badLeadFF: Span<u8> = [0xFF]
        let maxValid: Span<u8> = [0xF4, 0x8F, 0xBF, 0xBF]
        expect(UTF8.isValid(empty))
        expect(UTF8.isValid(maxValid))
        expect(!UTF8.isValid(aboveMax))
        expect(!UTF8.isValid(strayCont))
        expect(!UTF8.isValid(badLeadFE))
        expect(!UTF8.isValid(badLeadFF))

        // Differential parity across odd lengths (0,1,15,16,17,31,32,33,63,64,65) + unaligned multi-byte transitions
        let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65]
        var scratch = Span<u8>(stack: 70)
        for li in 0..lens.count {
            let n: usize = lens[li]
            for k in 0..n { scratch[k] = 'a' }
            expect(UTF8.isValid(scratch[0..n]) == UTF8.validateScalarTail(scratch[0..n], from: 0))
            if n >= 20 {
                // Inject valid 2-byte UTF-8 across the 16B/32B SIMD boundary + hostile surrogate check
                scratch[n - 5] = 0xC3
                scratch[n - 4] = 0xA9
                expect(UTF8.isValid(scratch[0..n]) == UTF8.validateScalarTail(scratch[0..n], from: 0))
                scratch[n - 3] = 0xED
                scratch[n - 2] = 0xA0
                scratch[n - 1] = 0x80
                expect(!UTF8.isValid(scratch[0..n]) && !UTF8.validateScalarTail(scratch[0..n], from: 0))
            }
        }
    }
}
