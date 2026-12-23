/// OpenType `name` table reader (`al.std.graphics.font.font_name`) — primary type `OpenTypeName`.
///
/// ```al
/// var dst = Span<u8>(stack: 8)
/// unsafe { OpenTypeName.readNameID(0, 0, nameOff: 0, nameID: 1, dst: dst.rawPtr, maxOut: 8) == 0 }
/// ```
proven mod al.std.graphics.font.font_name

use al.std.graphics.font.sfnt_tables

/// OpenType `name` table reader extracting Family (`nameID 16`/`1`) and Subfamily (`nameID 17`/`2`).
pub struct OpenTypeName: Sendable {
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
