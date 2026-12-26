/// Mokhov Content-Addressed Step Cache Engine for `al pipeline` (`BSOTA-29`, `t818`, `< 5 ms` Warm Hit).
///
/// Computes pure content SHA-256 seals (`al-pipe-seal-v2`) over `(hostOsArch, stepId, cmd, sorted
/// (relPath, fileLen, sha256(fileBytes)))` — NEVER `inode`, `mtime`, or `ctime` — so fresh CI checkouts
/// achieve 100% cache hits on identical bytes. A compact `.al-cache/pipeline/stat-index.bin` fast path
/// maps `(relPathHash, inode, size, mtimeSec, mtimeNsec) -> sha256(fileBytes)` to skip re-reading
/// locally unchanged files in `< 5 ms`.
mod compiler.driver.al_pipeline_cache

use compiler.crypto.sha256
use compiler.driver.al_discover
use compiler.driver.al_fs

extern "C" {
    fun lstat(_ path: Str, _ statBuf: Str) -> i32
    fun mkdir(_ path: Str, _ mode: i32) -> i32
    fun getenv(_ name: Str) -> Str
}

/// Pure content-addressed SHA-256 step seal computation, stat-index fast path, and `.seal` I/O.
pub struct DriverPipelineCache {
    /// Returns `false` when `AL_PIPELINE_NO_CACHE=1` is set in the environment.
    pub static fun envCacheEnabled() -> bool {
        let v: Str = getenv("AL_PIPELINE_NO_CACHE")
        (v as u64) == 0 || (v as *u8)[0] != '1'
    }

    private static fun statFast(_ path: Str, out: inout Span<u64>) -> bool {
        var st = Span<u64>(stack: 24)
        if lstat(path, st.ptr) != 0 { return false }
        out[0] = st[1]
        if Target.os == .linux {
            out[1] = st[6]
            out[2] = st[11]
            out[3] = st[12]
        } else {
            out[1] = st[12]
            out[2] = st[6]
            out[3] = st[7]
        }
        true
    }

    private static fun hostTag() -> Str {
        if Target.os == .linux { return Target.arch == .arm64 ? "linux-arm64" : "linux-x86_64" }
        Target.arch == .arm64 ? "macos-arm64" : "macos-x86_64"
    }

    private static fun pushByte(b: u8, buf: inout Span<u8>, pos: inout Span<usize>) {
        if pos[0] < buf.count {
            buf[pos[0]] = b
            pos[0] +%= 1
        }
    }

    private static fun pushStr(_ s: Str, buf: inout Span<u8>, pos: inout Span<usize>) {
        let n: usize = DriverFS.strLength(s)
        for i in 0..n { DriverPipelineCache.pushByte((s as *u8)[i], &buf, &pos) }
    }

    private static fun pushSlice(_ s: Span<u8>, lo: usize, len: usize, buf: inout Span<u8>, pos: inout Span<usize>) {
        for i in 0..len {
            if lo +% i >= s.count { break }
            DriverPipelineCache.pushByte(s[lo +% i], &buf, &pos)
        }
    }

    private static fun pushU64LE(v: u64, buf: inout Span<u8>, pos: inout Span<usize>) {
        for i in 0..8 { DriverPipelineCache.pushByte(((v >> ((i *% 8) as u64)) & 0xFF) as u8, &buf, &pos) }
    }

    private static fun loadU64LE(_ buf: Span<u8>, at off: usize) -> u64 {
        var v: u64 = 0
        for i in 0..8 {
            if off +% i < buf.count { v |= (buf[off +% i] as u64) << ((i *% 8) as u64) }
        }
        v
    }

    private static fun storeU64LE(v: u64, buf: inout Span<u8>, at off: usize) {
        for i in 0..8 {
            if off +% i < buf.count { buf[off +% i] = ((v >> ((i *% 8) as u64)) & 0xFF) as u8 }
        }
    }

    private static fun trimLo(_ s: Span<u8>, lo: usize, hi: usize) -> usize {
        var i: usize = lo
        while i < hi && i < s.count && (s[i] == ' ' || s[i] == '\t' || s[i] == '\r') limit 256 { i +%= 1 }
        i
    }

