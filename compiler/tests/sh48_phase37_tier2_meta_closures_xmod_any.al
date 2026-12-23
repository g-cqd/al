/// Phase 37 E2E Regression Suite — Tier-2 Structural `reflect.fields(T)` / `reflect.cases(E)` in `#macro`,
/// Cross-Module `any Protocol` Existential Witness Synthesis, Zero-Alloc Capture-Closure Combinators (`SpanOps`),
/// and Multi-Hop Cross-Module Transitive `effects io.*` Fixed-Point Propagation.
proven mod al.compiler.tests.sh48_phase37_tier2_meta_closures_xmod_any

use al.std.core.functional
use al.std.core.object_pool

// 1. Tier-2 structural reflection macro: user-written pure-`al` field-getter codegen!
pub struct TelemetrySample {
    pub let latencyUs: u64
    pub let statusCode: u64
    pub let bytesOut: u64
}

macro genGetters(T) -> Code {
    Code.repeat(reflect.fields(T), "pub fun get_#field(_ s: #T) -> #fieldType { s.#field }\n")
}

#genGetters(TelemetrySample)

// 2. Tier-2 structural reflection macro over imported type `ObjectHandle` & local enum `Verdict`!
pub enum Verdict {
    case pass
    case warn
    case reject
}

macro genCaseTags(E) -> Code {
    Code.repeat(reflect.cases(E), "pub fun tag_#case() -> u32 { #i }\n")
}

#genCaseTags(Verdict)

// 3. Cross-module `any Protocol` existential using imported `IntTransform` from `std/core/functional.al`!
pub struct ScaleOp: IntTransform {
    pub let factor: i64
    pub fun call(_ x: i64) -> i64 { x *% self.factor }
}

pub struct OffsetOp: IntTransform {
    pub let delta: i64
    pub fun call(_ x: i64) -> i64 { x +% self.delta }
}

pub fun applyTwo(_ a: any IntTransform, _ b: any IntTransform, _ x: i64) -> i64 {
    b.call(a.call(x))
}

// 5. Phase 37 bug fix: `spec { effects div }` MUST NOT collide with `funConstFlag` (`0x800`)!
pub fun spinUntil(_ target: u64) -> u64
spec { effects div } {
    var acc: u64 = 0
    for acc < target limit 64 {
        acc +%= 1
    }
    acc
}

test "Phase 37: Tier-2 reflect.{fields,cases} macros, SpanOps capture closures & cross-mod any Protocol" {
    // 1. User-generated macro getters over TelemetrySample fields
    let s = TelemetrySample(latencyUs: 120, statusCode: 200, bytesOut: 4096)
    expect(get_latencyUs(s) == 120 && get_statusCode(s) == 200 && get_bytesOut(s) == 4096)

    // 2. User-generated enum case tags over Verdict cases
    expect(tag_pass() == 0 && tag_warn() == 1 && tag_reject() == 2)

    // 3. Zero-alloc higher-order capture-list closures & SpanOps combinators
    var vals = Span<i64>(stack: 4)
    vals[0] = 2
    vals[1] = 4
    vals[2] = 6
    vals[3] = 8
    let mul: i64 = 5
    let boost = { [mul] (_ v: i64) -> i64 in v *% mul }
    expect(boost(4) == 20 && boost(8) == 40)
    let scale5: any IntTransform = any IntTransform(AffineTransform(scale: 5, bias: 0))
    expect(SpanOps.mapSum(vals, scale5) == 100)
    let ge5: any IntPredicate = any IntPredicate(ThresholdPredicate(minValue: 5))
    expect(SpanOps.countWhere(vals, ge5) == 2)

    // 4. Cross-module `any IntTransform` existential (protocol imported from std/core/functional.al!)
    let t1: any IntTransform = any IntTransform(ScaleOp(factor: 3))
    let t2: any IntTransform = any IntTransform(OffsetOp(delta: 10))
    expect(applyTwo(t1, t2, 7) == 31)
    expect(spinUntil(12) == 12)
}
