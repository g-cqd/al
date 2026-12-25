/// `al.std.compiler.tpde_jit` — `TpdeJitArena` executable buffer planner for `al test` / `-e` / `repl`
/// (`proven mod`, `no_alloc`, `no_recursion`, closes `IS-C6` / `P2-SPD-10`).
///
/// Manages:
/// 1. Strict **`W^X` RW/RX seal state machine** (`stateWritable -> stateSealed -> stateRetired`) with
///    mandatory icache-invalidation tracking before spawning test threads and `MAP_JIT` `EACCES` fallback.
/// 2. **ARM64 GOT/veneer stub table** (`LDR x16, #8; BR x16; .quad targetAddr`, 16 B/entry) so far
///    `dlsym` / `dyld_shared_cache` targets outside ARM64's `±128 MiB` `BL` range are always reachable.
/// 3. **In-process runtime & leak-tracker symbol table** (`__al_alloc`, `__al_free`, `__al_bench_alloc_stat`,
///    `_al_err_flag`, `__al_panic`, `malloc`, `free`, `memcpy`, `memset`) for `--check-leaks` & TLS parity.
///
/// ```al
/// var arena = Span<u64>(stack: 16)
/// TpdeJitArena.init(&arena, baseAddr: 0x1_0000_0000, capacityBytes: 65_536, mapJitAllowed: true)
/// TpdeJitArena.isWritable(arena) && !TpdeJitArena.needsFallback(arena)
/// ```
proven mod al.std.compiler.tpde_jit

/// `TpdeJitArena` executable buffer planner, ARM64 GOT/veneer emitter & runtime symbol table (`IS-C6`).
pub struct TpdeJitArena: Sendable {
    // Arena header (`arena: Span<u64>`, 16 slots):
    // [0] state (0=uninit, 1=writable, 2=sealed-RX, 3=fallback, 4=retired)
    // [1] baseAddr | [2] capacityBytes | [3] codeCursor | [4] veneerBase | [5] veneerCount | [6] maxVeneers
    // [7] icacheFlushed (0/1) | [8] fallbackReason | [9] activeWorkers | [10] sealGen | [11] runtimeSymCount

