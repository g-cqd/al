/// Flat parse-tape building blocks shared by every zero-copy parser (JSON, protobuf lazy views, TOML/YAML, CSV): one `u64`
/// slot per scalar or container, referencing the original bytes by offset, plus the nesting-depth guard.
///
/// ```al
/// let s: u64 = TapeSlot.packScalar(tag: 3, offset: 12, length: 5, flags: 0)
/// expect(TapeSlot.tag(s) == 3 && TapeSlot.low(s) == 12)
/// ```
proven mod al.std.core.tape

use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// Decoded zero-copy view of one 64-bit `TapeSlot` (`no_alloc`, `TextOutputStreamable`, `Sendable`).
pub struct TapeEntry: Equatable, TextOutputStreamable, Sendable {
    /// 4-bit value tag (`0..15`).
    pub let tag: u64
    /// Low 32-bit payload (byte offset for scalars, next-slot index for containers).
    pub let low: u64
    /// 28-bit auxiliary payload (`(length << 2) | flags` for scalars, element count for containers).
    pub let aux: u64

    /// Decodes a packed 64-bit `TapeSlot` into its structured `TapeEntry` fields.
    pub static fun decode(_ slot: u64) -> TapeEntry
    spec { effects no_alloc, no_recursion } {
        TapeEntry(tag: TapeSlot.tag(slot), low: TapeSlot.low(slot), aux: TapeSlot.aux(slot))
    }

    /// `true` iff this entry represents an object (`5`) or array (`6`) container slot.
    pub var isContainer: bool spec { effects no_alloc, no_recursion } { self.tag == 5 || self.tag == 6 }

    /// `TextOutputStreamable`: streams `"TapeEntry(tag=<t>, low=<l>, aux=<a>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &out, b"TapeEntry(tag=")
            && TextStreamFmt.writeU64(to: &out, self.tag)
            && TextStreamFmt.writeText(to: &out, b", low=")
            && TextStreamFmt.writeU64(to: &out, self.low)
            && TextStreamFmt.writeText(to: &out, b", aux=")
            && TextStreamFmt.writeU64(to: &out, self.aux)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this decoded tape entry into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// 64-bit tape slot codec — the layout of AemiJSON's `Slot` (bits 60.63 tag, 32.59 aux, 0.31 low).
/// Scalars: `aux = (length << 2) | flags`, `low = byte offset`. Containers: `aux = element count`, `low = next index`.
/// Each function carries the `@fc:spec` contract AemiJSON proves in Lean 4 (`Proofs/AemiJSONSpec`, `bv_decide`).
pub struct TapeSlot {
    /// @req(AemiJSON `Slot.packScalarSlot`)
    pub static fun packScalar(tag: u64, offset: u64, length: u64, flags: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires tag <= 15 && offset <= 4_294_967_295 && length <= 67_108_863 && flags <= 3
        ensures (result >> 60) == tag && (result & 0xFFFF_FFFF) == offset
        ensures ((result >> 34) & 0x3FF_FFFF) == length && ((result >> 32) & 3) == flags
    } {
        (tag << 60) | (((length & 0x3FF_FFFF) << 34) | ((flags & 3) << 32)) | (offset & 0xFFFF_FFFF)
    }

    /// @req(AemiJSON `Slot.packContainerSlot`)
    pub static fun packContainer(tag: u64, count: u64, next: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires tag <= 15 && count <= 268_435_455 && next <= 4_294_967_295
        ensures (result >> 60) == tag && (result & 0xFFFF_FFFF) == next && ((result >> 32) & 0x0FFF_FFFF) == count
    } {
        (tag << 60) | ((count & 0x0FFF_FFFF) << 32) | (next & 0xFFFF_FFFF)
    }

    /// Extracts the 4-bit value tag (`0..15`) from a packed tape slot.
    pub static fun tag(_ s: u64) -> u64 spec {
        effects no_alloc, no_recursion
        ensures result <= 15
    } { s >> 60 }
    /// Extracts the low 32-bit payload (source offset for scalars, next-slot index for containers).
    pub static fun low(_ s: u64) -> u64 spec {
        effects no_alloc, no_recursion
        ensures result <= 4_294_967_295
    } { s & 0xFFFF_FFFF }
    /// Extracts the 28-bit auxiliary payload (packed length/flags for scalars, child count for containers).
    pub static fun aux(_ s: u64) -> u64 spec {
        effects no_alloc, no_recursion
        ensures result <= 268_435_455
    } { (s >> 32) & 0x0FFF_FFFF }
    /// Extracts the 26-bit byte length of a scalar tape slot.
    pub static fun length(_ s: u64) -> u64 spec {
        effects no_alloc, no_recursion
        ensures result <= 67_108_863
    } { ((s >> 32) & 0x0FFF_FFFF) >> 2 }
    /// Extracts the 2-bit flag field of a scalar tape slot.
    pub static fun flags(_ s: u64) -> u64 spec {
        effects no_alloc, no_recursion
        ensures result <= 3
    } { ((s >> 32) & 0x0FFF_FFFF) & 3 }

    /// Index of the slot right after the value at `node` whose slot is `s` (O(1) subtree skip for containers).
    pub static fun next(after node: u64, _ s: u64) -> u64 spec {
        effects no_alloc, no_recursion
        requires node <= 4_294_967_295
    } {
        let t: u64 = s >> 60
        (t == 5 || t == 6) ? (s & 0xFFFF_FFFF) : node + 1
    }
}

/// Nesting-depth guard (AemiJSON `JSONNesting`): monotone deepest-depth watermark and the limit predicate (proven in Lean 4 upstream).
pub struct TapeDepth {
    /// Returns the updated maximum nesting depth watermark (`max(depth, deepest)`).
    pub static fun updateDeepest(depth: i64, deepest: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires depth >= 0 && deepest >= 0
        ensures result >= depth && result >= deepest
    } {
        depth > deepest ? depth : deepest
    }

    /// Returns `true` when the deepest observed depth exceeds `limit`.
    pub static fun isExceeding(deepest: i64, limit: i64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires deepest >= 0 && limit >= 0
        ensures result == (deepest > limit)
    } {
        deepest > limit
    }
}

test "TapeSlot pack/unpack round-trips scalars and containers" {
    let scalar: u64 = TapeSlot.packScalar(4, offset: 123_456, length: 789, flags: 1)
    let container: u64 = TapeSlot.packContainer(5, count: 3, next: 99)
    var ok: bool = TapeSlot.tag(scalar) == 4 && TapeSlot.low(scalar) == 123_456 && TapeSlot.length(scalar) == 789 && TapeSlot.flags(scalar) == 1
    ok = ok && TapeSlot.tag(container) == 5 && TapeSlot.aux(container) == 3 && TapeSlot.low(container) == 99
    ok = ok && TapeSlot.next(after: 7, scalar) == 8 && TapeSlot.next(after: 7, container) == 99
    expect(ok)
    expect(TapeDepth.updateDeepest(depth: 3, deepest: 5) == 5)
    expect(TapeDepth.isExceeding(deepest: 513, limit: 512))
    expect(!TapeDepth.isExceeding(deepest: 512, limit: 512))
}
