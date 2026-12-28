/// End-to-End Runtime & Leak Regression Suite for Native Multi-Word Value Structs in `Array<T>` (`t1010`).
///
/// Verifies 2-word (`Point`), 3-word (`SpanEdit`), and 4-word (`Rect4`) non-linear value structs in
/// `Array<T>` and `[T]`: empty/capacity/literal construction, exponential reallocation across 50 appends,
/// `arr[i].field`, `arr[i] = val`, `.get(i)`, `.set(i, val)`, `.popOr(fb)`, `for x in arr`,
/// passing `Array<Point>` by value to helper functions, and 0 memory leaks under `--sanitize=all --check-leaks`.
proven mod compiler.tests.t_array_multiword_struct

use std.collections.array

pub struct Point {
    pub x: i64
    pub y: i64
}

pub struct SpanEdit {
    pub start: usize
    pub end: usize
    pub kind: u32
}

pub struct Rect4 {
    pub x: f64
    pub y: f64
    pub w: f64
    pub h: f64
}

pub struct Big5 {
    pub a: i64
    pub b: i64
    pub c: i64
    pub d: i64
    pub e: i64
}

pub struct Tag1 {
    pub v: i64
}

pub fun makePoint(_ x: i64, _ y: i64) -> Point {
    Point(x: x, y: y)
}

pub fun makeBig5(_ seed: i64) -> Big5 {
    Big5(a: seed, b: seed * 2, c: seed * 3, d: seed * 4, e: seed * 5)
}

pub fun sumPoints(_ pts: Array<Point>) -> i64 {
    var acc: i64 = 0
    for i in 0..pts.count {
        let p: Point = pts[i]
        acc += p.x * 10 + p.y
    }
    acc
}

pub fun sumPointsForIn(_ pts: Array<Point>) -> i64 {
    var acc: i64 = 0
    for p in pts {
        acc += p.x + p.y
    }
    acc
}

test "Array<Point> 2-word struct append, growth, get, set, subscript, popOr, for-in, 0 leaks" {
    var pts = Array<Point>()
    for i in 0..50 {
        let xi = i as i64
        pts.append(Point(x: xi * 3 + 1, y: xi * 7 - 5))
    }
    expect(pts.count == 50)
    for i in 0..50 {
        let xi = i as i64
        let p: Point = pts[i]
        expect(p.x == xi * 3 + 1 && p.y == xi * 7 - 5)
        expect(pts.get(i).x == xi * 3 + 1 && pts.get(i).y == xi * 7 - 5)
    }
    pts[10] = Point(x: 999, y: -42)
    pts.set(11, Point(x: 1234, y: 5678))
    expect(pts[10].x == 999 && pts[10].y == -42)
    expect(pts.get(11).x == 1234 && pts.get(11).y == 5678)
    var sumLoop: i64 = 0
    for p in pts {
        sumLoop += p.x + p.y
    }
    expect(sumLoop == sumPointsForIn(pts))
    let popped: Point = pts.popOr(Point(x: -1, y: -1))
    expect(pts.count == 49 && popped.x == 49 * 3 + 1 && popped.y == 49 * 7 - 5)
    pts.clear()
    expect(pts.isEmpty)
    let fb: Point = pts.popOr(Point(x: 77, y: 88))
    expect(fb.x == 77 && fb.y == 88)
}

test "Array<SpanEdit> 3-word struct with capacity, literal, and helper call" {
    var edits = Array<SpanEdit>(capacity: 4)
    for i in 0..24 {
        edits.append(SpanEdit(start: i * 10, end: i * 10 + 5, kind: (i % 4) as u32))
    }
    expect(edits.count == 24)
    for i in 0..24 {
        let e: SpanEdit = edits[i]
        expect(e.start == i * 10 && e.end == i * 10 + 5 && e.kind == ((i % 4) as u32))
    }
    edits[5] = SpanEdit(start: 700, end: 800, kind: 9)
    expect(edits[5].start == 700 && edits[5].end == 800 && edits[5].kind == 9)
    let lit: Array<Point> = [Point(x: 2, y: 3), Point(x: 4, y: 5), Point(x: 6, y: 7)]
    expect(lit.count == 3)
    expect(lit[0].x == 2 && lit[0].y == 3)
    expect(lit[2].x == 6 && lit[2].y == 7)
    expect(sumPoints(lit) == (2 * 10 + 3) + (4 * 10 + 5) + (6 * 10 + 7))
}

test "Array<Rect4> 4-word f64 struct preserves all 4 fields across reallocation" {
    var rects = Array<Rect4>()
    for i in 0..20 {
        let f = i as f64
        rects.append(Rect4(x: f + 0.25, y: f + 0.5, w: f * 2.0 + 1.0, h: f * 3.0 + 0.75))
    }
    expect(rects.count == 20)
    for i in 0..20 {
        let f = i as f64
        let r: Rect4 = rects[i]
        expect(r.x == f + 0.25 && r.y == f + 0.5 && r.w == f * 2.0 + 1.0 && r.h == f * 3.0 + 0.75)
    }
    rects[3] = Rect4(x: 1.5, y: 2.5, w: 3.5, h: 4.5)
    expect(rects.get(3).x == 1.5 && rects.get(3).h == 4.5)
    var areaSum: f64 = 0.0
    for r in rects {
        areaSum = areaSum + r.w * r.h
    }
    expect(areaSum > 100.0)
}

test "Array<Big5> 5-word struct, call-returned elements, 1-word Tag1, and inline->heap spill (0 leaks)" {
    var bigs = Array<Big5>()
    for i in 0..16 {
        bigs.append(makeBig5((i as i64) + 1))
    }
    expect(bigs.count == 16)
    bigs[7] = makeBig5(100)
    expect(bigs[7].a == 100 && bigs[7].c == 300 && bigs[7].e == 500)
    expect(bigs[15].a == 16 && bigs[15].e == 80)

    let fromCalls: Array<Point> = [makePoint(11, 22), makePoint(33, 44)]
    expect(fromCalls.count == 2 && fromCalls[0].x == 11 && fromCalls[0].y == 22 && fromCalls[1].x == 33 && fromCalls[1].y == 44)

    let tags: Array<Tag1> = [Tag1(v: 7), Tag1(v: 9)]
    expect(tags.count == 2 && tags[0].v == 7 && tags[1].v == 9)

    var scratch = Span<u8>(stack: 64)
    var inl = Array<Point>(inline: scratch)
    for i in 0..12 {
        let xi = i as i64
        inl.append(Point(x: xi * 5, y: xi * 11 + 3))
    }
    expect(inl.count == 12)
    for i in 0..12 {
        let xi = i as i64
        expect(inl[i].x == xi * 5 && inl[i].y == xi * 11 + 3)
    }
}
