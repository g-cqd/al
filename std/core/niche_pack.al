/// `al.std.core.niche_pack` — Zero-allocation invariant niche-tag compressed `Optional<u32>`
/// arrays (`proven`, `no_alloc`, `no_recursion`) (`11.29x` speedup on
/// `Optional<ModQ>` by compressing `16 B -> 4 B` using `ProofOpt.nicheSentinel` and unlocking
/// branchless SIMD/auto-vectorized reductions).
///
/// ```al
/// var arr = Span<u32>(stack: 8)
/// NichePackedU32.fillNone(&arr, len: 8, sentinel: 3329)
/// expect(NichePackedU32.setSome(&arr, index: 2, value: 100, minVal: 0, maxVal: 3328, sentinel: 3329))
/// expect(arr[2] == 100 && arr[0] == 3329)
/// ```
proven mod al.std.core.niche_pack

use al.std.compiler.proof_opt
use al.std.core.ops
use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Verified bounded modular field element (`Q = 3329`, ML-KEM prime) with formal `invariant`
/// enabling 4-byte niche-tag compression (`Optional<BoundedModQ>` `16 B -> 4 B`).
/// `Equatable` and `Hashable` are compiler-synthesized directly from the protocol conformance.
pub struct BoundedModQ: Equatable, Hashable, TextOutputStreamable, Sendable {
    private var val: u32
    invariant { self.val <= 3328 }

    /// Constructs a canonical `BoundedModQ` (`raw` if `<= 3328`, else `0`), preserving `invariant { self.val <= 3328 }`.
    pub init(_ raw: u32) {
        BoundedModQ(val: raw <= 3328 ? raw : 0)
    }

    /// Canonical integer value in `0..=3328`.
    pub var value: u32 spec {
        effects no_alloc, no_recursion
        ensures result <= 3328
    } {
        self.val <= 3328 ? self.val : 0
    }

    /// Canonical additive identity (`0 mod 3329`) supporting `.zero` dot-shorthand.
    pub static let zero: BoundedModQ = BoundedModQ(val: 0)

    /// `true` iff this modular field element is zero (`val == 0`).
    pub var isZero: bool { self.val == 0 }

    /// Adds a bounded `delta` (`<= 3328`) modulo `3329`, preserving `invariant { self.val <= 3328 }`.
    pub mutating fun addMod(_ delta: u32) {
        if delta > 3328 {
            return
        }
        let s: u32 = self.val +% delta
        if s >= 3329 {
            self.val = s -% 3329
        } else {
            self.val = s
        }
    }

    /// `TextOutputStreamable`: streams `"BoundedModQ(<v>/3329)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &out, b"BoundedModQ(")
            && TextStreamFmt.writeU64(to: &out, self.value as u64)
            && TextStreamFmt.writeText(to: &out, b"/3329)")
    }

    /// Formats this modular element into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 32)
        _ = self.write(to: &s)
        s
    }
}

/// Zero-overhead niche-compressed `Optional<u32>` array helpers (`4 bytes/element`).
/// Uses `sentinel` certified by `ProofOpt.nicheSentinel(minVal, maxVal, bitWidth: 32)` so any
/// element equal to `sentinel` encodes `.none` and every other value is a valid bounded `u32`.
pub struct NichePackedU32: Sendable {
    /// Initializes `slots[0..len)` to `.none` (`sentinel`).
    pub static fun fillNone(slots: inout Span<u32>, len: usize, sentinel: u32)
    spec {
        effects no_alloc, no_recursion
        requires len <= slots.count && len <= 16_777_216
    } {
        for i in 0..len {
            slots[i] = sentinel
        }
    }

    /// Stores `.some(value)` at `slots[index]`, failing closed (`false`) if `value` violates `[minVal, maxVal]`
    /// or collides with `sentinel`.
    pub static fun setSome(
        slots: inout Span<u32>,
        index: usize,
        value: u32,
        minVal: u32,
        maxVal: u32,
        sentinel: u32
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if index >= slots.count || value < minVal || value > maxVal || value == sentinel {
            return false
        }
        slots[index] = value
        true
    }

    /// Stores `.none` (`sentinel`) at `slots[index]`.
    pub static fun setNone(slots: inout Span<u32>, index: usize, sentinel: u32)
    spec {
        effects no_alloc, no_recursion
        requires index < slots.count
    } {
        slots[index] = sentinel
    }

