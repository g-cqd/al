/// Phase 36 E2E Regression Suite — Cross-Module `reflect.*` (`sizeOf`/`fieldCount`/`fieldName`/`caseName`/`isLinear`),
/// Cross-Module Transitive `effects io.*`, `Shared<T>` (`0` leaks), Explicit Capture-List Closures (`{ [a, b] in ... }`),
/// Value-Position `switch` / `do { try ... } catch` Sub-Expressions, and Zero-Vtable `any Protocol` Existentials.
proven mod al.compiler.tests.sh47_phase36_cross_caps_reflect_closures_any

use al.std.core.box
use al.std.core.object_pool
use al.std.core.shared
use al.std.io.stdio

// 1. Cross-module compile-time reflection on imported stdlib types
#assert(reflect.sizeOf(ObjectHandle) == 16)
#assert(reflect.alignOf(ObjectHandle) == 8)
#assert(reflect.isValueType(ObjectHandle))
#assert(reflect.hasField(ObjectHandle, "index"))
#assert(reflect.hasField(ObjectHandle, "generation"))
#assert(reflect.fieldCount(ObjectHandle) == 2)
#assert(reflect.fieldName(ObjectHandle, 0) == "index")
#assert(reflect.fieldName(ObjectHandle, 1) == "generation")
#assert(reflect.isLinear(Box))
#assert(reflect.isLinear(ObjectPool))
#assert(reflect.isLinear(Shared))

pub enum GateDecision {
    case allow
    case throttle
    case deny
}

#assert(reflect.caseCount(GateDecision) == 3)
#assert(reflect.caseName(GateDecision, 0) == "allow")
#assert(reflect.caseName(GateDecision, 1) == "throttle")
#assert(reflect.caseName(GateDecision, 2) == "deny")

// 2. Cross-module transitive `effects io.stdio` declaration
pub fun emitAuditLine(_ code: u64) -> u64
spec { effects io.stdio } {
    if code == 999_999 {
        IO.println("audit")
    }
    code
}

// 3. Throwing helper for value-position `do { try ... } catch`
pub enum ParseErr {
    case badInput
}

pub fun checkedHalf(_ x: i64) throws(ParseErr) -> i64 {
    if x < 0 {
        throw ParseErr.badInput
    }
    x / 2
}

pub fun addTwo(_ a: i64, _ b: i64) -> i64 { a +% b }

// 4. Explicit zero-vtable `any Protocol` existential container
pub protocol RateScorer {
    fun score(_ load: i64) -> i64
}

pub struct LinearScorer: RateScorer {
    pub let weight: i64
    pub fun score(_ load: i64) -> i64 { load *% self.weight }
}

pub struct BiasScorer: RateScorer {
    pub let bias: i64
    pub fun score(_ load: i64) -> i64 { load +% self.bias }
}

pub fun totalScore(_ first: any RateScorer, _ second: any RateScorer, _ load: i64) -> i64 {
    first.score(load) +% second.score(load)
}

test "Phase 36: Shared<T>, capturing closures, value-position switch/do, cross-mod reflect.* & any Protocol" {
    // Shared<T> cycle-free atomic refcounted sharing (0 leaks)
    let s1: Shared<u64> = Shared<u64>.create(42)
    let s2: Shared<u64> = s1.clone()
    expect(s1.strongCount() == 2 && s2.get() == 42)
    s2.release()
    expect(s1.strongCount() == 1 && s1.get() == 42)
    s1.release()

    // Explicit capture-list closure
    let scale: i64 = 3
    let bias: i64 = 7
    let affine = { [scale, bias] (_ x: i64) -> i64 in x *% scale +% bias }
    expect(affine(10) == 37 && affine(0) == 7)

    // Value-position switch & do/catch sub-expressions inside calls
    let k: i64 = 2
    let r1: i64 = addTwo(switch k { case 2 { 20 } default { 5 } }, 22)
    let r2: i64 = addTwo(do { try checkedHalf(40) } catch _ { 0 }, 2)
    let r3: i64 = addTwo(do { try checkedHalf(-4) } catch _ { 9 }, 1)
    expect(r1 == 42 && r2 == 22 && r3 == 10)

    // Zero-vtable existential `any RateScorer` dynamic dispatch & runtime type switching
    var active: any RateScorer = any RateScorer(LinearScorer(weight: 4))
    let secondary: any RateScorer = any RateScorer(BiasScorer(bias: 12))
    expect(totalScore(active, secondary, 5) == 37)
    active = any RateScorer(BiasScorer(bias: 100))
    expect(active.score(5) == 105)

    expect(emitAuditLine(7) == 7)
}
