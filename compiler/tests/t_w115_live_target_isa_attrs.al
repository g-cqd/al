/// Wave 115 (`t1220` / `W115-A`): Live `@target(crc32|dotprod|i8mm|bf16|fhm|sme2)` & `comptime` `#assert(Target.has*)` End-to-End Tests.
proven mod compiler.tests.t_w115_live_target_isa_attrs

// Compile-time #assert folding for all 6 new ARMv8.2-v9.2 predicates (cross-target safe!)
#assert(Target.hasCrc32 == Target.hasNeon)
#assert(Target.hasI8mm == 0)
#assert(Target.hasBf16 == 0)
#assert(Target.hasSme2 == 0)

/// Multi-version `@target(crc32)` + `@target(scalar)` pair: selects `crc32` on ARM64, `scalar` on x86-64/WASM32.
@target(crc32)
pub fun checksumVariantTag(_ x: u32) -> u32 spec { effects no_alloc, no_recursion } { x +% 100 }

@target(scalar)
pub fun checksumVariantTag(_ x: u32) -> u32 spec { effects no_alloc, no_recursion } { x +% 1 }

/// Multi-version `@target(dotprod)` + `@target(scalar)` pair: selects `dotprod` on Apple Silicon ARM64, `scalar` on Linux/x86-64/WASM32.
@target(dotprod)
pub fun dotprodVariantTag(_ x: u32) -> u32 spec { effects no_alloc, no_recursion } { x +% 200 }

@target(scalar)
pub fun dotprodVariantTag(_ x: u32) -> u32 spec { effects no_alloc, no_recursion } { x +% 2 }

/// Multi-version `@target(fhm)` + `@target(scalar)` pair: selects `fhm` on Apple Silicon ARM64, `scalar` elsewhere.
@target(fhm)
pub fun fhmVariantTag(_ x: u32) -> u32 spec { effects no_alloc, no_recursion } { x +% 300 }

@target(scalar)
pub fun fhmVariantTag(_ x: u32) -> u32 spec { effects no_alloc, no_recursion } { x +% 3 }

/// Opt-in ARMv8.6/ARMv9.2 `@target(i8mm)` / `@target(bf16)` / `@target(sme2)` fall back cleanly to `@target(scalar)` on baseline targets.
@target(i8mm)
pub fun i8mmVariantTag(_ x: u32) -> u32 spec { effects no_alloc, no_recursion } { x +% 400 }

@target(scalar)
pub fun i8mmVariantTag(_ x: u32) -> u32 spec { effects no_alloc, no_recursion } { x +% 4 }

@target(bf16)
pub fun bf16VariantTag(_ x: u32) -> u32 spec { effects no_alloc, no_recursion } { x +% 500 }

@target(scalar)
pub fun bf16VariantTag(_ x: u32) -> u32 spec { effects no_alloc, no_recursion } { x +% 5 }

@target(sme2)
pub fun sme2VariantTag(_ x: u32) -> u32 spec { effects no_alloc, no_recursion } { x +% 600 }

@target(scalar)
pub fun sme2VariantTag(_ x: u32) -> u32 spec { effects no_alloc, no_recursion } { x +% 6 }

/// Struct-method `@target(crc32)` + `@target(scalar)` dispatch.
pub struct IsaProbe: Sendable {
    @target(crc32)
    pub static fun tag() -> u32 spec { effects no_alloc, no_recursion } { 77 }

    @target(scalar)
    pub static fun tag() -> u32 spec { effects no_alloc, no_recursion } { 11 }
}

suite "W115-A: Live @target(crc32|dotprod|fhm|i8mm|bf16|sme2) Dispatch & comptime Target.has* Folding" {
    test "1. Live @target(crc32|dotprod|fhm) + @target(scalar) select ARM64/Darwin variants on macOS ARM64 and scalar fallbacks cleanly" {
        let expectCrc: u32 = Target.arch == .arm64 ? 105 : 6
        let expectDot: u32 = (Target.arch == .arm64 && Target.os != .linux) ? 205 : 7
        let expectFhm: u32 = (Target.arch == .arm64 && Target.os != .linux) ? 305 : 8
        expect(checksumVariantTag(5) == expectCrc)
        expect(dotprodVariantTag(5) == expectDot)
        expect(fhmVariantTag(5) == expectFhm)
        expect(IsaProbe.tag() == (Target.arch == .arm64 ? 77 : 11))
    }

    test "2. Opt-in @target(i8mm|bf16|sme2) fall back cleanly to @target(scalar) & compile-time Target.has* guards fold cleanly" {
        expect(i8mmVariantTag(5) == 9)
        expect(bf16VariantTag(5) == 10)
        expect(sme2VariantTag(5) == 11)
        var crcHit = false
        var dotHit = false
        var fhmHit = false
        var i8Hit = false
        var bfHit = false
        var sme2Hit = false
        if Target.hasCrc32 { crcHit = true }
        if Target.hasDotprod { dotHit = true }
        if Target.hasFhm { fhmHit = true }
        if Target.hasI8mm { i8Hit = true }
        if Target.hasBf16 { bfHit = true }
        if Target.hasSme2 { sme2Hit = true }
        expect(crcHit == (Target.arch == .arm64))
        expect(dotHit == (Target.arch == .arm64 && Target.os != .linux))
        expect(fhmHit == (Target.arch == .arm64 && Target.os != .linux))
        expect(!i8Hit && !bfHit && !sme2Hit)
    }
}
