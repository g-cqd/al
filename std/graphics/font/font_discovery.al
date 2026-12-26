/// `al` system TrueType font discovery (`al.std.graphics.font.font_discovery`) —
/// primary type `SystemFontIndex` (POSIX `opendir`/`readdir`/`openat` catalog grouped by Typeface family).
///
/// ```al
/// if Target.os != .macOS { true } else {
///     let idx = SystemFontIndex.scanMacOS()
///     let n: u32 = idx.familyCount()
///     idx.release()
///     n > 0
/// }
/// ```
proven mod al.std.graphics.font.font_discovery

use al.std.graphics.font.font
use al.std.graphics.font.font_io
use al.std.graphics.font.font_name
use al.std.graphics.font.sfnt_tables
use al.std.graphics.render.render

target(posix)
native fun opendir(_ path: u64) -> u64
target(posix)
native fun readdir(_ dir: u64) -> u64
target(posix)
native fun closedir(_ dir: u64) -> i32
target(posix)
native fun getenv(_ name: Str) -> u64
target(posix)
native fun openat(_ dirfd: i32, _ path: u64, _ flags: i32, _ mode: u32) -> i32
target(posix)
native fun lseek(_ fd: i32, _ off: i64, _ whence: i32) -> i64
target(posix)
native fun close(_ fd: i32) -> i32
target(posix)
native fun mmap(_ addr: u64, _ len: usize, _ prot: i32, _ flags: i32, _ fd: i32, _ off: i64) -> u64

