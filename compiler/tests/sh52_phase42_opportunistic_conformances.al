/// Phase 42 E2E Lock: Opportunistic Compiler-Inferred Conformances (`Equatable`, `Hashable`,
/// `Identifiable`, `Sendable`) with Branchless POD Word-Equality Optimization, Manual Override
/// Preservation, CT-6 `secret` Firewall, & Compile-Time `reflect.is*` Gates.
proven mod compiler.tests.sh52_phase42_opportunistic_conformances

use al.std.core.ops

/// Plain POD value struct — NO `: Equatable`, NO `: Hashable`, NO `: Sendable`, NO `@derive`!
/// Opportunistically gets branchless word-wise `==`/`!=`, inline register `hash(into:)`, and `Sendable`.
pub struct GridPos {
    pub let row: u32
    pub let col: u32
    pub let layer: u64
}

/// Plain entity struct with stored `id` — opportunistically `Identifiable`, `Equatable`, `Hashable`, `Sendable`!
pub struct OrderRecord {
    pub let id: u64
    pub let totalCents: u64
}

/// Manual `Equatable` & `Hashable` override — ignores `cachedTag`! Proves manual conformance ALWAYS wins.
pub struct CustomOrder: Equatable, Hashable {
    pub let orderId: u64
    pub let cachedTag: u64

    pub operator fun ==(self, _ other: CustomOrder) -> bool {
        self.orderId == other.orderId
    }

    pub fun hash(into hasher: inout Hasher) {
        hasher.combineU64(self.orderId)
    }
}

/// Manual `Identifiable` override — computes transformed `id()`! Proves manual `fun id()` ALWAYS wins.
pub struct CustomEntity: Identifiable {
    pub let rawId: u64

    pub fun id() -> u64 { self.rawId +% 1000 }
}

/// Non-Sendable & CT-6 negative-contrast structs inspected via compile-time `#assert(reflect.*)`.
pub struct SecretKeyBox {
    pub let key: secret u64
}

pub struct RawCursor {
    pub let ptr: *u8
}

pub struct BorrowedWindow {
    pub let bytes: Span<u8>
}

pub linear struct LinearLease {
    pub let fd: i32
    pub consuming fun release() {}
}

#assert(reflect.isSendable(GridPos))
#assert(reflect.isSendable(OrderRecord))
#assert(!reflect.isSendable(RawCursor))
#assert(!reflect.isSendable(BorrowedWindow))
#assert(!reflect.isSendable(LinearLease))

#assert(reflect.isEquatable(GridPos))
#assert(reflect.isHashable(GridPos))
#assert(!reflect.isEquatable(SecretKeyBox))
#assert(!reflect.isHashable(SecretKeyBox))
#assert(!reflect.isEquatable(LinearLease))

#assert(reflect.isIdentifiable(OrderRecord))
#assert(reflect.isIdentifiable(CustomEntity))
#assert(!reflect.isIdentifiable(GridPos))

/// Exported helper whose LLVM IR is verified to use branchless `xor` + `or` + `icmp eq ... 0` with 0 calls.
pub fun gridPosEqBranchless(_ a: GridPos, _ b: GridPos) -> bool {
    a == b
}

test "Phase 42: opportunistic Equatable (branchless POD), Hashable, Identifiable, Sendable & manual overrides" {
    let a = GridPos(row: 3, col: 7, layer: 2)
    let b = GridPos(row: 3, col: 7, layer: 2)
    let c = GridPos(row: 3, col: 8, layer: 2)
    expect(gridPosEqBranchless(a, b))
    expect(!gridPosEqBranchless(a, c))
    expect(a == b && a != c)

    var h1 = Hasher(k0: 11, k1: 29)
    var h2 = Hasher(k0: 11, k1: 29)
    var h3 = Hasher(k0: 11, k1: 29)
    a.hash(into: &h1)
    b.hash(into: &h2)
    c.hash(into: &h3)
    expect(h1.finalize() == h2.finalize())
    expect(h1.finalize() != h3.finalize())

    // Opportunistic Identifiable (`order.id()` directly extracts `order.id` with 0 call overhead!)
    let ord = OrderRecord(id: 4242, totalCents: 1999)
    let ord2 = OrderRecord(id: 4242, totalCents: 1999)
    expect(ord.id() == 4242)
    expect(ord == ord2)

    // Manual Equatable + Hashable override ALWAYS wins over opportunistic inference!
    let co1 = CustomOrder(orderId: 99, cachedTag: 1)
    let co2 = CustomOrder(orderId: 99, cachedTag: 999)
    expect(co1 == co2)
    var ch1 = Hasher(k0: 5, k1: 7)
    var ch2 = Hasher(k0: 5, k1: 7)
    co1.hash(into: &ch1)
    co2.hash(into: &ch2)
    expect(ch1.finalize() == ch2.finalize())

    // Manual Identifiable override ALWAYS wins over stored field!
    let ce = CustomEntity(rawId: 77)
    expect(ce.id() == 1077)
}
