draft mod conf.hpackdriver
use al.std.core.bytes
use al.std.core.endian
use al.std.http.h2.hpack
use al.std.http.h2.hpack_codec

private fun putHex(out: inout Span<u8>, at pos: usize, _ src: Span<u8>, start: usize, length: usize) -> usize {
    let digits: Span<u8> = "0123456789abcdef"
    var o: usize = pos
    for i in 0..length {
        out[o] = digits[(src[start + i] >> 4) as usize]
        out[o + 1] = digits[(src[start + i] & 15) as usize]
        o = o + 2
    }
    o
}

/// Decodes a connection's header blocks (`[u32 LE length][bytes]`...) with ONE shared dynamic table.
/// Output lines: `H name_hex value_hex n|-` per field then `.` per block, or `E` (decoding stops at the first error).
pub fun al_hpack_decode(_ data: Span<u8>, length n: usize, tableSize: u32, out: inout Span<u8>) -> usize {
    var dynTable: HPACKDynamicTable = HPACKDynamicTable(capacity: 128, maximumBytes: tableSize)
    var dynSizes = Span<u32>(capacity: 128)
    var dynMeta = Span<u32>(capacity: 512)
    var dynBytes = Span<u8>(capacity: 65_536)
    var meta = Span<u32>(capacity: 5 * 4096)
    var arena = Span<u8>(capacity: 400_000)
    var cursor: usize = 0
    var o: usize = 0
    var pos: usize = 0
    for _ in 0..n {
        if pos + 4 > n { break }
        let blockLength: usize = Endian.loadLE32(data, at: pos) as usize
        pos = pos + 4
        if pos + blockLength > n || blockLength > 65_536 {
            o = Bytes.put(inout out, at: o, "E\n")
            break
        }
        let block: Span<u8> = data[pos..(pos + blockLength)]
        let lim: HPACKDecodeLimits = HPACKDecodeLimits(wireLength: blockLength, protocolMaxTableSize: tableSize, maxHeaderListSize: 1_000_000, dynByteCursorIn: cursor)
        let r: HPACKBlockDecodeResult = HPACKCodec.decodeHeaderBlock(block, lim, inout dynTable, inout dynSizes, inout dynMeta, inout dynBytes, inout meta, inout arena)
        pos = pos + blockLength
        if !r.ok {
            o = Bytes.put(inout out, at: o, "E\n")
            break
        }
        cursor = r.dynByteCursor
        for h in 0..r.headerCount {
            let b: usize = h * 5
            o = Bytes.put(inout out, at: o, "H ")
            o = putHex(inout out, at: o, arena, start: meta[b] as usize, length: meta[b + 1] as usize)
            o = Bytes.put(inout out, at: o, " ")
            o = putHex(inout out, at: o, arena, start: meta[b + 2] as usize, length: meta[b + 3] as usize)
            o = Bytes.put(inout out, at: o, meta[b + 4] == 1 ? " n\n" : " -\n")
        }
        o = Bytes.put(inout out, at: o, ".\n")
    }
    o
}

/// Encodes `[u16 LE nameLen][name][u16 LE valueLen][value]`... as one HPACK block: field i uses literal mode i%3
/// (incremental, without, never) and Huffman for odd i, raw for even i. Returns the block length (0 on failure).
pub fun al_hpack_encode(_ data: Span<u8>, length n: usize, out: inout Span<u8>) -> usize {
    var pos: usize = 0
    var o: usize = 0
    var i: u8 = 0
    for _ in 0..n {
        if pos + 2 > n { break }
        let nameLength: usize = Endian.loadLE16(data, at: pos) as usize
        let nameStart: usize = pos + 2
        if nameStart + nameLength + 2 > n { return 0 }
        let valueLength: usize = Endian.loadLE16(data, at: nameStart + nameLength) as usize
        let valueStart: usize = nameStart + nameLength + 2
        if valueStart + valueLength > n { return 0 }
        if o + 2 * (nameLength + valueLength) + 64 > out.count { return 0 }
        let w: usize = HPACKEncoder.encodeLiteralNewName(inout out, at: o, mode: i % 3, name: data[nameStart..(nameStart + nameLength)], value: data[valueStart..(valueStart + valueLength)], useHuffman: (i & 1) == 1)
        if w == 0 { return 0 }
        o = o + w
        pos = valueStart + valueLength
        i = i +% 1
    }
    o
}

/// Decodes the single header block `data[0..n)` with a fresh dynamic table `iters` times (arenas allocated once); returns a checksum.
pub fun al_hpack_bench(_ data: Span<u8>, length n: usize, iters: usize) -> u64 {
    var dynSizes = Span<u32>(capacity: 128)
    var dynMeta = Span<u32>(capacity: 512)
    var dynBytes = Span<u8>(capacity: 65_536)
    var meta = Span<u32>(capacity: 5 * 4096)
    var arena = Span<u8>(capacity: 400_000)
    var sum: u64 = 0
    for _ in 0..iters {
        var dynTable: HPACKDynamicTable = HPACKDynamicTable(capacity: 128, maximumBytes: 4096)
        let lim: HPACKDecodeLimits = HPACKDecodeLimits(wireLength: n, protocolMaxTableSize: 4096, maxHeaderListSize: 1_000_000, dynByteCursorIn: 0)
        let r: HPACKBlockDecodeResult = HPACKCodec.decodeHeaderBlock(data, lim, inout dynTable, inout dynSizes, inout dynMeta, inout dynBytes, inout meta, inout arena)
        sum = sum +% (r.headerCount as u64)
    }
    sum
}
