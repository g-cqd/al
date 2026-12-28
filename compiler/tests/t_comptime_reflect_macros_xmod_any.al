/// E2E Regression Suite — Tier-2 Structural `reflect.fields(T)` / `reflect.cases(E)` in `#macro`,
/// Cross-Module `any Protocol` Existential Witness Synthesis (`al.std.core.protocols.CustomStringConvertible`),
/// Zero-Alloc Capture-List Closures + Direct Capture-Fused Pipelines, and `spec { effects div }`.
proven mod al.compiler.tests.t_comptime_reflect_macros_xmod_any

use al.std.core.object_pool
use al.std.core.protocols

// 1. Tier-2 structural reflection macro: user-written `al` field-getter codegen!
pub struct TelemetrySample {
    pub let latencyUs: u64
    pub let statusCode: u64
    pub let bytesOut: u64
}

macro genGetters(T) -> Code {
    Code.repeat(reflect.fields(T), "pub fun get_#field(_ s: #T) -> #fieldType { s.#field }\n")
}

#genGetters(TelemetrySample)

// 2. Tier-2 structural reflection macro over local enum `Verdict`!
pub enum Verdict {
    case pass
    case warn
    case reject
}

macro genCaseTags(E) -> Code {
    Code.repeat(reflect.cases(E), "pub fun tag_#case() -> u32 { #i }\n")
}

#genCaseTags(Verdict)

// 3. Cross-module `any Protocol` existential using imported `CustomStringConvertible` from `std/core/protocols.al`!
pub struct ScaleTag: CustomStringConvertible {
    pub let factor: i64
    pub fun description() -> Str { self.factor == 3 ? "scale3" : "scaleN" }
}

pub struct OffsetTag: CustomStringConvertible {
    pub let delta: i64
    pub fun description() -> Str { self.delta == 10 ? "off10" : "offN" }
}

pub fun firstByteOf(_ item: any CustomStringConvertible) -> u8 {
    let s: Str = item.description()
    (s as *u8)[0]
}

// 4. Local protocol existential & composition
pub protocol LocalOp {
    fun apply(_ x: i64) -> i64
}

pub struct ScaleOp: LocalOp {
    pub let factor: i64
    pub fun apply(_ x: i64) -> i64 { x *% self.factor }
}

pub struct OffsetOp: LocalOp {
    pub let delta: i64
    pub fun apply(_ x: i64) -> i64 { x +% self.delta }
}

pub fun applyTwo(_ a: any LocalOp, _ b: any LocalOp, _ x: i64) -> i64 {
    b.apply(a.apply(x))
}

// 5. Regression: `spec { effects div }` MUST NOT collide with `funConstFlag` (`0x800`)!
pub fun spinUntil(_ target: u64) -> u64
spec { effects div } {
    var acc: u64 = 0
    while acc < target limit 64 { acc +%= 1 }
    acc
}

test "Tier-2 reflect.{fields,cases} macros, capture closures, direct pipelines & cross-mod any Protocol" {
    // 1. User-generated macro getters over TelemetrySample fields
    let s = TelemetrySample(latencyUs: 120, statusCode: 200, bytesOut: 4096)
    expect(get_latencyUs(s) == 120 && get_statusCode(s) == 200 && get_bytesOut(s) == 4096)

    // 2. User-generated enum case tags over Verdict cases
    expect(tag_pass() == 0 && tag_warn() == 1 && tag_reject() == 2)

    // 3. Zero-alloc capture-list closures & direct capture-fused Span pipelines
    let vals: Span<i64> = [2, 4, 6, 8]
    let mul: i64 = 5
    let boost = { [mul] (_ v: i64) -> i64 in v *% mul }
    expect(boost(4) == 20 && boost(8) == 40)
    let mappedSum: i64 = vals.map { $0 *% mul }.sum()
    let ge5Count: usize = vals.filter { $0 >= mul }.count()
    expect(mappedSum == 100 && ge5Count == 2)

    // 4. Cross-module `any CustomStringConvertible` (imported from std/core/protocols.al!) & local `any LocalOp`
    let c1: any CustomStringConvertible = any CustomStringConvertible(ScaleTag(factor: 3))
    let c2: any CustomStringConvertible = any CustomStringConvertible(OffsetTag(delta: 10))
    expect(firstByteOf(c1) == 's' && firstByteOf(c2) == 'o')

    let t1: any LocalOp = any LocalOp(ScaleOp(factor: 3))
    let t2: any LocalOp = any LocalOp(OffsetOp(delta: 10))
    expect(applyTwo(t1, t2, 7) == 31)
    expect(spinUntil(12) == 12)
}
