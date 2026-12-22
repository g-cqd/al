/// 100% Pure-`al` Multi-Core Parallel LLVM Codegen & Content-Addressed Incremental Object Cache (SH25–SH26 / S1–S2).
///
/// - Cold builds (`--cache` omitted): splits into `K = min(8, cores)` weight-balanced topological shards across pthreads.
/// - Incremental builds (`--cache <dir>`): compiles **1 `.o` per module** (`fileCount` units) with body-invariant
///   `hashApiTable` + comment/whitespace-invariant token hashing, SHA-256 `O_NOFOLLOW` object sidecars, a worker pool
///   reusing a single pre-loaded `libLLVM` C-API table, `-filelist` linking, and `.alkey` executable manifest link-skip!
mod compiler.driver.al_pure_par

use compiler.driver.al_pure_cache
use compiler.driver.al_pure_capi_rt
use compiler.driver.al_pure_fs
use compiler.driver.al_pure_llvm
use compiler.parser.cursor

native fun dlsym(_ handle: Str, _ symbol: Str) -> Str
native fun sysconf(_ name: i32) -> i64
native fun pthread_create(_ threadOut: Str, _ attr: Str, _ startRoutine: Str, _ arg: Str) -> i32
native fun pthread_join(_ thread: u64, _ retvalOut: Str) -> i32
native fun mkdir(_ path: Str, _ mode: i32) -> i32

