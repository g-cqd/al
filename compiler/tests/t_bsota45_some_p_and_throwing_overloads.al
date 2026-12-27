/// Verification suite for Wave 60 (`t912` — BSOTA-45 Decision #10b + User Note #3):
/// 1. Zero-vtable monomorphized `some P` opaque parameters (`SE-0341`) across free functions,
///    chained forwarding, `inout some P`, multi-field conformers, `extend S: P`, struct static/instance
///    methods, `throws(E)` opaque functions, and `constant_time` (`PostRaCtCert` `--cert=ct`) entry points.
/// 2. Throwing vs non-throwing function & method overloads (`parse(s)` vs `try parse(s)`) in both
///    declaration orders, across free functions, struct static/instance methods, multi-arity/labeled
///    overloads, nested call disambiguation, `void`/`struct`/`Str` returns, and exhaustive `catch` switches.
proven mod compiler.tests.t_bsota45_some_p_and_throwing_overloads

use al.std.crypto.constant_time

pub enum ParseErr: u8 {
    case empty = 1
    case invalid = 2
    case negative = 3
}

pub protocol MyHash {
    fun finish(_ v: u64) -> u64
}

pub struct HashA: MyHash {
    pub let salt: u64
    pub fun finish(_ v: u64) -> u64
    spec { effects constant_time, no_alloc, no_recursion } {
        (v ^ self.salt) *% 3
    }
}

pub struct HashB: MyHash {
    pub let salt: u64
    pub let mult: u64
    pub let mask: u64
    pub fun finish(_ v: u64) -> u64
    spec { effects constant_time, no_alloc, no_recursion } {
        ((v +% self.salt) *% self.mult) ^ self.mask
    }
}

pub struct ExtHash {
    pub let bias: u64
}

extend ExtHash: MyHash {
    pub fun finish(_ v: u64) -> u64
    spec { effects constant_time, no_alloc, no_recursion } {
        (v +% self.bias) *% 5
    }
}

pub protocol AccumHash {
    mutating fun add(_ v: u64)
    fun current() -> u64
}

pub struct XorAccum: AccumHash {
    pub var acc: u64
    pub mutating fun add(_ v: u64) { self.acc = (self.acc ^ v) +% 1 }
    pub fun current() -> u64 { self.acc }
}

pub struct SumAccum: AccumHash {
    pub var acc: u64
    pub var count: u64
    pub mutating fun add(_ v: u64) {
        self.acc +%= v
        self.count +%= 1
    }
    pub fun current() -> u64 { self.acc *% 10 +% self.count }
}

pub fun mix(_ h: some MyHash, _ v: u64) -> u64
spec { effects constant_time, no_alloc, no_recursion } {
    h.finish(v)
}

pub fun mixTwice(_ h: some MyHash, _ v: u64) -> u64
spec { effects constant_time, no_alloc, no_recursion } {
    mix(h, mix(h, v))
}

pub fun feedTwo(_ h: inout some AccumHash, _ a: u64, _ b: u64) -> u64 {
    h.add(a)
    h.add(b)
    h.current()
}

pub fun checkedMix(_ h: some MyHash, _ v: u64) throws(ParseErr) -> u64 {
    if v == 0 {
        throw ParseErr.empty
    }
    h.finish(v)
}

pub struct Mixer {
    pub let bias: u64

    pub static fun mixStatic(_ h: some MyHash, _ v: u64) -> u64 {
        h.finish(v) +% 1
    }

    pub fun mixInst(_ h: some MyHash, _ v: u64) -> u64 {
        h.finish(v) +% self.bias
    }
}

@export("C")
pub fun ctOpaqueMixEntry(_ v: u64) -> u64
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    let a = HashA(salt: 0x1337)
    let b = HashB(salt: 11, mult: 7, mask: 0x5A5A)
    mixTwice(a, v) ^ mix(b, v)
}

// --- Part 2: Throwing vs Non-Throwing Function Overloads ---

// Order A: non-throwing declared first, throwing second (free functions).
pub fun parseNum(_ s: Str) -> i64 {
    if s == "" { return -1 }
    if s == "7" { return 7 }
    if s == "4" { return 4 }
    -2
}

pub fun parseNum(_ s: Str) throws(ParseErr) -> i64 {
    if s == "" { throw ParseErr.empty }
    if s == "7" { return 70 }
    if s == "4" { return 40 }
    throw ParseErr.invalid
}

// Order B: throwing declared first, non-throwing second (free functions).
pub fun parseRev(_ x: i64) throws(ParseErr) -> i64 {
    if x < 0 { throw ParseErr.negative }
    x +% 100
}

pub fun parseRev(_ x: i64) -> i64 {
    x < 0 ? 0 : (x +% 1)
}

