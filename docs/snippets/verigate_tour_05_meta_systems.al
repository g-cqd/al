/// VeriGate Tour 5: Metaprogramming (`@derive(6)`, `@propertyWrapper`, `@resultBuilder`, `#macro`),
/// Concurrency (`actor`, `async`/`await`, `TaskGroup`, `@threadLocal`), SIMD, `constant_time` & `@export("C")`.
// al:region tour5_meta_systems
proven mod verigate.tour.systems

use al.std.concurrency.atomic
use al.std.concurrency.task
use al.std.intrinsics.simd
use al.std.ui.core.observation

macro mixTag(x) = x *% 0x9E37_79B9

macro makeScaler(name, k) -> Code {
    Code.quote("pub fun #name(_ v: i64) -> i64 { v *% #k }")
}

#makeScaler(scaleBy3, 3)

@threadLocal var workerCounter: u64 = 0

@derive(CaseIterable)
pub enum FlowState {
    case open
    case throttled
    case closed
}

@derive(OptionSet)
pub struct GatePerms {
    pub let rawValue: u64
}

@derive(Equatable, Hashable, Observable)
pub struct RouteSlot {
    pub var port: u64
    @ignored pub var cacheHint: u64
}

@propertyWrapper
pub struct ClampedBurst {
    pub var storage: i64
    pub let lo: i64
    pub let hi: i64

    pub init(wrappedValue: i64, lo: i64, hi: i64) {
        let v: i64 = wrappedValue < lo ? lo : (wrappedValue > hi ? hi : wrappedValue)
        ClampedBurst(storage: v, lo: lo, hi: hi)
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

@resultBuilder
pub struct WeightBuilder {
    pub static fun buildPartialBlock(first: i64) -> i64 { first }
    pub static fun buildPartialBlock(accumulated: i64, next: i64) -> i64 { accumulated +% next }
}

@WeightBuilder
pub fun defaultRouteScore() -> i64 {
    10
    20
    12
}

pub actor QuotaGate {
    var tokens: u64
    pub mutating fun take(cost: u64) -> bool {
        if self.tokens < cost { return false }
        self.tokens -= cost
        true
    }
}

pub async fun acquireOnce() -> bool {
    var gate = QuotaGate(tokens: 4)
    await gate.take(cost: 1)
}

pub fun parallelIngress() -> u64 {
    var total = Atomic<u64>(0)
    TaskGroup<u64>.run(workers: 4) { wid in
        let _ = total.fetchAdd(((wid as u64) + 1) * 5)
    }
    total.load()
}

pub fun blendTelemetry(_ prev: Simd4<f32>, _ cur: Simd4<f32>) -> Simd4<f32> {
    cur.fma(Simd4<f32>.splat(0.5), prev.mul(Simd4<f32>.splat(0.5)))
}

pub fun ctTagEqual(_ expected: u64, _ actual: u64) -> bool
spec { effects constant_time, no_alloc, no_recursion } {
    (expected ^ actual) == 0
}

@export("C")
pub fun verigateApiVersion() -> u32 { 1 }

async test "Tour 5: meta, actors, TaskGroup, @threadLocal, SIMD, CT & @export(C)" {
    @ClampedBurst(lo: 0, hi: 100) var burst: i64 = 50
    expect(burst == 50 && !$burst)
    burst = 200
    expect(burst == 100 && $burst)

    expect(#mixTag(2) == 0x1_3C6E_F372 && scaleBy3(7) == 21)
    expect(defaultRouteScore() == 42)
    expect(FlowState.caseCount() == 3 && GatePerms(rawValue: 1).union(GatePerms(rawValue: 2)).rawValue == 3)

    workerCounter +%= 1
    expect(workerCounter == 1)
    expect(await acquireOnce())
    expect(parallelIngress() == 50)

    let avg: Simd4<f32> = blendTelemetry(Simd4<f32>.splat(2.0), Simd4<f32>.splat(6.0))
    expect(avg.lane(0) == 4.0 && Simd.clmul64(3, 3) == 5)
    expect(ctTagEqual(0xCAFE, 0xCAFE) && verigateApiVersion() == 1)
}
// al:endregion tour5_meta_systems