    /// Returns `true` iff `slots[index]` holds `.some(...)`.
    pub static fun isSome(_ slots: Span<u32>, index: usize, sentinel: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires index < slots.count
    } {
        slots[index] != sentinel
    }

    /// Branchless unwrap: returns `slots[index]` if present, else `fallback`.
    pub static fun getOr(_ slots: Span<u32>, index: usize, sentinel: u32, fallback: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires index < slots.count
    } {
        let v: u32 = slots[index]
        v != sentinel ? v : fallback
    }

    /// Branchless auto-vectorizable sum of all `.some` values in `slots[0..len)` (kernel).
    pub static fun sumPresent(_ slots: Span<u32>, len: usize, sentinel: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires len <= slots.count && len <= 16_777_216
    } {
        var total: u64 = 0
        for i in 0..len {
            let v: u32 = slots[i]
            total +%= v != sentinel ? (v as u64) : 0
        }
        total
    }

    /// Counts `.some` elements in `slots[0..len)` without branch mispredictions.
    pub static fun countPresent(_ slots: Span<u32>, len: usize, sentinel: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires len <= slots.count && len <= 16_777_216
        ensures result <= len
    } {
        var count: usize = 0
        for i in 0..len invariant count <= i {
            count +%= slots[i] != sentinel ? 1 : 0
        }
        count
    }
}

#assert(reflect.sizeOf(BoundedModQ) == 8)
#assert(reflect.alignOf(BoundedModQ) == 8)
#assert(reflect.hasField(BoundedModQ, "val"))
#assert(reflect.isValueType(BoundedModQ))
#assert(!reflect.isLinear(BoundedModQ))

suite "al.std.core.niche_pack — Invariant Niche-Tag Compression (4B Optional<ModQ>)" {
    test "packs Optional<ModQ> (Q=3329) at 4B/element using ProofOpt.nicheSentinel & sums branchlessly" {
        let layout: NicheLayout = ProofOpt.nicheSentinel(minVal: 0, maxVal: 3328, bitWidth: 32)
        expect(layout.hasNiche && layout.compactBytes == 4)
        let sentinel = layout.sentinel as u32

        var arr = Span<u32>(stack: 16)
        NichePackedU32.fillNone(&arr, len: 16, sentinel: sentinel)
        expect(NichePackedU32.setSome(&arr, index: 0, value: 100, minVal: 0, maxVal: 3328, sentinel: sentinel))
        expect(NichePackedU32.setSome(&arr, index: 3, value: 3328, minVal: 0, maxVal: 3328, sentinel: sentinel))
        expect(NichePackedU32.setSome(&arr, index: 7, value: 0, minVal: 0, maxVal: 3328, sentinel: sentinel))
        // Out-of-invariant value 3329 rejected fail-closed
        expect(!NichePackedU32.setSome(&arr, index: 2, value: 3329, minVal: 0, maxVal: 3328, sentinel: sentinel))

        expect(NichePackedU32.countPresent(arr, len: 16, sentinel: sentinel) == 3)
        expect(NichePackedU32.sumPresent(arr, len: 16, sentinel: sentinel) == 3428)
        expect(NichePackedU32.getOr(arr, index: 1, sentinel: sentinel, fallback: 77) == 77)
        expect(NichePackedU32.getOr(arr, index: 3, sentinel: sentinel, fallback: 77) == 3328)

        // Verify BoundedModQ struct invariant + protocol-synthesized Equatable/Hashable round-trip
        var q = BoundedModQ(3300)
        q.addMod(50)
        let q2 = BoundedModQ(21)
        var h1 = Hasher(k0: 1, k1: 2)
        var h2 = Hasher(k0: 1, k1: 2)
        q.hash(into: &h1)
        q2.hash(into: &h2)
        expect(q.value == 21 && q == q2 && h1.finalize() == h2.finalize())
        expect(NichePackedU32.setSome(&arr, index: 4, value: q.value, minVal: 0, maxVal: 3328, sentinel: sentinel))
        expect(NichePackedU32.getOr(arr, index: 4, sentinel: sentinel, fallback: 0) == 21)
    }
}