    /// Minimum `Span<u64>` slot count required for an arena header (`16`).
    pub static fun headerSlots() -> usize spec { effects no_alloc, no_recursion; ensures result == 16 } { 16 }
    /// Arena state codes: `0=uninit`, `1=writable (RW)`, `2=sealed (RX)`, `3=fallback`, `4=retired`.
    pub static fun stateUninit() -> u64 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    pub static fun stateWritable() -> u64 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static fun stateSealed() -> u64 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static fun stateFallback() -> u64 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
    pub static fun stateRetired() -> u64 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }

    /// Fallback reason codes: `0=none`, `1=MAP_JIT EACCES`, `2=out-of-space`.
    pub static fun fallbackNone() -> u64 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    pub static fun fallbackMapJitEacces() -> u64 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static fun fallbackOutOfSpace() -> u64 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }

    /// Built-in runtime & leak-tracker symbol IDs (`1..9`, `0` = unknown).
    pub static fun symUnknown() -> u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    pub static fun symAlAlloc() -> u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static fun symAlFree() -> u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static fun symBenchAllocStat() -> u32 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
    pub static fun symErrFlagTls() -> u32 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static fun symAlPanic() -> u32 spec { effects no_alloc, no_recursion; ensures result == 5 } { 5 }
    pub static fun symLibcMalloc() -> u32 spec { effects no_alloc, no_recursion; ensures result == 6 } { 6 }
    pub static fun symLibcFree() -> u32 spec { effects no_alloc, no_recursion; ensures result == 7 } { 7 }
    pub static fun symLibcMemcpy() -> u32 spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }
    pub static fun symLibcMemset() -> u32 spec { effects no_alloc, no_recursion; ensures result == 9 } { 9 }

    /// ARM64 GOT/veneer encoding constants (`16 B`: `LDR x16, #8`, `BR x16`, `.quad addr`; `BL #0`).
    pub static fun veneerStrideBytes() -> usize spec { effects no_alloc, no_recursion; ensures result == 16 } { 16 }
    pub static fun insnLdrX16PcPlus8() -> u32 spec { effects no_alloc, no_recursion; ensures result == 0x5800_0050 } { 0x5800_0050 }
    pub static fun insnBrX16() -> u32 spec { effects no_alloc, no_recursion; ensures result == 0xD61F_0200 } { 0xD61F_0200 }
    pub static fun insnBlBase() -> u32 spec { effects no_alloc, no_recursion; ensures result == 0x9400_0000 } { 0x9400_0000 }

    /// Initializes `arena`. If `mapJitAllowed == false` (`MAP_JIT` `EACCES` under Hardened Runtime),
    /// enters `stateFallback` cleanly so the driver falls back to `TpdeObjWriter` / LLVM.
    pub static fun init(arena: inout Span<u64>, baseAddr: u64, capacityBytes: usize, mapJitAllowed: bool)
    spec { effects no_alloc, no_recursion; requires arena.count >= 16 } {
        for i in 0..16 { arena[i] = 0 }
        if !mapJitAllowed {
            arena[0] = TpdeJitArena.stateFallback()
            arena[8] = TpdeJitArena.fallbackMapJitEacces()
            return
        }
        let rawVeneerBytes: usize = capacityBytes >> 2
        let cappedVeneerBytes: usize = rawVeneerBytes > 4096 ? 4096 : rawVeneerBytes
        let veneerBytes: usize = cappedVeneerBytes & (~(15 as usize))
        let veneerBase: usize = (capacityBytes -% veneerBytes) & (~(15 as usize))
        let maxVeneers: usize = veneerBytes >> 4
        if capacityBytes < 64 || veneerBase < 32 || maxVeneers == 0 {
            arena[0] = TpdeJitArena.stateFallback()
            arena[8] = TpdeJitArena.fallbackOutOfSpace()
            return
        }
        arena[0] = TpdeJitArena.stateWritable()
        arena[1] = baseAddr
        arena[2] = capacityBytes as u64
        arena[4] = veneerBase as u64
        arena[6] = maxVeneers as u64
    }

    /// Records an OS `MAP_JIT` `EACCES` refusal at any point, forcing seamless AOT/LLVM fallback.
    pub static fun markMapJitEacces(arena: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires arena.count >= 16 } {
        arena[0] = TpdeJitArena.stateFallback()
        arena[7] = 0
        arena[8] = TpdeJitArena.fallbackMapJitEacces()
    }

    /// Returns `true` iff RW writable (with zero executing worker threads).
    pub static fun isWritable(_ arena: Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires arena.count >= 16 } {
        arena[0] == TpdeJitArena.stateWritable() && arena[9] == 0
    }

    /// Returns `true` iff RX sealed AND `sys_icache_invalidate` has completed.
    pub static fun isExecutable(_ arena: Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires arena.count >= 16 } {
        arena[0] == TpdeJitArena.stateSealed() && arena[7] == 1
    }

    /// Returns `true` iff the arena entered `MAP_JIT` / capacity fallback mode.
    pub static fun needsFallback(_ arena: Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires arena.count >= 16 } {
        arena[0] == TpdeJitArena.stateFallback()
    }

    /// Transitions `stateWritable -> stateSealed` (`W^X` barrier) and records icache flush status.
    pub static fun sealExecutable(arena: inout Span<u64>, icacheFlushed: bool) -> bool
    spec { effects no_alloc, no_recursion; requires arena.count >= 16 } {
        if arena[0] != TpdeJitArena.stateWritable() || arena[9] != 0 { return false }
        arena[0] = TpdeJitArena.stateSealed()
        arena[7] = icacheFlushed ? 1 : 0
        arena[10] = arena[10] +% 1
        true
    }

    /// Marks `sys_icache_invalidate` completed on an already-sealed RX arena.
    pub static fun markIcacheFlushed(arena: inout Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires arena.count >= 16 } {
        if arena[0] != TpdeJitArena.stateSealed() { return false }
        arena[7] = 1
        true
    }

    /// Re-opens a sealed RX arena back to RW writable ONLY if zero test worker threads are executing.
    pub static fun unsealForWrite(arena: inout Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires arena.count >= 16 } {
        if arena[0] != TpdeJitArena.stateSealed() || arena[9] != 0 { return false }
        arena[0] = TpdeJitArena.stateWritable()
        arena[7] = 0
        true
    }

    /// Acquires an execution lease for a test worker thread (fails unless RX-sealed & icache-flushed).
    pub static fun enterWorker(arena: inout Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires arena.count >= 16 } {
        if !TpdeJitArena.isExecutable(arena) { return false }
        arena[9] = arena[9] +% 1
        true
    }

    /// Releases a test worker thread execution lease.
    pub static fun leaveWorker(arena: inout Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires arena.count >= 16 } {
        if arena[9] == 0 { return false }
        arena[9] = arena[9] -% 1
        true
    }

    /// Retires the arena (fails if any worker thread is still active).
    pub static fun retire(arena: inout Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires arena.count >= 16 } {
        if arena[9] != 0 { return false }
        arena[0] = TpdeJitArena.stateRetired()
        arena[7] = 0
        true
    }

    private static fun putU32LE(buf: inout Span<u8>, at off: usize, _ v: u32)
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 4 <= buf.count } {
        buf[off] = (v & 0xFF) as u8
        buf[off +% 1] = ((v >> 8) & 0xFF) as u8
        buf[off +% 2] = ((v >> 16) & 0xFF) as u8
        buf[off +% 3] = ((v >> 24) & 0xFF) as u8
    }

    private static fun putU64LE(buf: inout Span<u8>, at off: usize, _ v: u64)
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 8 <= buf.count } {
        TpdeJitArena.putU32LE(&buf, at: off, (v & 0xFFFF_FFFF) as u32)
        TpdeJitArena.putU32LE(&buf, at: off +% 4, ((v >> 32) & 0xFFFF_FFFF) as u32)
    }

    /// Appends 32-bit ARM64 machine-code words into `buf` while RW writable; returns start offset or `0xFFFF_FFFF`.
    pub static fun appendCodeWords(arena: inout Span<u64>, buf: inout Span<u8>, _ words: Span<u32>, wordCount: usize) -> usize
    spec { effects no_alloc, no_recursion; requires arena.count >= 16 && wordCount <= words.count && wordCount <= 65_536 } {
        if !TpdeJitArena.isWritable(arena) { return 0xFFFF_FFFF }
        let startOff = arena[3] as usize
        let byteLen: usize = wordCount *% 4
        let veneerBase = arena[4] as usize
        if startOff > 1_000_000_000 || startOff +% byteLen > veneerBase || startOff +% byteLen > buf.count {
            return 0xFFFF_FFFF
        }
        for i in 0..wordCount {
            TpdeJitArena.putU32LE(&buf, at: startOff +% (i *% 4), words[i])
        }
        arena[3] = (startOff +% byteLen) as u64
        startOff
    }

    /// Returns `true` iff `targetAddr` is within ARM64's signed 26-bit `BL` range (`±128 MiB`) from `callSiteAddr`.
    pub static fun isDirectBlInRange(callSiteAddr: u64, targetAddr: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        if ((callSiteAddr | targetAddr) & 3) != 0 { return false }
        let diff: i64 = (targetAddr as i64) -% (callSiteAddr as i64)
        diff >= -134_217_728 && diff <= 134_217_724
    }

    /// Encodes ARM64 `BL #imm26` from `callSiteOff` to `targetOff` (returns `0` if out-of-range or misaligned).
    pub static fun encodeBl(callSiteOff: usize, targetOff: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if ((callSiteOff | targetOff) & 3) != 0 { return 0 }
        let byteDiff: i64 = (targetOff as i64) -% (callSiteOff as i64)
        if byteDiff < -134_217_728 || byteDiff > 134_217_724 { return 0 }
        TpdeJitArena.insnBlBase() | (((byteDiff >> 2) as u32) & 0x03FF_FFFF)
    }

    /// Emits a 16-byte ARM64 GOT/veneer stub (`LDR x16, #8; BR x16; .quad targetAddr`) into the veneer region.
    pub static fun emitArm64Veneer(arena: inout Span<u64>, buf: inout Span<u8>, targetAddr: u64) -> usize
    spec { effects no_alloc, no_recursion; requires arena.count >= 16 } {
        if !TpdeJitArena.isWritable(arena) || targetAddr == 0 { return 0xFFFF_FFFF }
        let idx = arena[5] as usize
        let maxV = arena[6] as usize
        let base = arena[4] as usize
        if idx >= maxV || base > 1_000_000_000 { return 0xFFFF_FFFF }
        let stubOff: usize = base +% (idx *% 16)
        if stubOff > 1_000_000_000 || stubOff +% 16 > buf.count { return 0xFFFF_FFFF }
        TpdeJitArena.putU32LE(&buf, at: stubOff, TpdeJitArena.insnLdrX16PcPlus8())
        TpdeJitArena.putU32LE(&buf, at: stubOff +% 4, TpdeJitArena.insnBrX16())
        TpdeJitArena.putU64LE(&buf, at: stubOff +% 8, targetAddr)
        arena[5] = (idx +% 1) as u64
        stubOff
    }

    /// Patches an ARM64 `BL` at `callSiteOff` to `targetAddr`: direct `BL` if within `±128 MiB`,
    /// else allocates a 16-byte ARM64 GOT/veneer stub (`LDR x16, #8; BR x16; .quad targetAddr`) and branches to it.
    pub static fun patchExternalCall(arena: inout Span<u64>, buf: inout Span<u8>, callSiteOff: usize, targetAddr: u64) -> bool
    spec { effects no_alloc, no_recursion; requires arena.count >= 16 } {
        if !TpdeJitArena.isWritable(arena) || targetAddr == 0 { return false }
        if callSiteOff > 1_000_000_000 || callSiteOff +% 4 > buf.count || (callSiteOff & 3) != 0 { return false }
        let callAddr: u64 = arena[1] +% (callSiteOff as u64)
        if TpdeJitArena.isDirectBlInRange(callSiteAddr: callAddr, targetAddr: targetAddr) {
            let wordDiff: i64 = ((targetAddr as i64) -% (callAddr as i64)) >> 2
            TpdeJitArena.putU32LE(&buf, at: callSiteOff, TpdeJitArena.insnBlBase() | ((wordDiff as u32) & 0x03FF_FFFF))
            return true
        }
        let stubOff: usize = TpdeJitArena.emitArm64Veneer(&arena, &buf, targetAddr: targetAddr)
        if stubOff == 0xFFFF_FFFF { return false }
        let blVeneer: u32 = TpdeJitArena.encodeBl(callSiteOff: callSiteOff, targetOff: stubOff)
        if blVeneer == 0 { return false }
        TpdeJitArena.putU32LE(&buf, at: callSiteOff, blVeneer)
        true
    }

    private static fun bytesEqual(_ a: Span<u8>, _ b: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if a.count != b.count { return false }
        for i in 0..a.count { if a[i] != b[i] { return false } }
        true
    }

    /// Maps an external symbol name to its built-in in-process runtime/leak-tracker symbol ID (`1..9`, or `0`).
    pub static fun lookupBuiltinSymbolId(_ name: Span<u8>) -> u32
    spec { effects no_alloc, no_recursion } {
        if TpdeJitArena.bytesEqual(name, b"__al_alloc") { return TpdeJitArena.symAlAlloc() }
        if TpdeJitArena.bytesEqual(name, b"__al_free") { return TpdeJitArena.symAlFree() }
        if TpdeJitArena.bytesEqual(name, b"__al_bench_alloc_stat") { return TpdeJitArena.symBenchAllocStat() }
        if TpdeJitArena.bytesEqual(name, b"_al_err_flag") { return TpdeJitArena.symErrFlagTls() }
        if TpdeJitArena.bytesEqual(name, b"__al_panic") { return TpdeJitArena.symAlPanic() }
        if TpdeJitArena.bytesEqual(name, b"malloc") { return TpdeJitArena.symLibcMalloc() }
        if TpdeJitArena.bytesEqual(name, b"free") { return TpdeJitArena.symLibcFree() }
        if TpdeJitArena.bytesEqual(name, b"memcpy") { return TpdeJitArena.symLibcMemcpy() }
        if TpdeJitArena.bytesEqual(name, b"memset") { return TpdeJitArena.symLibcMemset() }
        TpdeJitArena.symUnknown()
    }

    /// Registers an in-process runtime symbol address (`symId` in `1..15`) into `symTable[0..16)`.
    pub static fun registerRuntimeSymbol(arena: inout Span<u64>, symTable: inout Span<u64>, symId: u32, addr: u64) -> bool
    spec { effects no_alloc, no_recursion; requires arena.count >= 16 && symTable.count >= 16 } {
        if symId == 0 || (symId as usize) >= 16 || addr == 0 { return false }
        let idx = symId as usize
        if symTable[idx] == 0 { arena[11] = arena[11] +% 1 }
        symTable[idx] = addr
        true
    }

    /// Resolves a runtime symbol name (e.g. `__al_bench_alloc_stat`) against `symTable`, returning `0` if missing.
    pub static fun resolveRuntimeSymbol(_ symTable: Span<u64>, _ name: Span<u8>) -> u64
    spec { effects no_alloc, no_recursion; requires symTable.count >= 16 } {
        let sid: u32 = TpdeJitArena.lookupBuiltinSymbolId(name)
        if sid == 0 || (sid as usize) >= 16 { return 0 }
        symTable[sid as usize]
    }
}

