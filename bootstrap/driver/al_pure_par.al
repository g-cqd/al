/// 100% Pure-`al` Multi-Core Parallel LLVM Shard Codegen Engine (`pthread_create` + `ld_prime`) (SH25).
///
/// Splits a multi-file build into `K` contiguous topological shards (up to `min(8, numCores)`),
/// spawns `K` POSIX pthreads in pure `al` — each running an independent `LLVMContext`, zero-text
/// `PureCapiRt` + `PureCapiOps`, `LLVMVerifyModule`, New Pass Manager, and AArch64 `.o` emission —
/// then joins all threads and links all `K` `.o` objects in a single raw `/usr/bin/ld` invocation!
mod bootstrap.driver.al_pure_par

use bootstrap.driver.al_pure_fs
use bootstrap.driver.al_pure_llvm

native fun dlsym(_ handle: Str, _ symbol: Str) -> Str
native fun sysconf(_ name: i32) -> i64
native fun pthread_create(_ threadOut: Str, _ attr: Str, _ startRoutine: Str, _ arg: Str) -> i32
native fun pthread_join(_ thread: u64, _ retvalOut: Str) -> i32
native fun unlink(_ path: Str) -> i32

/// Pure-`al` multi-core parallel shard compiler for `al_pure build`.
pub struct PurePar {
    /// POSIX pthread entry point compiling one contiguous file shard `[fStart..fEnd)` into `outObj`.
    /// Task descriptor layout (`16 x u64`):
    /// `[0]=lib, [1]=fileCount, [2]=fStart, [3]=fEnd, [4]=shardMode, [5]=optLevel, [6]=totalTests,
    ///  [7]=orderPtr, [8]=srcPoolPtr, [9]=srcMetaPtr, [10]=tokPoolPtr, [11]=fileMetaPtr,
    ///  [12]=binPoolPtr, [13]=binMetaPtr, [14]=outObjPtr, [15]=rcOut`
    pub fun shardWorker(_ argPtr: Str) -> Str {
        let lib: Str = RawBuf.u64ToPointer(RawBuf.load_u64(argPtr, at: 0))
        let fileCount: u32 = RawBuf.load_u64(argPtr, at: 1) as u32
        let fStart: u32 = RawBuf.load_u64(argPtr, at: 2) as u32
        let fEnd: u32 = RawBuf.load_u64(argPtr, at: 3) as u32
        let shardMode: u32 = RawBuf.load_u64(argPtr, at: 4) as u32
        let optLevel: u32 = RawBuf.load_u64(argPtr, at: 5) as u32
        let totalTests: u32 = RawBuf.load_u64(argPtr, at: 6) as u32
        let order: Span<u32> = RawBuf.makeSpanU32(RawBuf.u64ToPointer(RawBuf.load_u64(argPtr, at: 7)), 128)
        let srcPool: Span<u8> = RawBuf.makeSpan(RawBuf.u64ToPointer(RawBuf.load_u64(argPtr, at: 8)), 2_097_152)
        let srcMeta: Span<u32> = RawBuf.makeSpanU32(RawBuf.u64ToPointer(RawBuf.load_u64(argPtr, at: 9)), 256)
        let tokPool: Span<u64> = RawBuf.makeSpanU64(RawBuf.u64ToPointer(RawBuf.load_u64(argPtr, at: 10)), 327_680)
        let fileMeta: Span<u32> = RawBuf.makeSpanU32(RawBuf.u64ToPointer(RawBuf.load_u64(argPtr, at: 11)), 1024)
        let binPool: Span<u64> = RawBuf.makeSpanU64(RawBuf.u64ToPointer(RawBuf.load_u64(argPtr, at: 12)), 524_288)
        let binMeta: Span<u32> = RawBuf.makeSpanU32(RawBuf.u64ToPointer(RawBuf.load_u64(argPtr, at: 13)), 256)
        let outObj: Str = RawBuf.u64ToPointer(RawBuf.load_u64(argPtr, at: 14))
        let ctx: u64 = RawBuf.call0(dlsym(lib, "LLVMContextCreate"))
        var cfg: Span<u32> = StackBuf.alloc_u32(8)
        cfg[0] = fileCount; cfg[1] = fStart; cfg[2] = fEnd; cfg[3] = shardMode; cfg[4] = totalTests; cfg[5] = 0
        let modVal: u64 = PureLlvm.buildShardModule(
            lib, ctx: ctx, cfg, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta
        )
        var rc: i32 = 21
        if modVal != 0 {
            rc = PureLlvm.emitModToObj(lib, modVal: modVal, optLevel: optLevel, outObj)
            let _dm: u64 = RawBuf.call1(dlsym(lib, "LLVMDisposeModule"), modVal)
        }
        let _dc: u64 = RawBuf.call1(dlsym(lib, "LLVMContextDispose"), ctx)
        RawBuf.store_u64(argPtr, at: 15, rc as u64)
        RawBuf.u64ToPointer(0)
    }

