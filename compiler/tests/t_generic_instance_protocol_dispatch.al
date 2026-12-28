/// Verification suite for Wave 73 (`t1009`): Zero-Vtable Generic `<V: Protocol>` Instance Method Monomorphization.
///
/// Proves:
/// 1. Generic `<V: MyView>` free functions, multi-param / non-zero-index params, chained generics, and
///    struct static/instance methods calling `v.count()`, `v.at(i)`, computed property `v.tag`, protocol
///    default methods, and `V.weight()` monomorphize cleanly across multi-field conformers (`ViewA`, `ViewB`,
///    `extend ExtView: MyView`) for BOTH explicit `fn<ViewA>(va)` AND inferred `fn(vb)` call sites;
/// 2. Mutable `<M: MutView>(_ m: inout M, ...)` monomorphizes `mutating fun` calls in place with zero copies;
/// 3. Constant-time `@export("C")` entry point over `<V: MyView>` passes `PostRaCtCert` (`--cert-ct`) with 0 violations;
/// 4. Real `al.std.encoding.view` `StructuredView` & `StructuredMut` generics work seamlessly with imported
///    `JsonTapeView` (`local struct`) and `PlistView` (`linear struct`) with 0 leaks.
proven mod compiler.tests.t_generic_instance_protocol_dispatch

use al.std.core.bytes
use al.std.crypto.constant_time
use al.std.encoding.json.json
use al.std.encoding.plist.document
use al.std.encoding.view

pub protocol MyView {
    fun count() -> u32
    fun at(_ i: u32) -> u64
    var tag: u32 { get }
    static fun weight() -> u64
    fun doubleCount() -> u32 { self.count() *% 2 }
}

pub struct ViewA: MyView {
    pub let a: u64
    pub let b: u64
    pub fun count() -> u32 spec { effects constant_time, no_alloc, no_recursion } { 2 }
    pub fun at(_ i: u32) -> u64 spec { effects constant_time, no_alloc, no_recursion } {
        ConstantTime.select(i == 0, self.a, self.b)
    }
    pub var tag: u32 spec { effects constant_time, no_alloc, no_recursion } { 10 }
    pub static fun weight() -> u64 spec { effects constant_time, no_alloc, no_recursion } { 3 }
}

pub struct ViewB: MyView {
    pub let w0: u64
    pub let w1: u64
    pub let w2: u64
    pub let w3: u64
    pub fun count() -> u32 spec { effects constant_time, no_alloc, no_recursion } { 4 }
    pub fun at(_ i: u32) -> u64 spec { effects constant_time, no_alloc, no_recursion } {
        let lo: u64 = ConstantTime.select(i == 0, self.w0, self.w1)
        let hi: u64 = ConstantTime.select(i == 2, self.w2, self.w3)
        ConstantTime.select(i < 2, lo, hi)
    }
    pub var tag: u32 spec { effects constant_time, no_alloc, no_recursion } { 20 }
    pub static fun weight() -> u64 spec { effects constant_time, no_alloc, no_recursion } { 5 }
}

pub struct ExtView {
    pub let base: u64
}

extend ExtView: MyView {
    pub fun count() -> u32 { 1 }
    pub fun at(_ i: u32) -> u64 { self.base +% (i as u64) }
    pub var tag: u32 { 30 }
    pub static fun weight() -> u64 { 7 }
}

pub protocol MutView {
    mutating fun bump(_ d: u64)
    fun current() -> u64
}

pub struct CounterA: MutView {
    pub var n: u64
    pub mutating fun bump(_ d: u64) { self.n +%= d }
    pub fun current() -> u64 { self.n }
}

pub struct CounterB: MutView {
    pub var acc: u64
    pub var steps: u64
    pub mutating fun bump(_ d: u64) {
        self.acc +%= d *% 2
        self.steps +%= 1
    }
    pub fun current() -> u64 { self.acc *% 10 +% self.steps }
}

pub fun sumAll<V: MyView>(_ v: V) -> u64 {
    let n: u32 = v.count()
    var acc: u64 = (v.tag as u64) +% (v.doubleCount() as u64) +% V.weight()
    for i in 0..(n as usize) {
        acc +%= v.at(i as u32)
    }
    acc
}

pub fun sumChained<W: MyView>(_ w: W) -> u64 {
    sumAll(w) +% sumAll<W>(w)
}

pub fun sumPair<V: MyView>(_ a: V, _ b: V) -> u64 {
    a.at(0) +% b.at(0) +% (a.tag as u64)
}

pub fun biasedFirst<V: MyView>(_ bias: u64, _ v: V) -> u64 {
    bias +% v.at(0)
}

pub fun ctMixView<V: MyView>(_ v: V, _ idx: u32) -> u64
spec { effects constant_time, no_alloc, no_recursion } {
    (v.at(idx) ^ (v.tag as u64)) *% V.weight() +% (v.count() as u64)
}

pub struct ViewQuery {
    pub let bias: u64

