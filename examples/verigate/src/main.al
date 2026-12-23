/// VeriGate — Verified Edge-Gateway Showcase App (`examples/verigate/src/main.al`).
///
/// End-to-end runnable `al` CLI demonstrating the unified Book & Tour feature surface:
///   - `packed struct PacketHeader` + zero-cost `#assert(reflect.{sizeOf,alignOf,hasField,caseCount,isLinear,isValueType})`
///   - `linear struct SessionLease`, `Box<u64>`, and generational `ObjectPool<u64>` / `ObjectHandle` (0 leaks)
///   - `@budget(maxTraps: 0, maxHeapAllocs: 0)` proven hot-path `clampBudget` & `routeFrame` (`switch` with `if`-guards)
///   - Protocol `Equatable`/`Hashable` + macro `@derive(Codable)`, `@propertyWrapper` (`ClampedPercent`), and `#macro(...)`
///   - `test "..."` block + `effects io.stdio` telemetry output via `IO.println`.
proven mod examples.verigate.main

use al.std.core.box
use al.std.core.object_pool
use al.std.core.ops
use al.std.encoding.json.codec
use al.std.encoding.protobuf.codec
use al.std.io.stdio

macro weightBoost(v) = (v *% 3) +% 1

/// Packed 6-byte wire header verified at compile time (`sizeOf == 6`, `alignOf == 1`).
pub packed struct PacketHeader {
    pub let version: u8
    pub let flags: u8
    pub let streamId: u32
}

/// Edge route target classes (`caseCount == 4`).
pub enum RouteAction {
    case drop
    case health
    case fastPath
    case telemetry
}

/// Value-type route snapshot with protocol `Equatable`/`Hashable` and macro `@derive(Codable)`.
@derive(Codable)
pub struct RouteRecord: Equatable, Hashable {
    @field(1) pub let streamId: u64
    @field(2) pub let priority: u64
    @field(3) pub let budgetMs: u64
}

/// Single-use linear session lease proving deterministic close on every control-flow path.
pub linear struct SessionLease {
    pub let id: u64
    pub let quota: u64

    /// Consumes the linear lease and returns its final quota receipt.
    pub consuming fun release() -> u64
    spec { effects no_alloc, no_recursion } {
        self.quota
    }
}

/// Property wrapper clamping a percentage gauge into `[lo, hi]` with `$projectedValue` saturation flag.
@propertyWrapper
pub struct ClampedPercent {
    pub var storage: i64
    pub let lo: i64
    pub let hi: i64

    pub init(wrappedValue: i64, lo: i64, hi: i64) {
        let v: i64 = wrappedValue < lo ? lo : (wrappedValue > hi ? hi : wrappedValue)
        ClampedPercent(storage: v, lo: lo, hi: hi)
    }

    pub var wrappedValue: i64 {
        get { self.storage }
        set {
            let v: i64 = newValue < self.lo ? self.lo : (newValue > self.hi ? self.hi : newValue)
            self.storage = v
        }
    }

    pub var projectedValue: bool {
        self.storage == self.lo || self.storage == self.hi
    }
}

/// Proven zero-alloc, zero-trap latency budget clamp (`0..=100 ms`).
@budget(maxTraps: 0, maxHeapAllocs: 0)
pub fun clampBudget(_ requestedMs: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires requestedMs <= 10_000
    ensures result <= 100
} {
    requestedMs <= 100 ? requestedMs : 100
}

/// Proven zero-alloc, zero-trap frame router using `switch` with `if`-guards and `#weightBoost`.
@budget(maxTraps: 0, maxHeapAllocs: 0)
pub fun routeFrame(version: u8, flags: u8, streamId: u32) -> u64
spec {
    effects no_alloc, no_recursion
    requires (streamId as u64) <= 100_000
    ensures result <= 400_000
} {
    let baseScore: u64 = #weightBoost(streamId as u64)
    switch version {
        case 2 if (flags & 1) != 0 { baseScore +% 100 }
        case 2 if (flags & 2) != 0 { baseScore +% 10 }
        case 1 { baseScore }
        default { 0 }
    }
}

