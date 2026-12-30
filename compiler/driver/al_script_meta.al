/// PEP-723 `// /// script` Metadata Parser, Comment-Safe Dependency Gate & Transitive Local-Import Cache Keying (`BSOTA-44A`, `BSOTA-48A F-02`).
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

/// Comment-safe PEP-723 metadata parser & transitive (`O_NOFOLLOW`) local-import digest folder for `DriverScriptCache`.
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

    private static fun isSpaceOrTab(_ b: u8) -> bool { b == ' ' || b == '\t' || b == '\r' }

    /// Returns `true` ONLY if `src[lo..hi)` contains `[` followed solely by optional spaces/tabs, `]`,
    /// and ONLY whitespace (`' '`, `'\t'`, `'\r'`) until `hi` (blocks `dependencies = [] , "evil"`, `F-02`).
    private static fun isEmptyBracketValue(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        var open: usize = hi
        for i in lo..hi { if src[i] == '[' { open = i
            break } }
        if open >= hi { return false }
        var close: usize = hi
        for i in (open +% 1)..hi {
            if src[i] == ']' { close = i
                break }
            if !DriverScriptMeta.isSpaceOrTab(src[i]) { return false }
        }
        if close >= hi { return false }
        for j in (close +% 1)..hi { if !DriverScriptMeta.isSpaceOrTab(src[j]) { return false } }
        true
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

    /// Maximum transitive local `use` dependencies folded into a script cache key (`256`, 4× raised).
    pub static fun maxTransitiveDeps() -> usize { 256 }

    /// Maximum transitive local `use` BFS depth (`32`, 4× raised).
    pub static fun maxTransitiveDepth() -> u32 { 32 }

    /// Opens local import file with `O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW` (CWE-59 symlink defense, `F-02`).
    private static fun openDepNoFollowFlags() -> i32 {
        if Target.os == .linux { return Target.arch == .arm64 ? 0x0008_8800 : 0x000A_0800 }
        0x0100_0104
    }

    private static fun readDepBytes(_ relPath: Str, outLen: inout Span<usize>) -> Span<u8> {
        outLen[0] = 0xFFFF_FFFF
        let fd: i32 = open(relPath, DriverScriptMeta.openDepNoFollowFlags(), 0)
        if fd < 0 { return Span<u8>.allocate(count: 16) }
        var st = Span<u64>(stack: 24)
        if fstat(fd, st.ptr) != 0 { let _c0: i32 = close(fd)
            return Span<u8>.allocate(count: 16) }
        let sz: usize = Target.os == .linux ? (st[6] as usize) : (st[12] as usize)
        let modeWord: u64 = Target.os == .linux ? (Target.arch == .arm64 ? st[2] : st[3]) : (st[0] >> 32)
        if ((modeWord & 0xF000) as u32) != 0x8000 || sz > 67_108_864 { let _c1: i32 = close(fd)
            return Span<u8>.allocate(count: 16) }
        var buf = Span<u8>.allocate(count: sz +% 16)
        var total: usize = 0
        while total < sz +% 16 limit 65_536 {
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
        n +% 3
    }

    private static fun hashPath64(_ rel: Span<u8>, len: usize) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        for i in 0..len { h = (h ^ (rel[i] as u64)) *% 1_099_511_628_211 }
        h == 0 ? 1 : h
    }

    private static fun enqueueIfUnseen(
        _ rel: Span<u8>, rLen: usize, depth: u32,
        seen: inout Span<u64>, qPool: inout Span<u8>, qOffs: inout Span<u32>, qDepths: inout Span<u32>, qSt: inout Span<usize>
    ) {
        if rLen == 0 || depth > 32 || qSt[1] >= 256 || qSt[2] +% rLen +% 1 >= qPool.count { return }
        let h: u64 = DriverScriptMeta.hashPath64(rel, len: rLen)
        for i in 0..qSt[1] { if seen[i] == h { return } }
        let idx: usize = qSt[1]
        let off: usize = qSt[2]
        seen[idx] = h
        qOffs[idx] = off as u32
        qDepths[idx] = depth
        for i in 0..rLen { qPool[off +% i] = rel[i] }
        qPool[off +% rLen] = 0
        qSt[1] = idx +% 1
        qSt[2] = off +% rLen +% 1
    }

    private static fun scanSourceUseLines(
        _ src: Span<u8>, sLen: usize, nextDepth: u32,
        seen: inout Span<u64>, qPool: inout Span<u8>, qOffs: inout Span<u32>, qDepths: inout Span<u32>, qSt: inout Span<usize>
    ) {
        var rel = Span<u8>(stack: 1024)
        var cur: usize = 0
        while cur < sLen && cur < src.count limit sLen +% 1 {
            var eol: usize = cur
            while eol < sLen && eol < src.count && src[eol] != '\n' limit sLen +% 1 { eol +%= 1 }
            var p: usize = cur
            while p < eol && (src[p] == ' ' || src[p] == '\t') limit 256 { p +%= 1 }
            if DriverScriptMeta.hasBytesAt(src, at: p, lim: eol, "use ", plen: 4) {
                let rLen: usize = DriverScriptMeta.buildLocalModPath(src, lo: p +% 4, hi: eol, &rel)
                if rLen > 0 { DriverScriptMeta.enqueueIfUnseen(rel, rLen: rLen, depth: nextDepth, &seen, &qPool, &qOffs, &qDepths, &qSt) }
            }
            cur = eol < sLen ? (eol +% 1) : sLen
        }
    }

    private static fun foldOneQueuedDep(
        _ depPath: Str, nextDepth: u32, hdr: inout Span<u8>, pos: inout Span<usize>,
        seen: inout Span<u64>, qPool: inout Span<u8>, qOffs: inout Span<u32>, qDepths: inout Span<u32>, qSt: inout Span<usize>
    ) {
        var fLen = Span<usize>(stack: 1)
        var depBytes: Span<u8> = DriverScriptMeta.readDepBytes(depPath, &fLen)
        defer { depBytes.deallocate() }
        if fLen[0] == 0xFFFF_FFFF { return }
        var depHex = Span<u8>(stack: 65)
        DriverCache.sha256HexBytes(depBytes, dataLen: fLen[0], &depHex)
        for k in 0..16 { if pos[0] < hdr.count { hdr[pos[0]] = depHex[k]
            pos[0] +%= 1 } }
        if nextDepth <= 32 {
            DriverScriptMeta.scanSourceUseLines(depBytes, sLen: fLen[0], nextDepth: nextDepth, &seen, &qPool, &qOffs, &qDepths, &qSt)
        }
    }

    /// Folds `AL_STD_DIR` and SHA-256 digests of all direct & transitive local `use <mod>` files (BFS `depth <= 32`, `<= 256` deps, `O_NOFOLLOW`, `F-02`).
    pub static fun foldLocalImports(_ wrapped: Span<u8>, wLen: usize, hdr: inout Span<u8>, pos: inout Span<usize>) {
        let stdEnv: Str = getenv("AL_STD_DIR")
        if (stdEnv as u64) != 0 {
            let next: usize = DriverFS.copyStr(stdEnv, &hdr, at: pos[0])
            if next > 0 { pos[0] = next -% 1 }
        }
        var seen = Span<u64>.allocate(count: 256)
        var qPool = Span<u8>.allocate(count: 65_536)
        var qOffs = Span<u32>.allocate(count: 256)
        var qDepths = Span<u32>.allocate(count: 256)
        defer { seen.deallocate() }
        defer { qPool.deallocate() }
        defer { qOffs.deallocate() }
        defer { qDepths.deallocate() }
        var qSt = Span<usize>(stack: 3)
        qSt[0] = 0
        qSt[1] = 0
        qSt[2] = 0
        DriverScriptMeta.scanSourceUseLines(wrapped, sLen: wLen, nextDepth: 1, &seen, &qPool, &qOffs, &qDepths, &qSt)
        while qSt[0] < qSt[1] && pos[0] +% 16 < hdr.count limit 256 {
            let idx: usize = qSt[0]
            qSt[0] = idx +% 1
            let depPath = ((qPool.ptr as u64) +% (qOffs[idx] as u64)) as Str
            DriverScriptMeta.foldOneQueuedDep(depPath, nextDepth: qDepths[idx] +% 1, &hdr, &pos, &seen, &qPool, &qOffs, &qDepths, &qSt)
        }
    }
}

test "DriverScriptMeta rejects trailing garbage after dependencies = [] & parses clean PEP-723 headers" {
    var meta = Span<u32>(stack: 4)
    let trailEvil: Span<u8> = b"// /// script\n// dependencies = [] , \"evil\"\n// ///\n"
    DriverScriptMeta.parseScriptMeta(trailEvil, len: trailEvil.count, defaultOpt: 0, &meta)
    expect(meta[3] == 1)
    let cleanEmpty: Span<u8> = b"// /// script\n// dependencies = [  ]  # ok\n// ///\n"
    DriverScriptMeta.parseScriptMeta(cleanEmpty, len: cleanEmpty.count, defaultOpt: 0, &meta)
    expect(meta[3] == 0)
}