// Multi-arity + labeled throwing vs non-throwing overloads.
pub fun fetchVal(_ x: i64) -> i64 { x +% 1 }
pub fun fetchVal(_ x: i64) throws(ParseErr) -> i64 {
    if x < 0 { throw ParseErr.negative }
    x +% 10
}
pub fun fetchVal(_ x: i64, scale: i64) -> i64 { x *% scale }
pub fun fetchVal(_ x: i64, scale: i64) throws(ParseErr) -> i64 {
    if scale == 0 { throw ParseErr.invalid }
    (x *% scale) +% 1000
}

// Void-returning, struct-returning, and Str-returning throwing vs non-throwing overloads.
pub fun checkVal(_ x: i64) { let _u: i64 = x }
pub fun checkVal(_ x: i64) throws(ParseErr) {
    if x < 0 { throw ParseErr.negative }
}

pub struct ParsedBox {
    pub let value: i64
    pub let strict: bool
}

pub fun makeBox(_ x: i64) -> ParsedBox {
    ParsedBox(value: x < 0 ? 0 : x, strict: false)
}

pub fun makeBox(_ x: i64) throws(ParseErr) -> ParsedBox {
    if x < 0 { throw ParseErr.negative }
    ParsedBox(value: x *% 2, strict: true)
}

pub fun labelFor(_ x: i64) -> Str {
    x < 0 ? "fallback" : "plain"
}

pub fun labelFor(_ x: i64) throws(ParseErr) -> Str {
    if x < 0 { throw ParseErr.negative }
    "checked"
}

pub fun guardNonZero(_ x: i64) -> i64 { x +% 50 }
pub fun guardNonZero(_ x: i64) throws(ParseErr) -> i64 {
    if x == 0 { throw ParseErr.empty }
    x *% 3
}

pub struct Parser {
    pub let offset: i64

    // Static method Order A: non-throwing first, throwing second.
    pub static fun decode(_ x: i64) -> i64 { x < 0 ? -1 : x }
    pub static fun decode(_ x: i64) throws(ParseErr) -> i64 {
        if x < 0 { throw ParseErr.negative }
        x +% 200
    }

    // Static method Order B: throwing first, non-throwing second.
    pub static fun decodeRev(_ x: i64) throws(ParseErr) -> i64 {
        if x == 0 { throw ParseErr.empty }
        x +% 300
    }
    pub static fun decodeRev(_ x: i64) -> i64 { x == 0 ? 99 : x }

    // Instance method Order A: non-throwing first, throwing second.
    pub fun eval(_ x: i64) -> i64 { self.offset +% x }
    pub fun eval(_ x: i64) throws(ParseErr) -> i64 {
        if x < 0 { throw ParseErr.negative }
        self.offset +% x +% 500
    }

    // Instance method Order B: throwing first, non-throwing second.
    pub fun evalRev(_ x: i64) throws(ParseErr) -> i64 {
        if x < 0 { throw ParseErr.invalid }
        self.offset +% x +% 700
    }
    pub fun evalRev(_ x: i64) -> i64 { self.offset -% x }
}

pub fun makeParser(_ off: i64) -> Parser {
    Parser(offset: off)
}