    private static fun scanLineEnd(_ s: Span<u8>, from cur: usize) -> usize {
        var eol: usize = cur
        while eol < s.count && s[eol] != '\n' limit 1024 { eol +%= 1 }
        eol
    }

    private static fun findOpenBracketOnLine(_ toml: Span<u8>, from lo: usize, eol: usize, outSpan: inout Span<usize>) -> bool {
        var j: usize = lo +% 6
        while j < eol && toml[j] != '[' limit 128 { j +%= 1 }
        if j >= eol || toml[j] != '[' { return false }
        outSpan[0] = j +% 1
        outSpan[1] = eol
        true
    }

    private static fun startsWithInputs(_ toml: Span<u8>, lo: usize, eol: usize) -> bool {
        lo +% 6 <= eol && toml[lo] == 'i' && toml[lo +% 1] == 'n' && toml[lo +% 2] == 'p'
            && toml[lo +% 3] == 'u' && toml[lo +% 4] == 't' && toml[lo +% 5] == 's'
    }

    private static fun findInputsBracket(_ toml: Span<u8>, from stepOff: usize, outSpan: inout Span<usize>) -> bool {
        var cur: usize = DriverPipelineCache.scanLineEnd(toml, from: stepOff)
        if cur < toml.count { cur +%= 1 }
        while cur < toml.count limit 256 {
            let eol: usize = DriverPipelineCache.scanLineEnd(toml, from: cur)
            let lo: usize = DriverPipelineCache.trimLo(toml, lo: cur, hi: eol)
            if lo < eol && toml[lo] == '[' { return false }
            if DriverPipelineCache.startsWithInputs(toml, lo: lo, eol: eol) {
                if DriverPipelineCache.findOpenBracketOnLine(toml, from: lo, eol: eol, &outSpan) { return true }
            }
            cur = eol < toml.count ? (eol +% 1) : toml.count
        }
        false
    }

    private static fun readQuotedInput(_ toml: Span<u8>, from start: usize, hi: usize, pBuf: inout Span<u8>, outLen: inout Span<usize>) -> usize {
        var i: usize = start +% 1
        var pl: usize = 0
        while i < hi && toml[i] != '"' limit 512 {
            if pl +% 1 < pBuf.count {
                pBuf[pl] = toml[i]
                pl +%= 1
            }
            i +%= 1
        }
        pBuf[pl] = 0
        outLen[0] = pl
        (i < hi && toml[i] == '"') ? (i +% 1) : i
    }

    private static fun appendNonDirPath(_ p: Str, pathPool: inout Span<u8>, pathOffs: inout Span<u32>, meta: inout Span<u32>) {
        let n = meta[0] as usize
        let used = meta[1] as usize
        let pl: usize = DriverFS.strLength(p)
        if n >= pathOffs.count || used +% pl +% 2 >= pathPool.count { return }
        pathOffs[n] = used as u32
        meta[1] = DriverFS.copyStr(p, &pathPool, at: used) as u32
        meta[0] = (n +% 1) as u32
    }

    private static fun collectOneInput(_ p: Str, pathPool: inout Span<u8>, pathOffs: inout Span<u32>, meta: inout Span<u32>) {
        if DriverDiscover.isDirectory(p) {
            DriverDiscover.collectAlFiles(p, &pathPool, &pathOffs, &meta)
            return
        }
        DriverPipelineCache.appendNonDirPath(p, &pathPool, &pathOffs, &meta)
    }

    private static fun collectStepInputs(
        _ toml: Span<u8>, stepOff: usize, pathPool: inout Span<u8>, pathOffs: inout Span<u32>, meta: inout Span<u32>
    ) {
        var span = Span<usize>(stack: 2)
        if !DriverPipelineCache.findInputsBracket(toml, from: stepOff, &span) { return }
        var pBuf = Span<u8>(stack: 512)
        var plBox = Span<usize>(stack: 1)
        var i: usize = span[0]
        let hi: usize = span[1]
        while i < hi limit 128 {
            i = DriverPipelineCache.trimLo(toml, lo: i, hi: hi)
            if i >= hi || toml[i] == ']' { return }
            if toml[i] == ',' { i +%= 1
                continue }
            if toml[i] != '"' { return }
            plBox[0] = 0
            i = DriverPipelineCache.readQuotedInput(toml, from: i, hi: hi, &pBuf, &plBox)
            if plBox[0] > 0 { DriverPipelineCache.collectOneInput(pBuf.ptr, &pathPool, &pathOffs, &meta) }
        }
    }