suite "al.std.compiler.tpde_jit — TpdeJitArena W^X, ARM64 Veneers & Runtime Symbol Table (IS-C6)" {
    test "enforces RW->RX W^X barrier, worker leases, and MAP_JIT EACCES fallback" {
        var arena = Span<u64>(stack: 16)
        var buf = Span<u8>(stack: 1024)
        var words = Span<u32>(stack: 4)
        words[0] = 0xD503_201F
        words[1] = 0xD65F_03C0
        TpdeJitArena.init(&arena, baseAddr: 0x1_0000_0000, capacityBytes: 1024, mapJitAllowed: true)
        expect(TpdeJitArena.isWritable(arena) && !TpdeJitArena.isExecutable(arena) && !TpdeJitArena.needsFallback(arena))
        expect(TpdeJitArena.appendCodeWords(&arena, &buf, words, wordCount: 2) == 0 && arena[3] == 8 && buf[4] == 0xC0 && buf[7] == 0xD6)
        expect(TpdeJitArena.sealExecutable(&arena, icacheFlushed: false) && !TpdeJitArena.isWritable(arena) && !TpdeJitArena.isExecutable(arena))
        expect(TpdeJitArena.appendCodeWords(&arena, &buf, words, wordCount: 1) == 0xFFFF_FFFF)
        expect(TpdeJitArena.markIcacheFlushed(&arena) && TpdeJitArena.isExecutable(arena))
        expect(TpdeJitArena.enterWorker(&arena) && !TpdeJitArena.unsealForWrite(&arena) && !TpdeJitArena.retire(&arena))
        expect(TpdeJitArena.leaveWorker(&arena) && TpdeJitArena.unsealForWrite(&arena) && TpdeJitArena.isWritable(arena))
        var fb = Span<u64>(stack: 16)
        TpdeJitArena.init(&fb, baseAddr: 0, capacityBytes: 4096, mapJitAllowed: false)
        expect(TpdeJitArena.needsFallback(fb) && fb[8] == TpdeJitArena.fallbackMapJitEacces())
    }

    test "emits ARM64 LDR x16; BR x16; .quad veneer for far targets, direct BL for near, and resolves __al_bench_alloc_stat" {
        var arena = Span<u64>(stack: 16)
        var buf = Span<u8>(stack: 1024)
        var symTbl = Span<u64>(stack: 16)
        for i in 0..16 { symTbl[i] = 0 }
        TpdeJitArena.init(&arena, baseAddr: 0x1_0000_0000, capacityBytes: 1024, mapJitAllowed: true)
        let statAddr: u64 = 0x7FF8_1234_5678
        expect(TpdeJitArena.registerRuntimeSymbol(&arena, &symTbl, symId: TpdeJitArena.symBenchAllocStat(), addr: statAddr))
        expect(TpdeJitArena.registerRuntimeSymbol(&arena, &symTbl, symId: TpdeJitArena.symErrFlagTls(), addr: 0x1_0000_4000))
        expect(TpdeJitArena.resolveRuntimeSymbol(symTbl, b"__al_bench_alloc_stat") == statAddr)
        expect(TpdeJitArena.resolveRuntimeSymbol(symTbl, b"_al_err_flag") == 0x1_0000_4000)
        expect(TpdeJitArena.resolveRuntimeSymbol(symTbl, b"unknown_sym") == 0)
        var code = Span<u32>(stack: 2)
        code[0] = 0x9400_0000
        code[1] = 0x9400_0000
        expect(TpdeJitArena.appendCodeWords(&arena, &buf, code, wordCount: 2) == 0)
        expect(!TpdeJitArena.isDirectBlInRange(callSiteAddr: 0x1_0000_0000, targetAddr: statAddr))
        expect(TpdeJitArena.patchExternalCall(&arena, &buf, callSiteOff: 0, targetAddr: statAddr) && arena[5] == 1)
        let vOff = arena[4] as usize
        expect(buf[vOff] == 0x50 && buf[vOff +% 3] == 0x58 && buf[vOff +% 4] == 0x00 && buf[vOff +% 7] == 0xD6)
        expect(buf[vOff +% 8] == 0x78 && buf[vOff +% 9] == 0x56 && buf[vOff +% 10] == 0x34 && buf[vOff +% 11] == 0x12)
        expect(buf[0] == 0xC0 && buf[1] == 0x00 && buf[2] == 0x00 && buf[3] == 0x94)
        // Direct near BL (+0x3FFC from 0x1_0000_0004 -> 0x1_0000_4000) needs no veneer.
        expect(TpdeJitArena.patchExternalCall(&arena, &buf, callSiteOff: 4, targetAddr: 0x1_0000_4000) && arena[5] == 1)
    }
}
