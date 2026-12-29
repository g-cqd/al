/// Wave 100 (`t1146` — `W100-B`) Verification Suite: High-Capacity Protocols, Generics & `some P` Monomorphization.
///
/// Proves 4x–16x raised monomorphization capacities well past the legacy 16-conformer cap:
/// 1. 28 distinct concrete `Scoreable` conformers (`C01..C28`) dispatched via `some Scoreable` (`evalSome`),
///    including inherited protocol default method `weighted()` (`self.score() *% Self.weight()`);
/// 2. All 28 conformers monomorphized through bounded generic function `<T: Scoreable>` (`evalGen`),
///    exercising both explicit `evalGen<Ck>(...)` and inferred `evalGen(ck)` call sites;
/// 3. All 24 conformers (`C01..C24`) monomorphized through generic struct `Boxed<T: Scoreable>`
///    with generic-typed field dispatch (`self.inner.score()`);
/// 4. 20 distinct `(some Scoreable, some Scoreable)` multi-opaque pairs across conformers past index 16.
proven mod compiler.tests.t_w100_high_capacity_generics_protos

pub protocol Scoreable {
    fun score() -> u64
    static fun weight() -> u64
}

extend Scoreable {
    pub fun weighted() -> u64 { self.score() *% Self.weight() }
}

pub struct C01: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 1 } }
pub struct C02: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 2 } }
pub struct C03: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 3 } }
pub struct C04: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 4 } }
pub struct C05: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 5 } }
pub struct C06: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 6 } }
pub struct C07: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 7 } }
pub struct C08: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 8 } }
pub struct C09: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 9 } }
pub struct C10: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 10 } }
pub struct C11: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 11 } }
pub struct C12: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 12 } }
pub struct C13: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 13 } }
pub struct C14: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 14 } }
pub struct C15: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 15 } }
pub struct C16: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 16 } }
pub struct C17: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 17 } }
pub struct C18: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 18 } }
pub struct C19: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 19 } }
pub struct C20: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 20 } }
pub struct C21: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 21 } }
pub struct C22: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 22 } }
pub struct C23: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 23 } }
pub struct C24: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 24 } }
pub struct C25: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 25 } }
pub struct C26: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 26 } }
pub struct C27: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 27 } }
pub struct C28: Scoreable { pub let v: u64
    pub fun score() -> u64 { self.v }
    pub static fun weight() -> u64 { 28 } }

pub struct Boxed<T: Scoreable> {
    pub let inner: T
    pub let bonus: u64
    pub fun total() -> u64 { self.inner.score() +% self.bonus }
}

pub fun evalSome(_ x: some Scoreable) -> u64 { x.weighted() }

pub fun evalGen<T: Scoreable>(_ x: T) -> u64 { x.score() *% T.weight() }

pub fun pairScore(_ a: some Scoreable, _ b: some Scoreable) -> u64 { a.score() +% b.score() }

fun sumSomeFirst14() -> u64 {
    evalSome(C01(v: 1)) +% evalSome(C02(v: 2)) +% evalSome(C03(v: 3)) +% evalSome(C04(v: 4)) +% evalSome(C05(v: 5)) +% evalSome(C06(v: 6)) +% evalSome(C07(v: 7))
        +% evalSome(C08(v: 8)) +% evalSome(C09(v: 9)) +% evalSome(C10(v: 10)) +% evalSome(C11(v: 11)) +% evalSome(C12(v: 12)) +% evalSome(C13(v: 13)) +% evalSome(C14(v: 14))
}

fun sumSomeLast14() -> u64 {
    evalSome(C15(v: 15)) +% evalSome(C16(v: 16)) +% evalSome(C17(v: 17)) +% evalSome(C18(v: 18)) +% evalSome(C19(v: 19)) +% evalSome(C20(v: 20)) +% evalSome(C21(v: 21))
        +% evalSome(C22(v: 22)) +% evalSome(C23(v: 23)) +% evalSome(C24(v: 24)) +% evalSome(C25(v: 25)) +% evalSome(C26(v: 26)) +% evalSome(C27(v: 27)) +% evalSome(C28(v: 28))
}

fun sumGenFirst14() -> u64 {
    evalGen<C01>(C01(v: 1)) +% evalGen<C02>(C02(v: 2)) +% evalGen<C03>(C03(v: 3)) +% evalGen<C04>(C04(v: 4)) +% evalGen<C05>(C05(v: 5)) +% evalGen<C06>(C06(v: 6)) +% evalGen<C07>(C07(v: 7))
        +% evalGen(C08(v: 8)) +% evalGen(C09(v: 9)) +% evalGen(C10(v: 10)) +% evalGen(C11(v: 11)) +% evalGen(C12(v: 12)) +% evalGen(C13(v: 13)) +% evalGen(C14(v: 14))
}

fun sumGenLast14() -> u64 {
    evalGen<C15>(C15(v: 15)) +% evalGen<C16>(C16(v: 16)) +% evalGen<C17>(C17(v: 17)) +% evalGen<C18>(C18(v: 18)) +% evalGen<C19>(C19(v: 19)) +% evalGen<C20>(C20(v: 20)) +% evalGen<C21>(C21(v: 21))
        +% evalGen(C22(v: 22)) +% evalGen(C23(v: 23)) +% evalGen(C24(v: 24)) +% evalGen(C25(v: 25)) +% evalGen(C26(v: 26)) +% evalGen(C27(v: 27)) +% evalGen(C28(v: 28))
}

