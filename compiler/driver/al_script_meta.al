/// PEP-723 `// /// script` Metadata Parser, Comment-Safe Dependency Gate & Local-Import Cache Keying (`BSOTA-44A`, `t902`).
mod compiler.driver.al_script_meta

use compiler.driver.al_cache
use compiler.driver.al_fs

extern "C" {
    fun open(_ path: Str, _ oflag: i32, _ mode: i32) -> i32
    fun read(_ fd: i32, _ buf: Str, _ count: usize) -> i64
    fun close(_ fd: i32) -> i32
    fun fstat(_ fd: i32, _ statBuf: Str) -> i32
    fun getenv(_ name: Str) -> Str
}

/// Comment-safe PEP-723 metadata parser & transitive local-import digest folder for `DriverScriptCache`.
pub struct DriverScriptMeta {
    private static fun hasBytesAt(_ src: Span<u8>, at off: usize, lim: usize, _ pat: Str, plen: usize) -> bool {
        if off +% plen > lim || off +% plen > src.count { return false }
        let p: *u8 = pat
        for i in 0..plen { if src[off +% i] != p[i] { return false } }
        true
    }

    private static fun lineContains(_ src: Span<u8>, lo: usize, hi: usize, _ pat: Str, plen: usize) -> bool {
        if plen == 0 || hi < lo || hi -% lo < plen { return false }
        for i in lo..(hi -% plen +% 1) {
            if DriverScriptMeta.hasBytesAt(src, at: i, lim: hi, pat, plen: plen) { return true }
        }
        false
    }

    private static fun stripTomlComment(_ src: Span<u8>, lo: usize, hi: usize) -> usize {
        var inQ = false
        var esc = false
        for i in lo..hi {
            let b: u8 = src[i]
            if inQ {
                if esc { esc = false }
                else if b == 92 { esc = true }
                else if b == '"' { inQ = false }
            } else if b == '"' { inQ = true }
            else if b == '#' { return i }
        }
        hi
    }

    private static fun isEmptyBracketValue(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        var open: usize = hi
        for i in lo..hi { if src[i] == '[' { open = i
            break } }
        if open >= hi { return false }
        for i in (open +% 1)..hi {
            let b: u8 = src[i]
            if b == ']' { return true }
            if b != ' ' && b != '\t' && b != '\r' { return false }
        }
        false
    }

