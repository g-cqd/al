// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// 100% Pure-`al` Multi-Core Parallel LLVM Shard Codegen & 128-Bit Content-Addressed Object Cache (SH25/SH26).
///
/// Splits a multi-file build into `K` balanced topological shards (up to `min(8, numCores)`),
/// computes a 128-bit content-addressed key per shard over `(optLevel, shardMode, SemaTable,
/// shard binary IR, shard source bytes)` when `--cache <dir>` is enabled, skips LLVM completely
/// on shard cache hits, spawns POSIX pthreads for cache misses, and links via raw `/usr/bin/ld`!
mod bootstrap.driver.al_pure_par

use bootstrap.driver.al_pure_cache
use bootstrap.driver.al_pure_fs
use bootstrap.driver.al_pure_llvm

native fun dlsym(_ handle: Str, _ symbol: Str) -> Str
native fun sysconf(_ name: i32) -> i64
native fun pthread_create(_ threadOut: Str, _ attr: Str, _ startRoutine: Str, _ arg: Str) -> i32
native fun pthread_join(_ thread: u64, _ retvalOut: Str) -> i32
native fun mkdir(_ path: Str, _ mode: i32) -> i32

/// Pure-`al` multi-core parallel shard compiler with 128-bit content-addressed `.o` caching.
pub struct PurePar {
    /// POSIX pthread entry point compiling one contiguous file shard `[fStart..fEnd)` into `outObj`.
    pub static fun shardWorker(_ argPtr: Str) -> Str {
        let lib: Str = unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 0) }) }
        let fileCount: u32 = unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 1) } as u32
        let fStart: u32 = unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 2) } as u32
        let fEnd: u32 = unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 3) } as u32
        let shardMode: u32 = unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 4) } as u32
        let optLevel: u32 = unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 5) } as u32
        let totalTests: u32 = unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 6) } as u32
        let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 7) }) }, 512) }
        let srcPool: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 8) }) }, 8_388_608) }
        let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 9) }) }, 1024) }
        let tokPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 10) }) }, 2_097_152) }
        let fileMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 11) }) }, 4128) }
        let binPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 12) }) }, 4_194_304) }
        let binMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 13) }) }, 1024) }
        let outObj: Str = unsafe { UnsafeRawBuffer.u64ToPointer(unsafe { UnsafeRawBuffer.load<u64>(argPtr, at: 14) }) }
        let ctx: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMContextCreate")) }
        var cfg: Span<u32> = Span<u32>(stack: 8)
        cfg[0] = fileCount
        cfg[1] = fStart
        cfg[2] = fEnd
        cfg[3] = shardMode
        cfg[4] = totalTests
        cfg[5] = 0
        let modVal: u64 = PureLlvm.buildShardModule(
            lib, ctx: ctx, cfg, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta
        )
        var rc: i32 = 21
        if modVal != 0 {
            rc = PureLlvm.emitModToObj(lib, modVal: modVal, optLevel: optLevel, outObj)
            let _dm: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeModule"), modVal) }
        }
        let _dc: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMContextDispose"), ctx) }
        unsafe { UnsafeRawBuffer.store<u64>(argPtr, at: 15, rc as u64) }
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
            let shift: u64 = ((15 -% nib) *% 4) as u64
            let d: u8 = ((v >> shift) & 0xF) as u8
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
            p = PurePar.putHex64(h0, inout pathBuf, at: p +% 4)
            p = PurePar.putHex64(h1, inout pathBuf, at: p)
            pathBuf[p] = 46
            pathBuf[p +% 1] = 111
            pathBuf[p +% 2] = 0
        }
    }

    private static fun writeTempShardPath(_ outExe: Str, shardIdx: usize, pathBuf: inout Span<u8>, at off: usize) {
        let n: usize = PureFS.strLength(outExe)
        var p: usize = off
        for i in 0..n {
            if p +% 8 < pathBuf.count {
                pathBuf[p] = unsafe { UnsafeRawBuffer.stringByte(outExe, at: i as u64) }
                p = p +% 1
            }
        }
        if p +% 6 <= pathBuf.count {
            pathBuf[p] = 46
            pathBuf[p +% 1] = 115
            pathBuf[p +% 2] = (48 +% shardIdx) as u8
            pathBuf[p +% 3] = 46
            pathBuf[p +% 4] = 111
            pathBuf[p +% 5] = 0
        }
    }

    private static fun pack8(_ srcPool: Span<u8>, at off: usize) -> u64 {
        let lo: u64 = (srcPool[off] as u64) | ((srcPool[off +% 1] as u64) << 8) | ((srcPool[off +% 2] as u64) << 16) | ((srcPool[off +% 3] as u64) << 24)
        let hi: u64 = (srcPool[off +% 4] as u64) | ((srcPool[off +% 5] as u64) << 8) | ((srcPool[off +% 6] as u64) << 16) | ((srcPool[off +% 7] as u64) << 24)
        lo | (hi << 32)
    }

    private static fun computeShardHash(
        _ cfg: Span<u32>, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ binPool: Span<u64>, _ binMeta: Span<u32>, _ apiH: Span<u64>, outH: inout Span<u64>
    ) {
        let optLevel: u64 = cfg[0] as u64
        let shardMode: u64 = cfg[1] as u64
        let totalTests: u64 = cfg[2] as u64
        let fileCount: u64 = cfg[3] as u64
        let fStart: usize = cfg[4] as usize
        let fEnd: usize = cfg[5] as usize
        var h0: u64 = PurePar.mixA(apiH[0] ^ 0xA126_0001_5448_BEEF, (optLevel << 32) | (shardMode << 16) | totalTests)
        var h1: u64 = PurePar.mixB(apiH[1] ^ 0xCAFE_BABE_1337_D00D, (fileCount << 32) | ((fStart as u64) << 16) | (fEnd as u64))
        for idx in fStart..fEnd {
            let fi: usize = order[idx] as usize
            let sOff: usize = srcMeta[fi *% 2] as usize
            let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let bO: usize = binMeta[idx *% 2] as usize
            let bW: usize = binMeta[idx *% 2 +% 1] as usize
            h0 = PurePar.mixA(h0, ((sLen as u64) << 32) | (bW as u64))
            h1 = PurePar.mixB(h1, ((bW as u64) << 32) | (sLen as u64))
            for k in 0..bW {
                let w: u64 = binPool[bO +% k]
                h0 = PurePar.mixA(h0, w)
                h1 = PurePar.mixB(h1, w ^ (k as u64))
            }
            var sb: usize = 0
            for sb +% 8 <= sLen limit 262_144 {
                let w: u64 = PurePar.pack8(srcPool, at: sOff +% sb)
                h0 = PurePar.mixA(h0, w)
                h1 = PurePar.mixB(h1, w)
                sb = sb +% 8
            }
            for sb < sLen limit 8 {
                let b: u64 = srcPool[sOff +% sb] as u64
                h0 = PurePar.mixA(h0, b)
                h1 = PurePar.mixB(h1, b)
                sb = sb +% 1
            }
        }
        outH[0] = h0
        outH[1] = h1
    }

    private static fun hashApiTable(_ syms: Span<u64>, outH: inout Span<u64>) {
        var h0: u64 = 0x517C_C1B7_2722_0A95
        var h1: u64 = 0x2545_F491_4F6C_DD1D
        let lim: usize = syms.count
        for i in 0..lim {
            let v: u64 = syms[i]
            if v != 0 {
                h0 = PurePar.mixA(h0, v ^ (i as u64))
                h1 = PurePar.mixB(h1, v +% (i as u64))
            }
        }
        outH[0] = h0
        outH[1] = h1
    }

    private static fun chooseShardCount(fileCount: usize) -> usize {
        let scOnln: i32 = Target.os == .linux ? 84 : 58
        let coresRaw: i64 = sysconf(scOnln)
        var k: usize = coresRaw > 1 && coresRaw < 16 ? (coresRaw as usize) : 4
        if k > 8 {
            k = 8
        }
        if k > fileCount {
            k = fileCount
        }
        k < 2 ? 1 : k
    }

    private static fun partitionByWeight(_ binMeta: Span<u32>, fileCount: usize, numShards: usize, bounds: inout Span<u32>) {
        var totalW: u64 = 0
        for i in 0..fileCount {
            totalW = totalW +% (binMeta[i *% 2 +% 1] as u64)
        }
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
        for r in s..=numShards {
            bounds[r] = fileCount as u32
        }
    }

    private static fun fillTask(
        tasks: inout Span<u64>, base: usize, libAddr: u64, fileCount: usize, fStart: u32, fEnd: u32,
        shardMode: u32, optLevel: u32, totalTests: u32, _ sharedPtrs: Span<u64>, objPathAddr: u64
    ) {
        tasks[base] = libAddr
        tasks[base +% 1] = fileCount as u64
        tasks[base +% 2] = fStart as u64
        tasks[base +% 3] = fEnd as u64
        tasks[base +% 4] = shardMode as u64
        tasks[base +% 5] = optLevel as u64
        tasks[base +% 6] = totalTests as u64
        for j in 0..7 {
            tasks[base +% 7 +% j] = sharedPtrs[j]
        }
        tasks[base +% 14] = objPathAddr
        tasks[base +% 15] = 99
    }

    private static fun dispatchMisses(
        numShards: usize, _ shardState: Span<u8>, _ workerFn: Str, tasks: inout Span<u64>, threads: inout Span<u64>
    ) -> i32 {
        let nullPtr: Str = unsafe { UnsafeRawBuffer.u64ToPointer(0) }
        var firstMiss: usize = 999
        for s in 0..numShards {
            if shardState[s] != 0 {
                continue
            }
            if firstMiss == 999 {
                firstMiss = s
                continue
            }
            let tSlice: Span<u64> = tasks[(s *% 16)..(s *% 16 +% 16)]
            let thSlice: Span<u64> = threads[s..(s +% 1)]
            let _pc: i32 = pthread_create(thSlice.ptr, nullPtr, workerFn, tSlice.ptr)
        }
        if firstMiss != 999 {
            let t0: Span<u64> = tasks[(firstMiss *% 16)..(firstMiss *% 16 +% 16)]
            let _w0: Str = PurePar.shardWorker(t0.ptr)
        }
        var anyErr: i32 = 0
        for s in 0..numShards {
            if shardState[s] != 0 {
                continue
            }
            if s != firstMiss {
                let _pj: i32 = pthread_join(threads[s], nullPtr)
            }
            let rc: i32 = tasks[s *% 16 +% 15] as i32
            if anyErr == 0 && rc != 0 {
                anyErr = rc
            }
        }
        anyErr
    }

    private static fun compileMissingShards(
        numShards: usize, optLevel: u32, fileCount: usize, totalTests: u32,
        _ bounds: Span<u32>, _ shardState: Span<u8>, _ sharedPtrs: Span<u64>, _ objPtrs: Span<u64>, _ workerFn: Str
    ) -> i32 {
        let lib: Str = PureLlvm.openLibLlvm()
        if unsafe { UnsafeRawBuffer.pointerToU64(lib) } == 0 {
            PureFS.printStr("al-pure-par: cannot dlopen libLLVM.dylib\n")
            return 20
        }
        PureLlvm.initTarget(lib, targetCode: 0)
        var tasks: Span<u64> = Span<u64>(stack: 144)
        var threads: Span<u64> = Span<u64>(stack: 16)
        for s in 0..numShards {
            if shardState[s] == 0 {
                PurePar.fillTask(inout tasks, base: s *% 16, libAddr: unsafe { UnsafeRawBuffer.pointerToU64(lib) }, fileCount: fileCount, fStart: bounds[s], fEnd: bounds[s +% 1], shardMode: s == 0 ? 1 : 2, optLevel: optLevel, totalTests: totalTests, sharedPtrs, objPathAddr: objPtrs[s])
            }
        }
        PurePar.dispatchMisses(numShards: numShards, shardState, workerFn, inout tasks, inout threads)
    }

    private static fun prepareShardPaths(
        numShards: usize, hasCache: bool, _ outExe: Str, _ cacheDir: Str, _ bounds: Span<u32>,
        _ sharedPtrs: Span<u64>, hcfg: inout Span<u32>, _ apiH: Span<u64>,
        pathBuf: inout Span<u8>, objPtrs: inout Span<u64>, shardState: inout Span<u8>
    ) -> u32 {
        let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(UnsafeRawBuffer.u64ToPointer(sharedPtrs[0]), 512) }
        let srcPool: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(UnsafeRawBuffer.u64ToPointer(sharedPtrs[1]), 8_388_608) }
        let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(UnsafeRawBuffer.u64ToPointer(sharedPtrs[2]), 1024) }
        let binPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(UnsafeRawBuffer.u64ToPointer(sharedPtrs[5]), 4_194_304) }
        let binMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(UnsafeRawBuffer.u64ToPointer(sharedPtrs[6]), 1024) }
        var shH: Span<u64> = Span<u64>(stack: 2)
        var hits: u32 = 0
        for s in 0..numShards {
            let pOff: usize = s *% 512
            if hasCache {
                hcfg[1] = s == 0 ? 1 : 2
                hcfg[4] = bounds[s]
                hcfg[5] = bounds[s +% 1]
                PurePar.computeShardHash(hcfg, order, srcPool, srcMeta, binPool, binMeta, apiH, inout shH)
                PurePar.writeCachedPath(cacheDir, h0: shH[0], h1: shH[1], inout pathBuf, at: pOff)
            } else {
                PurePar.writeTempShardPath(outExe, shardIdx: s, inout pathBuf, at: pOff)
            }
            let objSlice: Span<u8> = pathBuf[pOff..(pOff +% 512)]
            objPtrs[s] = unsafe { UnsafeRawBuffer.pointerToU64(objSlice.ptr) }
            shardState[s] = (hasCache && PureCache.verifyCachedObject(objSlice.ptr)) ? 1 : 0
            if shardState[s] != 0 {
                hits = hits +% 1
            }
        }
        hits
    }

    private static fun compileAndStampShards(
        numShards: usize, optLevel: u32, fileCount: usize, totalTests: u32, hasCache: bool,
        _ bounds: Span<u32>, _ shardState: Span<u8>, _ sharedPtrs: Span<u64>, _ objPtrs: Span<u64>, _ workerFn: Str
    ) -> i32 {
        for s in 0..numShards {
            if shardState[s] == 0 {
                let _ul: i32 = unlink(unsafe { UnsafeRawBuffer.u64ToPointer(objPtrs[s]) })
            }
        }
        let err: i32 = PurePar.compileMissingShards(numShards: numShards, optLevel: optLevel, fileCount: fileCount, totalTests: totalTests, bounds, shardState, sharedPtrs, objPtrs, workerFn)
        if err == 0 && hasCache {
            for s in 0..numShards {
                if shardState[s] == 0 {
                    let _ws: bool = PureCache.writeObjectSidecar(unsafe { UnsafeRawBuffer.u64ToPointer(objPtrs[s]) })
                }
            }
        }
        err
    }

    /// Compiles `fileCount` modules across `K` parallel Apple Silicon cores with SHA-256 verified `.o` cache.
    /// Writes `[cacheHits, numShards]` into `cacheStats[0..2]`.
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
        let numShards: usize = PurePar.chooseShardCount(fileCount: fileCount)
        var bounds: Span<u32> = Span<u32>(stack: 16)
        PurePar.partitionByWeight(binMeta, fileCount: fileCount, numShards: numShards, inout bounds)
        let syms: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(unsafe { UnsafeRawBuffer.u64ToPointer((fileMeta[4100] as u64) | ((fileMeta[4101] as u64) << 32)) }, 40_960) }
        var apiH: Span<u64> = Span<u64>(stack: 2)
        var hcfg: Span<u32> = Span<u32>(stack: 8)
        if hasCache {
            PurePar.hashApiTable(syms, inout apiH)
        }
        var sharedPtrs: Span<u64> = Span<u64>(stack: 8)
        sharedPtrs[0] = unsafe { UnsafeRawBuffer.pointerToU64(order.ptr) }
        sharedPtrs[1] = unsafe { UnsafeRawBuffer.pointerToU64(srcPool.ptr) }
        sharedPtrs[2] = unsafe { UnsafeRawBuffer.pointerToU64(srcMeta.ptr) }
        sharedPtrs[3] = unsafe { UnsafeRawBuffer.pointerToU64(tokPool.ptr) }
        sharedPtrs[4] = unsafe { UnsafeRawBuffer.pointerToU64(fileMeta.ptr) }
        sharedPtrs[5] = unsafe { UnsafeRawBuffer.pointerToU64(binPool.ptr) }
        sharedPtrs[6] = unsafe { UnsafeRawBuffer.pointerToU64(binMeta.ptr) }
        var pathBuf: Span<u8> = Span<u8>(stack: 4096)
        var objPtrs: Span<u64> = Span<u64>(stack: 16)
        var shardState: Span<u8> = Span<u8>(stack: 16)
        hcfg[0] = optLevel
        hcfg[2] = totalTests
        hcfg[3] = fileCount as u32
        let hits: u32 = PurePar.prepareShardPaths(numShards: numShards, hasCache: hasCache, outExe, cacheDir, bounds, sharedPtrs, inout hcfg, apiH, inout pathBuf, inout objPtrs, inout shardState)
        let anyErr: i32 = (hits as usize) < numShards
        ? PurePar.compileAndStampShards(numShards: numShards, optLevel: optLevel, fileCount: fileCount, totalTests: totalTests, hasCache: hasCache, bounds, shardState, sharedPtrs, objPtrs, workerFn)
        : 0
        cacheStats[0] = hits
        cacheStats[1] = numShards as u32
        let lrc: i32 = anyErr == 0 ? PureLlvm.linkMachOMulti(objPtrs, objCount: numShards, outExe) : anyErr
        if !hasCache {
            for s in 0..numShards {
                let _u: i32 = unlink(unsafe { UnsafeRawBuffer.u64ToPointer(objPtrs[s]) })
            }
        }
        lrc
    }
}

/// External C-ABI POSIX pthread worker entrypoint exported in the Mach-O symbol table for `dlsym`.
pub fun alPureShardWorker(_ argPtr: Str) -> Str { PurePar.shardWorker(argPtr) }
