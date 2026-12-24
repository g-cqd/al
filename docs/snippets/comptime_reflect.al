/// Executable Phase 32 showcase: zero-cost compile-time `#assert(...)` and `reflect.*` contracts.
// al:region reflect_asserts
proven mod docs.snippets.comptime_reflect

pub packed struct WireHeader {
    pub let tag: u8
    pub let payload: u64
}

@budget(maxTraps: 0)
pub fun pureKernel(_ a: i64) -> i64
spec {
    effects no_alloc, no_recursion
} {
    a *% a
}

#assert(reflect.policy(pureKernel) >= .proven)
#assert(!reflect.effects(pureKernel).contains(.unsafe))
#assert(reflect.effects(pureKernel).contains(.noAlloc))
#assert(reflect.effects(pureKernel).isTotal)
#assert(reflect.layout(WireHeader).bytes == 9)
#assert(reflect.layout(WireHeader).bits == 72)
#assert(reflect.layout(WireHeader).fieldCount == 2)
#assert(reflect.layout(WireHeader).isPacked)
#assert(reflect.typeName(WireHeader) == "WireHeader")
// al:endregion reflect_asserts

test "Phase 32 pureKernel executes cleanly" {
    expect(pureKernel(7) == 49)
}
