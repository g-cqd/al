/// 100% `al` Multi-Core Parallel LLVM Codegen & Content-Addressed Incremental Object Cache.
///
/// - Cold builds (`--cache` omitted): splits into `K = min(32, cores)` weight-balanced topological shards across pthreads.
/// - Incremental builds (`--cache <dir>`): compiles **1 `.o` per module** (`fileCount` units) with body-invariant
///   `hashApiTable` + comment/whitespace-invariant token hashing, SHA-256 `O_NOFOLLOW` object sidecars, a worker pool
///   reusing a single pre-loaded `libLLVM` C-API table, `-filelist` linking, and `.alkey` executable manifest link-skip.
mod compiler.driver.al_par

use compiler.driver.al_cache
use compiler.driver.al_capi_rt
use compiler.driver.al_fe_par
use compiler.driver.al_fs
use compiler.driver.al_link_args
use compiler.driver.al_llvm
use compiler.driver.al_llvm_link
use compiler.parser.cursor

extern "C" {
    fun dlsym(_ handle: Str, _ symbol: Str) -> Str
    fun getenv(_ name: Str) -> Str
    fun sysconf(_ name: i32) -> i64
    fun pthread_attr_init(_ attr: Str) -> i32
    fun pthread_attr_setstacksize(_ attr: Str, _ stackSize: usize) -> i32
    fun pthread_attr_destroy(_ attr: Str) -> i32
    fun pthread_create(_ threadOut: Str, _ attr: Str, _ startRoutine: Str, _ arg: Str) -> i32
    fun pthread_join(_ thread: u64, _ retvalOut: Str) -> i32
    fun mkdir(_ path: Str, _ mode: i32) -> i32
}

/// `al` multi-core parallel shard & per-module incremental compiler with SHA-256 verified `.o` cache.
pub struct DriverPar {
    /// Worker pthread stack size (`8 MiB`), preventing macOS's `512 KiB` default stack overflow inside `libLLVM` register allocation.
    pub static fun workerStackBytes() -> usize spec { effects no_alloc, no_recursion } { 8_388_608 }

