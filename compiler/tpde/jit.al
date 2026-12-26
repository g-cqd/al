/// C11-Seed-Safe Pure-`al` `MAP_JIT` Executable Arena (`compiler/tpde/jit.al`, `t623`).
///
/// Manages strict Apple Silicon `W^X` RW/RX executable memory (`mmap(PROT_READ|PROT_WRITE|PROT_EXEC,
/// MAP_PRIVATE|MAP_ANON|MAP_JIT)` + `pthread_jit_write_protect_np` + `sys_icache_invalidate`)
/// with clean fallback to `libLLVM` if `MAP_JIT` returns `EACCES` (e.g. Hardened Runtime without
/// `com.apple.security.cs.allow-jit`), plus ARM64 GOT/veneer emission (`LDR x16, #8; BR x16; .quad`).
///
/// Strictly C11-seed-safe: zero `al.std.*` imports (`W0207`-clean), zero `pub static let`, zero `Span=[...]`.
mod compiler.tpde.jit

native fun dlsym(_ handle: Str, _ symbol: Str) -> Str

/// Live Apple Silicon `MAP_JIT` executable arena & strict `W^X` state machine.
pub struct TpdeJit {
    private static fun rtldDefault() -> Str {
        let raw: u64 = Target.os == .macOS ? (0 -% 2) : 0
        unsafe { UnsafeRawBuffer.u64ToPointer(raw) }
    }

    private static fun resolveSym(_ name: Str) -> Str {
        unsafe { dlsym(TpdeJit.rtldDefault(), name) }
    }

    private static fun jitWriteProtect(_ enabled: u64) {
        let fnPtr: Str = TpdeJit.resolveSym("pthread_jit_write_protect_np")
        if (fnPtr as u64) != 0 {
            let _r: u64 = unsafe { UnsafeRawBuffer.call1(fnPtr, enabled) }
        }
    }

    private static fun flushIcache(_ start: u64, _ byteLen: usize) {
        let fnPtr: Str = TpdeJit.resolveSym("sys_icache_invalidate")
        if (fnPtr as u64) != 0 {
            let _r: u64 = unsafe { UnsafeRawBuffer.call2(fnPtr, start, byteLen as u64) }
        }
    }

    /// Arena state codes: `0=uninit`, `1=writable(RW)`, `2=sealed(RX)`, `3=fallback`, `4=retired`.
    pub static var stateUninit: u64 spec { effects no_alloc, no_recursion } { 0 }
    pub static var stateWritable: u64 spec { effects no_alloc, no_recursion } { 1 }
    pub static var stateSealed: u64 spec { effects no_alloc, no_recursion } { 2 }
    pub static var stateFallback: u64 spec { effects no_alloc, no_recursion } { 3 }
    pub static var stateRetired: u64 spec { effects no_alloc, no_recursion } { 4 }

    /// Darwin `mmap` constants: `PROT_READ|WRITE|EXEC = 7`, `MAP_PRIVATE|MAP_ANON|MAP_JIT = 0x1802`.
    pub static var protRwx: i32 spec { effects no_alloc, no_recursion } { 7 }
    pub static var mapPrivateAnonJit: i32 spec { effects no_alloc, no_recursion } { 0x1802 }

    /// Maps an executable `MAP_JIT` region of `capacityBytes` (`>= 4096`) and records it in `arena[0..8)`.
    /// Layout: `arena[0]=state`, `arena[1]=baseAddr`, `arena[2]=capacityBytes`, `arena[3]=codeBytes`, `arena[4]=icacheFlushed`.
    /// Returns `true` on success, or sets `stateFallback` cleanly on `MAP_JIT` `EACCES`.
    pub static fun mapArena(arena: inout Span<u64>, capacityBytes: usize) -> bool
    spec { requires arena.count >= 8 } {
        for i in 0..8 { arena[i] = 0 }
        let cap: usize = capacityBytes < 4096 ? 4096 : capacityBytes
        let fnPtr: Str = TpdeJit.resolveSym("mmap")
        if (fnPtr as u64) == 0 {
            arena[0] = TpdeJit.stateFallback
            return false
        }
        let addr: u64 = unsafe { UnsafeRawBuffer.call6(fnPtr, 0, cap as u64, TpdeJit.protRwx as u64, TpdeJit.mapPrivateAnonJit as u64, (0 -% 1) as u64, 0) }
        if addr == 0 || addr == 0xFFFF_FFFF_FFFF_FFFF {
            arena[0] = TpdeJit.stateFallback
            return false
        }
        arena[0] = TpdeJit.stateWritable
        arena[1] = addr
        arena[2] = cap as u64
        true
    }

