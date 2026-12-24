/// Phase 47 Round-2 Deep Adversarial Fortress E2E Lock:
/// - Declaration-order `OuterWrap` BEFORE `extend CustomInner { operator fun == }` honors manual `==` (R2-P0-5)
/// - Opportunistic `r.id()` returning nested struct `Key { hi, lo }` preserves exact field offsets (R2-P0-6)
/// - `AttrSynth` skips multi-line `/* case fake */` block comments AND honors explicit `= 200` raw values (R2-P1-2/3)
/// - Single-line structs work cleanly with recursive `#assert(reflect.isSendable(...))` (R2-P1-5)
proven mod compiler.tests.t_soundness_regressions_round2

use al.std.core.ops

/// Declared BEFORE `extend CustomInner` — `OuterEarly` MUST NOT keep a stale POD fast-path bit!
pub struct CustomInner {
    pub let id: u64
    pub let meta: u64
}

pub struct OuterEarly: Equatable {
    pub let inner: CustomInner
    pub let tag: u64
}

extend CustomInner {
    pub operator fun ==(self, _ other: CustomInner) -> bool {
        self.id == other.id
    }
}

/// Nested struct `id` field returned by opportunistic `r.id()` (verifies exact word 0 & word 1 offsets!).
pub struct Key {
    pub let hi: u64
    pub let lo: u64
}

pub struct Record {
    pub let id: Key
    pub let value: u64
}

/// Unit enum with multi-line block comment containing `case fake` AND explicit `= 200` / `= 404` raw values!
pub enum HttpStatus: CaseIterable, RawRepresentable {
    /*
       case fakeCommentedOut = 999
    */
    case ok = 200
    case created
    case notFound = 404
}

/// Single-line structs for `ReflectTraits` recursion!
pub struct SingleNoSend: ~Sendable { pub let x: u64 }
pub struct SingleOuterBad { pub let inner: SingleNoSend }
pub struct SinglePod { pub let a: i64 }
pub struct SingleOuterPod { pub let p: SinglePod }

#assert(!reflect.isSendable(SingleOuterBad))
#assert(reflect.isSendable(SingleOuterPod))
#assert(reflect.isEquatable(SingleOuterPod))

suite "Phase 47 — Round-2 Deep Adversarial Fortress" {
    test "OuterEarly declared BEFORE extend CustomInner honors CustomInner manual operator == (R2-P0-5)" {
        let a = OuterEarly(inner: CustomInner(id: 7, meta: 1), tag: 9)
        let b = OuterEarly(inner: CustomInner(id: 7, meta: 999), tag: 9)
        let c = OuterEarly(inner: CustomInner(id: 8, meta: 1), tag: 9)
        expect(a == b && a != c)
    }

    test "Opportunistic r.id() returning nested struct Key preserves hi (word 0) and lo (word 1) (R2-P0-6)" {
        let rec = Record(id: Key(hi: 3, lo: 4), value: 99)
        let k = rec.id()
        expect(k.hi == 3 && k.lo == 4)
        expect(rec.id().hi == 3 && rec.id().lo == 4)
    }

    test "AttrSynth skips /* case fake */ block comments and honors explicit = 200 / = 404 raw values (R2-P1-2/3)" {
        expect(HttpStatus.allCases.count == 3)
        expect(HttpStatus.allCases[0] == .ok)
        expect(HttpStatus.allCases[2] == .notFound)
        expect(HttpStatus.ok.rawValue == 200)
        expect(HttpStatus.created.rawValue == 201)
        expect(HttpStatus.notFound.rawValue == 404)
        if let s200 = HttpStatus(rawValue: 200) { expect(s200 == .ok) } else { expect(false) }
        if let s201 = HttpStatus(rawValue: 201) { expect(s201 == .created) } else { expect(false) }
        if let s404 = HttpStatus(rawValue: 404) { expect(s404 == .notFound) } else { expect(false) }
        let sBad: HttpStatus? = HttpStatus(rawValue: 999)
        expect(sBad == nil)
    }
}