    private static fun spawnWorkerPthread(_ threadOut: Str, _ startFn: Str, _ arg: Str) -> i32 {
        var attr = Span<u8>(stack: 128)
        let attrOk: bool = pthread_attr_init(attr.ptr) == 0
        let setOk: bool = attrOk && pthread_attr_setstacksize(attr.ptr, DriverPar.workerStackBytes()) == 0
        let rc: i32 = pthread_create(threadOut, setOk ? attr.ptr : (0 as Str), startFn, arg)
        if attrOk { let _da: i32 = pthread_attr_destroy(attr.ptr) }
        rc
    }
    /// POSIX pthread worker compiling all missed units `m` where `m % numWorkers == workerId`,
    /// reusing ONE pre-loaded `api` table and ONE `LLVMContext` across all assigned units.
    pub static fun shardWorker(_ argPtr: Str) -> Str {
        let lib: Str = (argPtr as *u64)[0]
        let fileCount = (argPtr as *u64)[1] as u32
        let workerId = (argPtr as *u64)[2] as usize
        let numUnits = (argPtr as *u64)[4] as usize
        let optLevel = (argPtr as *u64)[5] as u32
        let rawTests = (argPtr as *u64)[6] as u32
        let hasCache: bool = (rawTests & 0x8000_0000) != 0
        let totalTests: u32 = rawTests & 0x7FFF_FFFF
        let fileMeta: Span<u32> = unsafe { Span(((argPtr as *u64)[11]) as *u32, count: 32_800) }
        let srcCap: usize = (fileMeta[32_791] != 0) ? (fileMeta[32_791] as usize) : 67_108_864
        let order: Span<u32> = unsafe { Span(((argPtr as *u64)[7]) as *u32, count: 4096) }
        let srcPool: Span<u8> = unsafe { Span(((argPtr as *u64)[8]) as *u8, count: srcCap) }
        let srcMeta: Span<u32> = unsafe { Span(((argPtr as *u64)[9]) as *u32, count: 8192) }
        let tokPool: Span<u64> = unsafe { Span(((argPtr as *u64)[10]) as *u64, count: 33_554_432) }
        let binPool: Span<u64> = unsafe { Span(((argPtr as *u64)[12]) as *u64, count: 33_554_432) }
        let binMeta: Span<u32> = unsafe { Span(((argPtr as *u64)[13]) as *u32, count: 8192) }
        var unitMeta: Span<u64> = unsafe { Span(((argPtr as *u64)[14]) as *u64, count: 16_384) }
        let api: Span<u64> = unsafe { Span(((argPtr as *u64)[15]) as *u64, count: 122) }
        let ctx: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMContextCreate")) }
        let dispMod: Str = dlsym(lib, "LLVMDisposeModule")
        var wCtx = Span<u64>(stack: 6)
        let hasBe: bool = DriverLlvm.createWorkerBackend(lib, optLevel: optLevel, &wCtx)
        var cfg = Span<u32>(stack: 8)
        cfg[0] = fileCount
        cfg[4] = totalTests
        cfg[5] = 0
        for u in 0..numUnits {
            let ub: usize = u *% 4
            let metaSt: u64 = unitMeta[ub +% 3]
            // Bit 0 is immutable (`1` = cache hit, `0` = miss); bits 4..11 hold LPT-assigned workerId.
            if (metaSt & 1) != 0 || ((metaSt >> 4) as usize) != workerId {
                continue
            }
            cfg[1] = unitMeta[ub] as u32
            cfg[2] = unitMeta[ub +% 1] as u32
            cfg[3] = u == 0 ? 1 : 2
            let modVal: u64 = hasBe ? DriverLlvm.buildShardModuleWithApi(api, wCtx, ctx: ctx, cfg, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta) : 0
            var rc: i32 = 21
            if modVal != 0 {
                let outObj: Str = unitMeta[ub +% 2]
                rc = DriverLlvm.emitModToObjWithBackend(lib, wCtx, modVal: modVal, optLevel: optLevel, outObj)
                let _dm: u64 = unsafe { UnsafeRawBuffer.call1(dispMod, modVal) }
                if rc == 0 && hasCache { let _ws: bool = DriverCache.writeObjectSidecar(outObj) }
            }
            unitMeta[ub +% 3] = rc == 0 ? 2 : (((rc as u64) +% 100) << 1)
        }
        if hasBe { DriverLlvm.disposeWorkerBackend(lib, wCtx) }
        let _dc: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMContextDispose"), ctx) }
        0 as Str
    }

    private static fun mixA(_ h: u64, _ x: u64) -> u64 { DriverFePar.mixA(h, x) }
    private static fun mixB(_ h: u64, _ x: u64) -> u64 { DriverFePar.mixB(h, x) }
    private static fun putHex64(_ v: u64, buf: inout Span<u8>, at off: usize) -> usize { DriverFePar.putHex64(v, &buf, at: off) }

    /// Body-invariant API hash of `SemaTable` (`syms`): masks out `ownerToken` & non-fn AST/token indices.
    private static fun hashApiTable(_ syms: Span<u64>, outH: inout Span<u64>) {
        let tgtTag: u64 = (Target.os == .linux ? 1 : 0) | (Target.arch == .x86_64 ? 2 : 0)
        var h0: u64 = DriverPar.mixA(0x517C_C1B7_2722_0A95, tgtTag)
        var h1: u64 = DriverPar.mixB(0x2545_F491_4F6C_DD1D, tgtTag ^ 0xA5A5)
        let stride: usize = syms.count >= 40_960 ? 10 : 4
        var sb: usize = 0
        while sb +% stride <= syms.count limit 65_536 {
            let key: u64 = syms[sb]
            if key != 0 {
                let meta: u64 = syms[sb +% 1] & 0xFFFF_FFFF
                let fl: u64 = (meta >> 16) & 0xFF
                h0 = DriverPar.mixA(h0, key ^ (sb as u64))
                h1 = DriverPar.mixB(h1, meta)
                if (fl & 0xF0) == 0 { h0 = DriverPar.mixA(h0, syms[sb +% 2]) }
                for k in 3..stride {
                    let w: u64 = syms[sb +% k]
                    if w != 0 {
                        h0 = DriverPar.mixA(h0, w ^ (k as u64))
                        h1 = DriverPar.mixB(h1, w +% (k as u64))
                    }
                }
            }
            sb +%= stride
        }
        outH[0] = h0
        outH[1] = h1
    }

