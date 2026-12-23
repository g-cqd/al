/// RFC 7541 §5.2 & §6 HPACK String & Header Field Encoder (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// var buf = Span<u8>(stack: 16)
/// let n: usize = HPACKEncoder.encodeIndexed(&buf, at: 0, index: 2)
/// expect(n == 1 && buf[0] == 0x82)
/// ```
proven mod al.std.http.h2.hpack_encode

use al.std.http.h2.hpack
use al.std.http.h2.hpack_huffman

/// RFC 7541 §5.2 & §6 header field wire encoder (`proven`, zero heap, zero recursion).
pub struct HPACKEncoder: Sendable {
    /// Encodes a string literal into `out[outOffset..)` using Huffman if `useHuffman` is true and shorter.
    pub static fun encodeString(
        _ src: Span<u8>,
        at srcOffset: usize,
        length: usize,
        useHuffman: bool,
        out: inout Span<u8>,
        at outOffset: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires srcOffset <= 1_000_000 && length <= 65_536 && srcOffset + length <= src.count
        requires outOffset <= 900_000 && outOffset + 8 <= out.count
    } {
        let huffLen: usize = useHuffman ? HPACKHuffman.encodedLength(src, at: srcOffset, length: length) : length
        let doHuff: bool = useHuffman && huffLen < length
        let payloadLen: usize = doHuff ? huffLen : length
        let intBytes: usize = HPACK.encodeInteger(
            &out, at: outOffset, prefixByte: doHuff ? 0x80 : 0x00, prefixBits: 7, value: payloadLen as u64
        )
        let dataOff: usize = outOffset +% intBytes
        if dataOff > 1_000_000 || dataOff > out.count || payloadLen > (out.count -% dataOff) {
            return 0
        }
        if doHuff {
            let er: HPACKHuffmanResult = HPACKHuffman.encode(src, at: srcOffset, length: length, &out, at: dataOff)
            return er.ok ? (intBytes +% er.written) : 0
        }
        for i in 0..length {
            out[dataOff +% i] = src[srcOffset +% i]
        }
        intBytes +% length
    }

    /// Encodes an Indexed Header Field (`§6.1`, `1xxxxxxx`).
    pub static fun encodeIndexed(out: inout Span<u8>, at offset: usize, index: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires index >= 1 && index <= 268_435_455 && offset <= 1_000_000 && offset + 8 <= out.count
    } {
        HPACK.encodeInteger(&out, at: offset, prefixByte: 0x80, prefixBits: 7, value: index as u64)
    }

    /// Encodes a Literal Header Field with Indexed Name (`mode`: `0`=incremental, `1`=without, `2`=never).
    pub static fun encodeLiteralIndexedName(
        out: inout Span<u8>,
        at offset: usize,
        mode: u8,
        nameIndex: u32,
        value: Span<u8>,
        useHuffman: bool
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nameIndex >= 1 && nameIndex <= 268_435_455 && value.count <= 65_536
        requires offset <= 800_000 && offset + 16 <= out.count
    } {
        let pByte: u8 = mode == 0 ? 0x40 : (mode == 2 ? 0x10 : 0x00)
        let nBytes: usize = HPACK.encodeInteger(
            &out, at: offset, prefixByte: pByte, prefixBits: mode == 0 ? 6 : 4, value: nameIndex as u64
        )
        let valOff: usize = offset +% nBytes
        if valOff > 900_000 || valOff + 8 > out.count {
            return 0
        }
        let vBytes: usize = HPACKEncoder.encodeString(
            value, at: 0, length: value.count, useHuffman: useHuffman, &out, at: valOff
        )
        vBytes == 0 ? 0 : (nBytes +% vBytes)
    }

    /// Encodes a Literal Header Field with New Name (`mode`: `0`=incremental, `1`=without, `2`=never).
    pub static fun encodeLiteralNewName(
        out: inout Span<u8>,
        at offset: usize,
        mode: u8,
        name: Span<u8>,
        value: Span<u8>,
        useHuffman: bool
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires name.count <= 65_536 && value.count <= 65_536 && offset <= 800_000 && offset + 24 <= out.count
    } {
        out[offset] = mode == 0 ? 0x40 : (mode == 2 ? 0x10 : 0x00)
        let nBytes: usize = HPACKEncoder.encodeString(
            name, at: 0, length: name.count, useHuffman: useHuffman, &out, at: offset +% 1
        )
        if nBytes == 0 {
            return 0
        }
        let valOff: usize = offset +% 1 +% nBytes
        if valOff > 900_000 || valOff + 8 > out.count {
            return 0
        }
        let vBytes: usize = HPACKEncoder.encodeString(
            value, at: 0, length: value.count, useHuffman: useHuffman, &out, at: valOff
        )
        vBytes == 0 ? 0 : (1 +% nBytes +% vBytes)
    }
}

test "HPACKEncoder encodes indexed and Huffman literal fields matching RFC 7541 Appendix C.4.1" {
    var wire = Span<u8>(capacity: 64)
    let w1: usize = HPACKEncoder.encodeIndexed(&wire, at: 0, index: 2)
    let w2: usize = HPACKEncoder.encodeLiteralIndexedName(
        &wire, at: w1, mode: 0, nameIndex: 1, value: "www.example.com", useHuffman: true
    )
    expect(w1 == 1)
    expect(wire[0] == 0x82)
    expect(w2 == 14)
    expect(wire[1] == 0x41)
    expect(wire[2] == 0x8C)
    expect(wire[3] == 0xF1)
}
