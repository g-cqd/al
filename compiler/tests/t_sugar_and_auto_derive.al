/// Exhaustive Self-Hosted Syntactic Sugar & Automatic Inline `@derive(Codable, Observable)` Test Suite (`proven`).
proven mod compiler.tests.t_sugar_and_auto_derive

use al.std.encoding.json.codec
use al.std.encoding.protobuf.codec
use al.std.ui.core.layout_cache
use al.std.ui.core.observation

/// Model exercising ZERO-STEP automatic `@derive(Codable, Observable)` + `@field(N)` + `@ObservationIgnored`.
@derive(Codable, Observable)
pub struct ReactiveCounter {
    @field(1) pub var value: i64
    @field(2) pub var step: u64
    @field(3) pub let enabled: bool
    @ObservationIgnored var renderCount: u64
}

/// Verified function exercising `+%=`, `-%=`, `*%=`, `<<=`, `>>=`, `|=`, `&=`, `^=`, and `guard ... else`.
pub fun sugarPipeline(_ seed: u64) -> u64
spec { effects no_alloc, no_recursion } {
    guard seed > 0 else {
        return 0
    }
    var x: u64 = seed
    x +%= 7
    x -%= 2
    x *%= 3
    x <<= 2
    x >>= 1
    x |= 0x0100
    x &= 0x0FFF
    x ^= 0x0001
    x
}

/// Verified function exercising `if let`, `guard let`, and `??` optional sugar.
pub fun unwrapAndDouble(_ opt: u64?, fallback: u64) -> u64
spec { effects no_alloc, no_recursion } {
    let base: u64 = opt ?? fallback
    guard let v = opt else {
        return base
    }
    if let w = opt {
        return v +% w
    }
    base
}

test "Compound wrapping/shift ops, guard/if-let/??, open slicing & defer work in proven mod" {
    // (5 + 7 - 2) * 3 = 30; << 2 = 120; >> 1 = 60; | 256 = 316; & 4095 = 316; ^ 1 = 317
    expect(sugarPipeline(0) == 0 && sugarPipeline(5) == 317)
    let noneVal: u64? = nil
    let someVal: u64? = 21
    expect(unwrapAndDouble(noneVal, fallback: 42) == 42)
    expect(unwrapAndDouble(someVal, fallback: 0) == 42)

    let data: Span<u64> = [10, 20, 30, 40, 50]
    let tail: Span<u64> = data[3..]
    let head: Span<u64> = data[..2]
    let incl: Span<u64> = data[..=2]
    expect(tail.count == 2 && tail[0] == 40 && tail[1] == 50)
    expect(head.count == 2 && head[0] == 10 && head[1] == 20)
    expect(incl.count == 3 && incl[2] == 30)

    var deferred: u64 = 0
    if true {
        defer { deferred +%= 10 }
        deferred +%= 5
    }
    expect(deferred == 15)
}

test "Zero-step automatic @derive(Codable, Observable) works natively with ObservationRegistrar, DirtyLayoutCache, JSON & Proto" {
    var model = ReactiveCounter(value: 10, step: 2, enabled: true, renderCount: 0)
    var reg = ObservationRegistrar()

    expect(ReactiveCounter.trackedFieldCount() == 3)
    // View 1 observes `value`, View 2 observes `step`
    reg.beginTracking()
    let v0: i64 = model.getValue(&reg)
    let maskVal: u64 = reg.endTracking()
    reg.beginTracking()
    let s0: u64 = model.getStep(&reg)
    let maskStep: u64 = reg.endTracking()
    expect(v0 == 10 && s0 == 2 && maskVal == ReactiveCounter.keyPathValue() && maskStep == ReactiveCounter.keyPathStep())

    // Equality early-cutoff: setting `value` to 10 is a no-op.
    model.setValue(10, &reg)
    expect(reg.currentVersion() == 0 && reg.dirtyFieldCount() == 0)

    // Mutate `value` -> invalidates ONLY View 1 (not View 2) via DirtyLayoutCache
    model.setValue(42, &reg)
    expect(reg.currentVersion() == 1 && reg.needsInvalidation(observedMask: maskVal) && !reg.needsInvalidation(observedMask: maskStep))

    var parents = Span<u32>(stack: 3)
    parents[0] = 0xFFFF_FFFF
    parents[1] = 0
    parents[2] = 0
    var viewMasks = Span<u64>(stack: 3)
    ObservationDependencyTable.recordViewDependencies(node: 1, observedMask: maskVal, &viewMasks)
    ObservationDependencyTable.recordViewDependencies(node: 2, observedMask: maskStep, &viewMasks)
    var dirtyBits = Span<u64>(stack: 64)
    DirtyLayoutCache.clearAll(&dirtyBits)
    let hits: usize = ObservationDependencyTable.propagateMutation(dirtyMask: reg.consumeDirty(), viewCount: 3, viewMasks, parents, &dirtyBits)
    expect(hits == 1 && DirtyLayoutCache.isDirty(node: 1, dirtyBits) && !DirtyLayoutCache.isDirty(node: 2, dirtyBits))

    // Co-derived JSON & Protobuf codecs work automatically with zero manual `al expand`!
    var je = JSONEncoder()
    model.encodeJson(&je)
    let expJson: Span<u8> = #"{"value":42,"step":2,"enabled":true,"renderCount":0}"#
    expect(je.asSubstring() == expJson)
    je.release()

    var pbuf = Span<u8>(stack: 64)
    let pn: usize = model.encodeProto(&pbuf)
    expect(pn > 4 && ProtoCodec.getSInt64(pbuf, length: pn, field: 1) == 42 && ProtoCodec.getVarint(pbuf, length: pn, field: 2) == 2)
}
