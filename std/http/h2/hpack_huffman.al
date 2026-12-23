/// RFC 7541 Appendix B Canonical Huffman Codec (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// var enc = Span<u8>(stack: 32)
/// let r: HPACKHuffmanResult = HPACKHuffman.encode(b"www.example.com", at: 0, length: 15, &enc, at: 0)
/// expect(r.ok && r.written == 12)
/// ```
///
/// Full 256-symbol + EOS (256) RFC 7541 Appendix B encoder & decoder with strict RFC 7541 §5.2
/// validation (EOS rejection, non-1-bit padding rejection, overlong `>= 8`-bit padding rejection).
proven mod al.std.http.h2.hpack_huffman

use al.std.http.h2.hpack_huffman_table

/// Result of encoding or decoding an RFC 7541 Appendix B Huffman string.
pub struct HPACKHuffmanResult: Sendable {
    /// `true` when Huffman decoding succeeded with valid RFC 7541 §5.2 EOS padding.
    pub let ok: bool
    /// Number of decoded octets written into the output span.
    pub let written: usize
}

/// RFC 7541 Appendix B canonical Huffman codec (`proven`, zero heap, zero recursion).
pub struct HPACKHuffman: Sendable {
    /// Returns `(code << 8) | bitLength` for byte symbol `symbol ∈ 0..255`.
    pub static fun codeEntry(_ symbol: u8) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures (result & 0xFF) >= 5 && (result & 0xFF) <= 30
    } {
        HPACKHuffmanTable.codeEntry(symbol)
    }

    /// Computes exact RFC 7541 Appendix B Huffman-encoded byte length for `source[offset..offset+length)`.
    pub static fun encodedLength(_ source: Span<u8>, at offset: usize, length: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && length <= 65_536 && offset + length <= source.count
    } {
        var totalBits: usize = 0
        for i in 0..length {
            let entry: u64 = HPACKHuffmanTable.codeEntry(source[offset + i])
            totalBits = totalBits +% ((entry & 0xFF) as usize)
        }
        (totalBits +% 7) >> 3
    }

    /// Encodes `source[offset..offset+length)` using RFC 7541 Appendix B Huffman coding into `out[outOffset..)`,
    /// padding the final partial octet with 1-bits (prefix of EOS `0x3fffffff`).
    pub static fun encode(
        _ source: Span<u8>,
        at offset: usize,
        length: usize,
        out: inout Span<u8>,
        at outOffset: usize
    ) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && length <= 65_536 && offset + length <= source.count
        requires outOffset <= 1_000_000 && outOffset <= out.count
    } {
        var bitBuffer: u64 = 0
        var bitCount: u32 = 0
        var written: usize = 0
        let maxOut: usize = out.count -% outOffset
        for i in 0..length {
            let entry: u64 = HPACKHuffmanTable.codeEntry(source[offset + i])
            bitBuffer = (bitBuffer << (entry & 0xFF)) | (entry >> 8)
            bitCount = bitCount +% ((entry & 0xFF) as u32)
            for _ in 0..4 {
                if bitCount < 8 {
                    break
                }
                if written >= maxOut {
                    return HPACKHuffmanResult(ok: false, written: 0)
                }
                bitCount = bitCount -% 8
                let shiftAmt: u64 = bitCount < 64 ? (bitCount as u64) : 0
                out[outOffset +% written] = ((bitBuffer >> shiftAmt) & 0xFF) as u8
                written = written +% 1
            }
        }
        if bitCount > 0 && bitCount < 8 {
            if written >= maxOut {
                return HPACKHuffmanResult(ok: false, written: 0)
            }
            let padBits = (8 -% bitCount) as u64
            let padMask: u64 = ((1 as u64) << padBits) -% 1
            out[outOffset +% written] = (((bitBuffer << padBits) | padMask) & 0xFF) as u8
            written = written +% 1
        }
        HPACKHuffmanResult(ok: true, written: written)
    }

    private static fun lookupShort56(code: u64, bitLength: u32) -> u16
    spec {
        effects no_alloc, no_recursion
        requires bitLength == 5 || bitLength == 6
        ensures result <= 256
    } {
        if bitLength == 5 {
            switch code {
                case 0x0 { 48 } case 0x1 { 49 } case 0x2 { 50 } case 0x3 { 97 } case 0x4 { 99 }
                case 0x5 { 101 } case 0x6 { 105 } case 0x7 { 111 } case 0x8 { 115 } case 0x9 { 116 }
                default { 256 }
            }
        } else {
            switch code {
                case 0x14 { 32 } case 0x15 { 37 } case 0x16 { 45 } case 0x17 { 46 } case 0x18 { 47 }
                case 0x19 { 51 } case 0x1a { 52 } case 0x1b { 53 } case 0x1c { 54 } case 0x1d { 55 }
                case 0x1e { 56 } case 0x1f { 57 } case 0x20 { 61 } case 0x21 { 65 } case 0x22 { 95 }
                case 0x23 { 98 } case 0x24 { 100 } case 0x25 { 102 } case 0x26 { 103 } case 0x27 { 104 }
                case 0x28 { 108 } case 0x29 { 109 } case 0x2a { 110 } case 0x2b { 112 } case 0x2c { 114 }
                case 0x2d { 117 } default { 256 }
            }
        }
    }

    private static fun lookupShort78(code: u64, bitLength: u32) -> u16
    spec {
        effects no_alloc, no_recursion
        requires bitLength == 7 || bitLength == 8
        ensures result <= 256
    } {
        if bitLength == 7 {
            switch code {
                case 0x5c { 58 } case 0x5d { 66 } case 0x5e { 67 } case 0x5f { 68 } case 0x60 { 69 }
                case 0x61 { 70 } case 0x62 { 71 } case 0x63 { 72 } case 0x64 { 73 } case 0x65 { 74 }
                case 0x66 { 75 } case 0x67 { 76 } case 0x68 { 77 } case 0x69 { 78 } case 0x6a { 79 }
                case 0x6b { 80 } case 0x6c { 81 } case 0x6d { 82 } case 0x6e { 83 } case 0x6f { 84 }
                case 0x70 { 85 } case 0x71 { 86 } case 0x72 { 87 } case 0x73 { 89 } case 0x74 { 106 }
                case 0x75 { 107 } case 0x76 { 113 } case 0x77 { 118 } case 0x78 { 119 } case 0x79 { 120 }
                case 0x7a { 121 } case 0x7b { 122 } default { 256 }
            }
        } else {
            switch code {
                case 0xf8 { 38 } case 0xf9 { 42 } case 0xfa { 44 } case 0xfb { 59 } case 0xfc { 88 }
                case 0xfd { 90 } default { 256 }
            }
        }
    }

    private static fun lookupCanonical(code: u64, bitLength: u32) -> u16
    spec {
        effects no_alloc, no_recursion
        requires bitLength >= 5 && bitLength <= 30
        ensures result <= 256
    } {
        if bitLength <= 6 {
            return HPACKHuffman.lookupShort56(code: code, bitLength: bitLength)
        }
        if bitLength <= 8 {
            return HPACKHuffman.lookupShort78(code: code, bitLength: bitLength)
        }
        let target: u64 = (code << 8) | (bitLength as u64)
        for sym in 0..256 {
            if HPACKHuffmanTable.codeEntry(sym as u8) == target {
                return sym as u16
            }
        }
        256
    }

    /// Decodes an RFC 7541 Appendix B Huffman-encoded byte slice `source[offset..offset+length)` into
    /// `out[outOffset..)`. Enforces strict RFC 7541 §5.2 padding & EOS rejection.
    pub static fun decode(
        _ source: Span<u8>,
        at offset: usize,
        length: usize,
        out: inout Span<u8>,
        at outOffset: usize
    ) -> HPACKHuffmanResult
    spec {
        effects no_alloc, no_recursion
        requires offset <= 1_000_000 && length <= 65_536 && offset + length <= source.count
        requires outOffset <= 1_000_000 && outOffset <= out.count
    } {
        var curCode: u64 = 0
        var curBits: u32 = 0
        var written: usize = 0
        let maxOut: usize = out.count -% outOffset
        for i in 0..length {
            let byteVal: u8 = source[offset + i]
            for bitIdx in 0..8 {
                let shift = (7 -% bitIdx) as u8
                curCode = (curCode << 1) | (((byteVal >> shift) & 1) as u64)
                curBits = curBits +% 1
                if curBits > 30 {
                    return HPACKHuffmanResult(ok: false, written: 0)
                }
                if curBits >= 5 {
                    let sym: u16 = HPACKHuffman.lookupCanonical(code: curCode, bitLength: curBits)
                    if sym < 256 {
                        if written >= maxOut {
                            return HPACKHuffmanResult(ok: false, written: 0)
                        }
                        out[outOffset +% written] = sym as u8
                        written = written +% 1
                        curCode = 0
                        curBits = 0
                    }
                }
            }
        }
        if curBits > 7 {
            return HPACKHuffmanResult(ok: false, written: 0)
        }
        if curBits > 0 {
            let expectedOnes: u64 = ((1 as u64) << (curBits as u64)) -% 1
            if curCode != expectedOnes {
                return HPACKHuffmanResult(ok: false, written: 0)
            }
        }
        HPACKHuffmanResult(ok: true, written: written)
    }
}