/// Runs the generational `ObjectPool<u64>` + `Box<u64>` + linear `SessionLease` lifecycle cleanly.
pub fun runSessionPipeline() -> u64 {
    var pool = ObjectPool<u64>.create(capacity: 8)
    let h1: ObjectHandle = pool.insert(101)
    let h2: ObjectHandle = pool.insert(202)
    let v1: u64 = pool.getOr(h1, fallback: 0)
    let removed: bool = pool.remove(h1)
    let staleGone: bool = !pool.isLive(h1)
    let h3: ObjectHandle = pool.insert(303)
    let v2: u64 = pool.getOr(h2, fallback: 0)
    let v3: u64 = pool.getOr(h3, fallback: 0)
    pool.release()

    var boxed = Box<u64>.create(v1 +% v2 +% v3)
    let boxedSum: u64 = boxed.take()

    let lease = SessionLease(id: 7, quota: removed && staleGone ? boxedSum : 0)
    lease.release()
}

#assert(reflect.sizeOf(PacketHeader) == 6)
#assert(reflect.alignOf(PacketHeader) == 1)
#assert(reflect.hasField(PacketHeader, "streamId"))
#assert(!reflect.hasField(PacketHeader, "missingField"))
#assert(reflect.caseCount(RouteAction) == 4)
#assert(reflect.isLinear(SessionLease))
#assert(!reflect.isLinear(PacketHeader))
#assert(reflect.isValueType(PacketHeader))
#assert(reflect.isValueType(RouteAction))
#assert(reflect.policy(clampBudget) >= .proven)
#assert(reflect.effects(clampBudget).contains(.noAlloc))

test "VeriGate end-to-end: reflection, @budget routing, @propertyWrapper, @derive & zero-leak pool" {
    let hdr = PacketHeader(version: 2, flags: 1, streamId: 10)
    expect(hdr.version == 2 && hdr.streamId == 10)
    expect(clampBudget(42) == 42 && clampBudget(999) == 100)
    expect(routeFrame(version: 2, flags: 1, streamId: 10) == 131)
    expect(routeFrame(version: 2, flags: 2, streamId: 10) == 41)
    expect(routeFrame(version: 1, flags: 0, streamId: 10) == 31)
    expect(routeFrame(version: 9, flags: 0, streamId: 10) == 0)

    @ClampedPercent(lo: 0, hi: 100) var loadPct: i64 = 35
    expect(loadPct == 35 && !$loadPct)
    loadPct = 140
    expect(loadPct == 100 && $loadPct)

    let r1 = RouteRecord(streamId: 10, priority: 131, budgetMs: clampBudget(42))
    let r2 = RouteRecord(streamId: 10, priority: 131, budgetMs: 42)
    var h1 = Hasher(k0: 5, k1: 7)
    var h2 = Hasher(k0: 5, k1: 7)
    r1.hash(into: &h1)
    r2.hash(into: &h2)
    expect(r1 == r2 && h1.finalize() == h2.finalize())

    var je = JSONEncoder()
    r1.encodeJson(&je)
    let expectedJson: Span<u8> = #"{"streamId":10,"priority":131,"budgetMs":42}"#
    expect(je.asSubstring() == expectedJson)
    je.release()

    var pbuf = Span<u8>(stack: 64)
    let pn: usize = r1.encodeProto(&pbuf)
    expect(ProtoCodec.getVarint(pbuf, length: pn, field: 1) == 10 && ProtoCodec.getVarint(pbuf, length: pn, field: 2) == 131)

    expect(runSessionPipeline() == 606)
}

/// Entry point printing a crisp VeriGate edge-gateway telemetry summary (`effects io.stdio`).
pub fun main() -> i32
spec { effects io.stdio } {
    let budget: u64 = clampBudget(250)
    let score: u64 = routeFrame(version: 2, flags: 1, streamId: 10)
    let pipelineSum: u64 = runSessionPipeline()
    let rec = RouteRecord(streamId: 10, priority: score, budgetMs: budget)
    let ok: bool = budget == 100 && score == 131 && pipelineSum == 606 && rec.budgetMs == 100
    IO.println("VeriGate Edge-Gateway Telemetry")
    IO.println("  header  : PacketHeader (size=6B, align=1B, reflect verified)")
    IO.println("  budget  : clampBudget(250) = 100 ms (@budget maxTraps=0, maxHeapAllocs=0)")
    IO.println("  routing : routeFrame(v2, fast, #10) = 131")
    IO.println("  objects : ObjectPool + Box + SessionLease = 606 (0 leaks)")
    IO.println(ok ? "verigate: ALL PASS" : "verigate: FAIL")
    ok ? 0 : 1
}
