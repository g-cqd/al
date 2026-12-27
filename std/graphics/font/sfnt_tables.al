/// Bounds-proven SFNT big-endian binary reader & table directory locator (`al.std.graphics.font.sfnt_tables`) —
/// primary type `FontTables` plus support type `BigEndian`.
///
/// ```al
/// BigEndian.fits(4, 8, 16) && !BigEndian.fits(12, 8, 16)
/// ```
proven mod al.std.graphics.font.sfnt_tables

use al.std.graphics.font.font_io

/// Bounds-proven big-endian integer readers over raw immutable font blobs.
pub struct BigEndian: Sendable {
    /// Returns `true` iff `[offset, offset + count)` lies within `length` bytes (overflow-free).
    pub static fun fits(_ offset: u64, _ count: u64, _ length: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires count <= 8
        ensures result == (offset <= length && count <= length - offset)
    } { offset <= length && count <= length - offset }

    /// Reads an unsigned byte at `offset` (returns `0` if out of range).
    pub static fun readU8(_ buffer: u64, _ length: u64, _ offset: u64) -> u32
    spec { effects unsafe } {
        if offset >= length {
            return 0
        }
        let bytes: *u8 = buffer
        bytes[offset] as u32
    }

    /// Reads a big-endian `u16` at `offset` (returns `0` if out of range).
    pub static fun readU16(_ buffer: u64, _ length: u64, _ offset: u64) -> u32
    spec { effects unsafe } {
        if !BigEndian.fits(offset, 2, length) {
            return 0
        }
        let bytes: *u8 = buffer
        ((bytes[offset] as u32) << 8) | (bytes[offset + 1] as u32)
    }

    /// Reads a big-endian signed `i16` at `offset` (returns `0` if out of range).
    pub static fun readI16(_ buffer: u64, _ length: u64, _ offset: u64) -> i32
    spec { effects unsafe } {
        let v: u32 = BigEndian.readU16(buffer, length, offset)
        v >= 32_768 ? ((v as i32) - 65_536) : (v as i32)
    }

    /// Reads a big-endian `u32` at `offset` (returns `0` if out of range).
    pub static fun readU32(_ buffer: u64, _ length: u64, _ offset: u64) -> u32
    spec { effects unsafe } {
        if !BigEndian.fits(offset, 4, length) {
            return 0
        }
        (BigEndian.readU16(buffer, length, offset) << 16) | BigEndian.readU16(buffer, length, offset + 2)
    }
}

/// OpenType / TrueType 12-byte big-endian SFNT Offset Table header (`@packed(be)` zero-UB RUP-verified codec).
@packed(be)
pub struct SFNTOffsetTable: Sendable {
    /// SFNT magic version (`0x00010000` TrueType, `0x74727565` `'true'`, or `0x4F54544F` `'OTTO'`).
    pub let sfntVersion: u32
    /// Number of table directory entries following this header.
    pub let numTables: u16
    /// Maximum power of 2 <= `numTables`, times 16.
    pub let searchRange: u16
    /// `log2(maximum power of 2 <= numTables)`.
    pub let entrySelector: u16
    /// `numTables * 16 - searchRange`.
    pub let rangeShift: u16
}

/// OpenType / TrueType 16-byte big-endian SFNT Table Directory Record (`@packed(be)` zero-UB RUP-verified codec).
@packed(be)
pub struct SFNTTableRecord: Sendable {
    /// 4-byte ASCII table tag packed big-endian (e.g. `0x68656164` = `'head'`).
    pub let tableTag: u32
    /// Table checksum.
    pub let checkSum: u32
    /// Byte offset from the start of the font file.
    pub let offset: u32
    /// Byte length of the table payload.
    pub let length: u32
}

/// OpenType / TrueType 8-byte big-endian `cmap` Encoding Record (`@packed(be)` zero-UB RUP-verified codec).
@packed(be)
pub struct SFNTCmapEncodingRecord: Sendable {
    /// Platform ID (`0` = Unicode, `3` = Windows).
    pub let platformID: u16
    /// Platform-specific encoding ID (`1` = Unicode BMP, `10` = Unicode full).
    pub let encodingID: u16
    /// Byte offset from the beginning of the `cmap` table to the subtable.
    pub let subtableOffset: u32
}

#assert(reflect.sizeOf(SFNTOffsetTable) == 12)
#assert(reflect.alignOf(SFNTOffsetTable) == 1)
#assert(reflect.sizeOf(SFNTTableRecord) == 16)
#assert(reflect.sizeOf(SFNTCmapEncodingRecord) == 8)

