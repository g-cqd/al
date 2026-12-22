/// 100% Pure-`al` Multi-Core Parallel LLVM Codegen & Content-Addressed Incremental Object Cache (SH25–SH26 / S1–S2).
///
/// - Cold builds (`--cache` omitted): splits into `K = min(8, cores)` weight-balanced topological shards across pthreads.
/// - Incremental builds (`--cache <dir>`): compiles **1 `.o` per module** (`fileCount` units) with body-invariant
///   `hashApiTable` + comment/whitespace-invariant token hashing, SHA-256 `O_NOFOLLOW` object sidecars, a worker pool
///   reusing a single pre-loaded `libLLVM` C-API table, `-filelist` linking, and `.alkey` executable manifest link-skip.
mod compiler.driver.al_pure_par

use compiler.driver.al_pure_cache
use compiler.driver.al_pure_capi_rt
use compiler.driver.al_pure_fe_par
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
    /// reusing ONE pre-loaded `api` table and ONE `LLVMContext` across all assigned units.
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
        let binPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 12) }) }, 16_777_216) }
        let binMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 13) }) }, 2048) }
        var unitMeta: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 14) }) }, 4096) }
        let api: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 15) }) }, 120) }
        let ctx: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMContextCreate")) }
        let dispMod: Str = dlsym(lib, "LLVMDisposeModule")
        var wCtx = Span<u64>(stack: 6)
        let hasBe: bool = PureLlvm.createWorkerBackend(lib, optLevel: optLevel, &wCtx)
        var cfg = Span<u32>(stack: 8)
        cfg[0] = fileCount
        cfg[4] = totalTests
        cfg[5] = 0
        var missIdx: usize = 0
        for u in 0..numUnits {
            let ub: usize = u *% 4
            // Bit 0 is immutable (`1` = cache hit, `0` = miss); workers only write bits 1+, so `missIdx` is 100% race-free.
            if (unitMeta[ub +% 3] & 1) != 0 {
                continue
            }
            let mine: bool = (missIdx % numWorkers) == workerId
            missIdx +%= 1
            if !mine {
                continue
            }
            cfg[1] = unitMeta[ub] as u32
            cfg[2] = unitMeta[ub +% 1] as u32
            cfg[3] = u == 0 ? 1 : 2
            let modVal: u64 = hasBe ? PureLlvm.buildShardModuleWithApi(api, ctx: ctx, cfg, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta) : 0
            var rc: i32 = 21
            if modVal != 0 {
                let outObj: Str = unsafe { UnsafeRawBuffer.u64ToPointer(unitMeta[ub +% 2]) }
                rc = PureLlvm.emitModToObjWithBackend(lib, wCtx, modVal: modVal, optLevel: optLevel, outObj)
                let _dm: u64 = unsafe { UnsafeRawBuffer.call1(dispMod, modVal) }
            }
            unitMeta[ub +% 3] = rc == 0 ? 2 : (((rc as u64) +% 100) << 1)
        }
        if hasBe {
            PureLlvm.disposeWorkerBackend(lib, wCtx)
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
                p +%= 1
            }
        }
        p
    }

    /// Body-invariant API hash of `SemaTable` (`syms`): masks out `ownerToken` (`syms[sb+1] >> 32`)
    /// and AST/token indices (`syms[sb+2]` for non-fn entries) so private body edits NEVER bust other units.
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
            sb +%= stride
        }
        outH[0] = h0
        outH[1] = h1
    }

    private static fun chooseCoreCount(limitN: usize) -> usize {
        let scOnln: i32 = Target.os == .linux ? 84 : 58
        let coresRaw: i64 = sysconf(scOnln)
        var k: usize = coresRaw > 1 && coresRaw < 16 ? (coresRaw as usize) : 4
        if k > 8 {
            k = 8
        }
        if k > limitN {
            k = limitN
        }
        k < 1 ? 1 : k
    }

    private static fun partitionUnits(_ binMeta: Span<u32>, fileCount: usize, perFile: bool, bounds: inout Span<u32>) -> usize {
        if perFile {
            for i in 0..=fileCount {
                bounds[i] = i as u32
            }
            return fileCount
        }
        let numShards: usize = PurePar.chooseCoreCount(limitN: fileCount)
        var totalW: u64 = 0
        for i in 0..fileCount {
            totalW = totalW +% (binMeta[i *% 2 +% 1] as u64)
        }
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
        for r in s..=numShards {
            bounds[r] = fileCount as u32
        }
        numShards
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
        strPair[0] = unsafe { UnsafeRawBuffer.pointerToU64(cacheDir) }
        strPair[1] = unsafe { UnsafeRawBuffer.pointerToU64(outExe) }
        var tmpl = Span<u64>(stack: 18)
        tmpl[0] = 3
        tmpl[3] = numUnits as u64
        tmpl[4] = ((hcfg[0] as u64) << 32) | (hcfg[2] as u64)
        tmpl[5] = hasCache ? 1 : 0
        tmpl[6] = sharedPtrs[0]
        tmpl[7] = sharedPtrs[1]
        tmpl[8] = sharedPtrs[2]
        tmpl[9] = sharedPtrs[3]
        tmpl[10] = unsafe { UnsafeRawBuffer.pointerToU64(pathBuf.ptr) }
        tmpl[11] = unsafe { UnsafeRawBuffer.pointerToU64(unitMeta.ptr) }
        tmpl[12] = sharedPtrs[4]
        tmpl[13] = unsafe { UnsafeRawBuffer.pointerToU64(apiH.ptr) }
        tmpl[14] = sharedPtrs[5]
        tmpl[15] = sharedPtrs[6]
        tmpl[16] = unsafe { UnsafeRawBuffer.pointerToU64(unitHashes.ptr) }
        tmpl[17] = unsafe { UnsafeRawBuffer.pointerToU64(strPair.ptr) }
        PureFePar.dispatch(tmpl, itemCount: numUnits)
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
                manifestH[0] = PurePar.mixA(manifestH[0], h0)
                manifestH[1] = PurePar.mixB(manifestH[1], h1)
                manifestH[2] = PurePar.mixA(manifestH[2], h0 ^ (u as u64))
                manifestH[3] = PurePar.mixB(manifestH[3], h1 +% (u as u64))
            }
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
            for j in 0..7 {
                tasks[b +% 7 +% j] = sharedPtrs[j]
            }
            tasks[b +% 14] = unitMetaAddr
            tasks[b +% 15] = apiAddr
            threads[w] = 0
            if w > 0 {
                let tSlice: Span<u64> = tasks[b..(b +% 16)]
                let thSlice: Span<u64> = threads[w..(w +% 1)]
                if pthread_create(thSlice.ptr, nullPtr, workerFn, tSlice.ptr) != 0 {
                    threads[w] = 0
                    let _fi: Str = PurePar.shardWorker(tSlice.ptr)
                }
            }
        }
    }

    private static fun collectUnitResults(numUnits: usize, hasCache: bool, _ unitMeta: Span<u64>) -> i32 {
        var anyErr: i32 = 0
        for u in 0..numUnits {
            let st: u64 = unitMeta[u *% 4 +% 3]
            if st >= 200 && anyErr == 0 {
                anyErr = ((st >> 1) -% 100) as i32
            }
            if anyErr == 0 && hasCache && st == 2 {
                let _ws: bool = PureCache.writeObjectSidecar(unsafe { UnsafeRawBuffer.u64ToPointer(unitMeta[u *% 4 +% 2]) })
            }
        }
        anyErr
    }

    /// Spawns a background pthread to overlap `dlopen(libLLVM.dylib)` + `initTarget` + `loadApi` (~16 ms) with the compiler front-end.
    /// `preBuf` must have at least 116 `u64` slots: `[0]=libHandle`, `[1]=apiLoaded`, `[2..114]=api[0..112]`.
    pub static fun beginLlvmPreload(modeCode: u32, preThread: inout Span<u64>, preBuf: inout Span<u64>) {
        if modeCode != 6 && modeCode != 7 && modeCode != 8 && modeCode != 9 {
            return
        }
        let rtldDefault: u64 = Target.os == .linux ? 0 : 0xFFFF_FFFF_FFFF_FFFE
        let preFn: Str = dlsym(unsafe { UnsafeRawBuffer.u64ToPointer(rtldDefault) }, "alPureLlvmPreloadWorker")
        if unsafe { UnsafeRawBuffer.pointerToU64(preFn) } != 0 {
            let nullPtr: Str = unsafe { UnsafeRawBuffer.u64ToPointer(0) }
            if pthread_create(preThread.ptr, nullPtr, preFn, preBuf.ptr) != 0 {
                preThread[0] = 0
            }
        }
    }

    /// Joins the background LLVM preload thread (idempotent: clears `preThread[0] = 0` so double-join never occurs).
    pub static fun finishLlvmPreload(preThread: inout Span<u64>, _ preBuf: Span<u64>) -> u64 {
        if preThread[0] != 0 {
            let _jp: i32 = pthread_join(preThread[0], unsafe { UnsafeRawBuffer.u64ToPointer(0) })
            preThread[0] = 0
        }
        preBuf[0]
    }

    private static fun loadOrUsePreloadedApi(preBufAddr: u64, api: inout Span<u64>) -> Str {
        if preBufAddr != 0 {
            let preBuf: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(UnsafeRawBuffer.u64ToPointer(preBufAddr), 124) }
            if preBuf[0] != 0 && preBuf[1] != 0 {
                for i in 0..115 {
                    api[i] = preBuf[2 +% i]
                }
                return unsafe { UnsafeRawBuffer.u64ToPointer(preBuf[0]) }
            }
        }
        let lib: Str = PureLlvm.openLibLlvm()
        if unsafe { UnsafeRawBuffer.pointerToU64(lib) } == 0 {
            PureFS.printStr("al-pure-par: cannot dlopen libLLVM.dylib\n")
            return lib
        }
        PureLlvm.initTarget(lib, targetCode: 0)
        PureCapiRt.loadApi(lib, &api) ? lib : unsafe { UnsafeRawBuffer.u64ToPointer(0) }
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
        var api = Span<u64>(stack: 120)
        let lib: Str = PurePar.loadOrUsePreloadedApi(preBufAddr: sharedPtrs[7], &api)
        if unsafe { UnsafeRawBuffer.pointerToU64(lib) } == 0 {
            return 20
        }
        let numWorkers: usize = PurePar.chooseCoreCount(limitN: numMisses)
        var tasks = Span<u64>(stack: 144)
        var threads = Span<u64>(stack: 16)
        PurePar.initWorkerTasks(numWorkers: numWorkers, libAddr: unsafe { UnsafeRawBuffer.pointerToU64(lib) }, fileCount: fileCount, numUnits: numUnits, optLevel: optLevel, totalTests: totalTests, sharedPtrs, unitMetaAddr: unsafe { UnsafeRawBuffer.pointerToU64(unitMeta.ptr) }, apiAddr: unsafe { UnsafeRawBuffer.pointerToU64(api.ptr) }, workerFn, &tasks, &threads)
        let t0: Span<u64> = tasks[0..16]
        let _w0: Str = PurePar.shardWorker(t0.ptr)
        let nullPtr: Str = unsafe { UnsafeRawBuffer.u64ToPointer(0) }
        for w in 1..numWorkers {
            if threads[w] != 0 {
                let _pj: i32 = pthread_join(threads[w], nullPtr)
            }
        }
        PurePar.collectUnitResults(numUnits: numUnits, hasCache: hasCache, unitMeta)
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
        if hasCache {
            PurePar.formatManifestHex(manifestH, &mHex)
        }
        let skipLink: bool = anyErr == 0 && hasCache && misses == 0 && PureCache.verifyExeManifest(outExe, mHex)
        let lrc: i32 = anyErr != 0 ? anyErr : (skipLink ? 0 : PureLlvm.linkMachOMultiWithFlags(objPtrs, objCount: numUnits, outExe, linkFlags: linkFlags))
        if hasCache && lrc == 0 && !skipLink {
            let _wm: bool = PureCache.writeExeManifest(outExe, mHex)
        }
        if !hasCache {
            for u in 0..numUnits {
                let _u: i32 = unlink(unsafe { UnsafeRawBuffer.u64ToPointer(objPtrs[u]) })
            }
        }
        lrc
    }

    private static fun resolvePreloadedBuf(_ fileMeta: Span<u32>, misses: usize) -> u64 {
        if misses == 0 || fileMeta.count < 8206 {
            return 0
        }
        let preBufIn: u64 = (fileMeta[8202] as u64) | ((fileMeta[8203] as u64) << 32)
        let preThIn: u64 = (fileMeta[8204] as u64) | ((fileMeta[8205] as u64) << 32)
        if preBufIn == 0 || preThIn == 0 {
            return 0
        }
        var ptSp: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(UnsafeRawBuffer.u64ToPointer(preThIn), 1) }
        let pbSp: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(UnsafeRawBuffer.u64ToPointer(preBufIn), 124) }
        let _jp: u64 = PurePar.finishLlvmPreload(&ptSp, pbSp)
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
        let workerFn: Str = dlsym(unsafe { UnsafeRawBuffer.u64ToPointer(rtldDefault) }, "alPureShardWorker")
        if unsafe { UnsafeRawBuffer.pointerToU64(workerFn) } == 0 {
            return PureLlvm.executeMonolithic(kind: 1, optLevel: optLevel, outExe, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta, totalTests: totalTests)
        }
        var hasCache: bool = unsafe { UnsafeRawBuffer.stringByte(cacheDir, at: 0) } != 0
        if hasCache {
            let _mk: i32 = mkdir(cacheDir, 448)
            if !PureCache.isSafeCacheDirectory(cacheDir) {
                hasCache = false
            }
        }
        var bounds = Span<u32>(stack: 1026)
        let numUnits: usize = PurePar.partitionUnits(binMeta, fileCount: fileCount, perFile: hasCache, &bounds)
        let symCap: usize = fileCount > 256 ? 131_072 : 40_960
        let syms: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(unsafe { UnsafeRawBuffer.u64ToPointer((fileMeta[8196] as u64) | ((fileMeta[8197] as u64) << 32)) }, symCap) }
        var apiH = Span<u64>(stack: 2)
        if hasCache {
            PurePar.hashApiTable(syms, &apiH)
        }
        var sharedPtrs = Span<u64>(stack: 8)
        sharedPtrs[0] = unsafe { UnsafeRawBuffer.pointerToU64(order.ptr) }
        sharedPtrs[1] = unsafe { UnsafeRawBuffer.pointerToU64(srcPool.ptr) }
        sharedPtrs[2] = unsafe { UnsafeRawBuffer.pointerToU64(srcMeta.ptr) }
        sharedPtrs[3] = unsafe { UnsafeRawBuffer.pointerToU64(tokPool.ptr) }
        sharedPtrs[4] = unsafe { UnsafeRawBuffer.pointerToU64(fileMeta.ptr) }
        sharedPtrs[5] = unsafe { UnsafeRawBuffer.pointerToU64(binPool.ptr) }
        sharedPtrs[6] = unsafe { UnsafeRawBuffer.pointerToU64(binMeta.ptr) }
        var pathBuf = Span<u8>(heap: (numUnits +% 1) *% 256)
        var objPtrs = Span<u64>(heap: numUnits +% 1)
        var unitMeta = Span<u64>(heap: (numUnits +% 1) *% 4)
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
        sharedPtrs[7] = PurePar.resolvePreloadedBuf(fileMeta, misses: misses)
        let anyErr: i32 = misses > 0 ? PurePar.compileMissedUnits(numUnits: numUnits, numMisses: misses, optLevel: optLevel, fileCount: fileCount, totalTests: totalTests, hasCache: hasCache, sharedPtrs, &unitMeta, workerFn) : 0
        cacheStats[0] = hits
        cacheStats[1] = numUnits as u32
        PurePar.finalizeAndLink(anyErr: anyErr, hasCache: hasCache, misses: misses, numUnits: numUnits, linkFlags: linkFlags, manifestH, objPtrs, outExe)
    }
}

/// External C-ABI POSIX pthread worker entrypoint exported in the Mach-O symbol table for `dlsym`.
pub fun alPureShardWorker(_ argPtr: Str) -> Str { PurePar.shardWorker(argPtr) }

/// Background pthread entrypoint to overlap `dlopen(libLLVM.dylib)` + `initTarget` + `loadApi` with front-end.
pub fun alPureLlvmPreloadWorker(_ argPtr: Str) -> Str {
    var preBuf: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(argPtr, 124) }
    let lib: Str = PureLlvm.openLibLlvm()
    let libU: u64 = unsafe { UnsafeRawBuffer.pointerToU64(lib) }
    preBuf[0] = libU
    preBuf[1] = 0
    if libU != 0 {
        PureLlvm.initTarget(lib, targetCode: 0)
        var api = Span<u64>(stack: 120)
        if PureCapiRt.loadApi(lib, &api) {
            for i in 0..115 {
                preBuf[2 +% i] = api[i]
            }
            preBuf[1] = 1
        }
    }
    unsafe { UnsafeRawBuffer.u64ToPointer(0) }
}