    private fun writeShardPath(_ outExe: Str, shardIdx: usize, mut pathBuf: Span<u8>, at off: usize) {
        let n: usize = PureFS.strLength(outExe)
        var p: usize = off
        for i in 0..n { if p +% 8 < pathBuf.count { pathBuf[p] = RawBuf.str_byte(outExe, at: i as u64); p = p +% 1 } }
        if p +% 6 <= pathBuf.count {
            pathBuf[p] = 46; pathBuf[p +% 1] = 115; pathBuf[p +% 2] = (48 +% shardIdx) as u8
            pathBuf[p +% 3] = 46; pathBuf[p +% 4] = 111; pathBuf[p +% 5] = 0
        }
    }

    private fun chooseShardCount(fileCount: usize) -> usize {
        let coresRaw: i64 = sysconf(58)
        var k: usize = coresRaw > 1 && coresRaw < 16 ? (coresRaw as usize) : 4
        if k > 8 { k = 8 }
        if k > fileCount { k = fileCount }
        k < 2 ? 1 : k
    }

    /// Computes balanced shard boundaries `[fStart..fEnd)` by binary-IR word weight (not naive file count!).
    private fun partitionByWeight(_ binMeta: Span<u32>, fileCount: usize, numShards: usize, mut bounds: Span<u32>) {
        var totalW: u64 = 0
        for i in 0..fileCount { totalW = totalW +% (binMeta[i *% 2 +% 1] as u64) }
        bounds[0] = 0
        var acc: u64 = 0; var s: usize = 1
        for i in 0..fileCount {
            acc = acc +% (binMeta[i *% 2 +% 1] as u64)
            let target: u64 = (totalW *% (s as u64)) / (numShards as u64)
            if s < numShards && (acc >= target || fileCount -% (i +% 1) <= numShards -% s) {
                bounds[s] = (i +% 1) as u32
                s = s +% 1
            }
        }
        for r in s..=numShards { bounds[r] = fileCount as u32 }
    }

    private fun fillTask(
        mut tasks: Span<u64>, base: usize, libAddr: u64, fileCount: usize, fStart: u32, fEnd: u32,
        shardMode: u32, optLevel: u32, totalTests: u32, _ sharedPtrs: Span<u64>, objPathAddr: u64
    ) {
        tasks[base] = libAddr; tasks[base +% 1] = fileCount as u64; tasks[base +% 2] = fStart as u64
        tasks[base +% 3] = fEnd as u64; tasks[base +% 4] = shardMode as u64; tasks[base +% 5] = optLevel as u64
        tasks[base +% 6] = totalTests as u64
        for j in 0..7 { tasks[base +% 7 +% j] = sharedPtrs[j] }
        tasks[base +% 14] = objPathAddr; tasks[base +% 15] = 99
    }