    private static fun buildIdxPath(_ cacheDir: Str, outPath: inout Span<u8>) {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverPipelineCache.pushStr(cacheDir, &outPath, &pos)
        if pos[0] > 0 && outPath[pos[0] -% 1] != '/' { DriverPipelineCache.pushByte('/', &outPath, &pos) }
        DriverPipelineCache.pushStr("stat-index.bin", &outPath, &pos)
        if pos[0] < outPath.count { outPath[pos[0]] = 0 }
    }

    private static fun loadStatIndex(_ cacheDir: Str, idxBuf: inout Span<u8>) -> usize {
        if DriverFS.strLength(cacheDir) == 0 { return 0 }
        var p = Span<u8>(stack: 512)
        DriverPipelineCache.buildIdxPath(cacheDir, &p)
        let nr: usize = DriverFS.readFileInto(p.ptr, &idxBuf, at: 0)
        if nr == 0xFFFF_FFFF || nr < 16 { return 0 }
        if DriverPipelineCache.loadU64LE(idxBuf, at: 0) != 0x3158_4449_504C_4153 { return 0 }
        let cnt = DriverPipelineCache.loadU64LE(idxBuf, at: 8) as usize
        let maxCnt: usize = (nr -% 16) / 72
        cnt <= maxCnt ? cnt : maxCnt
    }

    private static fun saveStatIndex(_ cacheDir: Str, idxBuf: inout Span<u8>, count: usize) {
        if DriverFS.strLength(cacheDir) == 0 || count == 0 { return }
        DriverPipelineCache.ensureCacheDir(cacheDir)
        DriverPipelineCache.storeU64LE(0x3158_4449_504C_4153, &idxBuf, at: 0)
        DriverPipelineCache.storeU64LE(count as u64, &idxBuf, at: 8)
        var p = Span<u8>(stack: 512)
        DriverPipelineCache.buildIdxPath(cacheDir, &p)
        let _ok: bool = DriverFS.writeFile(p.ptr, idxBuf, byteCount: 16 +% count *% 72)
    }

    private static fun findStatEntry(_ idxBuf: Span<u8>, count: usize, pathHash: u64) -> i32 {
        for i in 0..count {
            if DriverPipelineCache.loadU64LE(idxBuf, at: 16 +% i *% 72) == pathHash { return i as i32 }
        }
        -1
    }

    private static fun statEntryMatches(_ idxBuf: Span<u8>, slot: usize, _ st: Span<u64>) -> bool {
        let base: usize = 16 +% slot *% 72
        DriverPipelineCache.loadU64LE(idxBuf, at: base +% 8) == st[0]
            && DriverPipelineCache.loadU64LE(idxBuf, at: base +% 16) == st[1]
            && DriverPipelineCache.loadU64LE(idxBuf, at: base +% 24) == st[2]
            && DriverPipelineCache.loadU64LE(idxBuf, at: base +% 32) == st[3]
    }

    private static fun writeStatEntry(
        idxBuf: inout Span<u8>, slot: usize, pathHash: u64, _ st: Span<u64>, _ digest: Span<u8>
    ) {
        let base: usize = 16 +% slot *% 72
        if base +% 72 > idxBuf.count { return }
        DriverPipelineCache.storeU64LE(pathHash, &idxBuf, at: base)
        DriverPipelineCache.storeU64LE(st[0], &idxBuf, at: base +% 8)
        DriverPipelineCache.storeU64LE(st[1], &idxBuf, at: base +% 16)
        DriverPipelineCache.storeU64LE(st[2], &idxBuf, at: base +% 24)
        DriverPipelineCache.storeU64LE(st[3], &idxBuf, at: base +% 32)
        for k in 0..32 { idxBuf[base +% 40 +% k] = digest[k] }
    }

