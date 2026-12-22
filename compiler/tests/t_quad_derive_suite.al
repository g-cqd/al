/// End-to-End Test Suite for Full 4-Trait Auto-`@derive(Equatable, Hashable, Codable, Observable)` (`proven`).
proven mod compiler.tests.t_quad_derive_suite

use al.std.core.ops
use al.std.encoding.json.codec
use al.std.encoding.protobuf.codec
use al.std.ui.core.observation

/// Zero-field marker struct with `@derive(Equatable)` (must synthesize `==` returning `true`).
@derive(Equatable)
pub struct UnitMarker {}

/// Nested `@derive(Equatable, Hashable)` struct used inside an outer derived struct.
@derive(Equatable, Hashable)
pub struct Coord {
    pub let x: i32
    pub let y: i32
}

/// Full 4-trait `@derive(Equatable, Hashable, Codable, Observable)` model with `@field(N)` & `@ObservationIgnored`.
@derive(Equatable, Hashable, Codable, Observable)
pub struct PlayerState {
    @field(1) pub var id: u64
    @field(2) pub var hp: i64
    @field(3) pub let alive: bool
    @ObservationIgnored var frameScratch: u32
}

test "Zero-field Equatable, nested Equatable+Hashable, and full 4-trait auto-derive work seamlessly" {
    let u1 = UnitMarker()
    let u2 = UnitMarker()
    expect(u1 == u2 && !(u1 != u2))

    let c1 = Coord(x: -4, y: 9)
    let c2 = Coord(x: -4, y: 9)
    let c3 = Coord(x: -4, y: 10)
    expect(c1 == c2 && c1 != c3)
    var hc1 = Hasher(k0: 5, k1: 7)
    var hc2 = Hasher(k0: 5, k1: 7)
    var hc3 = Hasher(k0: 5, k1: 7)
    c1.hash(into: &hc1)
    c2.hash(into: &hc2)
    c3.hash(into: &hc3)
    expect(hc1.finalize() == hc2.finalize() && hc1.finalize() != hc3.finalize())

    var p1 = PlayerState(id: 99, hp: 100, alive: true, frameScratch: 1)
    let p2 = PlayerState(id: 99, hp: 100, alive: true, frameScratch: 1)
    let p3 = PlayerState(id: 99, hp: 50, alive: true, frameScratch: 1)
    expect(p1 == p2 && p1 != p3)

    var reg = ObservationRegistrar()
    expect(PlayerState.trackedFieldCount() == 3)
    reg.beginTracking()
    let hp0: i64 = p1.getHp(&reg)
    let mask: u64 = reg.endTracking()
    expect(hp0 == 100 && mask == PlayerState.keyPathHp())
    p1.setHp(100, &reg)
    expect(reg.currentVersion() == 0)
    p1.setHp(75, &reg)
    expect(reg.currentVersion() == 1 && reg.needsInvalidation(observedMask: mask))

    var je = JSONEncoder()
    p1.encodeJson(&je)
    let expected: Span<u8> = #"{"id":99,"hp":75,"alive":true,"frameScratch":1}"#
    expect(je.asSubstring() == expected)
    je.release()

    var pbuf = Span<u8>(stack: 64)
    let pn: usize = p1.encodeProto(&pbuf)
    expect(ProtoCodec.getVarint(pbuf, length: pn, field: 1) == 99 && ProtoCodec.getSInt64(pbuf, length: pn, field: 2) == 75)
}
