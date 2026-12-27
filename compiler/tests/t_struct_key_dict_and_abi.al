/// E2E Regression Suite — `Dictionary<StructKey, V>` & `Set<StructKey>` (`t615`),
/// Compact Exact-Size Register Struct ABI + `fastcc` (`t645` / W4), Register-Returned `throws(E)` (`t646` / W5),
/// and `SemaLayout`-Backed `reflect.cSizeOf` / `reflect.cAlignOf` / `@repr(C)` (`t673`).
proven mod al.compiler.tests.t_struct_key_dict_and_abi

use std.collections.dictionary
use std.collections.set

pub struct Point: Equatable, Hashable {
    pub var x: i64
    pub var y: i64
}

pub struct Tag1 {
    pub var id: u64
}

pub struct Vec4 {
    pub var a: i64
    pub var b: i64
    pub var c: i64
    pub var d: i64
}

@packed(le)
struct PackedHeader {
    pub var magic: u32
    pub var flags: u16
    pub var kind: u8
}

pub struct PlainMixed {
    pub var magic: u32
    pub var flags: u16
    pub var kind: u8
    pub var name: Str
    pub var data: Span<u8>
}

pub enum MathErr {
    case divZero
    case overflow
}

#assert(reflect.sizeOf(PackedHeader) == 7)
#assert(reflect.alignOf(PackedHeader) == 1)
#assert(reflect.cSizeOf(PlainMixed) == 32)
#assert(reflect.cAlignOf(PlainMixed) == 8)
#assert(reflect.layout(PlainMixed).cBytes == 32)
#assert(reflect.layout(PlainMixed).cAlign == 8)
#assert(reflect.cSizeOf(Point) == 16)
#assert(reflect.sizeOf(Point) == 16)

private fun makePoint(_ x: i64, _ y: i64) -> Point {
    Point(x: x, y: y)
}

private fun makeVec4(_ a: i64, _ b: i64, _ c: i64, _ d: i64) -> Vec4 {
    Vec4(a: a, b: b, c: c, d: d)
}

private fun lookupViaParam(_ d: inout Dictionary<Point, u64>, _ k: Point) -> u64 {
    d.getOr(k, fallback: 0)
}

private fun checkedDiv(_ a: i64, _ b: i64) throws(MathErr) -> i64 {
    if b == 0 { throw .divZero }
    a / b
}

private fun chainDiv(_ a: i64, _ b: i64) throws(MathErr) -> i64 {
    let q: i64 = try checkedDiv(a, b)
    q +% 1
}

test "Dictionary<Point, u64>, Set<Point>, and 1-word struct keys hash & lookup cleanly" {
    var d = Dictionary<Point, u64>()
    let p1: Point = makePoint(10, 20)
    let p2: Point = makePoint(20, 10)
    let p3: Point = makePoint(-5, 99)
    d.set(p1, 111)
    d.set(p2, 222)
    d.set(p3, 333)
    expect(d.getOr(p1, fallback: 0) == 111)
    expect(d.getOr(p2, fallback: 0) == 222)
    expect(d.getOr(p3, fallback: 0) == 333)
    // Order-sensitive FNV-1a distinguishes (10,20) from (20,10) and matches fresh identical Point
    expect(lookupViaParam(&d, makePoint(10, 20)) == 111)
    expect(lookupViaParam(&d, makePoint(20, 10)) == 222)
    expect(lookupViaParam(&d, makePoint(99, 99)) == 0)
    d.release()

    var s = Set<Point>()
    expect(s.insert(p1) && !s.insert(makePoint(10, 20)))
    expect(s.insert(p2) && s.contains(p1) && s.contains(p2) && !s.contains(p3))
    expect(s.remove(p1) && !s.contains(p1) && s.contains(p2))
    s.release()

    var d1 = Dictionary<Tag1, u64>()
    let tA = Tag1(id: 7)
    let tB = Tag1(id: 42)
    d1.set(tA, 700)
    d1.set(tB, 4200)
    expect(d1.getOr(tA, fallback: 0) == 700 && d1.getOr(tB, fallback: 0) == 4200)
    d1.release()
}

test "Compact exact-size register struct ABI (fastcc) & zero-global register throws(E)" {
    let v4: Vec4 = makeVec4(10, 20, 30, 40)
    expect(v4.a == 10 && v4.b == 20 && v4.c == 30 && v4.d == 40)

    var okRes: i64 = 0
    var errRes: i64 = 0
    do {
        okRes = try chainDiv(84, 2)
    } catch _e {
        okRes = -1
    }
    do {
        errRes = try chainDiv(84, 0)
    } catch e {
        errRes = e == .divZero ? 777 : -1
    }
    expect(okRes == 43 && errRes == 777)
}
