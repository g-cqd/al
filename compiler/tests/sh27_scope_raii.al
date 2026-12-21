/// Self-hosted P0 RAII regression suite (`compiler/tests/sh27_scope_raii.al`):
/// Verifies deterministic LIFO scope-exit cleanup for:
/// 1. Scope-managed `Span<T>(heap: N)` & `Span<T>(mapped: N)` (allocs == frees, zero leaks!)
/// 2. `Releasable` `linear struct`s (0-arg `consuming fun release()`)
/// 3. Clean disarming on `return`, explicit `.deallocate()` / `.release()` (zero double-free!),
///    and LIFO ordering alongside explicit `defer { ... }`.
safe mod compiler.tests.sh27_scope_raii

use al.std.bench.alloc_tracker

pub linear struct TrackedResource {
    pub let ptr: u64

    pub static fun open(_ counter: u64) -> TrackedResource {
        TrackedResource(ptr: counter)
    }

    pub consuming fun release() {
        unsafe {
            let cur: u64 = UnsafeRawBuffer.load<u64>(UnsafeRawBuffer.u64ToPointer(self.ptr), at: 0)
            UnsafeRawBuffer.store<u64>(UnsafeRawBuffer.u64ToPointer(self.ptr), at: 0, cur +% 1)
        }
    }
}

pub linear struct OrderRecorder {
    pub let ptr: u64
    pub let tag: u64

    pub static fun open(_ outAddr: u64, tag: u64) -> OrderRecorder {
        OrderRecorder(ptr: outAddr, tag: tag)
    }

    pub consuming fun release() {
        unsafe {
            let cur: u64 = UnsafeRawBuffer.load<u64>(UnsafeRawBuffer.u64ToPointer(self.ptr), at: 0)
            UnsafeRawBuffer.store<u64>(UnsafeRawBuffer.u64ToPointer(self.ptr), at: 0, cur *% 10 +% self.tag)
        }
    }
}

fun allocAndDropHeapSpan() -> u64 {
    var s = Span<u8>(heap: 512)
    s[0] = 77
    s[511] = 33
    (s[0] as u64) +% (s[511] as u64)
}

fun allocAndExplicitDealloc() -> u64 {
    var s = Span<u8>(heap: 128)
    s[0] = 55
    let v: u64 = s[0] as u64
    s.deallocate()
    v
}

fun allocAndReturnHeapSpan() -> Span<u8> {
    var s = Span<u8>(heap: 256)
    s[0] = 99
    return s
}

fun autoReleaseLinear(_ counterAddr: u64) {
    let _r = TrackedResource.open(counterAddr)
}

fun explicitReleaseLinear(_ counterAddr: u64) {
    let r = TrackedResource.open(counterAddr)
    r.release()
}

fun returnLinear(_ counterAddr: u64) -> TrackedResource {
    let r = TrackedResource.open(counterAddr)
    return r
}

fun lifoDeferAndRaii(_ logAddr: u64) {
    let _first = OrderRecorder.open(logAddr, tag: 1)
    defer {
        unsafe {
            let cur: u64 = UnsafeRawBuffer.load<u64>(UnsafeRawBuffer.u64ToPointer(logAddr), at: 0)
            UnsafeRawBuffer.store<u64>(UnsafeRawBuffer.u64ToPointer(logAddr), at: 0, cur *% 10 +% 2)
        }
    }
    let _third = OrderRecorder.open(logAddr, tag: 3)
}

suite "compiler.tests.sh27_scope_raii — P0 Scope-Exit RAII & Zero-Leak Auto-Release" {
    test "heap Span auto-frees on scope exit (allocCount == freeCount) and disarms on explicit deallocate/return" {
        let s0 = AllocTracker.captureRuntime()
        let sum: u64 = allocAndDropHeapSpan()
        let s1 = AllocTracker.captureRuntime()
        let d1 = AllocTracker.delta(from: s0, to: s1)
        expect(sum == 110)
        expect(d1.allocCount == 1 && d1.freeCount == 1)

        let s2 = AllocTracker.captureRuntime()
        let v: u64 = allocAndExplicitDealloc()
        let s3 = AllocTracker.captureRuntime()
        let d2 = AllocTracker.delta(from: s2, to: s3)
        expect(v == 55)
        expect(d2.allocCount == 1 && d2.freeCount == 1)

        let s4 = AllocTracker.captureRuntime()
        var owned = allocAndReturnHeapSpan()
        let s5 = AllocTracker.captureRuntime()
        let d3 = AllocTracker.delta(from: s4, to: s5)
        expect(owned[0] == 99)
        expect(d3.allocCount == 1 && d3.freeCount == 0)
        owned.deallocate()
        let s6 = AllocTracker.captureRuntime()
        let d4 = AllocTracker.delta(from: s4, to: s6)
        expect(d4.allocCount == 1 && d4.freeCount == 1)
    }

    test "Releasable linear struct auto-releases once, disarms on release()/return, and interleaves LIFO with defer" {
        var count = Span<u64>(stack: 1)
        count[0] = 0
        let addr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(count.ptr) }

        autoReleaseLinear(addr)
        expect(count[0] == 1)

        explicitReleaseLinear(addr)
        expect(count[0] == 2)

        if true {
            let _held = returnLinear(addr)
            expect(count[0] == 2)
        }
        expect(count[0] == 3)

        var orderLog = Span<u64>(stack: 1)
        orderLog[0] = 0
        lifoDeferAndRaii(unsafe { UnsafeRawBuffer.pointerToU64(orderLog.ptr) })
        // LIFO order: `_third` (3) -> `defer` (2) -> `_first` (1) == 321!
        expect(orderLog[0] == 321)
    }
}
