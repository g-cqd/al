/// 100% `al` Multi-Core Parallel Front-End & Cache-Verify Worker Pool (Phase S3, `W106-D`: up to `64` workers).
///
/// Parallelizes the 4 embarrassingly-parallel compiler phases across `K = min(64, cores)` POSIX pthreads:
///   - `job 0`: Parallel lex + parse (`Al1Driver.lexAndParseOnly`) into disjoint per-file `(tokPool, astPool, extPool)` slices
///   - `job 1`: Parallel `al lint` / `al check` / `al verify` (all RUP-certified proofs)
///   - `job 2`: Parallel zero-text binary IR lowering (`driverEmitLlvmBin`) with deterministic per-file `asyncId = idx * 64`
///   - `job 3`: Parallel unit hashing (`computeUnitHash`) + FIPS 180-4 SHA-256 object sidecar verification (`verifyCachedObject`)
mod compiler.driver.al_fe_par

use compiler.driver.al1_driver
use compiler.driver.al_cache
use compiler.driver.al_fs
use compiler.driver.al_lint_dir
use compiler.parser.cursor

extern "C" {
    fun dlsym(_ handle: Str, _ symbol: Str) -> Str
    fun sysconf(_ name: i32) -> i64
    fun pthread_create(_ threadOut: Str, _ attr: Str, _ startRoutine: Str, _ arg: Str) -> i32
    fun pthread_join(_ thread: u64, _ retvalOut: Str) -> i32
    fun pthread_mutex_init(_ mtx: Str, _ attr: Str) -> i32
    fun pthread_mutex_destroy(_ mtx: Str) -> i32
    fun pthread_mutex_lock(_ mtx: Str) -> i32
    fun pthread_mutex_unlock(_ mtx: Str) -> i32
}

/// Multi-core parallel front-end & cache verification dispatcher (scales up to `64` pthreads).
pub struct DriverFePar {
    /// Maximum worker pthread count supported by `DriverFePar` (`64`, for Apple M4 Ultra / 64-core Linux servers).
    pub static fun maxWorkers() -> usize { 64 }
    /// Pure deterministic worker-count chooser for `itemCount` items on a `cores`-CPU host (`1..64`).
    pub static fun chooseWorkersForCores(itemCount: usize, cores: i64) -> usize {
        if itemCount < 8 { return 1 }
        var k: usize = cores > 1 ? (cores <= 64 ? (cores as usize) : 64) : 4
        if k > itemCount { k = itemCount }
        k < 1 ? 1 : k
    }
    pub static fun chooseWorkers(itemCount: usize) -> usize { DriverFePar.chooseWorkersForCores(itemCount: itemCount, cores: sysconf(Target.os == .linux ? 84 : 58)) }