test "HPACKHuffman matches RFC 7541 Appendix C.4.1/C.4.2 vectors and rejects bad padding & EOS" {
    let plain: Span<u8> = "www.example.com"
    var encoded = Span<u8>(capacity: 32)
    let er: HPACKHuffmanResult = HPACKHuffman.encode(plain, at: 0, length: 15, &encoded, at: 0)
    let expectedVec: bool = er.ok && er.written == 12
        && encoded[0] == 0xf1 && encoded[1] == 0xe3 && encoded[2] == 0xc2 && encoded[3] == 0xe5
        && encoded[4] == 0xf2 && encoded[5] == 0x3a && encoded[6] == 0x6b && encoded[7] == 0xa0
        && encoded[8] == 0xab && encoded[9] == 0x90 && encoded[10] == 0xf4 && encoded[11] == 0xff

    var decoded = Span<u8>(capacity: 32)
    let dr: HPACKHuffmanResult = HPACKHuffman.decode(encoded, at: 0, length: 12, &decoded, at: 0)
    var roundTripOk: bool = dr.ok && dr.written == 15
    for i in 0..15 {
        if decoded[i] != plain[i] {
            roundTripOk = false
        }
    }

    encoded[11] = 0xfe
    let badPad: HPACKHuffmanResult = HPACKHuffman.decode(encoded, at: 0, length: 12, &decoded, at: 0)
    var overlong = Span<u8>(capacity: 2)
    overlong[0] = 0xff
    let badOverlong: HPACKHuffmanResult = HPACKHuffman.decode(overlong, at: 0, length: 1, &decoded, at: 0)
    var eosWire = Span<u8>(capacity: 4)
    eosWire[0] = 0xff
    eosWire[1] = 0xff
    eosWire[2] = 0xff
    eosWire[3] = 0xff
    let badEos: HPACKHuffmanResult = HPACKHuffman.decode(eosWire, at: 0, length: 4, &decoded, at: 0)

    expect(expectedVec)
    expect(roundTripOk)
    expect(!badPad.ok)
    expect(!badOverlong.ok)
    expect(!badEos.ok)
}
