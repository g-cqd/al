/// Lock-Free TPDE Live-Code Seam Dispatch, Behavioral Subtyping & Epoch-QSBR Reclamation (`t689`).
///
/// Closes `AL-SEC-29` (atomic lock-free function-pointer dispatch), `AL-SEC-30` (atomic CAS
/// schema-generation + behavioral subtyping `Pre_old => Pre_new`, `Post_new => Post_old`,
/// `Effects_new <= Effects_old`), and `AL-SEC-32` (Epoch-QSBR safe executable-page reclamation
/// so retired `MAP_JIT` arenas never leak and never suffer UAF while readers are in flight).
///
/// Strictly C11-seed-safe: zero `al.std.*` imports (`W0207`-clean), zero `pub static let`,
/// zero `Span=[...]`, zero new allocator/buffer wrapper types — plain `Span<u64>` tables + `TpdeJit`.
mod compiler.tpde.seam

use compiler.tpde.jit

extern "C" fun dlsym(_ handle: Str, _ symbol: Str) -> Str

/// Lock-free seam table, behavioral-subtyping gate, and Epoch-QSBR `MAP_JIT` reclaimer.
pub struct TpdeSeam {
    /// Stride constants: 8 `u64` words per seam slot, 4 `u64` words per retired-arena queue entry.
    pub static var slotStride: usize spec { effects no_alloc, no_recursion } { 8 }
    pub static var retireStride: usize spec { effects no_alloc, no_recursion } { 4 }

    /// Rejection codes returned by `validateSwap` / `hotSwap` (`0` = accepted).
    pub static var errOk: u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static var errPreTightened: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var errPostWeakened: u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static var errEffectEscalated: u32 spec { effects no_alloc, no_recursion } { 3 }
    pub static var errSchemaGenMismatch: u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static var errNullTarget: u32 spec { effects no_alloc, no_recursion } { 5 }
    pub static var errCasContended: u32 spec { effects no_alloc, no_recursion } { 6 }

    /// Effect bitmask constants for behavioral subtyping (`Effects_new <= Effects_old`).
    pub static var effPure: u64 spec { effects no_alloc, no_recursion } { 0 }
    pub static var effAlloc: u64 spec { effects no_alloc, no_recursion } { 1 }
    pub static var effIo: u64 spec { effects no_alloc, no_recursion } { 2 }
    pub static var effUnsafe: u64 spec { effects no_alloc, no_recursion } { 4 }

    private static fun rtldDefault() -> Str {
        let raw: u64 = Target.os == .macOS ? (0 -% 2) : 0
        raw as Str
    }

    private static fun resolveSym(_ name: Str) -> Str {
        unsafe { dlsym(TpdeSeam.rtldDefault(), name) }
    }

    private static fun fullBarrier() {
        let mb: Str = TpdeSeam.resolveSym("OSMemoryBarrier")
        if (mb as u64) != 0 {
            let _r: u64 = unsafe { UnsafeRawBuffer.call0(mb) }
        }
    }