    private static fun claimNextChunk(_ argPtr: Str, n: usize, chunk: usize, out: inout Span<usize>) -> bool {
        let mtxRaw: u64 = (argPtr as *u64)[18]
        if mtxRaw == 0 {
            if out[1] != 0 { return false }
            out[0] = 0
            out[1] = n
            return n > 0
        }
        let mtxPtr = mtxRaw as Str
        let _lk: i32 = pthread_mutex_lock(mtxPtr)
        var cur: Span<u64> = unsafe { Span(((argPtr as *u64)[19]) as *u64, count: 1) }
        let lo = cur[0] as usize
        let hi: usize = (lo +% chunk) < n ? (lo +% chunk) : n
        cur[0] = hi as u64
        let _ul: i32 = pthread_mutex_unlock(mtxPtr)
        out[0] = lo
        out[1] = hi
        lo < n
    }
    /// SplitMix64 mixing step A (shared with `DriverPar` incremental cache hashing).
    @inline(always)
    pub static fun mixA(_ h: u64, _ x: u64) -> u64 { let z: u64 = (h ^ x) *% 0x9E37_79B9_7F4A_7C15
        z ^ (z >> 30) }
    /// SplitMix64 mixing step B (shared with `DriverPar` incremental cache hashing).
    @inline(always)
    pub static fun mixB(_ h: u64, _ x: u64) -> u64 { let z: u64 = (h ^ x) *% 0xBF58_476D_1CE4_E5B9
        z ^ (z >> 27) }
    /// Writes 16 lowercase hex digits of `v` into `buf[off..off+16)` (shared with `DriverPar`).
    pub static fun putHex64(_ v: u64, buf: inout Span<u8>, at off: usize) -> usize {
        var p: usize = off
        for nib in 0..16 {
            let d = ((v >> (((15 -% nib) *% 4) as u64)) & 0xF) as u8
            if p < buf.count { buf[p] = d < 10 ? (48 +% d) : (87 +% d)
                p +%= 1 }
        }
        p
    }
    private static fun hashTokenBytes(_ srcPool: Span<u8>, base: usize, len: usize, hOut: inout Span<u64>) {
        var h0: u64 = hOut[0]
        var h1: u64 = hOut[1]
        var acc: u64 = 0
        var sh: u64 = 0
        for j in 0..len {
            acc = acc | ((srcPool[base +% j] as u64) << sh)
            sh +%= 8
            if sh == 64 { h0 = DriverFePar.mixA(h0, acc)
                h1 = DriverFePar.mixB(h1, acc)
                acc = 0
                sh = 0 }
        }
        if sh > 0 { h0 = DriverFePar.mixA(h0, acc)
            h1 = DriverFePar.mixB(h1, acc) }
        hOut[0] = h0
        hOut[1] = h1
    }
    private static fun hashFileTokens(_ srcPool: Span<u8>, sOff: usize, sLen: usize, _ tokPool: Span<u64>, tO: usize, tC: usize, hOut: inout Span<u64>) {
        for k in 0..tC {
            let tok: u64 = tokPool[tO +% k]
            let kind = tokenKind(tok) as u64
            if kind == 0 { break }
            let len: usize = tokenLength(tok)
            let off: usize = tokenOffset(tok)
            hOut[0] = DriverFePar.mixA(hOut[0], (kind << 32) | (len as u64))
            hOut[1] = DriverFePar.mixB(hOut[1], (len as u64) ^ (kind << 16))
            if off +% len <= sLen { DriverFePar.hashTokenBytes(srcPool, base: sOff +% off, len: len, &hOut) }
        }
    }

    private static fun writeUnitPath(hasCache: bool, _ cacheDir: Str, _ outExe: Str, u: usize, h0: u64, h1: u64, pathBuf: inout Span<u8>, at off: usize) {
        let baseStr: Str = hasCache ? cacheDir : outExe
        let n: usize = DriverFS.strLength(baseStr)
        var p: usize = off
        for i in 0..n { if p +% 42 < pathBuf.count { pathBuf[p] = (baseStr as *u8)[i]
            p +%= 1 } }
        if hasCache && p +% 40 <= pathBuf.count {
            pathBuf[p] = 47
            pathBuf[p +% 1] = 97
            pathBuf[p +% 2] = 108
            pathBuf[p +% 3] = 95
            p = DriverFePar.putHex64(h1, &pathBuf, at: DriverFePar.putHex64(h0, &pathBuf, at: p +% 4))
            pathBuf[p] = 46
            pathBuf[p +% 1] = 111
            pathBuf[p +% 2] = 0
        } else if !hasCache && p +% 10 <= pathBuf.count {
            let h2 = ((u >> 8) & 15) as u8
            let h1n = ((u >> 4) & 15) as u8
            let h0n = (u & 15) as u8
            pathBuf[p] = 46
            pathBuf[p +% 1] = 115
            pathBuf[p +% 2] = h2 < 10 ? (48 +% h2) : (87 +% h2)
            pathBuf[p +% 3] = h1n < 10 ? (48 +% h1n) : (87 +% h1n)
            pathBuf[p +% 4] = h0n < 10 ? (48 +% h0n) : (87 +% h0n)
            pathBuf[p +% 5] = 46
            pathBuf[p +% 6] = 111
            pathBuf[p +% 7] = 0
        }
    }