    private static fun parseJobsEnv() -> usize {
        let ev: Str = getenv("AL_JOBS")
        if (ev as u64) == 0 { return 0 }
        let p = ev as *u8
        var v: usize = 0
        for i in 0..4 {
            let ch: u8 = p[i]
            if ch < 48 || ch > 57 { break }
            v = v *% 10 +% ((ch -% 48) as usize)
        }
        v > 32 ? 32 : v
    }

    /// Pure deterministic shard count (independent of `AL_JOBS` / host core count for bit-exact reproducible `.o` builds, scaling up to 32 shards).
    pub static fun canonicalShardCount(fileCount: usize) -> usize {
        fileCount < 1 ? 1 : (fileCount < 16 ? fileCount : (fileCount >= 64 ? 32 : 16))
    }

    pub static fun chooseCoreCount(limitN: usize) -> usize {
        let envJ: usize = DriverPar.parseJobsEnv()
        let scOnln: i32 = Target.os == .linux ? 84 : 58
        let coresRaw: i64 = sysconf(scOnln)
        var k: usize = envJ > 0 ? envJ : (coresRaw > 1 ? (coresRaw <= 32 ? (coresRaw as usize) : 32) : 4)
        if k > 32 { k = 32 }
        if k > limitN { k = limitN }
        k < 1 ? 1 : k
    }

    /// Partitions `fileCount` modules into up to `min(32, maxShards, fileCount)` weight-balanced topological shards.
    pub static fun partitionShards(_ binMeta: Span<u32>, fileCount: usize, maxShards: usize, bounds: inout Span<u32>) -> usize {
        let cap: usize = maxShards > 32 ? 32 : (maxShards < 1 ? 1 : maxShards)
        let numShards: usize = fileCount < cap ? (fileCount < 1 ? 1 : fileCount) : cap
        var totalW: u64 = 0
        for i in 0..fileCount { totalW = totalW +% (binMeta[i *% 2 +% 1] as u64) }
        bounds[0] = 0
        var acc: u64 = 0
        var s: usize = 1
        for i in 0..fileCount {
            acc +%= (binMeta[i *% 2 +% 1] as u64)
            let target: u64 = (totalW *% (s as u64)) / (numShards as u64)
            if s < numShards && (acc >= target || fileCount -% (i +% 1) <= numShards -% s) {
                bounds[s] = (i +% 1) as u32
                s +%= 1
            }
        }
        for r in s..=numShards { bounds[r] = fileCount as u32 }
        numShards
    }

    pub static fun partitionUnits(_ binMeta: Span<u32>, fileCount: usize, perFile: bool, bounds: inout Span<u32>) -> usize {
        if perFile { for i in 0..=fileCount { bounds[i] = i as u32 }
            return fileCount }
        DriverPar.partitionShards(binMeta, fileCount: fileCount, maxShards: DriverPar.canonicalShardCount(fileCount: fileCount), &bounds)
    }

