/// VeriGate Tour 3: Data & Non-Class Object Model — packed struct, enum, -> some Protocol,
/// linear struct, local struct, Box<T> & generational ObjectPool<T> / ObjectHandle.
// al:region tour3_objects
proven mod verigate.tour.objects

use al.std.core.box
use al.std.core.object_pool

/// Zero-padding wire header (6 bytes, 1-byte aligned).
pub packed struct PacketFrame {
    pub let version: u8
    pub let flags: u8
    pub let streamId: u32
}

pub protocol Metered {
    fun weight() -> u64
}

pub struct IngressRule: Metered {
    pub let cost: u64
    pub fun weight() -> u64 { self.cost }
}

/// Opaque return type (`-> some Protocol`): zero boxing, statically monomorphized dispatch.
pub fun defaultRule(cost: u64) -> some Metered {
    IngressRule(cost: cost)
}

/// Linear handle: compiler proves exact-once consumption via `release()`.
pub linear struct SessionLease {
    pub let id: u64
    pub consuming fun release() { let _ = self.id }
}

/// Non-escaping stack-bound view over a `Span<u8>`.
pub local struct PacketCursor {
    pub let bytes: Span<u8>
    pub var offset: usize

    pub fun remaining() -> usize {
        self.offset <= self.bytes.count ? (self.bytes.count - self.offset) : 0
    }
}

test "Tour 3: non-class object model — struct, -> some Protocol, linear, local, Box<T> & ObjectPool<T>" {
    let hdr = PacketFrame(version: 1, flags: 0b0011, streamId: 42)
    expect(hdr.streamId == 42)

    let rule = defaultRule(cost: 15)
    expect(rule.weight() == 15)

    let lease = SessionLease(id: 9)
    expect(lease.id == 9)
    lease.release()

    let data: Span<u8> = b"VG01"
    let cursor = PacketCursor(bytes: data, offset: 1)
    expect(cursor.remaining() == 3)

    // Single-owner heap allocation without `class` or GC: `Box<T>`
    var boxed = Box<u64>.create(77)
    expect(boxed.isValid() && boxed.get() == 77)
    boxed.set(88)
    expect(boxed.take() == 88)

    // Shared ABA-safe object identity without ARC cycles: `ObjectPool<T>` + `ObjectHandle`
    var pool = ObjectPool<u64>.create(capacity: 4)
    let h1: ObjectHandle = pool.insert(101)
    let h2: ObjectHandle = pool.insert(202)
    expect(pool.isLive(h1) && pool.getOr(h1, fallback: 0) == 101 && pool.getOr(h2, fallback: 0) == 202)
    expect(pool.remove(h1) && !pool.isLive(h1))
    let h3: ObjectHandle = pool.insert(303)
    expect(!pool.isLive(h1) && pool.isLive(h3) && pool.getOr(h3, fallback: 0) == 303)
    pool.release()
}
// al:endregion tour3_objects
