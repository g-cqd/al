/// Bounds-proven SFNT big-endian binary reader & table directory locator (`al.std.graphics.font.sfnt_tables`) —
/// primary type `FontTables` plus support type `BigEndian`.
mod al.std.graphics.font.sfnt_tables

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
        offset >= length ? 0 : (UnsafeRawBuffer.load<u8>(buffer, at: offset) as u32)
    }

    /// Reads a big-endian `u16` at `offset` (returns `0` if out of range).
    pub static fun readU16(_ buffer: u64, _ length: u64, _ offset: u64) -> u32
    spec { effects unsafe } {
        if !BigEndian.fits(offset, 2, length) {
            return 0
        }
        let hi: u32 = UnsafeRawBuffer.load<u8>(buffer, at: offset) as u32
        let lo: u32 = UnsafeRawBuffer.load<u8>(buffer, at: offset + 1) as u32
        (hi << 8) | lo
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

/// SFNT table directory locator helpers.
pub struct FontTables: Sendable {
    /// Finds SFNT table `tag` and returns `(offset << 32) | length`, validated in-bounds.
    pub static fun find(_ buffer: u64, _ length: u64, tag: u32) throws(FontError) -> u64
    spec { effects unsafe } {
        let count: usize = BigEndian.readU16(buffer, length, 4) as usize
        if !BigEndian.fits(12, 8, length) || (count as u64) *% 16 > length -% 12 {
            throw .truncated
        }
        for index in 0..count {
            let rec: u64 = 12 +% (index as u64) *% 16
            if BigEndian.readU32(buffer, length, rec) == tag {
                let off: u64 = BigEndian.readU32(buffer, length, rec +% 8) as u64
                let ln: u64 = BigEndian.readU32(buffer, length, rec +% 12) as u64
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

    /// Locates a Unicode (or Microsoft Symbol `pid=3,eid=0` fallback) `cmap` subtable of `format` (`4` or `12`).
    pub static fun findCmap(_ buffer: u64, _ length: u64, cmap: u64, format: u32) -> u64
    spec { effects unsafe } {
        let count: usize = BigEndian.readU16(buffer, length, cmap +% 2) as usize
        var symFallback: u64 = 0
        for index in 0..count {
            let rec: u64 = cmap +% 4 +% (index as u64) *% 8
            let pid: u32 = BigEndian.readU16(buffer, length, rec)
            let eid: u32 = BigEndian.readU16(buffer, length, rec +% 2)
            let sub: u64 = cmap +% (BigEndian.readU32(buffer, length, rec +% 4) as u64)
            if sub >= length || BigEndian.readU16(buffer, length, sub) != format {
                continue
            }
            if pid == 0 || (pid == 3 && (eid == 1 || eid == 10)) {
                return sub
            }
            if pid == 3 && eid == 0 && symFallback == 0 {
                symFallback = sub
            }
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
            let subLen: u64 = BigEndian.readU16(buffer, length, pos +% 2) as u64
            let cov: u32 = BigEndian.readU16(buffer, length, pos +% 4)
            if (cov & 0xFF00) == 0 && (cov & 1) != 0 {
                return pos +% 6
            }
            if subLen < 6 {
                break
            }
            pos = pos +% subLen
        }
        0
    }
}

suite "FontTables SFNT Directory & Table Lookup" {
    test "find locates an SFNT table record and rejects missing tags cleanly" {
        // Minimal SFNT header: sfntVersion(4) + numTables=1(2) + 6 pad + 16B record for 'head'(0x68656164) at off=28 len=4
        var sfnt: Span<u8> = [
            0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0,
            0x68, 0x65, 0x61, 0x64, 0, 0, 0, 0, 0, 0, 0, 28, 0, 0, 0, 4,
            1, 2, 3, 4
        ]
        let ptr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(sfnt.ptr) }
        let found: u64 = unsafe { FontTables.optional(ptr, 32, tag: 0x6865_6164) }
        let missing: u64 = unsafe { FontTables.optional(ptr, 32, tag: 0x4142_4344) }
        expect((found >> 32) == 28 && (found & 0xFFFF_FFFF) == 4)
        expect(missing == 0)
    }
}