    private static fun prepareUnits(
        numUnits: usize, hasCache: bool, _ outExe: Str, _ cacheDir: Str, _ bounds: Span<u32>,
        _ sharedPtrs: Span<u64>, hcfg: inout Span<u32>, _ apiH: Span<u64>,
        pathBuf: inout Span<u8>, objPtrs: inout Span<u64>, unitMeta: inout Span<u64>, manifestH: inout Span<u64>
    ) -> u32 {
        for u in 0..numUnits {
            let ub: usize = u *% 4
            unitMeta[ub] = bounds[u] as u64
            unitMeta[ub +% 1] = bounds[u +% 1] as u64
            unitMeta[ub +% 2] = 0
            unitMeta[ub +% 3] = 0
        }
        var unitHashes = Span<u64>(heap: (numUnits +% 1) *% 2)
        var strPair = Span<u64>(stack: 2)
        strPair[0] = cacheDir as u64
        strPair[1] = outExe as u64
        var tmpl = Span<u64>(stack: 18)
        tmpl[0] = 3
        tmpl[3] = numUnits as u64
        tmpl[4] = ((hcfg[0] as u64) << 32) | (hcfg[2] as u64)
        tmpl[5] = hasCache ? 1 : 0
        tmpl[6] = sharedPtrs[0]
        tmpl[7] = sharedPtrs[1]
        tmpl[8] = sharedPtrs[2]
        tmpl[9] = sharedPtrs[3]
        tmpl[10] = pathBuf.rawPtr as u64
        tmpl[11] = unitMeta.rawPtr as u64
        tmpl[12] = sharedPtrs[4]
        tmpl[13] = apiH.rawPtr as u64
        tmpl[14] = sharedPtrs[5]
        tmpl[15] = sharedPtrs[6]
        tmpl[16] = unitHashes.rawPtr as u64
        tmpl[17] = strPair.rawPtr as u64
        DriverFePar.dispatch(tmpl, itemCount: numUnits)
        var hits: u32 = 0
        for u in 0..numUnits {
            let ub: usize = u *% 4
            objPtrs[u] = unitMeta[ub +% 2]
            if unitMeta[ub +% 3] != 0 {
                hits = hits +% 1
            }
            if hasCache {
                let h0: u64 = unitHashes[u *% 2]
                let h1: u64 = unitHashes[u *% 2 +% 1]
                manifestH[0] = DriverPar.mixA(manifestH[0], h0)
                manifestH[1] = DriverPar.mixB(manifestH[1], h1)
                manifestH[2] = DriverPar.mixA(manifestH[2], h0 ^ (u as u64))
                manifestH[3] = DriverPar.mixB(manifestH[3], h1 +% (u as u64))
            }
        }
        hits
    }