    private static fun parseOptFastOrBal(_ src: Span<u8>, lo: usize, hi: usize, meta: inout Span<u32>) -> bool {
        if DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "\"fast\"", plen: 6)
            || DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "\"debug\"", plen: 7)
            || DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "= 0", plen: 3) { meta[0] = 0
            return true }
        if DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "\"balanced\"", plen: 10)
            || DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "= 1", plen: 3) { meta[0] = 1
            return true }
        false
    }

    private static fun parseOptMetaLine(_ src: Span<u8>, lo: usize, hi: usize, meta: inout Span<u32>) {
        if !DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "optimize", plen: 8)
            && !DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "opt =", plen: 5) { return }
        if DriverScriptMeta.parseOptFastOrBal(src, lo: lo, hi: hi, &meta) { return }
        if DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "\"aggressive\"", plen: 12)
            || DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "= 3", plen: 3) { meta[0] = 3 }
        else if DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "\"release\"", plen: 9)
            || DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "= 2", plen: 3) { meta[0] = 2 }
    }

    private static fun parseCapMetaLine(_ src: Span<u8>, lo: usize, hi: usize, meta: inout Span<u32>) {
        if !DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "capabilities", plen: 12)
            && !DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "caps", plen: 4) { return }
        var mask: u32 = 0
        if DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "io.stdio", plen: 8) { mask |= 1 }
        if DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "io.fs", plen: 5) { mask |= 2 }
        if DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "io.process", plen: 10) { mask |= 4 }
        if DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "io.net", plen: 6) { mask |= 8 }
        if DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "io.clock", plen: 8) { mask |= 16 }
        meta[2] = mask
    }

    private static fun parseMetaBodyLine(_ src: Span<u8>, lo: usize, hi0: usize, meta: inout Span<u32>) {
        let hi: usize = DriverScriptMeta.stripTomlComment(src, lo: lo, hi: hi0)
        DriverScriptMeta.parseOptMetaLine(src, lo: lo, hi: hi, &meta)
        DriverScriptMeta.parseCapMetaLine(src, lo: lo, hi: hi, &meta)
        let isLax: bool = (DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "proven", plen: 6)
            && DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "false", plen: 5))
            || DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "\"lax\"", plen: 5)
        if isLax { meta[1] = 0 }
        let hasDep: bool = DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "dependencies", plen: 12)
            || DriverScriptMeta.lineContains(src, lo: lo, hi: hi, "deps", plen: 4)
        if hasDep && !DriverScriptMeta.isEmptyBracketValue(src, lo: lo, hi: hi) { meta[3] = 1 }
    }

    /// Parses optional PEP-723 `// /// script ... // ///` header (`meta[0]=opt, [1]=proven, [2]=capMask, [3]=hasDeps`).
    pub static fun parseScriptMeta(_ src: Span<u8>, len: usize, defaultOpt: u32, meta: inout Span<u32>) {
        meta[0] = defaultOpt
        meta[1] = 1
        meta[2] = 23
        meta[3] = 0
        var inBlock = false
        var cur: usize = 0
        while cur < len && cur < src.count limit len +% 1 {
            var eol: usize = cur
            while eol < len && eol < src.count && src[eol] != '\n' limit len +% 1 { eol +%= 1 }
            let isStart: bool = DriverScriptMeta.hasBytesAt(src, at: cur, lim: eol, "// /// script", plen: 13)
            let isEnd: bool = inBlock && DriverScriptMeta.hasBytesAt(src, at: cur, lim: eol, "// ///", plen: 6)
            if isStart { inBlock = true }
            else if isEnd { return }
            else if inBlock { DriverScriptMeta.parseMetaBodyLine(src, lo: cur, hi0: eol, &meta) }
            cur = eol < len ? (eol +% 1) : len
        }
    }

    private static fun readDepBytes(_ relPath: Str, outLen: inout Span<usize>) -> Span<u8> {
        outLen[0] = 0xFFFF_FFFF
        let fd: i32 = open(relPath, Target.os == .linux ? 0x0008_0800 : 0x0100_0004, 0)
        if fd < 0 { return Span<u8>.allocate(count: 16) }
        var st = Span<u64>(stack: 24)
        if fstat(fd, st.ptr) != 0 { let _c0: i32 = close(fd)
            return Span<u8>.allocate(count: 16) }
        let sz: usize = Target.os == .linux ? (st[6] as usize) : (st[12] as usize)
        let modeWord: u64 = Target.os == .linux ? (Target.arch == .arm64 ? st[2] : st[3]) : (st[0] >> 32)
        if ((modeWord & 0xF000) as u32) != 0x8000 || sz > 16_777_216 { let _c1: i32 = close(fd)
            return Span<u8>.allocate(count: 16) }
        var buf = Span<u8>.allocate(count: sz +% 16)
        var total: usize = 0
        while total < sz +% 16 limit 4096 {
            let n: i64 = read(fd, buf[total..(sz +% 16)].ptr, (sz +% 16) -% total)
            if n <= 0 { break }
            total +%= (n as usize)
        }
        let _c2: i32 = close(fd)
        outLen[0] = total
        buf
    }

    private static fun isModStopByte(_ b: u8) -> bool { b == ' ' || b == '\t' || b == '\r' || b == '/' }

    private static fun isAlStdPrefix(_ rel: Span<u8>, n: usize) -> bool {
        n >= 3 && rel[0] == 'a' && rel[1] == 'l' && rel[2] == '/'
    }

    private static fun buildLocalModPath(_ src: Span<u8>, lo: usize, hi: usize, rel: inout Span<u8>) -> usize {
        var n: usize = 0
        for i in lo..hi {
            let b: u8 = src[i]
            if DriverScriptMeta.isModStopByte(b) { break }
            if n +% 5 < rel.count {
                rel[n] = b == '.' ? '/' : b
                n +%= 1
            }
        }
        if n == 0 || DriverScriptMeta.isAlStdPrefix(rel, n: n) { return 0 }
        rel[n] = '.'
        rel[n +% 1] = 'a'
        rel[n +% 2] = 'l'
        rel[n +% 3] = 0
        n
    }

    private static fun foldLocalUseFile(_ src: Span<u8>, lo: usize, hi: usize, hdr: inout Span<u8>, pos: inout Span<usize>) {
        var rel = Span<u8>(stack: 256)
        if DriverScriptMeta.buildLocalModPath(src, lo: lo, hi: hi, &rel) == 0 { return }
        var fLen = Span<usize>(stack: 1)
        var depBytes: Span<u8> = DriverScriptMeta.readDepBytes(rel.ptr, &fLen)
        defer { depBytes.deallocate() }
        if fLen[0] == 0xFFFF_FFFF { return }
        var depHex = Span<u8>(stack: 65)
        DriverCache.sha256HexBytes(depBytes, dataLen: fLen[0], &depHex)
        for k in 0..16 { if pos[0] < hdr.count { hdr[pos[0]] = depHex[k]
            pos[0] +%= 1 } }
    }

    /// Folds `AL_STD_DIR` and SHA-256 digests of all local relative `use <mod>` files into `hdr[pos[0]..]` (`F-05`).
    pub static fun foldLocalImports(_ wrapped: Span<u8>, wLen: usize, hdr: inout Span<u8>, pos: inout Span<usize>) {
        let stdEnv: Str = getenv("AL_STD_DIR")
        if (stdEnv as u64) != 0 {
            let next: usize = DriverFS.copyStr(stdEnv, &hdr, at: pos[0])
            if next > 0 { pos[0] = next -% 1 }
        }
        var cur: usize = 0
        while cur < wLen && cur < wrapped.count && pos[0] +% 32 < hdr.count limit wLen +% 1 {
            var eol: usize = cur
            while eol < wLen && eol < wrapped.count && wrapped[eol] != '\n' limit wLen +% 1 { eol +%= 1 }
            var p: usize = cur
            while p < eol && (wrapped[p] == ' ' || wrapped[p] == '\t') limit 64 { p +%= 1 }
            if DriverScriptMeta.hasBytesAt(wrapped, at: p, lim: eol, "use ", plen: 4) {
                DriverScriptMeta.foldLocalUseFile(wrapped, lo: p +% 4, hi: eol, &hdr, &pos)
            }
            cur = eol < wLen ? (eol +% 1) : wLen
        }
    }
}
