/// Pure-`al` system TrueType font discovery (macOS/POSIX `opendir`/`readdir` + OpenType `name` table).
mod al.std.ui.font_discovery

use al.std.ui.font
use al.std.ui.font_io
use al.std.ui.render

native fun opendir(_ path: u64) -> u64
native fun readdir(_ dir: u64) -> u64
native fun closedir(_ dir: u64) -> i32
native fun getenv(_ name: Str) -> u64
native fun openat(_ dirfd: i32, _ path: u64, _ flags: i32, _ mode: u32) -> i32
native fun lseek(_ fd: i32, _ off: i64, _ whence: i32) -> i64
native fun close(_ fd: i32) -> i32
native fun mmap(_ addr: u64, _ len: usize, _ prot: i32, _ flags: i32, _ fd: i32, _ off: i64) -> u64

/// OpenType `name` table reader extracting Family (`nameID 16`/`1`) and Subfamily (`nameID 17`/`2`).
pub struct OpenTypeName {
    private fun copyText(_ buf: u64, _ len: u64, off: u64, byteLen: u32, dst: u64, maxOut: u32, isUTF16: bool) -> u32
    spec { effects unsafe } {
        let count: usize = (isUTF16 ? (byteLen / 2) : byteLen) as usize
        let step: u64 = isUTF16 ? 2 : 1
        var written: u32 = 0
        for i in 0..count {
            if written + 1 >= maxOut { break }
            let at: u64 = off +% (i as u64) *% step
            let code: u32 = isUTF16 ? BigEndian.readU16(buf, len, at) : BigEndian.readU8(buf, len, at)
            if code >= 32 && code < 127 {
                UnsafeRawBuffer.store<u8>(dst, at: written as u64, code as u8)
                written += 1
            }
        }
        UnsafeRawBuffer.store<u8>(dst, at: written as u64, 0)
        written
    }

    private fun isWinUnicode(_ pid: u32, _ eid: u32, _ lid: u32) -> bool { pid == 3 && (eid == 1 || eid == 10) && lid == 0x0409 }
    private fun isFallbackRec(_ pid: u32, _ eid: u32) -> bool { pid == 0 || (pid == 1 && eid == 0) }

