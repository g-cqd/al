/// Phase 26 E2E Regression Suite — True By-Reference `inout Span<T>` Reassignment,
/// RAII Heap Transfer (`--check-leaks`), Multi-Level Forwarding, Typed Array-Literal Reassignment,
/// `inout Span<Struct>` Owner Resolution, and `native fun` Raw-Pointer Interop.
mod al.compiler.tests.sh39_phase26_inout_span

native fun getentropy(buffer: inout Span<u8>, _ length: usize) -> i32

pub struct PairItem {
    pub let key: u32
    pub let val: u64
}

pub struct InoutSpanOps {
    /// Grows a heap-allocated `Span<u32>` in place, freeing the old buffer and reassigning the caller's `Span`.
    pub static fun growHeapU32(arena: inout Span<u32>, minCap: usize) {
        if arena.count >= minCap {
            return
        }
        var next = Span<u32>(heap: minCap)
        let oldCount: usize = arena.count
        for i in 0..oldCount {
            next[i] = arena[i]
        }
        arena.deallocate()
        arena = next
    }

    /// Grows a heap-allocated `Span<u64>` in place across multiple doubling steps (mirrors `lrat_stream.al`).
    pub static fun pushU64(buf: inout Span<u64>, len: inout usize, val: u64) {
        if len >= buf.count {
            let newCap: usize = buf.count == 0 ? 4 : (buf.count *% 2)
            var next = Span<u64>(heap: newCap)
            for i in 0..len {
                next[i] = buf[i]
            }
            buf.deallocate()
            buf = next
        }
        buf[len] = val
        len +%= 1
    }

    /// Multi-level `inout Span<u32>` forwarding across two call frames.
    pub static fun forwardGrow(arena: inout Span<u32>, minCap: usize, extraVal: u32) {
        InoutSpanOps.growHeapU32(&arena, minCap: minCap)
        if arena.count > 0 {
            arena[arena.count -% 1] = extraVal
        }
    }

    /// Reassigns an `inout Span<u32>` parameter to a caller-supplied replacement span.
    pub static fun swapTo(dst: inout Span<u32>, _ replacement: Span<u32>) {
        dst = replacement
    }

    /// Mutates an `inout Span<PairItem>` (`Span<Struct>` with owner token preserved).
    pub static fun writePair(items: inout Span<PairItem>, idx: usize, key: u32, val: u64) {
        if idx < items.count {
            items[idx] = PairItem(key: key, val: val)
        }
    }

    /// Exercises `native fun` `inout Span<u8>` raw-buffer ABI (`getentropy` writes into `buf.ptr`).
    pub static fun fillEntropy(buf: inout Span<u8>) -> i32 {
        getentropy(&buf, buf.count)
    }
}

test "Phase 26: inout Span<u32> callee reassignment & multi-level forwarding with RAII heap transfer" {
    var arena = Span<u32>(heap: 4)
    arena[0] = 10
    arena[1] = 20
    arena[2] = 30
    arena[3] = 40
    InoutSpanOps.growHeapU32(&arena, minCap: 16)
    expect(arena.count == 16)
    expect(arena[0] == 10 && arena[1] == 20 && arena[2] == 30 && arena[3] == 40)
    expect(arena[15] == 0)

    InoutSpanOps.forwardGrow(&arena, minCap: 32, extraVal: 777)
    expect(arena.count == 32)
    expect(arena[0] == 10 && arena[3] == 40 && arena[31] == 777)
}

test "Phase 26: repeated doubling pushU64 (4 -> 8 -> 16 -> 32 -> 64 -> 128) with zero leaks" {
    var buf = Span<u64>(heap: 4)
    var len: usize = 0
    for i in 0..100 {
        InoutSpanOps.pushU64(&buf, &len, val: (i as u64) *% 7 +% 3)
    }
    expect(len == 100 && buf.count == 128)
    expect(buf[0] == 3 && buf[50] == 353 && buf[99] == 696)
}

test "Phase 26: typed Span<u32> literal reassignment, inout Span<Struct> & native fun raw-ptr interop" {
    var s: Span<u32> = [1, 2]
    let lit: Span<u32> = [11, 22, 33, 44]
    InoutSpanOps.swapTo(&s, lit)
    expect(s.count == 4 && s[0] == 11 && s[3] == 44)
    s = [5, 6, 7]
    expect(s.count == 3 && s[0] == 5 && s[2] == 7)

    var pairs = Span<PairItem>(stack: 4)
    InoutSpanOps.writePair(&pairs, idx: 0, key: 1, val: 100)
    InoutSpanOps.writePair(&pairs, idx: 3, key: 77, val: 9001)
    expect(pairs[0].key == 1 && pairs[0].val == 100)
    expect(pairs[3].key == 77 && pairs[3].val == 9001)

    var rnd = Span<u8>(stack: 16)
    let rc: i32 = InoutSpanOps.fillEntropy(&rnd)
    expect(rc == 0)
    var acc: u64 = 0
    for i in 0..16 {
        acc +%= rnd[i] as u64
    }
    expect(acc > 0)

    let fm32: f32 = Math.fma32(2.5, 4.0, 1.5)
    let fm64: f64 = Math.fma64(3.25, 4.0, 0.5)
    expect(fm32 > 11.49 && fm32 < 11.51)
    expect(fm64 > 13.49 && fm64 < 13.51)
}