/// Discovered system TrueType font catalog grouped alphabetically by Typeface family (`linear struct`).
pub linear struct SystemFontIndex {
    let fonts: u64
    let families: u64
    let strings: u64
    let counts: u64

    /// Scans macOS system & user font directories (`/System/Library/Fonts`, `Supplemental`, `/Library/Fonts`, `~/Library/Fonts`).
    pub static fun scanMacOS() -> SystemFontIndex {
        let idx = SystemFontIndex(
            fonts: unsafe { allocateZeroed(1536 * 8, stride: 4) },
            families: unsafe { allocateZeroed(512 * 4, stride: 4) },
            strings: unsafe { allocateZeroed(262_144, stride: 1) },
            counts: unsafe { allocateZeroed(8, stride: 4) }
        )
        idx.scanDirLiteral("/System/Library/Fonts")
        idx.scanDirLiteral("/System/Library/Fonts/Supplemental")
        idx.scanDirLiteral("/Library/Fonts")
        idx.scanUserHomeFonts()
        idx.sortFamilies()
        idx
    }

    /// Releases all index buffers cleanly.
    pub consuming fun release() {
        if self.fonts != 0 {
            unsafe { UnsafeRawBuffer.free(self.fonts) }
        }
        if self.families != 0 {
            unsafe { UnsafeRawBuffer.free(self.families) }
        }
        if self.strings != 0 {
            unsafe { UnsafeRawBuffer.free(self.strings) }
        }
        if self.counts != 0 {
            unsafe { UnsafeRawBuffer.free(self.counts) }
        }
    }

    /// Total number of discovered unique Typeface families.
    pub fun familyCount() -> u32 {
        unsafe { (self.counts as *u32)[1] }
    }
    /// Total number of discovered TrueType font files across all families.
    pub fun fontCount() -> u32 {
        unsafe { (self.counts as *u32)[0] }
    }
    /// Number of font styles/faces inside Typeface family `familyIdx`.
    pub fun faceCount(familyIdx: u32) -> u32 {
        familyIdx >= self.familyCount() ? 0 : unsafe { (self.families as *u32)[(familyIdx as u64) * 4 + 3] }
    }

    /// Copies the Typeface family name into `out`; returns byte count.
    pub fun familyName(_ familyIdx: u32, out: inout Span<u8>) -> usize {
        if familyIdx >= self.familyCount() {
            return 0
        }
        let b: u64 = (familyIdx as u64) * 4
        let fams: *u32 = self.families
        self.copyStr(off: unsafe { fams[b] }, len: unsafe { fams[b + 1] }, &out)
    }

    private fun resolveFontIndex(familyIdx: u32, faceIdx: u32) -> u32 {
        if familyIdx >= self.familyCount() {
            return 0xFFFF_FFFF
        }
        let fams: *u32 = self.families
        let fnts: *u32 = self.fonts
        var cur: u32 = unsafe { fams[(familyIdx as u64) * 4 + 2] }
        var k: u32 = 0
        for cur != 0xFFFF_FFFF && k < faceIdx limit 64 {
            cur = unsafe { fnts[(cur as u64) * 8 + 6] }
            k += 1
        }
        cur
    }

    /// Copies the Style/Subfamily name (e.g. `"Regular"`, `"Bold"`, `"Italic"`) for `(familyIdx, faceIdx)` into `out`.
    pub fun faceStyleName(familyIdx: u32, faceIdx: u32, out: inout Span<u8>) -> usize {
        let fi: u32 = self.resolveFontIndex(familyIdx: familyIdx, faceIdx: faceIdx)
        if fi == 0xFFFF_FFFF {
            return 0
        }
        let b: u64 = (fi as u64) * 8
        let fnts: *u32 = self.fonts
        self.copyStr(off: unsafe { fnts[b + 3] }, len: unsafe { fnts[b + 4] }, &out)
    }

    /// Memory-maps the `.ttf` file for `(familyIdx, faceIdx)` as a zero-copy `FontData`.
    pub fun loadFontData(familyIdx: u32, faceIdx: u32) throws(FontError) -> FontData {
        let fi: u32 = self.resolveFontIndex(familyIdx: familyIdx, faceIdx: faceIdx)
        if fi == 0xFFFF_FFFF {
            throw .ioFailed
        }
        let pOff: u32 = unsafe { (self.fonts as *u32)[(fi as u64) * 8] }
        try unsafe { SystemFontIndex.mmapPath(self.strings +% (pOff as u64)) }
    }

    private static fun rawOpenAt(_ pathPtr: u64) -> i32 {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { openat(-2, pathPtr, 4, 0) } }
    }
    private static fun rawLseekEnd(_ fd: i32) -> i64 {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { lseek(fd, 0, 2) } }
    }
    private static fun rawClose(_ fd: i32) -> i32 {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { close(fd) } }
    }
    private static fun rawMmap(_ size: usize, _ fd: i32) -> u64 {
        if Target.arch == .wasm32 { return 0xFFFF_FFFF_FFFF_FFFF }
        switch Target.os { case .macOS, .iOS, .linux { mmap(0, size, 1, 2, fd, 0) } }
    }
    private static fun rawGetenv(_ name: Str) -> u64 {
        if Target.arch == .wasm32 { return 0 }
        switch Target.os { case .macOS, .iOS, .linux { getenv(name) } }
    }
    private static fun rawOpendir(_ path: u64) -> u64 {
        if Target.arch == .wasm32 { return 0 }
        switch Target.os { case .macOS, .iOS, .linux { opendir(path) } }
    }
    private static fun rawReaddir(_ dir: u64) -> u64 {
        if Target.arch == .wasm32 { return 0 }
        switch Target.os { case .macOS, .iOS, .linux { readdir(dir) } }
    }
    private static fun rawClosedir(_ dir: u64) -> i32 {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { closedir(dir) } }
    }

    private static fun mmapPath(_ pathPtr: u64) throws(FontError) -> FontData
    spec { effects unsafe } {
        let fd: i32 = SystemFontIndex.rawOpenAt(pathPtr)
        if fd < 0 {
            throw .ioFailed
        }
        defer {
            let _c: i32 = SystemFontIndex.rawClose(fd)
        }
        let size: i64 = SystemFontIndex.rawLseekEnd(fd)
        if size <= 12 || size > 67_108_864 {
            throw .ioFailed
        }
        let mapped: u64 = SystemFontIndex.rawMmap(size as usize, fd)
        if mapped == 0 || mapped == 0xFFFF_FFFF_FFFF_FFFF {
            throw .ioFailed
        }
        FontData.adoptMapped(pointer: mapped, byteCount: size as u64)
    }

    private fun copyStr(off: u32, len: u32, out: inout Span<u8>) -> usize {
        let lim: usize = (len as usize) < out.count ? (len as usize) : out.count
        let strs: *u8 = self.strings
        for i in 0..lim {
            out[i] = unsafe { strs[(off as u64) +% (i as u64)] }
        }
        lim
    }

    private fun scanDirLiteral(_ dir: Str) {
        let dirBuf: u64 = unsafe { allocateZeroed(512, stride: 1) }
        defer {
            unsafe { UnsafeRawBuffer.free(dirBuf) }
        }
        let src = dir as *u8
        var dst: *u8 = dirBuf
        var n: usize = 0
        for i in 0..255 {
            let b: u8 = unsafe { src[i] }
            if b == 0 {
                break
            }
            unsafe { dst[i] = b }
            n = i + 1
        }
        self.scanDirRaw(dirBuf, len: n)
    }

    private fun scanUserHomeFonts() {
        let home: u64 = SystemFontIndex.rawGetenv("HOME")
        if home == 0 {
            return
        }
        let dirBuf: u64 = unsafe { allocateZeroed(512, stride: 1) }
        defer {
            unsafe { UnsafeRawBuffer.free(dirBuf) }
        }
        let hp: *u8 = home
        let suf = "/Library/Fonts" as *u8
        var dst: *u8 = dirBuf
        var n: usize = 0
        for i in 0..200 {
            let b: u8 = unsafe { hp[i] }
            if b == 0 {
                break
            }
            unsafe { dst[n] = b }
            n +%= 1
        }
        for i in 0..32 {
            let b: u8 = unsafe { suf[i] }
            if b == 0 || n >= 254 {
                break
            }
            unsafe { dst[n] = b }
            n +%= 1
        }
        self.scanDirRaw(dirBuf, len: n)
    }

    private static fun isTtfEntry(_ ent: u64, nLen: u32) -> bool
    spec { effects unsafe } {
        if nLen < 5 || nLen > 240 {
            return false
        }
        let ep: *u8 = ent
        let base: u64 = 21 +% (nLen as u64) -% 4
        ep[base] == '.'
            && (ep[base +% 1] | 32) == 't'
            && (ep[base +% 2] | 32) == 't'
            && (ep[base +% 3] | 32) == 'f'
    }

    private fun scanDirRaw(_ dirBuf: u64, len: usize) {
        let d: u64 = SystemFontIndex.rawOpendir(dirBuf)
        if d == 0 {
            return
        }
        defer {
            let _c: i32 = SystemFontIndex.rawClosedir(d)
        }
        let fullBuf: u64 = unsafe { allocateZeroed(512, stride: 1) }
        defer {
            unsafe { UnsafeRawBuffer.free(fullBuf) }
        }
        let dirP: *u8 = dirBuf
        var fullP: *u8 = fullBuf
        for _ in 0..4096 {
            let ent: u64 = SystemFontIndex.rawReaddir(d)
            if ent == 0 {
                break
            }
            let nLen = unsafe { (ent as *u16)[9] } as u32
            if !unsafe { SystemFontIndex.isTtfEntry(ent, nLen: nLen) } {
                continue
            }
            let entP: *u8 = ent
            unsafe {
                for i in 0..len {
                    fullP[i] = dirP[i]
                }
                fullP[len] = '/'
                for i in 0..(nLen as usize) {
                    fullP[len + 1 + i] = entP[21 + (i as u64)]
                }
                fullP[len + 1 + (nLen as usize)] = 0
            }
            self.inspectAndRegister(pathPtr: fullBuf, pathLen: (len as u32) +% 1 +% nLen)
        }
    }

    private fun readNameOrFallback(buf: u64, len: u64, nameOff: u64, primary: u32, fallback: u32, dstOff: u32, maxOut: u32) -> u32 {
        let dst: u64 = self.strings +% (dstOff as u64)
        let n: u32 = unsafe { OpenTypeName.readNameID(buf, len, nameOff: nameOff, nameID: primary, dst: dst, maxOut: maxOut) }
        n > 0 ? n : unsafe { OpenTypeName.readNameID(buf, len, nameOff: nameOff, nameID: fallback, dst: dst, maxOut: maxOut) }
    }

    private static fun hasRequiredTables(_ buf: u64, _ len: u64) -> u64
    spec { effects unsafe } {
        let ver: u32 = BigEndian.readU32(buf, len, 0)
        if ver != 0x0001_0000 && ver != 0x7472_7565 {
            return 0
        }
        if FontTables.optional(buf, len, tag: 0x676C_7966) == 0 || FontTables.optional(buf, len, tag: 0x636D_6170) == 0 {
            return 0
        }
        FontTables.optional(buf, len, tag: 0x6E61_6D65) >> 32
    }

    private fun inspectAndRegister(pathPtr: u64, pathLen: u32) {
        var cnts: *u32 = self.counts
        let fCount: u32 = unsafe { cnts[0] }
        let famOff: u32 = unsafe { cnts[2] }
        if fCount >= 1536 || pathLen >= 510 || famOff >= 261_200 {
            return
        }
        let data: FontData = do { try unsafe { SystemFontIndex.mmapPath(pathPtr) } } catch _ { return }
        let nameOff: u64 = unsafe { SystemFontIndex.hasRequiredTables(unsafe { data.rawPointer }, data.byteCount) }
        if nameOff == 0 {
            return
        }
        let famLen: u32 = self.readNameOrFallback(buf: unsafe { data.rawPointer }, len: data.byteCount, nameOff: nameOff, primary: 16, fallback: 1, dstOff: famOff, maxOut: 64)
        var strs: *u8 = self.strings
        if famLen == 0 || famLen >= 64 || unsafe { strs[famOff as u64] } == '.' {
            return
        }
        let styleOff: u32 = famOff +% famLen +% 1
        var styleLen: u32 = self.readNameOrFallback(buf: unsafe { data.rawPointer }, len: data.byteCount, nameOff: nameOff, primary: 17, fallback: 2, dstOff: styleOff, maxOut: 48)
        if styleLen == 0 || styleLen >= 48 {
            unsafe { strs[styleOff as u64] = 'R' }
            styleLen = 1
        }
        let pOff: u32 = styleOff +% styleLen +% 1
        let srcP: *u8 = pathPtr
        unsafe {
            for i in 0..(pathLen as usize) {
                strs[(pOff as u64) +% (i as u64)] = srcP[i]
            }
            strs[(pOff +% pathLen) as u64] = 0
            cnts[2] = pOff +% pathLen +% 1
        }
        self.registerFontRecord(fCount: fCount, pOff: pOff, famOff: famOff, famLen: famLen, styleOff: styleOff, styleLen: styleLen)
    }

    private fun registerFontRecord(fCount: u32, pOff: u32, famOff: u32, famLen: u32, styleOff: u32, styleLen: u32) {
        let famIdx: u32 = self.findOrInsertFamily(nameOff: famOff, nameLen: famLen)
        if famIdx == 0xFFFF_FFFF {
            return
        }
        let fb: u64 = (fCount as u64) * 8
        let famB: u64 = (famIdx as u64) * 4
        unsafe {
            var fnts: *u32 = self.fonts
            var fams: *u32 = self.families
            var cnts: *u32 = self.counts
            fnts[fb] = pOff
            fnts[fb + 1] = famOff
            fnts[fb + 2] = famLen
            fnts[fb + 3] = styleOff
            fnts[fb + 4] = styleLen
            fnts[fb + 5] = famIdx
            fnts[fb + 6] = fams[famB + 2]
            fams[famB + 2] = fCount
            fams[famB + 3] +%= 1
            cnts[0] = fCount +% 1
        }
    }

    private fun cmpStr(aOff: u32, aLen: u32, bOff: u32, bLen: u32) -> i32 {
        let minL = (aLen < bLen ? aLen : bLen) as usize
        let strs: *u8 = self.strings
        for i in 0..minL {
            let ca: u8 = unsafe { strs[(aOff as u64) +% (i as u64)] }
            let cb: u8 = unsafe { strs[(bOff as u64) +% (i as u64)] }
            if ca != cb {
                return ca < cb ? -1 : 1
            }
        }
        aLen == bLen ? 0 : (aLen < bLen ? -1 : 1)
    }

    private fun writeFamilyRow(idx: u32, k0: u32, k1: u32, k2: u32, k3: u32) {
        let db: u64 = (idx as u64) * 4
        unsafe {
            var fams: *u32 = self.families
            fams[db] = k0
            fams[db + 1] = k1
            fams[db + 2] = k2
            fams[db + 3] = k3
        }
    }

    private fun findOrInsertFamily(nameOff: u32, nameLen: u32) -> u32 {
        var cnts: *u32 = self.counts
        let fams: *u32 = self.families
        let famCount: u32 = unsafe { cnts[1] }
        for i in 0..(famCount as usize) {
            let b: u64 = (i as u64) * 4
            if self.cmpStr(aOff: unsafe { fams[b] }, aLen: unsafe { fams[b + 1] }, bOff: nameOff, bLen: nameLen) == 0 {
                return i as u32
            }
        }
        if famCount >= 512 {
            return 0xFFFF_FFFF
        }
        self.writeFamilyRow(idx: famCount, k0: nameOff, k1: nameLen, k2: 0xFFFF_FFFF, k3: 0)
        unsafe { cnts[1] = famCount +% 1 }
        famCount
    }

    private fun sortFamilies() {
        let n: u32 = self.familyCount()
        if n < 2 {
            return
        }
        var fams: *u32 = self.families
        var i: u32 = 1
        for i < n limit 512 {
            let b: u64 = (i as u64) * 4
            let k0: u32 = unsafe { fams[b] }
            let k1: u32 = unsafe { fams[b + 1] }
            let k2: u32 = unsafe { fams[b + 2] }
            let k3: u32 = unsafe { fams[b + 3] }
            var j: u32 = i
            for j > 0 limit 512 {
                let pb: u64 = ((j - 1) as u64) * 4
                if self.cmpStr(aOff: unsafe { fams[pb] }, aLen: unsafe { fams[pb + 1] }, bOff: k0, bLen: k1) <= 0 {
                    break
                }
                unsafe {
                    for w in 0..4 {
                        fams[(j as u64) * 4 + (w as u64)] = fams[pb + (w as u64)]
                    }
                }
                j -= 1
            }
            self.writeFamilyRow(idx: j, k0: k0, k1: k1, k2: k2, k3: k3)
            i += 1
        }
    }
}

suite "SystemFontIndex macOS font discovery" {
    test "scanMacOS discovers sorted system font families with valid face counts" {
        if Target.os != .macOS {
            return
        }
        let idx = SystemFontIndex.scanMacOS()
        defer {
            idx.release()
        }
        let fams: u32 = idx.familyCount()
        var nameBuf = Span<u8>(stack: 128)
        let nameLen: usize = idx.familyName(0, &nameBuf)
        expect(fams > 5)
        expect(idx.faceCount(familyIdx: 0) >= 1)
        expect(nameLen > 0)
    }
}