/// SFNT table directory locator helpers.
pub struct FontTables: Sendable {
    /// Finds SFNT table `tag` and returns `(offset << 32) | length`, validated in-bounds via [[SFNTOffsetTable]] & [[SFNTTableRecord]].
    pub static fun find(_ buffer: u64, _ length: u64, tag: u32) throws(FontError) -> u64
    spec { effects unsafe } {
        if !BigEndian.fits(12, 8, length) || length > 1_000_000_000 {
            throw .truncated
        }
        let raw: Span<u8> = Span(buffer as *u8, count: length as usize)
        let hdr: SFNTOffsetTable = SFNTOffsetTable.decode(raw[0..12])
        let count = hdr.numTables as usize
        if (count as u64) *% 16 > length -% 12 {
            throw .truncated
        }
        for index in 0..count {
            let recOff: usize = 12 +% (index *% 16)
            let entry: SFNTTableRecord = SFNTTableRecord.decode(raw[recOff..(recOff +% 16)])
            if entry.tableTag == tag {
                let off = entry.offset as u64
                let ln = entry.length as u64
                if off > length || ln > length -% off {
                    throw .truncated
                }
                return (off << 32) | ln
            }
        }
        throw .missingTable(tag)
    }

    /// Finds an optional SFNT table or returns `0` if absent.
    pub static fun optional(_ buffer: u64, _ length: u64, tag: u32) -> u64
    spec { effects unsafe } {
        do { try FontTables.find(buffer, length, tag: tag) } catch _ { 0 }
    }

    private static fun isUnicodeCmapPlatform(pid: u32, eid: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        pid == 0 || (pid == 3 && (eid == 1 || eid == 10))
    }

    /// Locates a Unicode (or Microsoft Symbol `pid=3,eid=0` fallback) `cmap` subtable of `format` (`4` or `12`).
    pub static fun findCmap(_ buffer: u64, _ length: u64, cmap: u64, format: u32) -> u64
    spec { effects unsafe } {
        if !BigEndian.fits(cmap, 4, length) || length > 1_000_000_000 { return 0 }
        let raw: Span<u8> = Span(buffer as *u8, count: length as usize)
        let count = BigEndian.readU16(buffer, length, cmap +% 2) as usize
        var symFallback: u64 = 0
        for index in 0..count {
            let rec: u64 = cmap +% 4 +% (index as u64) *% 8
            if !BigEndian.fits(rec, 8, length) { break }
            let enc: SFNTCmapEncodingRecord = SFNTCmapEncodingRecord.decode(raw[(rec as usize)..((rec +% 8) as usize)])
            let sub: u64 = cmap +% (enc.subtableOffset as u64)
            if sub >= length || BigEndian.readU16(buffer, length, sub) != format { continue }
            if FontTables.isUnicodeCmapPlatform(pid: enc.platformID as u32, eid: enc.encodingID as u32) { return sub }
            if enc.platformID == 3 && enc.encodingID == 0 && symFallback == 0 { symFallback = sub }
        }
        symFallback
    }

    /// Locates a horizontal legacy `kern` format-0 subtable payload offset (`0` if absent).
    pub static fun findKern0(_ buffer: u64, _ length: u64, kern: u64) -> u64
    spec { effects unsafe } {
        if kern == 0 {
            return 0
        }
        let nTables: u32 = BigEndian.readU16(buffer, length, kern +% 2)
        let lim: usize = nTables <= 16 ? (nTables as usize) : 16
        var pos: u64 = kern +% 4
        for _ in 0..lim {
            if !BigEndian.fits(pos, 6, length) {
                break
            }
            let subLen = BigEndian.readU16(buffer, length, pos +% 2) as u64
            let cov: u32 = BigEndian.readU16(buffer, length, pos +% 4)
            if (cov & 0xFF00) == 0 && (cov & 1) != 0 {
                return pos +% 6
            }
            if subLen < 6 {
                break
            }
            pos +%= subLen
        }
        0
    }
}

suite "FontTables SFNT Directory & Table Lookup" {
    test "find locates an SFNT table record and rejects missing tags cleanly" {
        // Minimal SFNT header: sfntVersion(4) + numTables=1(2) + 6 pad + 16B record for 'head'(0x68656164) at off=28 len=4
        var sfnt = Span<u8>(stack: 32)
        SFNTOffsetTable(sfntVersion: 0x0001_0000, numTables: 1, searchRange: 16, entrySelector: 0, rangeShift: 0).encode(&sfnt, at: 0)
        SFNTTableRecord(tableTag: 0x6865_6164, checkSum: 0, offset: 28, length: 4).encode(&sfnt, at: 12)
        sfnt[28] = 1
        sfnt[29] = 2
        sfnt[30] = 3
        sfnt[31] = 4
        let hdr: SFNTOffsetTable = SFNTOffsetTable.decode(sfnt, at: 0)
        let rec: SFNTTableRecord = SFNTTableRecord.decode(sfnt, at: 12)
        expect(SFNTOffsetTable.wireSize == 12 && SFNTTableRecord.wireSize == 16 && SFNTCmapEncodingRecord.wireSize == 8)
        expect(hdr.sfntVersion == 0x0001_0000 && hdr.numTables == 1 && rec.tableTag == 0x6865_6164 && rec.offset == 28 && rec.length == 4)
        let ptr: u64 = sfnt.rawPtr
        let found: u64 = unsafe { FontTables.optional(ptr, 32, tag: 0x6865_6164) }
        let missing: u64 = unsafe { FontTables.optional(ptr, 32, tag: 0x4142_4344) }
        expect((found >> 32) == 28 && (found & 0xFFFF_FFFF) == 4)
        expect(missing == 0)
    }
}