    /// Reads OpenType `name` record `nameID` into NUL-terminated `dst[0..maxOut]`; returns byte length.
    pub fun readNameID(_ buf: u64, _ len: u64, nameOff: u64, nameID: u32, dst: u64, maxOut: u32) -> u32
    spec { effects unsafe } {
        if nameOff == 0 || maxOut < 2 { return 0 }
        let count: u32 = BigEndian.readU16(buf, len, nameOff +% 2)
        let strBase: u64 = nameOff +% (BigEndian.readU16(buf, len, nameOff +% 4) as u64)
        var fbOff: u64 = 0
        var fbLen: u32 = 0
        var fbU16: bool = false
        for i in 0..(count <= 256 ? (count as usize) : 256) {
            let rec: u64 = nameOff +% 6 +% (i as u64) *% 12
            if BigEndian.readU16(buf, len, rec +% 6) != nameID { continue }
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

/// Discovered system TrueType font catalog grouped alphabetically by Typeface family (`linear struct`).
pub linear struct SystemFontIndex {
    let fonts: u64
    let families: u64
    let strings: u64
    let counts: u64

    /// Scans macOS system & user font directories (`/System/Library/Fonts`, `Supplemental`, `/Library/Fonts`, `~/Library/Fonts`).
    pub fun scanMacOS() -> SystemFontIndex {
        let idx: SystemFontIndex = SystemFontIndex(
            fonts: allocateZeroed(1536 * 8, stride: 4),
            families: allocateZeroed(512 * 4, stride: 4),
            strings: allocateZeroed(262_144, stride: 1),
            counts: allocateZeroed(8, stride: 4)
        )
        idx.scanDirLiteral("/System/Library/Fonts")
        idx.scanDirLiteral("/System/Library/Fonts/Supplemental")
        idx.scanDirLiteral("/Library/Fonts")
        idx.scanUserHomeFonts()
        idx.sortFamilies()
        idx
    }

    /// Releases all index buffers cleanly.
    pub fun release(move self) {
        if self.fonts != 0 { UnsafeRawBuffer.free(self.fonts) }
        if self.families != 0 { UnsafeRawBuffer.free(self.families) }
        if self.strings != 0 { UnsafeRawBuffer.free(self.strings) }
        if self.counts != 0 { UnsafeRawBuffer.free(self.counts) }
    }

    /// Total number of discovered unique Typeface families.
    pub fun familyCount(self) -> u32 { UnsafeRawBuffer.load<u32>(self.counts, at: 1) }
    /// Total number of discovered TrueType font files across all families.
    pub fun fontCount(self) -> u32 { UnsafeRawBuffer.load<u32>(self.counts, at: 0) }
    /// Number of font styles/faces inside Typeface family `familyIdx`.
    pub fun faceCount(self, familyIdx: u32) -> u32 {
        familyIdx >= self.familyCount() ? 0 : UnsafeRawBuffer.load<u32>(self.families, at: (familyIdx as u64) * 4 + 3)
    }

    /// Copies the Typeface family name into `out`; returns byte count.
    pub fun familyName(self, _ familyIdx: u32, mut out: Span<u8>) -> usize {
        if familyIdx >= self.familyCount() { return 0 }
        let b: u64 = (familyIdx as u64) * 4
        self.copyStr(off: UnsafeRawBuffer.load<u32>(self.families, at: b), len: UnsafeRawBuffer.load<u32>(self.families, at: b + 1), mut out)
    }

    private fun resolveFontIndex(self, familyIdx: u32, faceIdx: u32) -> u32 {
        if familyIdx >= self.familyCount() { return 0xFFFF_FFFF }
        var cur: u32 = UnsafeRawBuffer.load<u32>(self.families, at: (familyIdx as u64) * 4 + 2)
        var k: u32 = 0
        for cur != 0xFFFF_FFFF && k < faceIdx limit 64 {
            cur = UnsafeRawBuffer.load<u32>(self.fonts, at: (cur as u64) * 8 + 6)
            k += 1
        }
        cur
    }

    /// Copies the Style/Subfamily name (e.g. `"Regular"`, `"Bold"`, `"Italic"`) for `(familyIdx, faceIdx)` into `out`.
    pub fun faceStyleName(self, familyIdx: u32, faceIdx: u32, mut out: Span<u8>) -> usize {
        let fi: u32 = self.resolveFontIndex(familyIdx: familyIdx, faceIdx: faceIdx)
        if fi == 0xFFFF_FFFF { return 0 }
        let b: u64 = (fi as u64) * 8
        self.copyStr(off: UnsafeRawBuffer.load<u32>(self.fonts, at: b + 3), len: UnsafeRawBuffer.load<u32>(self.fonts, at: b + 4), mut out)
    }

    /// Memory-maps the `.ttf` file for `(familyIdx, faceIdx)` as a zero-copy `FontData`.
    pub fun loadFontData(self, familyIdx: u32, faceIdx: u32) throws(FontError) -> FontData {
        let fi: u32 = self.resolveFontIndex(familyIdx: familyIdx, faceIdx: faceIdx)
        if fi == 0xFFFF_FFFF { throw .ioFailed }
        let pOff: u32 = UnsafeRawBuffer.load<u32>(self.fonts, at: (fi as u64) * 8)
        try SystemFontIndex.mmapPath(self.strings +% (pOff as u64))
    }

    private fun mmapPath(_ pathPtr: u64) throws(FontError) -> FontData
    spec { effects unsafe } {
        let fd: i32 = openat(-2, pathPtr, 4, 0)
        if fd < 0 { throw .ioFailed }
        defer { let _c: i32 = close(fd) }
        let size: i64 = lseek(fd, 0, 2)
        if size <= 12 || size > 67_108_864 { throw .ioFailed }
        let mapped: u64 = mmap(0, size as usize, 1, 2, fd, 0)
        if mapped == 0 || mapped == 0xFFFF_FFFF_FFFF_FFFF { throw .ioFailed }
        FontData.adoptMapped(pointer: mapped, byteCount: size as u64)
    }

    private fun copyStr(self, off: u32, len: u32, mut out: Span<u8>) -> usize {
        let lim: usize = (len as usize) < out.count ? (len as usize) : out.count
        for i in 0..lim { out[i] = UnsafeRawBuffer.load<u8>(self.strings, at: (off as u64) +% (i as u64)) }
        lim
    }

    private fun scanDirLiteral(self, _ dir: Str) {
        let dirBuf: u64 = allocateZeroed(512, stride: 1)
        defer { UnsafeRawBuffer.free(dirBuf) }
        var n: usize = 0
        for i in 0..255 {
            let b: u8 = UnsafeRawBuffer.stringByte(dir, at: i as u64)
            if b == 0 { break }
            UnsafeRawBuffer.store<u8>(dirBuf, at: i as u64, b)
            n = i + 1
        }
        self.scanDirRaw(dirBuf, len: n)
    }

    private fun scanUserHomeFonts(self) {
        let home: u64 = getenv("HOME")
        if home == 0 { return }
        let dirBuf: u64 = allocateZeroed(512, stride: 1)
        defer { UnsafeRawBuffer.free(dirBuf) }
        var n: usize = 0
        for i in 0..200 {
            let b: u8 = UnsafeRawBuffer.load<u8>(home, at: i as u64)
            if b == 0 { break }
            UnsafeRawBuffer.store<u8>(dirBuf, at: n as u64, b)
            n = n +% 1
        }
        let suf: Str = "/Library/Fonts"
        for i in 0..32 {
            let b: u8 = UnsafeRawBuffer.stringByte(suf, at: i as u64)
            if b == 0 || n >= 254 { break }
            UnsafeRawBuffer.store<u8>(dirBuf, at: n as u64, b)
            n = n +% 1
        }
        self.scanDirRaw(dirBuf, len: n)
    }

    private fun isTtfEntry(_ ent: u64, nLen: u32) -> bool
    spec { effects unsafe } {
        if nLen < 5 || nLen > 240 { return false }
        let base: u64 = 21 +% (nLen as u64) -% 4
        let e0: u8 = UnsafeRawBuffer.load<u8>(ent, at: base)
        let e1: u8 = UnsafeRawBuffer.load<u8>(ent, at: base +% 1) | 32
        let e2: u8 = UnsafeRawBuffer.load<u8>(ent, at: base +% 2) | 32
        let e3: u8 = UnsafeRawBuffer.load<u8>(ent, at: base +% 3) | 32
        e0 == 46 && e1 == 116 && e2 == 116 && e3 == 102
    }

    private fun scanDirRaw(self, _ dirBuf: u64, len: usize) {
        let d: u64 = opendir(dirBuf)
        if d == 0 { return }
        defer { let _c: i32 = closedir(d) }
        let fullBuf: u64 = allocateZeroed(512, stride: 1)
        defer { UnsafeRawBuffer.free(fullBuf) }
        for _ in 0..4096 {
            let ent: u64 = readdir(d)
            if ent == 0 { break }
            let nLen: u32 = UnsafeRawBuffer.load<u16>(ent, at: 9) as u32
            if !SystemFontIndex.isTtfEntry(ent, nLen: nLen) { continue }
            for i in 0..len { UnsafeRawBuffer.store<u8>(fullBuf, at: i as u64, UnsafeRawBuffer.load<u8>(dirBuf, at: i as u64)) }
            UnsafeRawBuffer.store<u8>(fullBuf, at: len as u64, 47)
            for i in 0..(nLen as usize) {
                UnsafeRawBuffer.store<u8>(fullBuf, at: (len + 1 + i) as u64, UnsafeRawBuffer.load<u8>(ent, at: 21 + (i as u64)))
            }
            UnsafeRawBuffer.store<u8>(fullBuf, at: (len + 1 + (nLen as usize)) as u64, 0)
            self.inspectAndRegister(pathPtr: fullBuf, pathLen: (len as u32) +% 1 +% nLen)
        }
    }

    private fun readNameOrFallback(self, buf: u64, len: u64, nameOff: u64, primary: u32, fallback: u32, dstOff: u32, maxOut: u32) -> u32 {
        let dst: u64 = self.strings +% (dstOff as u64)
        let n: u32 = OpenTypeName.readNameID(buf, len, nameOff: nameOff, nameID: primary, dst: dst, maxOut: maxOut)
        n > 0 ? n : OpenTypeName.readNameID(buf, len, nameOff: nameOff, nameID: fallback, dst: dst, maxOut: maxOut)
    }

    private fun hasRequiredTables(_ buf: u64, _ len: u64) -> u64
    spec { effects unsafe } {
        let ver: u32 = BigEndian.readU32(buf, len, 0)
        if ver != 0x0001_0000 && ver != 0x7472_7565 { return 0 }
        if FontTables.optional(buf, len, tag: 0x676C_7966) == 0 || FontTables.optional(buf, len, tag: 0x636D_6170) == 0 { return 0 }
        FontTables.optional(buf, len, tag: 0x6E61_6D65) >> 32
    }

    private fun inspectAndRegister(self, pathPtr: u64, pathLen: u32) {
        let fCount: u32 = UnsafeRawBuffer.load<u32>(self.counts, at: 0)
        let famOff: u32 = UnsafeRawBuffer.load<u32>(self.counts, at: 2)
        if fCount >= 1536 || pathLen >= 510 || famOff >= 261_200 { return }
        let data: FontData = do { try SystemFontIndex.mmapPath(pathPtr) } catch _ { return }
        defer { data.release() }
        let nameOff: u64 = SystemFontIndex.hasRequiredTables(data.rawPointer(), data.byteCount)
        if nameOff == 0 { return }
        let famLen: u32 = self.readNameOrFallback(buf: data.rawPointer(), len: data.byteCount, nameOff: nameOff, primary: 16, fallback: 1, dstOff: famOff, maxOut: 64)
        if famLen == 0 || famLen >= 64 || UnsafeRawBuffer.load<u8>(self.strings, at: famOff as u64) == 46 { return }
        let styleOff: u32 = famOff +% famLen +% 1
        var styleLen: u32 = self.readNameOrFallback(buf: data.rawPointer(), len: data.byteCount, nameOff: nameOff, primary: 17, fallback: 2, dstOff: styleOff, maxOut: 48)
        if styleLen == 0 || styleLen >= 48 {
            UnsafeRawBuffer.store<u8>(self.strings, at: styleOff as u64, 82)
            styleLen = 1
        }
        let pOff: u32 = styleOff +% styleLen +% 1
        for i in 0..(pathLen as usize) {
            UnsafeRawBuffer.store<u8>(self.strings, at: (pOff as u64) +% (i as u64), UnsafeRawBuffer.load<u8>(pathPtr, at: i as u64))
        }
        UnsafeRawBuffer.store<u8>(self.strings, at: (pOff +% pathLen) as u64, 0)
        UnsafeRawBuffer.store<u32>(self.counts, at: 2, pOff +% pathLen +% 1)
        self.registerFontRecord(fCount: fCount, pOff: pOff, famOff: famOff, famLen: famLen, styleOff: styleOff, styleLen: styleLen)
    }

    private fun registerFontRecord(self, fCount: u32, pOff: u32, famOff: u32, famLen: u32, styleOff: u32, styleLen: u32) {
        let famIdx: u32 = self.findOrInsertFamily(nameOff: famOff, nameLen: famLen)
        if famIdx == 0xFFFF_FFFF { return }
        let fb: u64 = (fCount as u64) * 8
        UnsafeRawBuffer.store<u32>(self.fonts, at: fb, pOff)
        UnsafeRawBuffer.store<u32>(self.fonts, at: fb + 1, famOff)
        UnsafeRawBuffer.store<u32>(self.fonts, at: fb + 2, famLen)
        UnsafeRawBuffer.store<u32>(self.fonts, at: fb + 3, styleOff)
        UnsafeRawBuffer.store<u32>(self.fonts, at: fb + 4, styleLen)
        UnsafeRawBuffer.store<u32>(self.fonts, at: fb + 5, famIdx)
        UnsafeRawBuffer.store<u32>(self.fonts, at: fb + 6, UnsafeRawBuffer.load<u32>(self.families, at: (famIdx as u64) * 4 + 2))
        UnsafeRawBuffer.store<u32>(self.families, at: (famIdx as u64) * 4 + 2, fCount)
        UnsafeRawBuffer.store<u32>(self.families, at: (famIdx as u64) * 4 + 3, UnsafeRawBuffer.load<u32>(self.families, at: (famIdx as u64) * 4 + 3) +% 1)
        UnsafeRawBuffer.store<u32>(self.counts, at: 0, fCount +% 1)
    }

    private fun cmpStr(self, aOff: u32, aLen: u32, bOff: u32, bLen: u32) -> i32 {
        let minL: usize = (aLen < bLen ? aLen : bLen) as usize
        for i in 0..minL {
            let ca: u8 = UnsafeRawBuffer.load<u8>(self.strings, at: (aOff as u64) +% (i as u64))
            let cb: u8 = UnsafeRawBuffer.load<u8>(self.strings, at: (bOff as u64) +% (i as u64))
            if ca != cb { return ca < cb ? -1 : 1 }
        }
        aLen == bLen ? 0 : (aLen < bLen ? -1 : 1)
    }

    private fun writeFamilyRow(self, idx: u32, k0: u32, k1: u32, k2: u32, k3: u32) {
        let db: u64 = (idx as u64) * 4
        UnsafeRawBuffer.store<u32>(self.families, at: db, k0)
        UnsafeRawBuffer.store<u32>(self.families, at: db + 1, k1)
        UnsafeRawBuffer.store<u32>(self.families, at: db + 2, k2)
        UnsafeRawBuffer.store<u32>(self.families, at: db + 3, k3)
    }

    private fun findOrInsertFamily(self, nameOff: u32, nameLen: u32) -> u32 {
        let famCount: u32 = UnsafeRawBuffer.load<u32>(self.counts, at: 1)
        for i in 0..(famCount as usize) {
            let b: u64 = (i as u64) * 4
            if self.cmpStr(aOff: UnsafeRawBuffer.load<u32>(self.families, at: b), aLen: UnsafeRawBuffer.load<u32>(self.families, at: b + 1), bOff: nameOff, bLen: nameLen) == 0 {
                return i as u32
            }
        }
        if famCount >= 512 { return 0xFFFF_FFFF }
        self.writeFamilyRow(idx: famCount, k0: nameOff, k1: nameLen, k2: 0xFFFF_FFFF, k3: 0)
        UnsafeRawBuffer.store<u32>(self.counts, at: 1, famCount +% 1)
        famCount
    }

    private fun sortFamilies(self) {
        let n: u32 = self.familyCount()
        if n < 2 { return }
        var i: u32 = 1
        for i < n limit 512 {
            let b: u64 = (i as u64) * 4
            let k0: u32 = UnsafeRawBuffer.load<u32>(self.families, at: b)
            let k1: u32 = UnsafeRawBuffer.load<u32>(self.families, at: b + 1)
            let k2: u32 = UnsafeRawBuffer.load<u32>(self.families, at: b + 2)
            let k3: u32 = UnsafeRawBuffer.load<u32>(self.families, at: b + 3)
            var j: u32 = i
            for j > 0 limit 512 {
                let pb: u64 = ((j - 1) as u64) * 4
                if self.cmpStr(aOff: UnsafeRawBuffer.load<u32>(self.families, at: pb), aLen: UnsafeRawBuffer.load<u32>(self.families, at: pb + 1), bOff: k0, bLen: k1) <= 0 { break }
                for w in 0..4 { UnsafeRawBuffer.store<u32>(self.families, at: (j as u64) * 4 + (w as u64), UnsafeRawBuffer.load<u32>(self.families, at: pb + (w as u64))) }
                j -= 1
            }
            self.writeFamilyRow(idx: j, k0: k0, k1: k1, k2: k2, k3: k3)
            i += 1
        }
    }
}