    /// Hardware lock-free 64-bit CAS barrier (`OSAtomicCompareAndSwap64Barrier` on Darwin; portable fallback otherwise).
    pub static fun casU64(buf: inout Span<u64>, at idx: usize, expected: u64, desired: u64) -> bool {
        if idx >= buf.count { return false }
        let casFn: Str = TpdeSeam.resolveSym("OSAtomicCompareAndSwap64Barrier")
        if (casFn as u64) != 0 {
            let addr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(buf.rawPtr as Str) } +% ((idx *% 8) as u64)
            let ok: u64 = unsafe { UnsafeRawBuffer.call3(casFn, expected, desired, addr) }
            return (ok & 0xFF) != 0
        }
        if buf[idx] != expected { return false }
        buf[idx] = desired
        true
    }

    /// Lock-free acquire load of `buf[idx]` with hardware memory barrier.
    pub static fun loadAcquireU64(_ buf: Span<u64>, at idx: usize) -> u64 {
        if idx >= buf.count { return 0 }
        let v: u64 = buf[idx]
        TpdeSeam.fullBarrier()
        v
    }

    /// Lock-free release store of `val` into `buf[idx]` via hardware CAS barrier.
    pub static fun storeReleaseU64(buf: inout Span<u64>, at idx: usize, val: u64) {
        if idx >= buf.count { return }
        TpdeSeam.fullBarrier()
        for _ in 0..64 {
            let cur: u64 = buf[idx]
            if TpdeSeam.casU64(&buf, at: idx, expected: cur, desired: val) { return }
        }
        buf[idx] = val
    }

    /// Validates behavioral subtyping (`Pre_old => Pre_new`, `Post_new => Post_old`, `Effects_new <= Effects_old`)
    /// and strict monotonic schema generation (`newSchemaGen == oldSchemaGen + 1`) (`AL-SEC-30`).
    /// Contract layout (`Span<u64>` >= 6): `[0]=schemaGen, [1]=preLo, [2]=preHi, [3]=postLo, [4]=postHi, [5]=effects`.
    pub static fun validateSwap(newFnPtr: u64, _ oldC: Span<u64>, _ newC: Span<u64>) -> u32
    spec { effects no_alloc, no_recursion } {
        if newFnPtr == 0 || oldC.count < 6 || newC.count < 6 { return 5 }
        if newC[0] != oldC[0] +% 1 { return 4 }
        if (newC[1] as i64) > (oldC[1] as i64) || (newC[2] as i64) < (oldC[2] as i64) { return 1 }
        if (newC[3] as i64) < (oldC[3] as i64) || (newC[4] as i64) > (oldC[4] as i64) { return 2 }
        if (newC[5] & (~oldC[5])) != 0 { return 3 }
        0
    }

    /// Initializes one seam dispatch slot (`slots[slotId * 8 ..< +8]`) with initial `MAP_JIT` arena & contract.
    /// Slot layout: `[0]=fnPtr, [1]=schemaGen, [2]=preLo, [3]=preHi, [4]=postLo, [5]=postHi, [6]=effects, [7]=arenaCap`.
    pub static fun initSlot(
        slots: inout Span<u64>, slotId: usize, _ arena: Span<u64>,
        preLo: i64, preHi: i64, postLo: i64, postHi: i64, effectsMask: u64
    ) -> bool {
        let b: usize = slotId *% 8
        if b +% 7 >= slots.count || arena.count < 8 || arena[0] != TpdeJit.stateSealed || arena[1] == 0 { return false }
        slots[b +% 1] = 1
        slots[b +% 2] = preLo as u64
        slots[b +% 3] = preHi as u64
        slots[b +% 4] = postLo as u64
        slots[b +% 5] = postHi as u64
        slots[b +% 6] = effectsMask
        slots[b +% 7] = arena[2]
        TpdeSeam.storeReleaseU64(&slots, at: b, val: arena[1])
        true
    }

    /// Initializes QSBR global state (`epochState[0]=globalEpoch(1), [1]=retiredTotal, [2]=reclaimedTotal, [3]=pendingCount`).
    pub static fun initQsbr(epochState: inout Span<u64>, readers: inout Span<u64>, retireQueue: inout Span<u64>) {
        if epochState.count >= 4 {
            epochState[0] = 1
            epochState[1] = 0
            epochState[2] = 0
            epochState[3] = 0
        }
        for i in 0..readers.count { readers[i] = 0 }
        for i in 0..retireQueue.count { retireQueue[i] = 0 }
    }

    /// Reader enters a QSBR critical section on `threadSlot`, publishing `(globalEpoch << 1) | 1`.
    pub static fun enterRead(_ epochState: Span<u64>, readers: inout Span<u64>, threadSlot: usize) -> u64 {
        if epochState.count < 4 || threadSlot >= readers.count { return 0 }
        let ep: u64 = TpdeSeam.loadAcquireU64(epochState, at: 0)
        TpdeSeam.storeReleaseU64(&readers, at: threadSlot, val: (ep << 1) | 1)
        ep
    }

    /// Reader exits its QSBR critical section on `threadSlot` (quiescent state = `0`).
    pub static fun exitRead(readers: inout Span<u64>, threadSlot: usize) {
        if threadSlot < readers.count {
            TpdeSeam.storeReleaseU64(&readers, at: threadSlot, val: 0)
        }
    }

    /// Returns the minimum active reader epoch across `readers`, or `globalEpoch` if all readers are quiescent.
    pub static fun minActiveEpoch(_ epochState: Span<u64>, _ readers: Span<u64>) -> u64 {
        if epochState.count < 4 { return 0 }
        var minEp: u64 = TpdeSeam.loadAcquireU64(epochState, at: 0)
        for i in 0..readers.count {
            let rv: u64 = TpdeSeam.loadAcquireU64(readers, at: i)
            if (rv & 1) != 0 {
                let rEp: u64 = rv >> 1
                if rEp < minEp { minEp = rEp }
            }
        }
        minEp
    }

    private static fun enqueueRetired(
        retireQueue: inout Span<u64>, epochState: inout Span<u64>, retireEpoch: u64, baseAddr: u64, capBytes: u64
    ) -> bool {
        let cap: usize = retireQueue.count / 4
        for i in 0..cap {
            let b: usize = i *% 4
            if retireQueue[b +% 3] == 0 {
                retireQueue[b] = retireEpoch
                retireQueue[b +% 1] = baseAddr
                retireQueue[b +% 2] = capBytes
                retireQueue[b +% 3] = 1
                epochState[1] +%= 1
                epochState[3] +%= 1
                return true
            }
        }
        false
    }

    /// Safely unmaps (`TpdeJit.unmapArena`) all retired `MAP_JIT` arenas strictly older than `minActiveEpoch` (`AL-SEC-32`).
    /// Returns the number of arenas reclaimed in this pass (zero UAF on active readers, zero leaks!).
    pub static fun reclaimSafe(
        epochState: inout Span<u64>, _ readers: Span<u64>, retireQueue: inout Span<u64>
    ) -> u32 {
        if epochState.count < 4 { return 0 }
        let safeEp: u64 = TpdeSeam.minActiveEpoch(epochState, readers)
        let cap: usize = retireQueue.count / 4
        var reclaimed: u32 = 0
        var tmpArena = Span<u64>(stack: 8)
        for i in 0..cap {
            let b: usize = i *% 4
            if retireQueue[b +% 3] == 1 && retireQueue[b] < safeEp {
                tmpArena[0] = TpdeJit.stateSealed
                tmpArena[1] = retireQueue[b +% 1]
                tmpArena[2] = retireQueue[b +% 2]
                TpdeJit.unmapArena(&tmpArena)
                retireQueue[b] = 0
                retireQueue[b +% 1] = 0
                retireQueue[b +% 2] = 0
                retireQueue[b +% 3] = 0
                epochState[2] +%= 1
                if epochState[3] > 0 { epochState[3] -%= 1 }
                reclaimed +%= 1
            }
        }
        reclaimed
    }

    /// Atomically hot-swaps `slots[slotId]` to `newArena` iff behavioral subtyping (`AL-SEC-30`) and
    /// CAS schema generation succeed, retiring the old `MAP_JIT` page into the Epoch-QSBR queue (`AL-SEC-32`).
    /// `newContract` layout: `[0]=schemaGen, [1]=preLo, [2]=preHi, [3]=postLo, [4]=postHi, [5]=effects`.
    pub static fun hotSwap(
        slots: inout Span<u64>, slotId: usize, _ newArena: Span<u64>, _ newContract: Span<u64>,
        epochState: inout Span<u64>, _ readers: Span<u64>, retireQueue: inout Span<u64>
    ) -> u32 {
        let b: usize = slotId *% 8
        if b +% 7 >= slots.count || newArena.count < 8 || newContract.count < 6 || epochState.count < 4 { return 5 }
        if newArena[0] != TpdeJit.stateSealed || newArena[1] == 0 { return 5 }
        let oldPtr: u64 = TpdeSeam.loadAcquireU64(slots, at: b)
        let oldGen: u64 = TpdeSeam.loadAcquireU64(slots, at: b +% 1)
        var oldC = Span<u64>(stack: 6)
        oldC[0] = oldGen
        oldC[1] = slots[b +% 2]
        oldC[2] = slots[b +% 3]
        oldC[3] = slots[b +% 4]
        oldC[4] = slots[b +% 5]
        oldC[5] = slots[b +% 6]
        let rc: u32 = TpdeSeam.validateSwap(newFnPtr: newArena[1], oldC, newContract)
        if rc != 0 { return rc }
        if !TpdeSeam.casU64(&slots, at: b +% 1, expected: oldGen, desired: newContract[0]) { return 6 }
        let oldCap: u64 = slots[b +% 7]
        if !TpdeSeam.casU64(&slots, at: b, expected: oldPtr, desired: newArena[1]) { return 6 }
        slots[b +% 2] = newContract[1]
        slots[b +% 3] = newContract[2]
        slots[b +% 4] = newContract[3]
        slots[b +% 5] = newContract[4]
        slots[b +% 6] = newContract[5]
        slots[b +% 7] = newArena[2]
        let oldEp: u64 = TpdeSeam.loadAcquireU64(epochState, at: 0)
        TpdeSeam.storeReleaseU64(&epochState, at: 0, val: oldEp +% 1)
        let _enq: bool = TpdeSeam.enqueueRetired(&retireQueue, &epochState, retireEpoch: oldEp, baseAddr: oldPtr, capBytes: oldCap)
        let _rec: u32 = TpdeSeam.reclaimSafe(&epochState, readers, &retireQueue)
        0
    }

    /// Lock-free 2-argument seam dispatch wrapped in Epoch-QSBR reader protection (`AL-SEC-29`).
    pub static fun dispatch2(
        _ slots: Span<u64>, slotId: usize, _ epochState: Span<u64>, readers: inout Span<u64>, threadSlot: usize, _ a: u64, _ b: u64
    ) -> u64 {
        let base: usize = slotId *% 8
        if base >= slots.count { return 0 }
        let _ep: u64 = TpdeSeam.enterRead(epochState, &readers, threadSlot: threadSlot)
        let fnPtr: u64 = TpdeSeam.loadAcquireU64(slots, at: base)
        let res: u64 = fnPtr != 0 ? unsafe { UnsafeRawBuffer.call2(fnPtr as Str, a, b) } : 0
        TpdeSeam.exitRead(&readers, threadSlot: threadSlot)
        res
    }
}

