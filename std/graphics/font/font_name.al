/// OpenType `name` table reader (`al.std.graphics.font.font_name`) — primary type `OpenTypeName`.
///
/// ```al
/// var dst = Span<u8>(stack: 8)
/// unsafe { OpenTypeName.readNameID(0, 0, nameOff: 0, nameID: 1, dst: dst.rawPtr, maxOut: 8) == 0 }
/// ```
proven mod al.std.graphics.font.font_name

use al.std.core.protocols
use al.std.graphics.font.sfnt_tables
use al.std.text.string
use al.std.text.text_stream

/// Pure value metadata descriptor for one OpenType `name` table record (`no_alloc`, `TextOutputStreamable`, `Sendable`).
pub struct FontNameRecord: Equatable, TextOutputStreamable, Sendable {
    /// OpenType `nameID` (`1=family`, `2=subfamily`, `4=fullName`, `6=postScript`, `16=typoFamily`, `17=typoSubfamily`).
    pub let nameID: u32
    /// OpenType `platformID` (`0=Unicode`, `1=Mac`, `3=Windows`).
    pub let platformID: u32
    /// OpenType `encodingID`.
    pub let encodingID: u32
    /// Encoded string length in bytes inside the `name` storage block.
    pub let byteLength: u32
    /// `true` when encoded as UTF-16BE (`platformID == 0 || platformID == 3`).
    pub let isUTF16: bool

    /// Human-readable OpenType `nameID` kind label.
    pub fun kindName() -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        OpenTypeName.nameLabel(nameID: self.nameID)
    }

    /// `TextOutputStreamable`: streams `"FontNameRecord(id=<id>, kind=<k>, len=<l>, utf16=<true|false>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"FontNameRecord(id=")
            && TextStreamFmt.writeU64(to: &out, self.nameID as u64)
            && TextStreamFmt.writeText(to: &out, b", kind=")
            && TextStreamFmt.writeText(to: &out, self.kindName())
            && TextStreamFmt.writeText(to: &out, b", len=")
            && TextStreamFmt.writeU64(to: &out, self.byteLength as u64)
            && TextStreamFmt.writeText(to: &out, self.isUTF16 ? b", utf16=true)" : b", utf16=false)")
    }

    /// Formats this OpenType name record descriptor into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 72)
        _ = self.write(to: &s)
        s
    }
}

/// OpenType `name` table reader extracting Family (`nameID 16`/`1`) and Subfamily (`nameID 17`/`2`).
pub struct OpenTypeName: Sendable {
    /// Returns a human-readable label for common OpenType `nameID` values (`1`, `2`, `4`, `6`, `16`, `17`).
    pub static fun nameLabel(nameID: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch nameID {
            case 1 { b"family" }
            case 2 { b"subfamily" }
            case 4 { b"fullName" }
            case 6 { b"postScript" }
            case 16 { b"typoFamily" }
            case 17 { b"typoSubfamily" }
            default { b"custom" }
        }
    }
    private static fun copyText(_ buf: u64, _ len: u64, off: u64, byteLen: u32, dst: u64, maxOut: u32, isUTF16: bool) -> u32
    spec { effects unsafe } {
        var out: *u8 = dst
        let count = (isUTF16 ? (byteLen / 2) : byteLen) as usize
        let step: u64 = isUTF16 ? 2 : 1
        var written: u32 = 0
        for i in 0..count {
            if written + 1 >= maxOut {
                break
            }
            let at: u64 = off +% (i as u64) *% step
            let code: u32 = isUTF16 ? BigEndian.readU16(buf, len, at) : BigEndian.readU8(buf, len, at)
            if code >= (' ' as u32) && code < 0x7F {
                out[written as u64] = code as u8
                written += 1
            }
        }
        out[written as u64] = 0
        written
    }

    private static fun isWinUnicode(_ pid: u32, _ eid: u32, _ lid: u32) -> bool {
        pid == 3 && (eid == 1 || eid == 10) && lid == 0x0409
    }

    private static fun isFallbackRec(_ pid: u32, _ eid: u32) -> bool {
        pid == 0 || (pid == 1 && eid == 0)
    }

    /// Reads OpenType `name` record `nameID` into NUL-terminated `dst[0..maxOut]`; returns byte length.
    pub static fun readNameID(_ buf: u64, _ len: u64, nameOff: u64, nameID: u32, dst: u64, maxOut: u32) -> u32
    spec { effects unsafe } {
        if nameOff == 0 || maxOut < 2 {
            return 0
        }
        let count: u32 = BigEndian.readU16(buf, len, nameOff +% 2)
        let strBase: u64 = nameOff +% (BigEndian.readU16(buf, len, nameOff +% 4) as u64)
        var fbOff: u64 = 0
        var fbLen: u32 = 0
        var fbU16 = false
        for i in 0..(count <= 256 ? (count as usize) : 256) {
            let rec: u64 = nameOff +% 6 +% (i as u64) *% 12
            if BigEndian.readU16(buf, len, rec +% 6) != nameID {
                continue
            }
            let pid: u32 = BigEndian.readU16(buf, len, rec)
            let eid: u32 = BigEndian.readU16(buf, len, rec +% 2)
            let nLen: u32 = BigEndian.readU16(buf, len, rec +% 8)
            let nOff: u64 = strBase +% (BigEndian.readU16(buf, len, rec +% 10) as u64)
            if OpenTypeName.isWinUnicode(pid, eid, BigEndian.readU16(buf, len, rec +% 4)) {
                return OpenTypeName.copyText(buf, len, off: nOff, byteLen: nLen, dst: dst, maxOut: maxOut, isUTF16: true)
            }
            if fbLen == 0 && OpenTypeName.isFallbackRec(pid, eid) {
                fbOff = nOff
                fbLen = nLen
                fbU16 = pid == 0
            }
        }
        fbLen == 0 ? 0 : OpenTypeName.copyText(buf, len, off: fbOff, byteLen: fbLen, dst: dst, maxOut: maxOut, isUTF16: fbU16)
    }
}

suite "OpenTypeName Table Extraction" {
    test "readNameID extracts UTF-16BE Windows English record and returns 0 when nameOff is 0" {
        // Format=0(2), count=1(2), stringOffset=18(2), 12B record (pid=3,eid=1,lid=0x0409,nameID=1,len=4,off=0) + "Al" UTF-16BE
        var tbl: Span<u8> = [
            0, 0, 0, 0,
            0, 0, 0, 1, 0, 18,
            0, 3, 0, 1, 0x04, 0x09, 0, 1, 0, 4, 0, 0,
            0, 'A', 0, 'l'
        ]
        var dst = Span<u8>(stack: 16)
        let ptr: u64 = tbl.rawPtr
        let outP: u64 = dst.rawPtr
        expect(unsafe { OpenTypeName.readNameID(ptr, 26, nameOff: 0, nameID: 1, dst: outP, maxOut: 16) } == 0)
        let n: u32 = unsafe { OpenTypeName.readNameID(ptr, 26, nameOff: 4, nameID: 1, dst: outP, maxOut: 16) }
        expect(n == 2 && dst[0] == 'A' && dst[1] == 'l' && dst[2] == 0)
    }
}