    /// Copies `wordCount` ARM64 instructions from `words[0..wordCount)` into `arena` under `W^X` RW->RX
    /// transition (`pthread_jit_write_protect_np(0)` -> copy -> `pthread_jit_write_protect_np(1)` -> `sys_icache_invalidate`).
    pub static fun loadAndSeal(arena: inout Span<u64>, _ words: Span<u32>, wordCount: usize) -> bool
    spec { requires arena.count >= 8 && wordCount <= words.count } {
        if arena[0] != TpdeJit.stateWritable || arena[1] == 0 || wordCount == 0 { return false }
        let byteLen: usize = wordCount *% 4
        if (byteLen as u64) > arena[2] { return false }
        TpdeJit.jitWriteProtect(0)
        unsafe {
            var dst: *u32 = arena[1]
            for i in 0..wordCount {
                dst[i] = words[i]
            }
        }
        TpdeJit.jitWriteProtect(1)
        TpdeJit.flushIcache(arena[1], byteLen)
        arena[0] = TpdeJit.stateSealed
        arena[3] = byteLen as u64
        arena[4] = 1
        true
    }

    /// Executes sealed 0-arg, 1-arg, or 2-arg ARM64 JIT code at `arena[1]` returning `u64`.
    pub static fun invoke0(_ arena: Span<u64>) -> u64
    spec { requires arena.count >= 8 } {
        if arena[0] != TpdeJit.stateSealed || arena[4] != 1 || arena[1] == 0 { return 0 }
        unsafe { UnsafeRawBuffer.call0(UnsafeRawBuffer.u64ToPointer(arena[1])) }
    }

    pub static fun invoke1(_ arena: Span<u64>, _ a: u64) -> u64
    spec { requires arena.count >= 8 } {
        if arena[0] != TpdeJit.stateSealed || arena[4] != 1 || arena[1] == 0 { return 0 }
        unsafe { UnsafeRawBuffer.call1(UnsafeRawBuffer.u64ToPointer(arena[1]), a) }
    }

    pub static fun invoke2(_ arena: Span<u64>, _ a: u64, _ b: u64) -> u64
    spec { requires arena.count >= 8 } {
        if arena[0] != TpdeJit.stateSealed || arena[4] != 1 || arena[1] == 0 { return 0 }
        unsafe { UnsafeRawBuffer.call2(UnsafeRawBuffer.u64ToPointer(arena[1]), a, b) }
    }

    /// Unmaps `arena` cleanly and transitions to `stateRetired`.
    pub static fun unmapArena(arena: inout Span<u64>)
    spec { requires arena.count >= 8 } {
        if arena[1] != 0 && arena[2] != 0 {
            let fnPtr: Str = TpdeJit.resolveSym("munmap")
            if (fnPtr as u64) != 0 {
                let _rc: u64 = unsafe { UnsafeRawBuffer.call2(fnPtr, arena[1], arena[2]) }
            }
        }
        arena[0] = TpdeJit.stateRetired
        arena[1] = 0
        arena[3] = 0
        arena[4] = 0
    }

    /// Emits a 16-byte ARM64 GOT/veneer stub (`LDR x16, #8; BR x16; .quad targetAddr`) into `words[pos..]`.
    pub static fun emitVeneerStub(targetAddr: u64, words: inout Span<u32>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        let p: usize = pos[0]
        if p +% 4 > words.count { return false }
        words[p] = 0x5800_0050
        words[p +% 1] = 0xD61F_0200
        words[p +% 2] = (targetAddr & 0xFFFF_FFFF) as u32
        words[p +% 3] = ((targetAddr >> 32) & 0xFFFF_FFFF) as u32
        pos[0] = p +% 4
        true
    }
}

test "TpdeJit maps live MAP_JIT arena on Apple Silicon, executes ARM64 add+ret under W^X, and unmaps cleanly" {
    var arena = Span<u64>(stack: 8)
    let mapped: bool = TpdeJit.mapArena(&arena, capacityBytes: 16_384)
    expect(mapped && arena[0] == TpdeJit.stateWritable && arena[1] != 0)
    // ARM64 machine code: `ADD x0, x0, x1` (0x8B01_0000); `RET` (0xD65F_03C0)
    var code = Span<u32>(stack: 8)
    code[0] = 0x8B01_0000
    code[1] = 0xD65F_03C0
    expect(TpdeJit.loadAndSeal(&arena, code, wordCount: 2))
    expect(arena[0] == TpdeJit.stateSealed && arena[4] == 1)
    let sum: u64 = TpdeJit.invoke2(arena, 19, 23)
    expect(sum == 42)
    TpdeJit.unmapArena(&arena)
    expect(arena[0] == TpdeJit.stateRetired && arena[1] == 0)

    // Verify 16-byte ARM64 veneer stub encoding
    var ven = Span<u32>(stack: 4)
    var vPos = Span<usize>(stack: 1)
    expect(TpdeJit.emitVeneerStub(targetAddr: 0x0000_0001_8000_1234, &ven, &vPos) && vPos[0] == 4)
    expect(ven[0] == 0x5800_0050 && ven[1] == 0xD61F_0200 && ven[2] == 0x8000_1234 && ven[3] == 1)
}