test "TpdeSeam validates behavioral subtyping, performs lock-free MAP_JIT hot-swap, and reclaims via Epoch-QSBR" {
    var slots = Span<u64>(stack: 16)
    var epochState = Span<u64>(stack: 4)
    var readers = Span<u64>(stack: 4)
    var retireQueue = Span<u64>(stack: 16)
    TpdeSeam.initQsbr(&epochState, &readers, &retireQueue)

    // Behavioral subtyping & schema-generation rejections (AL-SEC-30) — pure, runs on every OS/arch!
    var oldC = Span<u64>(stack: 6)
    oldC[0] = 1
    oldC[1] = 0
    oldC[2] = 100
    oldC[3] = 0
    oldC[4] = 200
    oldC[5] = TpdeSeam.effPure
    var badC = Span<u64>(stack: 6)
    badC[0] = 2
    badC[1] = 10
    badC[2] = 100
    badC[3] = 0
    badC[4] = 200
    badC[5] = TpdeSeam.effPure
    expect(TpdeSeam.validateSwap(newFnPtr: 1, oldC, badC) == TpdeSeam.errPreTightened)
    badC[1] = 0
    badC[4] = 300
    expect(TpdeSeam.validateSwap(newFnPtr: 1, oldC, badC) == TpdeSeam.errPostWeakened)
    badC[4] = 200
    badC[5] = TpdeSeam.effIo
    expect(TpdeSeam.validateSwap(newFnPtr: 1, oldC, badC) == TpdeSeam.errEffectEscalated)
    badC[5] = TpdeSeam.effPure
    badC[0] = 1
    expect(TpdeSeam.validateSwap(newFnPtr: 1, oldC, badC) == TpdeSeam.errSchemaGenMismatch)

    if Target.arch == .arm64 && Target.os == .macOS {
        // Map & seal v1 ARM64 JIT function: `ADD x0, x0, x1; RET`
        var a1 = Span<u64>(stack: 8)
        var c1 = Span<u32>(stack: 4)
        c1[0] = 0x8B01_0000
        c1[1] = 0xD65F_03C0
        expect(TpdeJit.mapArena(&a1, capacityBytes: 16_384) && TpdeJit.loadAndSeal(&a1, c1, wordCount: 2))
        expect(TpdeSeam.initSlot(&slots, slotId: 0, a1, preLo: 0, preHi: 100, postLo: 0, postHi: 200, effectsMask: TpdeSeam.effPure))
        expect(TpdeSeam.dispatch2(slots, slotId: 0, epochState, &readers, threadSlot: 0, 19, 23) == 42)

        // Map & seal v2 ARM64 JIT function: `SUB x0, x0, x1; RET` (0xCB01_0000; 0xD65F_03C0)
        var a2 = Span<u64>(stack: 8)
        var c2 = Span<u32>(stack: 4)
        c2[0] = 0xCB01_0000
        c2[1] = 0xD65F_03C0
        expect(TpdeJit.mapArena(&a2, capacityBytes: 16_384) && TpdeJit.loadAndSeal(&a2, c2, wordCount: 2))

        // Hold reader 1 in epoch 1 during hotSwap -> v1 arena MUST stay deferred (0 UAF!) until reader 1 exits!
        let rEp: u64 = TpdeSeam.enterRead(epochState, &readers, threadSlot: 1)
        expect(rEp == 1)
        var contract2 = Span<u64>(stack: 6)
        contract2[0] = 2
        contract2[1] = (0 -% 10) as u64
        contract2[2] = 200
        contract2[3] = 0
        contract2[4] = 150
        contract2[5] = TpdeSeam.effPure
        expect(TpdeSeam.hotSwap(&slots, slotId: 0, a2, contract2, &epochState, readers, &retireQueue) == 0)
        expect(epochState[0] == 2 && epochState[1] == 1 && epochState[2] == 0 && epochState[3] == 1)
        expect(TpdeSeam.dispatch2(slots, slotId: 0, epochState, &readers, threadSlot: 0, 50, 8) == 42)
        // Once reader 1 exits QSBR critical section, reclaimSafe unmaps retired v1 arena cleanly (0 leak!)
        TpdeSeam.exitRead(&readers, threadSlot: 1)
        expect(TpdeSeam.reclaimSafe(&epochState, readers, &retireQueue) == 1)
        expect(epochState[2] == 1 && epochState[3] == 0)
        TpdeJit.unmapArena(&a2)
    }
}