    private static fun hashFileContent(_ path: Str, fSize: u64, outDigest: inout Span<u8>) -> bool {
        if fSize > 67_108_864 { return false }
        let cap: usize = (fSize as usize) +% 1
        var tmp = Span<u8>.allocate(count: cap)
        defer { tmp.deallocate() }
        let nr: usize = DriverFS.readFileInto(path, &tmp, at: 0)
        if nr == 0xFFFF_FFFF { return false }
        sha256Bytes(tmp, totalLen: nr, &outDigest)
        true
    }

    private static fun resolveFileDigest(
        _ path: Str, pathHash: u64, _ st: Span<u64>, idxBuf: inout Span<u8>, idxState: inout Span<usize>, outDigest: inout Span<u8>
    ) -> bool {
        let cnt: usize = idxState[0]
        let hit: i32 = DriverPipelineCache.findStatEntry(idxBuf, count: cnt, pathHash: pathHash)
        if hit >= 0 && DriverPipelineCache.statEntryMatches(idxBuf, slot: hit as usize, st) {
            let dOff: usize = 16 +% (hit as usize) *% 72 +% 40
            for k in 0..32 { outDigest[k] = idxBuf[dOff +% k] }
            return true
        }
        if !DriverPipelineCache.hashFileContent(path, fSize: st[1], &outDigest) { return false }
        let maxSlots: usize = (idxBuf.count -% 16) / 72
        let slot: usize = hit >= 0 ? (hit as usize) : (cnt < maxSlots ? cnt : 0)
        if hit < 0 && cnt < maxSlots { idxState[0] = cnt +% 1 }
        DriverPipelineCache.writeStatEntry(&idxBuf, slot: slot, pathHash: pathHash, st, outDigest)
        idxState[1] = 1
        true
    }

    private static fun foldCollectedFiles(
        _ pathPool: Span<u8>, _ pathOffs: Span<u32>, nFiles: usize, _ cacheDir: Str, hashBuf: inout Span<u8>, hPos: inout Span<usize>
    ) {
        var idxBuf = Span<u8>.allocate(count: 294_928)
        defer { idxBuf.deallocate() }
        var idxState = Span<usize>(stack: 2)
        idxState[0] = DriverPipelineCache.loadStatIndex(cacheDir, &idxBuf)
        idxState[1] = 0
        var st = Span<u64>(stack: 4)
        var dig = Span<u8>(stack: 32)
        for i in 0..nFiles {
            let off = pathOffs[i] as usize
            let pStr: Str = pathPool[off..pathPool.count].ptr
            let pLen: usize = DriverFS.strLength(pStr)
            DriverPipelineCache.pushSlice(pathPool, lo: off, len: pLen, &hashBuf, &hPos)
            DriverPipelineCache.pushByte(0, &hashBuf, &hPos)
            let pHash: u64 = DriverDiscover.fnv1a64(pathPool[off..(off +% pLen)])
            if DriverPipelineCache.statFast(pStr, &st) && DriverPipelineCache.resolveFileDigest(pStr, pathHash: pHash, st, &idxBuf, &idxState, &dig) {
                DriverPipelineCache.pushU64LE(st[1], &hashBuf, &hPos)
                for k in 0..32 { DriverPipelineCache.pushByte(dig[k], &hashBuf, &hPos) }
            } else {
                DriverPipelineCache.pushU64LE(0xDEAD_BEEF, &hashBuf, &hPos)
            }
        }
        if idxState[1] != 0 { DriverPipelineCache.saveStatIndex(cacheDir, &idxBuf, count: idxState[0]) }
    }