fun sumBoxedFirst12() -> u64 {
    let b01: Boxed<C01> = Boxed(inner: C01(v: 1), bonus: 10)
    let b02: Boxed<C02> = Boxed(inner: C02(v: 2), bonus: 10)
    let b03: Boxed<C03> = Boxed(inner: C03(v: 3), bonus: 10)
    let b04: Boxed<C04> = Boxed(inner: C04(v: 4), bonus: 10)
    let b05: Boxed<C05> = Boxed(inner: C05(v: 5), bonus: 10)
    let b06: Boxed<C06> = Boxed(inner: C06(v: 6), bonus: 10)
    let b07: Boxed<C07> = Boxed(inner: C07(v: 7), bonus: 10)
    let b08: Boxed<C08> = Boxed(inner: C08(v: 8), bonus: 10)
    let b09: Boxed<C09> = Boxed(inner: C09(v: 9), bonus: 10)
    let b10: Boxed<C10> = Boxed(inner: C10(v: 10), bonus: 10)
    let b11: Boxed<C11> = Boxed(inner: C11(v: 11), bonus: 10)
    let b12: Boxed<C12> = Boxed(inner: C12(v: 12), bonus: 10)
    b01.total() +% b02.total() +% b03.total() +% b04.total() +% b05.total() +% b06.total()
        +% b07.total() +% b08.total() +% b09.total() +% b10.total() +% b11.total() +% b12.total()
}

fun sumBoxedLast12() -> u64 {
    let b13: Boxed<C13> = Boxed(inner: C13(v: 13), bonus: 10)
    let b14: Boxed<C14> = Boxed(inner: C14(v: 14), bonus: 10)
    let b15: Boxed<C15> = Boxed(inner: C15(v: 15), bonus: 10)
    let b16: Boxed<C16> = Boxed(inner: C16(v: 16), bonus: 10)
    let b17: Boxed<C17> = Boxed(inner: C17(v: 17), bonus: 10)
    let b18: Boxed<C18> = Boxed(inner: C18(v: 18), bonus: 10)
    let b19: Boxed<C19> = Boxed(inner: C19(v: 19), bonus: 10)
    let b20: Boxed<C20> = Boxed(inner: C20(v: 20), bonus: 10)
    let b21: Boxed<C21> = Boxed(inner: C21(v: 21), bonus: 10)
    let b22: Boxed<C22> = Boxed(inner: C22(v: 22), bonus: 10)
    let b23: Boxed<C23> = Boxed(inner: C23(v: 23), bonus: 10)
    let b24: Boxed<C24> = Boxed(inner: C24(v: 24), bonus: 10)
    b13.total() +% b14.total() +% b15.total() +% b16.total() +% b17.total() +% b18.total()
        +% b19.total() +% b20.total() +% b21.total() +% b22.total() +% b23.total() +% b24.total()
}

test "W100-B: 28 conformers dispatch through some Scoreable with default methods" {
    // sum_{k=1}^{28} k^2 = 28 * 29 * 57 / 6 = 7714
    let total: u64 = sumSomeFirst14() +% sumSomeLast14()
    expect(total == 7714)
}

test "W100-B: 28 conformers monomorphize through <T: Scoreable> explicit and inferred" {
    let total: u64 = sumGenFirst14() +% sumGenLast14()
    expect(total == 7714)
}

test "W100-B: 24 conformers monomorphize through generic struct Boxed<T: Scoreable>" {
    // sum_{k=1}^{24} (k + 10) = 300 + 240 = 540
    let total: u64 = sumBoxedFirst12() +% sumBoxedLast12()
    expect(total == 540)
}

test "W100-B: 20 distinct multi-opaque (some Scoreable, some Scoreable) pairs past legacy 16 cap" {
    var acc: u64 = 0
    acc +%= pairScore(C01(v: 1), C17(v: 17))
    acc +%= pairScore(C02(v: 2), C18(v: 18))
    acc +%= pairScore(C03(v: 3), C19(v: 19))
    acc +%= pairScore(C04(v: 4), C20(v: 20))
    acc +%= pairScore(C05(v: 5), C21(v: 21))
    acc +%= pairScore(C06(v: 6), C22(v: 22))
    acc +%= pairScore(C07(v: 7), C23(v: 23))
    acc +%= pairScore(C08(v: 8), C24(v: 24))
    acc +%= pairScore(C09(v: 9), C25(v: 25))
    acc +%= pairScore(C10(v: 10), C26(v: 26))
    acc +%= pairScore(C11(v: 11), C27(v: 27))
    acc +%= pairScore(C12(v: 12), C28(v: 28))
    acc +%= pairScore(C17(v: 17), C01(v: 1))
    acc +%= pairScore(C18(v: 18), C02(v: 2))
    acc +%= pairScore(C19(v: 19), C03(v: 3))
    acc +%= pairScore(C20(v: 20), C04(v: 4))
    acc +%= pairScore(C21(v: 21), C05(v: 5))
    acc +%= pairScore(C22(v: 22), C06(v: 6))
    acc +%= pairScore(C23(v: 23), C07(v: 7))
    acc +%= pairScore(C24(v: 24), C08(v: 8))
    // First 12 pairs: sum(1..12) + sum(17..28) = 78 + 270 = 348
    // Next 8 pairs: sum(17..24) + sum(1..8) = 164 + 36 = 200
    expect(acc == 548)
}
