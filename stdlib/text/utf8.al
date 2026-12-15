/// Strict RFC 3629 UTF-8 validator with hardware `Simd16<u8>` ASCII fast-path and boundary truncation.
mod al.std.text.utf8

/// Strict RFC 3629 UTF-8 byte-stream validator & safe codepoint-boundary truncator (`no_alloc`).
pub struct UTF8 {
    /// Returns `true` when `byte` is a 7-bit ASCII byte (`0x00..0x7F`).
    pub fun isASCIIByte(_ byte: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (byte < 0x80)
    } {
        byte < 0x80
    }

    /// Returns `true` when `byte` is a UTF-8 continuation byte (`10xxxxxx`: `0x80..0xBF`).
    pub fun isContinuation(_ byte: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == ((byte & 0xC0) == 0x80)
    } {
        (byte & 0xC0) == 0x80
    }

    /// Validates a 2-byte UTF-8 sequence `(first, second)` (rejects overlong `< U+0080`).
    private fun isValidTwoByte(_ first: u8, _ second: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        first >= 0xC2 && first <= 0xDF && UTF8.isContinuation(second)
    }

    /// Validates a 3-byte UTF-8 sequence `(first, second, third)` (rejects overlong & UTF-16 surrogates).
    private fun isValidThreeByte(_ first: u8, _ second: u8, _ third: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        if !UTF8.isContinuation(second) || !UTF8.isContinuation(third) { return false }
        if first == 0xE0 { return second >= 0xA0 }
        if first == 0xED { return second <= 0x9F }
        first >= 0xE1 && first <= 0xEF
    }

    /// Validates a 4-byte UTF-8 sequence `(first, second, third, fourth)` (rejects overlong & `> U+10FFFF`).
    private fun isValidFourByte(_ first: u8, _ second: u8, _ third: u8, _ fourth: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        if !UTF8.isContinuation(second) || !UTF8.isContinuation(third) || !UTF8.isContinuation(fourth) { return false }
        if first == 0xF0 { return second >= 0x90 }
        if first == 0xF4 { return second <= 0x8F }
        first >= 0xF1 && first <= 0xF3
    }

    /// Returns the largest byte offset `<= maximumBytes` (and `<= bytes.count`) that lies on a
    /// UTF-8 codepoint boundary (`cut-then-decode` safe truncation primitive).
    pub fun prefixAtBoundary(_ bytes: Span<u8>, maximumBytes: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= bytes.count && result <= maximumBytes
    } {
        let capacity: usize = maximumBytes <= bytes.count ? maximumBytes : bytes.count
        if capacity == 0 || capacity == bytes.count { return capacity }
        if !UTF8.isContinuation(bytes[capacity]) { return capacity }
        var position: usize = capacity
        for _ in 0..4 invariant position <= capacity {
            if position == 0 { return 0 }
            position = position - 1
            if !UTF8.isContinuation(bytes[position]) { return position }
        }
        0
    }

    private fun validLongSequenceLength(_ bytes: Span<u8>, at index: usize) -> usize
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
            return (index + 3 < count && UTF8.isValidFourByte(first, bytes[index + 1], bytes[index + 2], bytes[index + 3])) ? 4 : 0
        }
        0
    }

    private fun validSequenceLength(_ bytes: Span<u8>, at index: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires index < bytes.count && index <= 1_000_000_000
        ensures result <= 4
    } {
        let first: u8 = bytes[index]
        if first < 0x80 { return 1 }
        if first >= 0xC2 && first <= 0xDF {
            return (index + 1 < bytes.count && UTF8.isValidTwoByte(first, bytes[index + 1])) ? 2 : 0
        }
        UTF8.validLongSequenceLength(bytes, at: index)
    }

    /// Validates an entire byte span as strict RFC 3629 UTF-8 using a 16-byte `Simd16<u8>` ASCII fast-path.
    pub fun isValid(_ bytes: Span<u8>) -> bool {
        let highMask: Simd16<u8> = Simd16<u8>.splat(0x80)
        var index: usize = 0
        let count: usize = bytes.count
        for index < count limit count - index {
            if index + 16 <= count {
                let chunk: Simd16<u8> = Simd16<u8>.load(bytes, at: index)
                if (chunk & highMask).all_zero() {
                    index += 16
                    continue
                }
            }
            let step: usize = UTF8.validSequenceLength(bytes, at: index)
            if step == 0 { return false }
            index += step
        }
        true
    }
}

suite "RFC 3629 UTF-8 SIMD Validator" {
    test "UTF8.isValid accepts valid ASCII + multi-byte UTF-8 and rejects overlong/surrogate bytes" {
        let ascii: Span<u8> = "Hello, world! 0123456789"
        let validUTF8: Span<u8> = [0xC3, 0xA9, 0xE2, 0x82, 0xAC, 0xF0, 0x9F, 0x9A, 0x80]
        let surrogate: Span<u8> = [0xED, 0xA0, 0x80]
        let overlong: Span<u8> = [0xC0, 0xAF]

        let boundaryValid: bool = UTF8.prefixAtBoundary(validUTF8, maximumBytes: 1) == 0
            && UTF8.prefixAtBoundary(validUTF8, maximumBytes: 2) == 2
            && UTF8.prefixAtBoundary(validUTF8, maximumBytes: 4) == 2
            && UTF8.prefixAtBoundary(validUTF8, maximumBytes: 5) == 5
            && UTF8.prefixAtBoundary(validUTF8, maximumBytes: 7) == 5
            && UTF8.prefixAtBoundary(validUTF8, maximumBytes: 9) == 9

        UTF8.isASCIIByte(65) && !UTF8.isASCIIByte(0xC3)
            && UTF8.isValid(ascii) && UTF8.isValid(validUTF8) && !UTF8.isValid(surrogate) && !UTF8.isValid(overlong)
            && boundaryValid
    }
}