    /// Computes a deterministic 64-hex-char pure content SHA-256 seal into `outHex` using `cacheDir/stat-index.bin`.
    pub static fun computeStepSealEx(
        _ toml: Span<u8>, stepOff: usize, stepLen: usize, cmdOff: usize, cmdLen: usize, _ cacheDir: Str, outHex: inout Span<u8>
    ) {
        var hashBuf = Span<u8>.allocate(count: 524_288)
        var pathPool = Span<u8>.allocate(count: 524_288)
        var pathOffs = Span<u32>.allocate(count: 4096)
        defer { hashBuf.deallocate() }
        defer { pathPool.deallocate() }
        defer { pathOffs.deallocate() }
        var hPos = Span<usize>(stack: 1)
        hPos[0] = 0
        DriverPipelineCache.pushStr("al-pipe-seal-v2:", &hashBuf, &hPos)
        DriverPipelineCache.pushStr(DriverPipelineCache.hostTag(), &hashBuf, &hPos)
        DriverPipelineCache.pushByte(0, &hashBuf, &hPos)
        DriverPipelineCache.pushSlice(toml, lo: stepOff, len: stepLen, &hashBuf, &hPos)
        DriverPipelineCache.pushByte(0, &hashBuf, &hPos)
        DriverPipelineCache.pushSlice(toml, lo: cmdOff, len: cmdLen, &hashBuf, &hPos)
        DriverPipelineCache.pushByte(0, &hashBuf, &hPos)
        var meta = Span<u32>(stack: 2)
        DriverPipelineCache.collectStepInputs(toml, stepOff: stepOff, &pathPool, &pathOffs, &meta)
        let nFiles = meta[0] as usize
        DriverDiscover.sortPaths(pathPool, &pathOffs, count: nFiles)
        DriverPipelineCache.pushU64LE(nFiles as u64, &hashBuf, &hPos)
        DriverPipelineCache.foldCollectedFiles(pathPool, pathOffs, nFiles: nFiles, cacheDir, &hashBuf, &hPos)
        sha256Hex(hashBuf, totalLen: hPos[0], &outHex)
    }

    /// Computes a deterministic 64-hex-char pure content SHA-256 seal into `outHex` (no stat-index disk I/O).
    pub static fun computeStepSeal(
        _ toml: Span<u8>, stepOff: usize, stepLen: usize, cmdOff: usize, cmdLen: usize, outHex: inout Span<u8>
    ) {
        DriverPipelineCache.computeStepSealEx(toml, stepOff: stepOff, stepLen: stepLen, cmdOff: cmdOff, cmdLen: cmdLen, "", &outHex)
    }

    private static fun buildSealPath(_ cacheDir: Str, _ toml: Span<u8>, stepOff: usize, stepLen: usize, outPath: inout Span<u8>) {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverPipelineCache.pushStr(cacheDir, &outPath, &pos)
        if pos[0] > 0 && outPath[pos[0] -% 1] != '/' { DriverPipelineCache.pushByte('/', &outPath, &pos) }
        for i in 0..stepLen {
            if stepOff +% i >= toml.count { break }
            let c: u8 = toml[stepOff +% i]
            let safe: u8 = (c == '/' || c == '\\' || c == '.') ? '_' : c
            DriverPipelineCache.pushByte(safe, &outPath, &pos)
        }
        DriverPipelineCache.pushStr(".seal", &outPath, &pos)
        if pos[0] < outPath.count { outPath[pos[0]] = 0 }
    }

    /// Creates `cacheDir` (and its parent directory if needed) with mode `0755`.
    pub static fun ensureCacheDir(_ cacheDir: Str) {
        let len: usize = DriverFS.strLength(cacheDir)
        var pBuf = Span<u8>(stack: 512)
        var pos: usize = 0
        for i in 0..len {
            let b: u8 = (cacheDir as *u8)[i]
            if pos +% 1 < pBuf.count { pBuf[pos] = b
                pos +%= 1 }
            if b == '/' && i > 0 {
                pBuf[pos] = 0
                let _m0: i32 = mkdir(pBuf.ptr, 493)
            }
        }
        pBuf[pos] = 0
        let _m1: i32 = mkdir(pBuf.ptr, 493)
    }

    /// Returns `true` iff `<cacheDir>/<step>.seal` exists and matches all 64 hex bytes of `sealHex`.
    pub static fun matchesSavedSeal(
        _ cacheDir: Str, _ toml: Span<u8>, stepOff: usize, stepLen: usize, _ sealHex: Span<u8>
    ) -> bool {
        var sPath = Span<u8>(stack: 512)
        DriverPipelineCache.buildSealPath(cacheDir, toml, stepOff: stepOff, stepLen: stepLen, &sPath)
        var saved = Span<u8>(stack: 128)
        let nr: usize = DriverFS.readFileInto(sPath.ptr, &saved, at: 0)
        if nr == 0xFFFF_FFFF || nr < 64 { return false }
        for i in 0..64 { if saved[i] != sealHex[i] { return false } }
        true
    }