    private static fun initWorkerTasks(
        numWorkers: usize, libAddr: u64, fileCount: usize, numUnits: usize, optLevel: u32, totalTests: u32,
        _ sharedPtrs: Span<u64>, unitMetaAddr: u64, apiAddr: u64, _ workerFn: Str,
        tasks: inout Span<u64>, threads: inout Span<u64>
    ) {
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
            threads[w] = 0
            if w > 0 {
                let tSlice: Span<u64> = tasks[b..(b +% 16)]
                let thSlice: Span<u64> = threads[w..(w +% 1)]
                if DriverPar.spawnWorkerPthread(thSlice.ptr, workerFn, tSlice.ptr) != 0 {
                    threads[w] = 0
                    let _fi: Str = DriverPar.shardWorker(tSlice.ptr)
                }
            }
        }
    }

    pub static fun assignLptWorkers(numUnits: usize, numWorkers: usize, _ binMeta: Span<u32>, unitMeta: inout Span<u64>) {
        var weights = Span<u64>(heap: numUnits +% 1)
        var orderIdx = Span<u32>(heap: numUnits +% 1)
        var mCnt: usize = 0
        for u in 0..numUnits {
            let ub: usize = u *% 4
            if (unitMeta[ub +% 3] & 1) != 0 { continue }
            var w: u64 = 1
            let f0 = unitMeta[ub] as usize
            let f1 = unitMeta[ub +% 1] as usize
            for f in f0..f1 {
                if f *% 2 +% 1 < binMeta.count { w +%= binMeta[f *% 2 +% 1] as u64 }
            }
            weights[mCnt] = w
            orderIdx[mCnt] = u as u32
            var j: usize = mCnt
            while j > 0 && weights[j] > weights[j -% 1] limit 2048 {
                let tw: u64 = weights[j -% 1]
                let ti: u32 = orderIdx[j -% 1]
                weights[j -% 1] = weights[j]
                orderIdx[j -% 1] = orderIdx[j]
                weights[j] = tw
                orderIdx[j] = ti
                j -%= 1
            }
            mCnt +%= 1
        }
        let effW: usize = numWorkers > 32 ? 32 : (numWorkers < 1 ? 1 : numWorkers)
        var loads = Span<u64>(stack: 32)
        for k in 0..mCnt {
            var bestW: usize = 0
            for w in 1..effW {
                if loads[w] < loads[bestW] { bestW = w }
            }
            loads[bestW] +%= weights[k]
            let u = orderIdx[k] as usize
            unitMeta[u *% 4 +% 3] = (bestW as u64) << 4
        }
        weights.deallocate()
        orderIdx.deallocate()
    }

    private static fun collectUnitResults(numUnits: usize, _ unitMeta: Span<u64>) -> i32 {
        var anyErr: i32 = 0
        for u in 0..numUnits {
            let st: u64 = unitMeta[u *% 4 +% 3]
            if st >= 200 && anyErr == 0 { anyErr = ((st >> 1) -% 100) as i32 }
        }
        anyErr
    }

    /// Spawns a background pthread to overlap `dlopen(libLLVM.dylib)` + `initTarget` + `loadApi` with the front-end.
    pub static fun beginLlvmPreload(modeCode: u32, preThread: inout Span<u64>, preBuf: inout Span<u64>) {
        if modeCode != 6 && modeCode != 7 && modeCode != 8 && modeCode != 9 { return }
        let rtldDefault: u64 = Target.os == .linux ? 0 : 0xFFFF_FFFF_FFFF_FFFE
        let preFn: Str = dlsym(rtldDefault as Str, "alLlvmPreloadWorker")
        if preFn as u64 != 0 && DriverPar.spawnWorkerPthread(preThread.ptr, preFn, preBuf.ptr) != 0 { preThread[0] = 0 }
    }

    /// Joins the background LLVM preload thread (idempotent).
    pub static fun finishLlvmPreload(preThread: inout Span<u64>, _ preBuf: Span<u64>) -> u64 {
        if preThread[0] != 0 {
            let _jp: i32 = pthread_join(preThread[0], 0 as Str)
            preThread[0] = 0
        }
        preBuf[0]
    }

    private static fun loadOrUsePreloadedApi(preBufAddr: u64, api: inout Span<u64>) -> Str {
        if preBufAddr != 0 {
            let preBuf: Span<u64> = unsafe { Span(preBufAddr as *u64, count: 128) }
            if preBuf[0] != 0 && preBuf[1] != 0 {
                for i in 0..121 { api[i] = preBuf[2 +% i] }
                return preBuf[0] as Str
            }
        }
        let lib: Str = DriverLlvm.openLibLlvm()
        if lib as u64 == 0 {
            DriverFS.printStr("al par: cannot dlopen libLLVM.dylib\n")
            return lib
        }
        DriverLlvm.initTarget(lib, targetCode: 0)
        DriverCapiRt.loadApi(lib, &api) ? lib : 0 as Str
    }

    private static fun compileMissedUnits(
        numUnits: usize, numMisses: usize, optLevel: u32, fileCount: usize, totalTests: u32, hasCache: bool,
        _ sharedPtrs: Span<u64>, unitMeta: inout Span<u64>, _ workerFn: Str
    ) -> i32 {
        for u in 0..numUnits {
            if unitMeta[u *% 4 +% 3] == 0 {
                let _ul: i32 = unlink(unitMeta[u *% 4 +% 2] as Str)
            }
        }
        var api = Span<u64>(stack: 122)
        let lib: Str = DriverPar.loadOrUsePreloadedApi(preBufAddr: sharedPtrs[7], &api)
        if lib as u64 == 0 {
            return 20
        }
        let numWorkers: usize = DriverPar.chooseCoreCount(limitN: numMisses)
        let binMetaView: Span<u32> = unsafe { Span(sharedPtrs[6] as *u32, count: (fileCount +% 1) *% 2) }
        DriverPar.assignLptWorkers(numUnits: numUnits, numWorkers: numWorkers, binMetaView, &unitMeta)
        var tasks = Span<u64>(stack: 512)
        var threads = Span<u64>(stack: 32)
        let packedTests: u32 = (totalTests & 0x7FFF_FFFF) | (hasCache ? 0x8000_0000 : 0)
        DriverPar.initWorkerTasks(numWorkers: numWorkers, libAddr: lib as u64, fileCount: fileCount, numUnits: numUnits, optLevel: optLevel, totalTests: packedTests, sharedPtrs, unitMetaAddr: unitMeta.rawPtr as u64, apiAddr: api.rawPtr as u64, workerFn, &tasks, &threads)
        let t0: Span<u64> = tasks[0..16]
        let _w0: Str = DriverPar.shardWorker(t0.ptr)
        for w in 1..numWorkers { if threads[w] != 0 { let _pj: i32 = pthread_join(threads[w], 0 as Str) } }
        DriverPar.collectUnitResults(numUnits: numUnits, unitMeta)
    }

    private static fun formatManifestHex(_ manifestH: Span<u64>, hexOut: inout Span<u8>) {
        var p: usize = DriverPar.putHex64(manifestH[0], &hexOut, at: 0)
        p = DriverPar.putHex64(manifestH[1], &hexOut, at: p)
        p = DriverPar.putHex64(manifestH[2], &hexOut, at: p)
        let _p4: usize = DriverPar.putHex64(manifestH[3], &hexOut, at: p)
    }

    private static fun finalizeAndLink(
        anyErr: i32, hasCache: bool, misses: usize, numUnits: usize, linkFlags: u32, extraLinkPtr: u64,
        _ manifestH: Span<u64>, _ objPtrs: Span<u64>, _ outExe: Str
    ) -> i32 {
        var mHex = Span<u8>(stack: 64)
        if hasCache { DriverPar.formatManifestHex(manifestH, &mHex) }
        let skipLink: bool = anyErr == 0 && hasCache && misses == 0 && DriverCache.verifyExeManifest(outExe, mHex)
        let lrc: i32 = anyErr != 0 ? anyErr : (skipLink ? 0 : DriverLlvmLink.linkMachOMultiWithExtra(objPtrs, objCount: numUnits, outExe, linkFlags: linkFlags, extraLinkPtr: extraLinkPtr))
        if hasCache && lrc == 0 && !skipLink { let _wm: bool = DriverCache.writeExeManifest(outExe, mHex) }
        if !hasCache { for u in 0..numUnits { let _u: i32 = unlink(objPtrs[u] as Str) } }
        lrc
    }

    private static fun resolvePreloadedBuf(_ fileMeta: Span<u32>, misses: usize) -> u64 {
        if misses == 0 || fileMeta.count < 32_782 { return 0 }
        let preBufIn: u64 = (fileMeta[32_778] as u64) | ((fileMeta[32_779] as u64) << 32)
        let preThIn: u64 = (fileMeta[32_780] as u64) | ((fileMeta[32_781] as u64) << 32)
        if preBufIn == 0 || preThIn == 0 { return 0 }
        var ptSp: Span<u64> = unsafe { Span(preThIn as *u64, count: 1) }
        let pbSp: Span<u64> = unsafe { Span(preBufIn as *u64, count: 124) }
        let _jp: u64 = DriverPar.finishLlvmPreload(&ptSp, pbSp)
        preBufIn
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
        let workerFn: Str = dlsym(rtldDefault as Str, "alShardWorker")
        if workerFn as u64 == 0 {
            return DriverLlvm.executeMonolithic(kind: 1, optLevel: optLevel, outExe, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta, totalTests: totalTests)
        }
        var hasCache: bool = (cacheDir as *u8)[0] != 0
        if hasCache {
            let _mk: i32 = mkdir(cacheDir, 448)
            if !DriverCache.isSafeCacheDirectory(cacheDir) {
                hasCache = false
            }
        }
        var bounds = Span<u32>.allocate(count: fileCount +% 2)
        let numUnits: usize = DriverPar.partitionUnits(binMeta, fileCount: fileCount, perFile: hasCache, &bounds)
        let symCap: usize = fileCount > 200 ? 655_360 : (fileCount > 64 ? 163_840 : 40_960)
        let syms: Span<u64> = unsafe { Span(((fileMeta[32_772] as u64) | ((fileMeta[32_773] as u64) << 32)) as *u64, count: symCap) }
        var apiH = Span<u64>(stack: 2)
        if hasCache {
            DriverPar.hashApiTable(syms, &apiH)
        }
        var sharedPtrs = Span<u64>(stack: 8)
        sharedPtrs[0] = order.rawPtr as u64
        sharedPtrs[1] = srcPool.rawPtr as u64
        sharedPtrs[2] = srcMeta.rawPtr as u64
        sharedPtrs[3] = tokPool.rawPtr as u64
        sharedPtrs[4] = fileMeta.rawPtr as u64
        sharedPtrs[5] = binPool.rawPtr as u64
        sharedPtrs[6] = binMeta.rawPtr as u64
        var pathBuf = Span<u8>(heap: (numUnits +% 1) *% 256)
        var objPtrs = Span<u64>(heap: numUnits +% 1)
        var unitMeta = Span<u64>(heap: (numUnits +% 1) *% 4)
        var hcfg = Span<u32>(stack: 8)
        hcfg[0] = optLevel
        hcfg[2] = totalTests
        hcfg[3] = fileCount as u32
        let linkFlags: u32 = fileMeta.count > 32_777 ? fileMeta[32_777] : 0
        let extraLinkPtr: u64 = DriverLinkArgs.extraPtrFromMeta(fileMeta)
        var manifestH = Span<u64>(stack: 4)
        manifestH[0] = DriverPar.mixA(0xA1E7_0001_55AA_1234, ((optLevel as u64) << 32) | (linkFlags as u64))
        manifestH[1] = DriverPar.mixB(0xA1E7_0002_AA55_5678, numUnits as u64)
        manifestH[2] = 0x1357_9BDF_2468_ACE0 ^ DriverLinkArgs.manifestHash(extraLinkPtr)
        manifestH[3] = 0xFEDC_BA98_7654_3210
        let hits: u32 = DriverPar.prepareUnits(numUnits: numUnits, hasCache: hasCache, outExe, cacheDir, bounds, sharedPtrs, &hcfg, apiH, &pathBuf, &objPtrs, &unitMeta, &manifestH)
        bounds.deallocate()
        let misses: usize = numUnits -% (hits as usize)
        sharedPtrs[7] = DriverPar.resolvePreloadedBuf(fileMeta, misses: misses)
        let anyErr: i32 = misses > 0 ? DriverPar.compileMissedUnits(numUnits: numUnits, numMisses: misses, optLevel: optLevel, fileCount: fileCount, totalTests: totalTests, hasCache: hasCache, sharedPtrs, &unitMeta, workerFn) : 0
        cacheStats[0] = hits
        cacheStats[1] = numUnits as u32
        DriverPar.finalizeAndLink(anyErr: anyErr, hasCache: hasCache, misses: misses, numUnits: numUnits, linkFlags: linkFlags, extraLinkPtr: extraLinkPtr, manifestH, objPtrs, outExe)
    }
}

/// External C-ABI POSIX pthread worker entrypoint exported in the Mach-O symbol table for `dlsym`.
pub fun alShardWorker(_ argPtr: Str) -> Str { DriverPar.shardWorker(argPtr) }

/// Background pthread entrypoint to overlap `dlopen(libLLVM.dylib)` + `initTarget` + `loadApi` with front-end.
pub fun alLlvmPreloadWorker(_ argPtr: Str) -> Str {
    var preBuf: Span<u64> = unsafe { Span(argPtr as *u64, count: 128) }
    let lib: Str = DriverLlvm.openLibLlvm()
    let libU: u64 = lib
    preBuf[0] = libU
    preBuf[1] = 0
    if libU != 0 {
        DriverLlvm.initTarget(lib, targetCode: 0)
        var api = Span<u64>(stack: 122)
        if DriverCapiRt.loadApi(lib, &api) {
            for i in 0..121 {
                preBuf[2 +% i] = api[i]
            }
            preBuf[1] = 1
        }
    }
    0 as Str
}