suite "BSOTA-45 Decision #10b (some P) & Throwing vs Non-Throwing Overloads (Wave 60 t912)" {
    test "monomorphized some P free, chained, multi-field, extend, inout, and struct methods" {
        let a = HashA(salt: 7)
        let b = HashB(salt: 11, mult: 5, mask: 0x3C)
        let e = ExtHash(bias: 13)
        expect(mix(a, 10) == a.finish(10))
        expect(mix(HashA(salt: 7), 10) == a.finish(10))
        expect(mix(b, 10) == b.finish(10))
        expect(mix(e, 10) == e.finish(10))
        expect(mixTwice(a, 10) == a.finish(a.finish(10)))
        expect(mixTwice(b, 10) == b.finish(b.finish(10)))
        expect(Mixer.mixStatic(a, 10) == a.finish(10) +% 1)
        expect(Mixer.mixStatic(b, 10) == b.finish(10) +% 1)
        let m = Mixer(bias: 42)
        expect(m.mixInst(a, 10) == a.finish(10) +% 42)
        expect(m.mixInst(b, 10) == b.finish(10) +% 42)
        var xa = XorAccum(acc: 3)
        var sa = SumAccum(acc: 10, count: 0)
        expect(feedTwo(&xa, 4, 9) == (((3 ^ 4) +% 1) ^ 9) +% 1)
        expect(feedTwo(&sa, 4, 9) == 232)
        expect(xa.acc == (((3 ^ 4) +% 1) ^ 9) +% 1 && sa.count == 2)
        var okMix: u64 = 0
        var caughtEmpty = false
        do { okMix = try checkedMix(b, 10) } catch _ { okMix = 0 }
        do { let _bad: u64 = try checkedMix(b, 0) } catch _ { caughtEmpty = true }
        expect(okMix == b.finish(10) && caughtEmpty)
        expect(ctOpaqueMixEntry(99) == (HashA(salt: 0x1337).finish(HashA(salt: 0x1337).finish(99)) ^ HashB(salt: 11, mult: 7, mask: 0x5A5A).finish(99)))
    }

    test "throwing vs non-throwing free function overloads in both declaration orders" {
        expect(parseNum("7") == 7)
        expect(parseNum("") == -1)
        expect(parseNum("x") == -2)
        var okV: i64 = 0
        var emptyCode: u8 = 0
        var invCode: u8 = 0
        do { okV = try parseNum("7") } catch _ { okV = -99 }
        do { let _x: i64 = try parseNum("") } catch err {
            switch err {
                case .empty { emptyCode = 1 }
                case .invalid { emptyCode = 2 }
                case .negative { emptyCode = 3 }
            }
        }
        do { let _x: i64 = try parseNum("z") } catch err {
            switch err {
                case .empty { invCode = 1 }
                case .invalid { invCode = 2 }
                case .negative { invCode = 3 }
            }
        }
        expect(okV == 70 && emptyCode == 1 && invCode == 2)
        // `try?` also disambiguates to the throwing overload (returning Optional<i64> instead of the non-throwing fallback):
        let optOk: i64? = try? parseNum("7")
        let optBad: i64? = try? parseNum("")
        expect((optOk ?? -1) == 70 && (optBad ?? -99) == -99)
        expect(parseRev(5) == 6 && parseRev(-3) == 0)
        var revOk: i64 = 0
        var revCaught = false
        do { revOk = try parseRev(5) } catch _ { revOk = -1 }
        do { let _r: i64 = try parseRev(-3) } catch _ { revCaught = true }
        expect(revOk == 105 && revCaught)
    }

    test "throwing vs non-throwing struct static/instance, multi-arity, nested, void/struct/Str overloads" {
        expect(Parser.decode(5) == 5 && Parser.decode(-1) == -1)
        expect(Parser.decodeRev(5) == 5 && Parser.decodeRev(0) == 99)
        let p = Parser(offset: 10)
        expect(p.eval(5) == 15 && p.eval(-2) == 8)
        expect(p.evalRev(5) == 5)
        var sOk: i64 = 0
        var srOk: i64 = 0
        var iOk: i64 = 0
        var irOk: i64 = 0
        var iCaught = false
        do { sOk = try Parser.decode(5) } catch _ { sOk = -1 }
        do { srOk = try Parser.decodeRev(5) } catch _ { srOk = -1 }
        do { iOk = try p.eval(5) } catch _ { iOk = -1 }
        do { irOk = try p.evalRev(5) } catch _ { irOk = -1 }
        do { let _x: i64 = try makeParser(10).eval(-1) } catch _ { iCaught = true }
        expect(sOk == 205 && srOk == 305 && iOk == 515 && irOk == 715 && iCaught)
        expect(((try? Parser.decode(5)) ?? -1) == 205 && ((try? Parser.decode(-1)) ?? -77) == -77)
        expect(((try? p.eval(5)) ?? -1) == 515 && ((try? p.eval(-1)) ?? -88) == -88)
        expect(fetchVal(4) == 5 && fetchVal(4, scale: 3) == 12)
        var f1: i64 = 0
        var f2: i64 = 0
        do { f1 = try fetchVal(4) } catch _ { f1 = -1 }
        do { f2 = try fetchVal(4, scale: 3) } catch _ { f2 = -1 }
        expect(f1 == 14 && f2 == 1012)
        // Nested disambiguation: inner `parseNum("x")` is non-throwing (-2), outer `try guardNonZero(-2)` is throwing (-6)!
        var nested1: i64 = 0
        var nested2: i64 = 0
        do { nested1 = try guardNonZero(parseNum("x")) } catch _ { nested1 = -99 }
        do { nested2 = try guardNonZero(try parseNum("4")) } catch _ { nested2 = -99 }
        expect(nested1 == -6 && nested2 == 120 && guardNonZero(4) == 54)
        // Void, compact struct, and Str throwing vs non-throwing overloads:
        checkVal(-5)
        var voidCaught = false
        do { try checkVal(-5) } catch _ { voidCaught = true }
        let bPlain: ParsedBox = makeBox(-5)
        var bStrict = ParsedBox(value: 0, strict: false)
        do { bStrict = try makeBox(9) } catch _ { bStrict = ParsedBox(value: -1, strict: false) }
        let lPlain: Str = labelFor(-1)
        var lStrict: Str = ""
        do { lStrict = try labelFor(1) } catch _ { lStrict = "err" }
        expect(voidCaught && bPlain.value == 0 && !bPlain.strict && bStrict.value == 18 && bStrict.strict)
        expect(lPlain == "fallback" && lStrict == "checked")
    }
}