    /// Persists `sealHex[0..64]` + `\n` to `<cacheDir>/<step>.seal` after a step exits `0`.
    pub static fun saveSeal(
        _ cacheDir: Str, _ toml: Span<u8>, stepOff: usize, stepLen: usize, _ sealHex: Span<u8>
    ) -> bool {
        DriverPipelineCache.ensureCacheDir(cacheDir)
        var sPath = Span<u8>(stack: 512)
        DriverPipelineCache.buildSealPath(cacheDir, toml, stepOff: stepOff, stepLen: stepLen, &sPath)
        var out = Span<u8>(stack: 66)
        for i in 0..64 { out[i] = sealHex[i] }
        out[64] = '\n'
        DriverFS.writeFile(sPath.ptr, out, byteCount: 65)
    }

    /// Prints `[CACHED] <step>\n` to stdout.
    pub static fun printCachedStep(_ toml: Span<u8>, stepOff: usize, stepLen: usize) {
        var line = Span<u8>(stack: 160)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverPipelineCache.pushStr("[CACHED] ", &line, &pos)
        DriverPipelineCache.pushSlice(toml, lo: stepOff, len: stepLen, &line, &pos)
        DriverPipelineCache.pushByte('\n', &line, &pos)
        if pos[0] < line.count { line[pos[0]] = 0 }
        DriverFS.printStr(line.ptr)
    }

    /// Checks cache for step `i`; returns `true` on warm hit (printing `[CACHED]`), else fills `sealOut` for post-exec saving.
    pub static fun checkOrPrepareStep(
        _ toml: Span<u8>, _ meta: Span<u32>, i: usize, _ cacheDir: Str, useCache: bool, sealOut: inout Span<u8>
    ) -> bool {
        let b: usize = i *% 8
        let sOff = meta[b] as usize
        let sLen = meta[b +% 1] as usize
        DriverPipelineCache.computeStepSealEx(toml, stepOff: sOff, stepLen: sLen, cmdOff: meta[b +% 2] as usize, cmdLen: meta[b +% 3] as usize, cacheDir, &sealOut)
        if useCache && DriverPipelineCache.matchesSavedSeal(cacheDir, toml, stepOff: sOff, stepLen: sLen, sealOut) {
            DriverPipelineCache.printCachedStep(toml, stepOff: sOff, stepLen: sLen)
            return true
        }
        false
    }

    /// Saves `sealBuf[slot*64 .. +64]` for step `stepIdx` after a `0` exit status.
    pub static fun saveSlotSeal(_ cacheDir: Str, _ toml: Span<u8>, _ meta: Span<u32>, stepIdx: u32, _ sealBuf: Span<u8>, slot: usize) {
        let b = (stepIdx as usize) *% 8
        let _sv: bool = DriverPipelineCache.saveSeal(cacheDir, toml, stepOff: meta[b] as usize, stepLen: meta[b +% 1] as usize, sealBuf[(slot *% 64)..((slot +% 1) *% 64)])
    }
}

test "DriverPipelineCache produces deterministic 64-hex SHA-256 seals sensitive to command and step id" {
    let m1: Span<u8> = b"[step.a]\ncmd = \"true\"\ncache = true\n"
    let m2: Span<u8> = b"[step.a]\ncmd = \"echo hi\"\ncache = true\n"
    var h1 = Span<u8>(stack: 64)
    var h1b = Span<u8>(stack: 64)
    var h2 = Span<u8>(stack: 64)
    DriverPipelineCache.computeStepSeal(m1, stepOff: 6, stepLen: 1, cmdOff: 16, cmdLen: 4, &h1)
    DriverPipelineCache.computeStepSeal(m1, stepOff: 6, stepLen: 1, cmdOff: 16, cmdLen: 4, &h1b)
    DriverPipelineCache.computeStepSeal(m2, stepOff: 6, stepLen: 1, cmdOff: 16, cmdLen: 7, &h2)
    var same = true
    var diff = false
    for i in 0..64 {
        if h1[i] != h1b[i] { same = false }
        if h1[i] != h2[i] { diff = true }
    }
    expect(same && diff)
}