    private static fun srcPoolFromMeta(_ ptr: u64, _ fileMeta: Span<u32>) -> Span<u8> {
        let cap: usize = fileMeta[32_791] != 0 ? (fileMeta[32_791] as usize) : 67_108_864
        unsafe { Span(ptr as *u8, count: cap) }
    }
    private static fun runParseJob(_ argPtr: Str, w: usize, k: usize, n: usize) {
        var fileMeta: Span<u32> = unsafe { Span(((argPtr as *u64)[12]) as *u32, count: 32_800) }
        let order: Span<u32> = unsafe { Span(((argPtr as *u64)[6]) as *u32, count: 4096) }
        let srcPool: Span<u8> = DriverFePar.srcPoolFromMeta((argPtr as *u64)[7], fileMeta)
        let srcMeta: Span<u32> = unsafe { Span(((argPtr as *u64)[8]) as *u32, count: 8192) }
        var tokPool: Span<u64> = unsafe { Span(((argPtr as *u64)[9]) as *u64, count: 134_217_728) }
        var astPool: Span<u32> = unsafe { Span(((argPtr as *u64)[10]) as *u32, count: 536_870_912) }
        var extPool: Span<u32> = unsafe { Span(((argPtr as *u64)[11]) as *u32, count: 268_435_456) }
        var wStats: Span<u64> = unsafe { Span(((argPtr as *u64)[16]) as *u64, count: 512) }
        var scratch = Span<u8>(stack: 32)
        var st = Span<u32>(stack: 8)
        var errFile: u64 = 0
        var errTok: u64 = 0
        var rng = Span<usize>(stack: 2)
        while DriverFePar.claimNextChunk(argPtr, n: n, chunk: 4, &rng) limit 65_536 {
            for idx in rng[0]..rng[1] {
                let fi = order[idx] as usize
                let sOff = srcMeta[fi *% 2] as usize
                let sLen = srcMeta[fi *% 2 +% 1] as usize
                let mBase: usize = idx *% 8
                let tO = fileMeta[mBase] as usize
                let tC = fileMeta[mBase +% 1] as usize
                let aO = fileMeta[mBase +% 2] as usize
                let aC = fileMeta[mBase +% 3] as usize
                let eO = fileMeta[mBase +% 4] as usize
                let eC = fileMeta[mBase +% 5] as usize
                var tokS: Span<u64> = tokPool[tO..(tO +% tC)]
                var astS: Span<u32> = astPool[aO..(aO +% aC)]
                var extS: Span<u32> = extPool[eO..(eO +% eC)]
                let root: u32 = Al1Driver.lexAndParseOnly(srcPool[sOff..(sOff +% sLen)], &tokS, &scratch, &astS, &extS, &st)
                fileMeta[mBase +% 6] = root
                fileMeta[mBase +% 7] = st[0]
                fileMeta[mBase +% 1] = (((st[0] as usize) +% 2) < tC ? ((st[0] as usize) +% 2) : tC) as u32
                fileMeta[mBase +% 3] = ((((st[1] as usize) +% 2) *% 4) < aC ? (((st[1] as usize) +% 2) *% 4) : aC) as u32
                fileMeta[mBase +% 5] = (((st[2] as usize) +% 2) < eC ? ((st[2] as usize) +% 2) : eC) as u32
                if st[3] != 0 && errFile == 0 { errFile = (idx as u64) +% 1
                    errTok = st[3] as u64 }
            }
        }
        wStats[w *% 8] = errFile
        wStats[w *% 8 +% 1] = errTok
    }
    private static fun resolveCheckFlags(ruleMask: u64, _ fileMeta: Span<u32>) -> u32 {
        (ruleMask as u32) | (((fileMeta[32_776] >> 5) & 3) == 3 ? 0x0008_0000 : 0) | ((fileMeta.count > 32_795 && (fileMeta[32_795] & 8) != 0) ? 0x0004_0000 : 0) | ((fileMeta.count > 32_784 && (fileMeta[32_784] & 256) != 0) ? 0x0010_0000 : 0)
    }
    private static fun runCheckVerifyLintJob(_ argPtr: Str, w: usize, k: usize, n: usize, subMode: u32) {
        let symCnt = (argPtr as *u64)[5] as u32
        let fileMeta: Span<u32> = unsafe { Span(((argPtr as *u64)[12]) as *u32, count: 32_800) }
        let order: Span<u32> = unsafe { Span(((argPtr as *u64)[6]) as *u32, count: 4096) }
        let srcPool: Span<u8> = DriverFePar.srcPoolFromMeta((argPtr as *u64)[7], fileMeta)
        let srcMeta: Span<u32> = unsafe { Span(((argPtr as *u64)[8]) as *u32, count: 8192) }
        let tokPool: Span<u64> = unsafe { Span(((argPtr as *u64)[9]) as *u64, count: 134_217_728) }
        let astPool: Span<u32> = unsafe { Span(((argPtr as *u64)[10]) as *u32, count: 536_870_912) }
        let extPool: Span<u32> = unsafe { Span(((argPtr as *u64)[11]) as *u32, count: 268_435_456) }
        let syms: Span<u64> = unsafe { Span(((argPtr as *u64)[13]) as *u64, count: n > 200 ? 655_360 : (n > 64 ? 163_840 : 40_960)) }
        var outMasks: Span<u64> = unsafe { Span(((argPtr as *u64)[14]) as *u64, count: 4096) }
        var wStats: Span<u64> = unsafe { Span(((argPtr as *u64)[16]) as *u64, count: 512) }
        let ruleMask: u64 = (argPtr as *u64)[17]
        var rep = Span<u32>(stack: 12)
        if subMode != 2 { rep[10] = DriverFePar.resolveCheckFlags(ruleMask: ruleMask, fileMeta) }
        var rng = Span<usize>(stack: 2)
        while DriverFePar.claimNextChunk(argPtr, n: n, chunk: 1, &rng) limit 65_536 {
            for idx in rng[0]..rng[1] {
                let fi = order[idx] as usize
                let sOff = srcMeta[fi *% 2] as usize
                let sLen = srcMeta[fi *% 2 +% 1] as usize
                let mBase: usize = idx *% 8
                let tO = fileMeta[mBase] as usize
                if subMode == 2 { outMasks[idx] = DriverLintDir.lintModuleHonoringDirectives(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% (fileMeta[mBase +% 7] as usize))], maxFileLines: 500, maxFnLines: 80, maxComplexity: 12, checkTotal: false) & ruleMask
                    continue }
                let tC = fileMeta[mBase +% 1] as usize
                let aO = fileMeta[mBase +% 2] as usize
                let aC = fileMeta[mBase +% 3] as usize
                let eO = fileMeta[mBase +% 4] as usize
                let eC = fileMeta[mBase +% 5] as usize
                rep[7] = idx as u32
                let _r: u32 = subMode == 1
                    ? driverVerifyModule(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], astPool[aO..(aO +% aC)], extPool[eO..(eO +% eC)], syms, symCnt, fileMeta[mBase +% 6], &rep)
                    : driverCheckModule(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], astPool[aO..(aO +% aC)], extPool[eO..(eO +% eC)], syms, symCnt, fileMeta[mBase +% 6], &rep)
            }
        }
        let wb: usize = w *% 8
        for j in 0..5 { wStats[wb +% j] = rep[j] as u64 }
    }
    private static fun runEmitBinJob(_ argPtr: Str, w: usize, k: usize, n: usize, targetMeta: u32) {
        let symCnt = (argPtr as *u64)[5] as u32
        let fileMeta: Span<u32> = unsafe { Span(((argPtr as *u64)[12]) as *u32, count: 32_800) }
        let order: Span<u32> = unsafe { Span(((argPtr as *u64)[6]) as *u32, count: 4096) }
        let srcPool: Span<u8> = DriverFePar.srcPoolFromMeta((argPtr as *u64)[7], fileMeta)
        let srcMeta: Span<u32> = unsafe { Span(((argPtr as *u64)[8]) as *u32, count: 8192) }
        let tokPool: Span<u64> = unsafe { Span(((argPtr as *u64)[9]) as *u64, count: 134_217_728) }
        let astPool: Span<u32> = unsafe { Span(((argPtr as *u64)[10]) as *u32, count: 536_870_912) }
        let extPool: Span<u32> = unsafe { Span(((argPtr as *u64)[11]) as *u32, count: 268_435_456) }
        let syms: Span<u64> = unsafe { Span(((argPtr as *u64)[13]) as *u64, count: n > 200 ? 655_360 : (n > 64 ? 163_840 : 40_960)) }
        var binPool: Span<u64> = unsafe { Span(((argPtr as *u64)[14]) as *u64, count: 134_217_728) }
        var binMeta: Span<u32> = unsafe { Span(((argPtr as *u64)[15]) as *u32, count: 8192) }
        var wStats: Span<u64> = unsafe { Span(((argPtr as *u64)[16]) as *u64, count: 512) }
        var bcur = Span<u32>(stack: 40)
        bcur[10] = targetMeta
        var rejCnt: u64 = 0
        var rng = Span<usize>(stack: 2)
        while DriverFePar.claimNextChunk(argPtr, n: n, chunk: 4, &rng) limit 65_536 {
            for idx in rng[0]..rng[1] {
                let fi = order[idx] as usize
                let mBase: usize = idx *% 8
                let sOff = srcMeta[fi *% 2] as usize
                let tO = fileMeta[mBase] as usize
                let aO = fileMeta[mBase +% 2] as usize
                let eO = fileMeta[mBase +% 4] as usize
                let bO = binMeta[idx *% 2] as usize
                bcur[0] = 0
                bcur[7] = 0
                bcur[8] = 0
                bcur[9] = (idx as u32) *% 1024
                bcur[11] = idx as u32
                bcur[12] = (idx as u32) *% 64
                var bSlice: Span<u64> = binPool[bO..(bO +% (binMeta[idx *% 2 +% 1] as usize))]
                let wCnt: usize = driverEmitLlvmBin(srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))], tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))], astPool[aO..(aO +% (fileMeta[mBase +% 3] as usize))], extPool[eO..(eO +% (fileMeta[mBase +% 5] as usize))], syms, symCnt, fileMeta[mBase +% 6], &bSlice, &bcur)
                binMeta[idx *% 2 +% 1] = wCnt as u32
                rejCnt +%= (bcur[8] as u64)
            }
        }
        wStats[w *% 8] = rejCnt
        wStats[w *% 8 +% 1] = bcur[32] as u64
        wStats[w *% 8 +% 2] = bcur[33] as u64
        wStats[w *% 8 +% 3] = bcur[34] as u64
    }

    private static fun runPrepareUnitsJob(_ argPtr: Str, w: usize, k: usize, numUnits: usize) {
        let packedOpt: u64 = (argPtr as *u64)[4]
        let optLevel = (packedOpt >> 32) as u64
        let totalTests = (packedOpt & 0xFFFF_FFFF) as u64
        let hasCache: bool = (argPtr as *u64)[5] != 0
        let fileMeta: Span<u32> = unsafe { Span(((argPtr as *u64)[12]) as *u32, count: 32_800) }
        let order: Span<u32> = unsafe { Span(((argPtr as *u64)[6]) as *u32, count: 4096) }
        let srcPool: Span<u8> = DriverFePar.srcPoolFromMeta((argPtr as *u64)[7], fileMeta)
        let srcMeta: Span<u32> = unsafe { Span(((argPtr as *u64)[8]) as *u32, count: 8192) }
        let tokPool: Span<u64> = unsafe { Span(((argPtr as *u64)[9]) as *u64, count: 134_217_728) }
        var pathBuf: Span<u8> = unsafe { Span(((argPtr as *u64)[10]) as *u8, count: 1_048_576) }
        var unitMeta: Span<u64> = unsafe { Span(((argPtr as *u64)[11]) as *u64, count: 16_384) }
        let apiH: Span<u64> = unsafe { Span(((argPtr as *u64)[13]) as *u64, count: 4) }
        let binPool: Span<u64> = unsafe { Span(((argPtr as *u64)[14]) as *u64, count: 134_217_728) }
        let binMeta: Span<u32> = unsafe { Span(((argPtr as *u64)[15]) as *u32, count: 8192) }
        var unitHashes: Span<u64> = unsafe { Span(((argPtr as *u64)[16]) as *u64, count: 8192) }
        let strPair: Span<u64> = unsafe { Span(((argPtr as *u64)[17]) as *u64, count: 2) }
        let cacheDir: Str = strPair[0]
        let outExe: Str = strPair[1]
        var h = Span<u64>(stack: 2)
        var rng = Span<usize>(stack: 2)
        while DriverFePar.claimNextChunk(argPtr, n: numUnits, chunk: 1, &rng) limit 65_536 {
            for u in rng[0]..rng[1] {
                let ub: usize = u *% 4
                let fStart = unitMeta[ub] as usize
                let fEnd = unitMeta[ub +% 1] as usize
                let pOff: usize = u *% 256
                h[0] = 0
                h[1] = 0
                if hasCache {
                    let sMode: u64 = u == 0 ? 1 : 2
                    let tTests: u64 = sMode == 1 ? totalTests : 0
                    h[0] = DriverFePar.mixA(apiH[0] ^ 0xA126_0002_5448_BEEF, (optLevel << 32) | (sMode << 16) | tTests)
                    h[1] = DriverFePar.mixB(apiH[1] ^ 0xCAFE_BABE_1337_D00D, (sMode << 32) | ((fEnd -% fStart) as u64))
                    for idx in fStart..fEnd {
                        let fi = order[idx] as usize
                        let sOff = srcMeta[fi *% 2] as usize
                        let sLen = srcMeta[fi *% 2 +% 1] as usize
                        let mBase: usize = idx *% 8
                        let bO = binMeta[idx *% 2] as usize
                        let bW = binMeta[idx *% 2 +% 1] as usize
                        h[0] = DriverFePar.mixA(h[0], bW as u64)
                        h[1] = DriverFePar.mixB(h[1], (bW as u64) ^ 0x9E37_79B9)
                        for bi in 0..bW {
                            let wv: u64 = binPool[bO +% bi]
                            h[0] = DriverFePar.mixA(h[0], wv)
                            h[1] = DriverFePar.mixB(h[1], wv ^ (bi as u64))
                        }
                        DriverFePar.hashFileTokens(srcPool, sOff: sOff, sLen: sLen, tokPool, tO: fileMeta[mBase] as usize, tC: fileMeta[mBase +% 1] as usize, &h)
                    }
                    unitHashes[u *% 2] = h[0]
                    unitHashes[u *% 2 +% 1] = h[1]
                }
                var objSlice: Span<u8> = pathBuf[pOff..(pOff +% 256)]
                DriverFePar.writeUnitPath(hasCache: hasCache, cacheDir, outExe, u: u, h0: h[0], h1: h[1], &objSlice, at: 0)
                unitMeta[ub +% 2] = objSlice.rawPtr as u64
                unitMeta[ub +% 3] = (hasCache && DriverCache.verifyCachedObject(objSlice.ptr)) ? 1 : 0
            }
        }
    }

    /// Unified POSIX pthread worker entrypoint for all 4 front-end / cache parallel passes.
    pub static fun feWorker(_ argPtr: Str) -> Str {
        let job = (argPtr as *u64)[0] as u32
        let w = (argPtr as *u64)[1] as usize
        let k = (argPtr as *u64)[2] as usize
        let n = (argPtr as *u64)[3] as usize
        let aux = (argPtr as *u64)[4] as u32
        if job == 0 { DriverFePar.runParseJob(argPtr, w: w, k: k, n: n) }
        else if job == 1 { DriverFePar.runCheckVerifyLintJob(argPtr, w: w, k: k, n: n, subMode: aux) }
        else if job == 2 { DriverFePar.runEmitBinJob(argPtr, w: w, k: k, n: n, targetMeta: aux) }
        else { DriverFePar.runPrepareUnitsJob(argPtr, w: w, k: k, numUnits: n) }
        0 as Str
    }

    private static fun reduceOneWorker(job: u32, wb: usize, _ parStats: Span<u64>, outStats: inout Span<u64>) {
        if job == 0 {
            if parStats[wb] != 0 && (outStats[0] == 0 || parStats[wb] < outStats[0]) { outStats[0] = parStats[wb]
                outStats[1] = parStats[wb +% 1] }
            return
        }
        if job == 1 {
            for j in 0..5 { outStats[j] +%= parStats[wb +% j] }
            return
        }
        if parStats[wb] != 0 && outStats[1] == 0 { outStats[1] = parStats[wb +% 1]
            outStats[2] = parStats[wb +% 2]
            outStats[3] = parStats[wb +% 3] }
        outStats[0] +%= parStats[wb]
    }
    /// Deterministically reduces `k` workers' per-thread stats `parStats[0..k*8)` into caller's 64-word `outStats[0..64)`.
    pub static fun reduceWorkerStats(job: u32, k: usize, _ parStats: Span<u64>, outStats: inout Span<u64>) {
        for i in 0..64 { outStats[i] = 0 }
        for w in 0..k { DriverFePar.reduceOneWorker(job: job, wb: w *% 8, parStats, &outStats) }
    }
    private static fun spawnWorkerSlice(w: usize, k: usize, _ template: Span<u64>, parStatsPtr: u64, mtxVal: u64, curPtr: u64, _ workerFn: Str, tasks: inout Span<u64>, threads: inout Span<u64>) {
        let b: usize = w *% 20
        for j in 0..18 { tasks[b +% j] = template[j] }
        if parStatsPtr != 0 { tasks[b +% 16] = parStatsPtr }
        tasks[b +% 1] = w as u64
        tasks[b +% 2] = k as u64
        tasks[b +% 18] = mtxVal
        tasks[b +% 19] = curPtr
        threads[w] = 0
        if w > 0 {
            let tSlice: Span<u64> = tasks[b..(b +% 20)]
            let thSlice: Span<u64> = threads[w..(w +% 1)]
            if pthread_create(thSlice.ptr, 0 as Str, workerFn, tSlice.ptr) != 0 { threads[w] = 0
                let _fi: Str = DriverFePar.feWorker(tSlice.ptr) }
        }
    }
    private static fun runAndJoinPool(k: usize, _ template: Span<u64>, psPtr: u64, _ workerFn: Str) {
        var tasks = Span<u64>.allocate(count: k *% 20)
        defer { tasks.deallocate() }
        var threads = Span<u64>(stack: 64)
        var mtx = Span<u64>(stack: 12)
        var cursor = Span<u64>(stack: 2)
        if k > 1 { let _mi: i32 = pthread_mutex_init(mtx.ptr, 0 as Str) }
        let mtxVal: u64 = k > 1 ? (mtx.rawPtr as u64) : 0
        for w in 0..k { DriverFePar.spawnWorkerSlice(w: w, k: k, template, parStatsPtr: psPtr, mtxVal: mtxVal, curPtr: cursor.rawPtr as u64, workerFn, &tasks, &threads) }
        let t0: Span<u64> = tasks[0..20]
        let _w0: Str = DriverFePar.feWorker(t0.ptr)
        for w in 1..k { if threads[w] != 0 { let _pj: i32 = pthread_join(threads[w], 0 as Str) } }
        if k > 1 { let _md: i32 = pthread_mutex_destroy(mtx.ptr) }
    }
    /// Dispatches `template[0..18]` across `K = chooseWorkers(count)` pthreads (`1..64`) with dynamic work-stealing.
    pub static fun dispatch(_ template: Span<u64>, itemCount: usize) {
        let workerFn: Str = dlsym((Target.os == .linux ? 0 : 0xFFFF_FFFF_FFFF_FFFE) as Str, "alFeWorker")
        let k: usize = workerFn as u64 != 0 ? DriverFePar.chooseWorkers(itemCount: itemCount) : 1
        let job = template[0] as u32
        let useParStats: bool = job <= 2 && template[16] != 0
        var parStats = Span<u64>.allocate(count: useParStats ? (k *% 8) : 1)
        defer { parStats.deallocate() }
        DriverFePar.runAndJoinPool(k: k, template, psPtr: useParStats ? (parStats.rawPtr as u64) : 0, workerFn)
        if useParStats {
            var callerStats: Span<u64> = unsafe { Span(template[16] as *u64, count: 64) }
            DriverFePar.reduceWorkerStats(job: job, k: k, parStats, &callerStats)
        }
    }

    /// Parallel lex + parse across `K` pthreads into disjoint `(tokPool, astPool, extPool)` slices; returns `true` if all files parsed cleanly.
    pub static fun parseAllParallel(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        tokPool: inout Span<u64>, astPool: inout Span<u32>, extPool: inout Span<u32>, fileMeta: inout Span<u32>
    ) -> bool {
        var tUsed: usize = 0
        var aUsed: usize = 0
        var eUsed: usize = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let tCap: usize = ((srcMeta[fi *% 2 +% 1] as usize) / 2) +% 1024
            let mBase: usize = idx *% 8
            fileMeta[mBase] = tUsed as u32
            fileMeta[mBase +% 1] = tCap as u32
            fileMeta[mBase +% 2] = aUsed as u32
            fileMeta[mBase +% 3] = (tCap *% 4) as u32
            fileMeta[mBase +% 4] = eUsed as u32
            fileMeta[mBase +% 5] = (tCap *% 2) as u32
            tUsed +%= tCap
            aUsed +%= tCap *% 4
            eUsed +%= tCap *% 2
        }
        fileMeta[32_791] = srcPool.count as u32
        var wStats = Span<u64>(stack: 64)
        var tmpl = Span<u64>(stack: 18)
        tmpl[0] = 0
        tmpl[3] = fileCount as u64
        tmpl[6] = order.rawPtr as u64
        tmpl[7] = srcPool.rawPtr as u64
        tmpl[8] = srcMeta.rawPtr as u64
        tmpl[9] = tokPool.rawPtr as u64
        tmpl[10] = astPool.rawPtr as u64
        tmpl[11] = extPool.rawPtr as u64
        tmpl[12] = fileMeta.rawPtr as u64
        tmpl[16] = wStats.rawPtr as u64
        DriverFePar.dispatch(tmpl, itemCount: fileCount)
        if wStats[0] != 0 { fileMeta[32_782] = wStats[0] as u32
            fileMeta[32_783] = wStats[1] as u32
            return false }
        true
    }

    /// Parallel zero-text binary IR lowering across `K` pthreads (`modeCode != 8`); `cfgBits = (symCnt << 32) | targetMeta`.
    pub static fun emitBinParallel(
        fileCount: usize, cfgBits: u64, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ astPool: Span<u32>,
        _ extPool: Span<u32>, fileMeta: inout Span<u32>, _ syms: Span<u64>, binPool: inout Span<u64>, binMeta: inout Span<u32>
    ) -> u32 {
        var bOff: usize = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let bCap: usize = (srcMeta[fi *% 2 +% 1] as usize) *% 3 +% 4096
            binMeta[idx *% 2] = bOff as u32
            binMeta[idx *% 2 +% 1] = bCap as u32
            bOff +%= bCap
        }
        var wStats = Span<u64>(stack: 64)
        var tmpl = Span<u64>(stack: 18)
        tmpl[0] = 2
        tmpl[3] = fileCount as u64
        tmpl[4] = cfgBits & 0xFFFF_FFFF
        tmpl[5] = cfgBits >> 32
        tmpl[6] = order.rawPtr as u64
        tmpl[7] = srcPool.rawPtr as u64
        tmpl[8] = srcMeta.rawPtr as u64
        tmpl[9] = tokPool.rawPtr as u64
        tmpl[10] = astPool.rawPtr as u64
        tmpl[11] = extPool.rawPtr as u64
        tmpl[12] = fileMeta.rawPtr as u64
        tmpl[13] = syms.rawPtr as u64
        tmpl[14] = binPool.rawPtr as u64
        tmpl[15] = binMeta.rawPtr as u64
        tmpl[16] = wStats.rawPtr as u64
        DriverFePar.dispatch(tmpl, itemCount: fileCount)
        fileMeta[32_788] = wStats[0] != 0 ? (wStats[1] as u32) : 0
        fileMeta[32_789] = wStats[0] != 0 ? (wStats[2] as u32) : 0xFFFF_FFFF
        fileMeta[32_790] = wStats[0] != 0 ? (wStats[3] as u32) : 0
        wStats[0] as u32
    }
}

/// External C-ABI POSIX pthread front-end worker entrypoint exported in the Mach-O symbol table for `dlsym`.
pub fun alFeWorker(_ argPtr: Str) -> Str { DriverFePar.feWorker(argPtr) }

test "DriverFePar chooseWorkers scales monotonically up to maxWorkers (64)" {
    expect(DriverFePar.maxWorkers() == 64 && DriverFePar.chooseWorkers(itemCount: 0) == 1 && DriverFePar.chooseWorkers(itemCount: 1) == 1)
    let w8: usize = DriverFePar.chooseWorkers(itemCount: 8)
    let w200: usize = DriverFePar.chooseWorkers(itemCount: 200)
    expect(w8 >= 1 && w8 <= 64 && w200 >= w8 && w200 <= 64 && DriverFePar.chooseWorkersForCores(itemCount: 100, cores: 32) == 32 && DriverFePar.chooseWorkersForCores(itemCount: 200, cores: 96) == 64)
}