    /// Compiles `fileCount` modules across `K` parallel Apple Silicon cores and links via raw `/usr/bin/ld`.
    pub fun buildParallel(
        optLevel: u32, _ outExe: Str, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>,
        _ binPool: Span<u64>, _ binMeta: Span<u32>, totalTests: u32
    ) -> i32 {
        let lib: Str = PureLlvm.openLibLlvm()
        if RawBuf.pointerToU64(lib) == 0 { PureFS.printStr("al-pure-par: cannot dlopen libLLVM.dylib\n"); return 20 }
        PureLlvm.initAArch64(lib)
        let workerFn: Str = dlsym(RawBuf.u64ToPointer(0xFFFF_FFFF_FFFF_FFFE), "alPureShardWorker")
        if RawBuf.pointerToU64(workerFn) == 0 {
            return PureLlvm.executeMonolithic(kind: 1, optLevel: optLevel, outExe, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta, totalTests: totalTests)
        }
        let numShards: usize = PurePar.chooseShardCount(fileCount: fileCount)
        var bounds: Span<u32> = StackBuf.alloc_u32(16)
        PurePar.partitionByWeight(binMeta, fileCount: fileCount, numShards: numShards, mut bounds)
        var sharedPtrs: Span<u64> = StackBuf.alloc_u64(8)
        sharedPtrs[0] = RawBuf.pointerToU64(order.ptr); sharedPtrs[1] = RawBuf.pointerToU64(srcPool.ptr)
        sharedPtrs[2] = RawBuf.pointerToU64(srcMeta.ptr); sharedPtrs[3] = RawBuf.pointerToU64(tokPool.ptr)
        sharedPtrs[4] = RawBuf.pointerToU64(fileMeta.ptr); sharedPtrs[5] = RawBuf.pointerToU64(binPool.ptr)
        sharedPtrs[6] = RawBuf.pointerToU64(binMeta.ptr)
        var tasks: Span<u64> = StackBuf.alloc_u64(144); var threads: Span<u64> = StackBuf.alloc_u64(16)
        var pathBuf: Span<u8> = StackBuf.alloc(4096); var objPtrs: Span<u64> = StackBuf.alloc_u64(16)
        let nullPtr: Str = RawBuf.u64ToPointer(0)
        for s in 0..numShards {
            let pOff: usize = s *% 512
            PurePar.writeShardPath(outExe, shardIdx: s, mut pathBuf, at: pOff)
            let objSlice: Span<u8> = pathBuf[pOff..(pOff +% 512)]
            objPtrs[s] = RawBuf.pointerToU64(objSlice.ptr)
            PurePar.fillTask(mut tasks, base: s *% 16, libAddr: RawBuf.pointerToU64(lib), fileCount: fileCount, fStart: bounds[s], fEnd: bounds[s +% 1], shardMode: s == 0 ? 1 : 2, optLevel: optLevel, totalTests: totalTests, sharedPtrs, objPathAddr: objPtrs[s])
            let tSlice: Span<u64> = tasks[(s *% 16)..(s *% 16 +% 16)]
            let thSlice: Span<u64> = threads[s..(s +% 1)]
            if s > 0 { let _pc: i32 = pthread_create(thSlice.ptr, nullPtr, workerFn, tSlice.ptr) }
        }
        let _w0: Str = PurePar.shardWorker(tasks.ptr)
        var anyErr: i32 = tasks[15] as i32
        for s in 1..numShards {
            let _pj: i32 = pthread_join(threads[s], nullPtr)
            let srcRc: i32 = tasks[s *% 16 +% 15] as i32
            if anyErr == 0 && srcRc != 0 { anyErr = srcRc }
        }
        let lrc: i32 = anyErr == 0 ? PureLlvm.linkMachOMulti(objPtrs, objCount: numShards, outExe) : anyErr
        for s in 0..numShards { let _u: i32 = unlink(RawBuf.u64ToPointer(objPtrs[s])) }
        lrc
    }
}

/// External C-ABI POSIX pthread worker entrypoint exported in the Mach-O symbol table for `dlsym`.
pub fun alPureShardWorker(_ argPtr: Str) -> Str { PurePar.shardWorker(argPtr) }