/// Pure-`al` multi-core parallel shard & per-module incremental compiler with SHA-256 verified `.o` cache.
pub struct PurePar {
    /// POSIX pthread worker compiling all missed units `m` where `m % numWorkers == workerId`,
    /// reusing ONE pre-loaded `api` table and ONE `LLVMContext` across all assigned units!
    pub static fun shardWorker(_ argPtr: Str) -> Str {
        let lib: Str = unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 0) }) }
        let fileCount = unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 1) } as u32
        let workerId = unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 2) } as usize
        let numWorkers = unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 3) } as usize
        let numUnits = unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 4) } as usize
        let optLevel = unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 5) } as u32
        let totalTests = unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 6) } as u32
        let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 7) }) }, 1024) }
        let srcPool: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 8) }) }, 12_582_912) }
        let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 9) }) }, 2048) }
        let tokPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 10) }) }, 8_388_608) }
        let fileMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 11) }) }, 8224) }
        let binPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 12) }) }, 4_194_304) }
        let binMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 13) }) }, 2048) }
        var unitMeta: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 14) }) }, 4096) }
        let api: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 15) }) }, 104) }
        let ctx: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMContextCreate")) }
        let dispMod: Str = dlsym(lib, "LLVMDisposeModule")
        var cfg = Span<u32>(stack: 8)
        cfg[0] = fileCount
        cfg[4] = totalTests
        cfg[5] = 0
        var missIdx: usize = 0
        for u in 0..numUnits {
            let ub: usize = u *% 4
            // Bit 0 is immutable (`1` = cache hit, `0` = miss); workers only write bits 1+, so `missIdx` is 100% race-free!
            if (unitMeta[ub +% 3] & 1) != 0 { continue }
            let mine: bool = (missIdx % numWorkers) == workerId
            missIdx = missIdx +% 1
            if !mine { continue }
            cfg[1] = unitMeta[ub] as u32
            cfg[2] = unitMeta[ub +% 1] as u32
            cfg[3] = u == 0 ? 1 : 2
            let modVal: u64 = PureLlvm.buildShardModuleWithApi(api, ctx: ctx, cfg, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta)
            var rc: i32 = 21
            if modVal != 0 {
                let outObj: Str = unsafe { UnsafeRawBuffer.u64ToPointer(unitMeta[ub +% 2]) }
                rc = PureLlvm.emitModToObj(lib, modVal: modVal, optLevel: optLevel, outObj)
                let _dm: u64 = unsafe { UnsafeRawBuffer.call1(dispMod, modVal) }
            }
            unitMeta[ub +% 3] = rc == 0 ? 2 : (((rc as u64) +% 100) << 1)
        }
        let _dc: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMContextDispose"), ctx) }
        unsafe { UnsafeRawBuffer.u64ToPointer(0) }
    }

    private static fun mixA(_ h: u64, _ x: u64) -> u64 {
        let z: u64 = (h ^ x) *% 0x9E37_79B9_7F4A_7C15
        z ^ (z >> 30)
    }

    private static fun mixB(_ h: u64, _ x: u64) -> u64 {
        let z: u64 = (h ^ x) *% 0xBF58_476D_1CE4_E5B9
        z ^ (z >> 27)
    }

    private static fun putHex64(_ v: u64, buf: inout Span<u8>, at off: usize) -> usize {
        var p: usize = off
        for nib in 0..16 {
            let shift = ((15 -% nib) *% 4) as u64
            let d = ((v >> shift) & 0xF) as u8
            if p < buf.count {
                buf[p] = d < 10 ? (48 +% d) : (87 +% d)
                p = p +% 1
            }
        }
        p
    }

    private static fun writeCachedPath(_ cacheDir: Str, h0: u64, h1: u64, pathBuf: inout Span<u8>, at off: usize) {
        let n: usize = PureFS.strLength(cacheDir)
        var p: usize = off
        for i in 0..n {
            if p +% 42 < pathBuf.count {
                pathBuf[p] = unsafe { UnsafeRawBuffer.stringByte(cacheDir, at: i as u64) }
                p = p +% 1
            }
        }
        if p +% 40 <= pathBuf.count {
            pathBuf[p] = 47
            pathBuf[p +% 1] = 97
            pathBuf[p +% 2] = 108
            pathBuf[p +% 3] = 95
            p = PurePar.putHex64(h0, &pathBuf, at: p +% 4)
            p = PurePar.putHex64(h1, &pathBuf, at: p)
            pathBuf[p] = 46
            pathBuf[p +% 1] = 111
            pathBuf[p +% 2] = 0
        }
    }

    private static fun writeTempShardPath(_ outExe: Str, shardIdx: usize, pathBuf: inout Span<u8>, at off: usize) {
        let n: usize = PureFS.strLength(outExe)
        var p: usize = off
        for i in 0..n {
            if p +% 12 < pathBuf.count {
                pathBuf[p] = unsafe { UnsafeRawBuffer.stringByte(outExe, at: i as u64) }
                p = p +% 1
            }
        }
        if p +% 8 <= pathBuf.count {
            pathBuf[p] = 46
            pathBuf[p +% 1] = 115
            pathBuf[p +% 2] = (48 +% (shardIdx & 7)) as u8
            pathBuf[p +% 3] = 46
            pathBuf[p +% 4] = 111
            pathBuf[p +% 5] = 0
        }
    }

    private static fun hashTokenBytes(_ srcPool: Span<u8>, base: usize, len: usize, hOut: inout Span<u64>) {
        var h0: u64 = hOut[0]
        var h1: u64 = hOut[1]
        var acc: u64 = 0
        var sh: u64 = 0
        for j in 0..len {
            acc = acc | ((srcPool[base +% j] as u64) << sh)
            sh = sh +% 8
            if sh == 64 {
                h0 = PurePar.mixA(h0, acc)
                h1 = PurePar.mixB(h1, acc)
                acc = 0
                sh = 0
            }
        }
        if sh > 0 {
            h0 = PurePar.mixA(h0, acc)
            h1 = PurePar.mixB(h1, acc)
        }
        hOut[0] = h0
        hOut[1] = h1
    }

    private static fun hashFileTokens(
        _ srcPool: Span<u8>, sOff: usize, sLen: usize, _ tokPool: Span<u64>, tO: usize, tC: usize,
        hOut: inout Span<u64>
    ) {
        for k in 0..tC {
            let tok: u64 = tokPool[tO +% k]
            let kind = tokenKind(tok) as u64
            if kind == 0 { break }
            let len: usize = tokenLength(tok)
            let off: usize = tokenOffset(tok)
            hOut[0] = PurePar.mixA(hOut[0], (kind << 32) | (len as u64))
            hOut[1] = PurePar.mixB(hOut[1], (len as u64) ^ (kind << 16))
            if off +% len <= sLen {
                PurePar.hashTokenBytes(srcPool, base: sOff +% off, len: len, &hOut)
            }
        }
    }

    /// Computes a comment- and whitespace-invariant 128-bit unit key over `(optLevel, shardMode, apiH, binPool, non-trivia tokens)`.
    private static fun computeUnitHash(
        _ cfg: Span<u32>, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ fileMeta: Span<u32>, _ binPool: Span<u64>, _ binMeta: Span<u32>,
        _ apiH: Span<u64>, outH: inout Span<u64>
    ) {
        let optLevel = cfg[0] as u64
        let shardMode = cfg[1] as u64
        let tTests: u64 = shardMode == 1 ? (cfg[2] as u64) : 0
        let fStart = cfg[4] as usize
        let fEnd = cfg[5] as usize
        var h = Span<u64>(stack: 2)
        h[0] = PurePar.mixA(apiH[0] ^ 0xA126_0002_5448_BEEF, (optLevel << 32) | (shardMode << 16) | tTests)
        h[1] = PurePar.mixB(apiH[1] ^ 0xCAFE_BABE_1337_D00D, (shardMode << 32) | ((fEnd -% fStart) as u64))
        for idx in fStart..fEnd {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let mBase: usize = idx *% 8
            let tO = fileMeta[mBase] as usize
            let tC = fileMeta[mBase +% 1] as usize
            let bO = binMeta[idx *% 2] as usize
            let bW = binMeta[idx *% 2 +% 1] as usize
            h[0] = PurePar.mixA(h[0], bW as u64)
            h[1] = PurePar.mixB(h[1], (bW as u64) ^ 0x9E37_79B9)
            for k in 0..bW {
                let w: u64 = binPool[bO +% k]
                h[0] = PurePar.mixA(h[0], w)
                h[1] = PurePar.mixB(h[1], w ^ (k as u64))
            }
            PurePar.hashFileTokens(srcPool, sOff: sOff, sLen: sLen, tokPool, tO: tO, tC: tC, &h)
        }
        outH[0] = h[0]
        outH[1] = h[1]
    }

    /// Body-invariant API hash of `SemaTable` (`syms`): masks out `ownerToken` (`syms[sb+1] >> 32`)
    /// and AST/token indices (`syms[sb+2]` for non-fn entries) so private body edits NEVER bust other units!
    private static fun hashApiTable(_ syms: Span<u64>, outH: inout Span<u64>) {
        var h0: u64 = 0x517C_C1B7_2722_0A95
        var h1: u64 = 0x2545_F491_4F6C_DD1D
        let stride: usize = syms.count >= 40_960 ? 10 : 4
        var sb: usize = 0
        for sb +% stride <= syms.count limit 16_384 {
            let key: u64 = syms[sb]
            if key != 0 {
                let meta: u64 = syms[sb +% 1] & 0xFFFF_FFFF
                let fl: u64 = (meta >> 16) & 0xFF
                h0 = PurePar.mixA(h0, key ^ (sb as u64))
                h1 = PurePar.mixB(h1, meta)
                if (fl & 0xF0) == 0 {
                    h0 = PurePar.mixA(h0, syms[sb +% 2])
                }
                for k in 3..stride {
                    let w: u64 = syms[sb +% k]
                    if w != 0 {
                        h0 = PurePar.mixA(h0, w ^ (k as u64))
                        h1 = PurePar.mixB(h1, w +% (k as u64))
                    }
                }
            }
            sb = sb +% stride
        }
        outH[0] = h0
        outH[1] = h1
    }

    private static fun chooseCoreCount(limitN: usize) -> usize {
        let scOnln: i32 = Target.os == .linux ? 84 : 58
        let coresRaw: i64 = sysconf(scOnln)
        var k: usize = coresRaw > 1 && coresRaw < 16 ? (coresRaw as usize) : 4
        if k > 8 { k = 8 }
        if k > limitN { k = limitN }
        k < 1 ? 1 : k
    }

    private static fun partitionUnits(_ binMeta: Span<u32>, fileCount: usize, perFile: bool, bounds: inout Span<u32>) -> usize {
        if perFile {
            for i in 0..=fileCount { bounds[i] = i as u32 }
            return fileCount
        }
        let numShards: usize = PurePar.chooseCoreCount(limitN: fileCount)
        var totalW: u64 = 0
        for i in 0..fileCount { totalW = totalW +% (binMeta[i *% 2 +% 1] as u64) }
        bounds[0] = 0
        var acc: u64 = 0
        var s: usize = 1
        for i in 0..fileCount {
            acc = acc +% (binMeta[i *% 2 +% 1] as u64)
            let target: u64 = (totalW *% (s as u64)) / (numShards as u64)
            if s < numShards && (acc >= target || fileCount -% (i +% 1) <= numShards -% s) {
                bounds[s] = (i +% 1) as u32
                s = s +% 1
            }
        }
        for r in s..=numShards { bounds[r] = fileCount as u32 }
        numShards
    }

    private static fun prepareUnits(
        numUnits: usize, hasCache: bool, _ outExe: Str, _ cacheDir: Str, _ bounds: Span<u32>,
        _ sharedPtrs: Span<u64>, hcfg: inout Span<u32>, _ apiH: Span<u64>,
        pathBuf: inout Span<u8>, objPtrs: inout Span<u64>, unitMeta: inout Span<u64>, manifestH: inout Span<u64>
    ) -> u32 {
        let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(UnsafeRawBuffer.u64ToPointer(sharedPtrs[0]), 1024) }
        let srcPool: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(UnsafeRawBuffer.u64ToPointer(sharedPtrs[1]), 12_582_912) }
        let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(UnsafeRawBuffer.u64ToPointer(sharedPtrs[2]), 2048) }
        let tokPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(UnsafeRawBuffer.u64ToPointer(sharedPtrs[3]), 8_388_608) }
        let fileMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(UnsafeRawBuffer.u64ToPointer(sharedPtrs[4]), 8224) }
        let binPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(UnsafeRawBuffer.u64ToPointer(sharedPtrs[5]), 4_194_304) }
        let binMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(UnsafeRawBuffer.u64ToPointer(sharedPtrs[6]), 2048) }
        var shH = Span<u64>(stack: 2)
        var hits: u32 = 0
        for u in 0..numUnits {
            let pOff: usize = u *% 128
            if hasCache {
                hcfg[1] = u == 0 ? 1 : 2
                hcfg[4] = bounds[u]
                hcfg[5] = bounds[u +% 1]
                PurePar.computeUnitHash(hcfg, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta, apiH, &shH)
                PurePar.writeCachedPath(cacheDir, h0: shH[0], h1: shH[1], &pathBuf, at: pOff)
                manifestH[0] = PurePar.mixA(manifestH[0], shH[0])
                manifestH[1] = PurePar.mixB(manifestH[1], shH[1])
                manifestH[2] = PurePar.mixA(manifestH[2], shH[0] ^ (u as u64))
                manifestH[3] = PurePar.mixB(manifestH[3], shH[1] +% (u as u64))
            } else {
                PurePar.writeTempShardPath(outExe, shardIdx: u, &pathBuf, at: pOff)
            }
            let objSlice: Span<u8> = pathBuf[pOff..(pOff +% 128)]
            let addr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(objSlice.ptr) }
            objPtrs[u] = addr
            let isHit: bool = hasCache && PureCache.verifyCachedObject(objSlice.ptr)
            let ub: usize = u *% 4
            unitMeta[ub] = bounds[u] as u64
            unitMeta[ub +% 1] = bounds[u +% 1] as u64
            unitMeta[ub +% 2] = addr
            unitMeta[ub +% 3] = isHit ? 1 : 0
            if isHit { hits = hits +% 1 }
        }
        hits
    }

    private static fun initWorkerTasks(
        numWorkers: usize, libAddr: u64, fileCount: usize, numUnits: usize, optLevel: u32, totalTests: u32,
        _ sharedPtrs: Span<u64>, unitMetaAddr: u64, apiAddr: u64, _ workerFn: Str,
        tasks: inout Span<u64>, threads: inout Span<u64>
    ) {
        let nullPtr: Str = unsafe { UnsafeRawBuffer.u64ToPointer(0) }
        for w in 0..numWorkers {
            let b: usize = w *% 16
            tasks[b] = libAddr
            tasks[b +% 1] = fileCount as u64
            tasks[b +% 2] = w as u64
            tasks[b +% 3] = numWorkers as u64
            tasks[b +% 4] = numUnits as u64
            tasks[b +% 5] = optLevel as u64
            tasks[b +% 6] = totalTests as u64
            for j in 0..7 { tasks[b +% 7 +% j] = sharedPtrs[j] }
            tasks[b +% 14] = unitMetaAddr
            tasks[b +% 15] = apiAddr
            if w > 0 {
                let tSlice: Span<u64> = tasks[b..(b +% 16)]
                let thSlice: Span<u64> = threads[w..(w +% 1)]
                let _pc: i32 = pthread_create(thSlice.ptr, nullPtr, workerFn, tSlice.ptr)
            }
        }
    }

    private static fun compileMissedUnits(
        numUnits: usize, numMisses: usize, optLevel: u32, fileCount: usize, totalTests: u32, hasCache: bool,
        _ sharedPtrs: Span<u64>, unitMeta: inout Span<u64>, _ workerFn: Str
    ) -> i32 {
        for u in 0..numUnits {
            if unitMeta[u *% 4 +% 3] == 0 {
                let _ul: i32 = unlink(unsafe { UnsafeRawBuffer.u64ToPointer(unitMeta[u *% 4 +% 2]) })
            }
        }
        let lib: Str = PureLlvm.openLibLlvm()
        if unsafe { UnsafeRawBuffer.pointerToU64(lib) } == 0 {
            PureFS.printStr("al-pure-par: cannot dlopen libLLVM.dylib\n")
            return 20
        }
        PureLlvm.initTarget(lib, targetCode: 0)
        var api = Span<u64>(stack: 104)
        if !PureCapiRt.loadApi(lib, &api) { return 20 }
        let numWorkers: usize = PurePar.chooseCoreCount(limitN: numMisses)
        var tasks = Span<u64>(stack: 144)
        var threads = Span<u64>(stack: 16)
        PurePar.initWorkerTasks(numWorkers: numWorkers, libAddr: unsafe { UnsafeRawBuffer.pointerToU64(lib) }, fileCount: fileCount, numUnits: numUnits, optLevel: optLevel, totalTests: totalTests, sharedPtrs, unitMetaAddr: unsafe { UnsafeRawBuffer.pointerToU64(unitMeta.ptr) }, apiAddr: unsafe { UnsafeRawBuffer.pointerToU64(api.ptr) }, workerFn, &tasks, &threads)
        let t0: Span<u64> = tasks[0..16]
        let _w0: Str = PurePar.shardWorker(t0.ptr)
        let nullPtr: Str = unsafe { UnsafeRawBuffer.u64ToPointer(0) }
        for w in 1..numWorkers { let _pj: i32 = pthread_join(threads[w], nullPtr) }
        var anyErr: i32 = 0
        for u in 0..numUnits {
            let st: u64 = unitMeta[u *% 4 +% 3]
            if st >= 200 && anyErr == 0 { anyErr = ((st >> 1) -% 100) as i32 }
            if anyErr == 0 && hasCache && st == 2 {
                let _ws: bool = PureCache.writeObjectSidecar(unsafe { UnsafeRawBuffer.u64ToPointer(unitMeta[u *% 4 +% 2]) })
            }
        }
        anyErr
    }

    private static fun formatManifestHex(_ manifestH: Span<u64>, hexOut: inout Span<u8>) {
        var p: usize = PurePar.putHex64(manifestH[0], &hexOut, at: 0)
        p = PurePar.putHex64(manifestH[1], &hexOut, at: p)
        p = PurePar.putHex64(manifestH[2], &hexOut, at: p)
        let _p4: usize = PurePar.putHex64(manifestH[3], &hexOut, at: p)
    }

    private static fun finalizeAndLink(
        anyErr: i32, hasCache: bool, misses: usize, numUnits: usize, linkFlags: u32,
        _ manifestH: Span<u64>, _ objPtrs: Span<u64>, _ outExe: Str
    ) -> i32 {
        var mHex = Span<u8>(stack: 64)
        if hasCache { PurePar.formatManifestHex(manifestH, &mHex) }
        let skipLink: bool = anyErr == 0 && hasCache && misses == 0 && PureCache.verifyExeManifest(outExe, mHex)
        let lrc: i32 = anyErr != 0 ? anyErr : (skipLink ? 0 : PureLlvm.linkMachOMultiWithFlags(objPtrs, objCount: numUnits, outExe, linkFlags: linkFlags))
        if hasCache && lrc == 0 && !skipLink { let _wm: bool = PureCache.writeExeManifest(outExe, mHex) }
        if !hasCache {
            for u in 0..numUnits { let _u: i32 = unlink(unsafe { UnsafeRawBuffer.u64ToPointer(objPtrs[u]) }) }
        }
        lrc
    }

    /// Compiles `fileCount` modules across `K` parallel cores with per-module SHA-256 verified `.o` caching and manifest link-skip.
    /// Writes `[cacheHits, numUnits]` into `cacheStats[0..2]`.
    pub static fun buildParallel(
        optLevel: u32, _ outExe: Str, _ cacheDir: Str, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>,
        _ binPool: Span<u64>, _ binMeta: Span<u32>, cacheStats: inout Span<u32>
    ) -> i32 {
        let totalTests: u32 = cacheStats[2]
        let rtldDefault: u64 = Target.os == .linux ? 0 : 0xFFFF_FFFF_FFFF_FFFE
        let workerFn: Str = dlsym(unsafe { UnsafeRawBuffer.u64ToPointer(rtldDefault) }, "alPureShardWorker")
        if unsafe { UnsafeRawBuffer.pointerToU64(workerFn) } == 0 {
            return PureLlvm.executeMonolithic(kind: 1, optLevel: optLevel, outExe, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta, totalTests: totalTests)
        }
        var hasCache: bool = unsafe { UnsafeRawBuffer.stringByte(cacheDir, at: 0) } != 0
        if hasCache {
            let _mk: i32 = mkdir(cacheDir, 448)
            if !PureCache.isSafeCacheDirectory(cacheDir) { hasCache = false }
        }
        var bounds = Span<u32>(stack: 1026)
        let numUnits: usize = PurePar.partitionUnits(binMeta, fileCount: fileCount, perFile: hasCache, &bounds)
        let symCap: usize = fileCount > 256 ? 131_072 : 40_960
        let syms: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(unsafe { UnsafeRawBuffer.u64ToPointer((fileMeta[8196] as u64) | ((fileMeta[8197] as u64) << 32)) }, symCap) }
        var apiH = Span<u64>(stack: 2)
        if hasCache { PurePar.hashApiTable(syms, &apiH) }
        var sharedPtrs = Span<u64>(stack: 8)
        sharedPtrs[0] = unsafe { UnsafeRawBuffer.pointerToU64(order.ptr) }
        sharedPtrs[1] = unsafe { UnsafeRawBuffer.pointerToU64(srcPool.ptr) }
        sharedPtrs[2] = unsafe { UnsafeRawBuffer.pointerToU64(srcMeta.ptr) }
        sharedPtrs[3] = unsafe { UnsafeRawBuffer.pointerToU64(tokPool.ptr) }
        sharedPtrs[4] = unsafe { UnsafeRawBuffer.pointerToU64(fileMeta.ptr) }
        sharedPtrs[5] = unsafe { UnsafeRawBuffer.pointerToU64(binPool.ptr) }
        sharedPtrs[6] = unsafe { UnsafeRawBuffer.pointerToU64(binMeta.ptr) }
        var pathBuf = Span<u8>.allocate(count: (numUnits +% 1) *% 128)
        var objPtrs = Span<u64>.allocate(count: numUnits +% 1)
        var unitMeta = Span<u64>.allocate(count: (numUnits +% 1) *% 4)
        var hcfg = Span<u32>(stack: 8)
        hcfg[0] = optLevel
        hcfg[2] = totalTests
        hcfg[3] = fileCount as u32
        let linkFlags: u32 = fileMeta.count > 8201 ? fileMeta[8201] : 0
        var manifestH = Span<u64>(stack: 4)
        manifestH[0] = PurePar.mixA(0xA1E7_0001_55AA_1234, ((optLevel as u64) << 32) | (linkFlags as u64))
        manifestH[1] = PurePar.mixB(0xA1E7_0002_AA55_5678, numUnits as u64)
        manifestH[2] = 0x1357_9BDF_2468_ACE0
        manifestH[3] = 0xFEDC_BA98_7654_3210
        let hits: u32 = PurePar.prepareUnits(numUnits: numUnits, hasCache: hasCache, outExe, cacheDir, bounds, sharedPtrs, &hcfg, apiH, &pathBuf, &objPtrs, &unitMeta, &manifestH)
        let misses: usize = numUnits -% (hits as usize)
        let anyErr: i32 = misses > 0 ? PurePar.compileMissedUnits(numUnits: numUnits, numMisses: misses, optLevel: optLevel, fileCount: fileCount, totalTests: totalTests, hasCache: hasCache, sharedPtrs, &unitMeta, workerFn) : 0
        cacheStats[0] = hits
        cacheStats[1] = numUnits as u32
        let lrc: i32 = PurePar.finalizeAndLink(anyErr: anyErr, hasCache: hasCache, misses: misses, numUnits: numUnits, linkFlags: linkFlags, manifestH, objPtrs, outExe)
        pathBuf.deallocate()
        objPtrs.deallocate()
        unitMeta.deallocate()
        lrc
    }
}

/// External C-ABI POSIX pthread worker entrypoint exported in the Mach-O symbol table for `dlsym`.
pub fun alPureShardWorker(_ argPtr: Str) -> Str { PurePar.shardWorker(argPtr) }