    pub static fun total<V: MyView>(_ v: V) -> u64 {
        sumAll(v) +% 1
    }

    pub fun biasedTotal<V: MyView>(_ v: V) -> u64 {
        sumAll(v) +% self.bias
    }
}

pub fun bumpTwice<M: MutView>(_ m: inout M, _ d: u64) -> u64 {
    m.bump(d)
    m.bump(d)
    m.current()
}

pub fun genericRootKind<V: StructuredView>(_ v: V) -> DataKind {
    v.nodeKind(v.rootNode())
}

pub fun genericRootChildren<V: StructuredView>(_ v: V) -> usize {
    v.childCount(v.rootNode())
}

pub fun genericCopyKey<V: StructuredView>(_ v: V, key: Span<u8>, out: inout Span<u8>) -> usize {
    let child: u32 = v.childByKey(v.rootNode(), key: key)
    v.copyScalar(child, &out)
}

pub fun genericSetLabel<M: StructuredMut>(_ m: inout M, value: Span<u8>) -> bool {
    m.setString(m.rootNode(), key: b"Label", value: value)
}

@export("C")
pub fun ctGenericViewEntry(_ x: u64) -> u64
spec { effects constant_time, no_alloc, no_recursion } {
    ConstantTime.specBarrier()
    let va = ViewA(a: x ^ 0x11, b: x +% 7)
    let vb = ViewB(w0: x, w1: x +% 1, w2: x +% 2, w3: x +% 3)
    ctMixView<ViewA>(va, 0) ^ ctMixView(vb, 2)
}

suite "Wave 73 t1009: Generic <V: Protocol> Instance Method Monomorphization" {
    test "free, chained, multi-param, static/instance methods, computed props, defaults & inout mutating dispatch" {
        let va = ViewA(a: 10, b: 20)
        let vb = ViewB(w0: 1, w1: 2, w2: 3, w3: 4)
        let ev = ExtView(base: 100)
        // ViewA: tag(10) + doubleCount(4) + weight(3) + at(0)(10) + at(1)(20) = 47
        // ViewB: tag(20) + doubleCount(8) + weight(5) + 1+2+3+4 = 43
        // ExtView: tag(30) + doubleCount(2) + weight(7) + 100 = 139
        expect(sumAll<ViewA>(va) == 47 && sumAll(va) == 47)
        expect(sumAll<ViewB>(vb) == 43 && sumAll(vb) == 43)
        expect(sumAll<ExtView>(ev) == 139 && sumAll(ev) == 139)
        expect(sumChained<ViewA>(va) == 94 && sumChained(vb) == 86)
        expect(sumPair(va, ViewA(a: 5, b: 6)) == 25 && sumPair<ViewB>(vb, ViewB(w0: 9, w1: 0, w2: 0, w3: 0)) == 30)
        expect(biasedFirst(100, va) == 110 && biasedFirst<ViewB>(100, vb) == 101)
        expect(ViewQuery.total<ViewA>(va) == 48 && ViewQuery.total(vb) == 44)
        let q = ViewQuery(bias: 50)
        expect(q.biasedTotal<ViewA>(va) == 97 && q.biasedTotal(vb) == 93)

        var ca = CounterA(n: 5)
        var cb = CounterB(acc: 1, steps: 0)
        expect(bumpTwice<CounterA>(&ca, 7) == 19 && ca.n == 19)
        expect(bumpTwice(&cb, 5) == 212 && cb.acc == 21 && cb.steps == 2)
        expect(ctGenericViewEntry(42) == (((((42 ^ 0x11) ^ 10) *% 3) +% 2) ^ ((((42 +% 2) ^ 20) *% 5) +% 4)))
    }

    test "real std/encoding/view StructuredView & StructuredMut generics work with JsonTapeView and PlistView" {
        let jSrc: Span<u8> = b"{\"mode\":\"fast\",\"items\":[10,20,30]}"
        var tape = Span<u64>(stack: 32)
        var stk = Span<u32>(stack: 8)
        let _jr: u64 = JSONTape.parse(jSrc, &tape, &stk, maxDepth: 4)
        let jv = JsonTapeView(jSrc, tape)
        var out = Span<u8>(stack: 32)
        expect(genericRootKind<JsonTapeView>(jv) == .objectVal && genericRootKind(jv) == .objectVal)
        expect(genericRootChildren<JsonTapeView>(jv) == 2 && genericRootChildren(jv) == 2)
        expect(genericCopyKey(jv, key: b"mode", &out) == 4 && Bytes.equals(out, at: 0, len: 4, b"fast"))

        var pv = PlistView(PlistDocument.emptyDict())
        defer { pv.release() }
        expect(genericSetLabel(&pv, value: b"al.w73") && genericRootKind(pv) == .objectVal)
        expect(genericRootChildren<PlistView>(pv) == 1)
        expect(genericCopyKey<PlistView>(pv, key: b"Label", &out) == 6 && Bytes.equals(out, at: 0, len: 6, b"al.w73"))
    }
}
