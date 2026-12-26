/// E2E Regression Suite — First-Class `while` Sugar (`t692`) & Orthogonal Nested Lvalue Assignments (`t691`).
proven mod al.compiler.tests.t_while_and_nested_lvalue

use std.collections.dictionary

pub struct Vec2 {
    pub var x: i64
    pub var y: i64
}

pub struct Entity {
    pub var id: u64
    pub var pos: Vec2
}

pub struct World {
    pub var scores: Span<u64>
    pub var entities: Span<Entity>
    pub var origin: Vec2
}

pub linear struct DictHolder {
    pub var table: Dictionary<u64, u64>

    pub consuming fun release() {
        self.table.release()
    }
}

pub struct Counter {
    pub var cur: i64
    pub var stop: i64

    pub mutating fun next() -> i64? {
        if self.cur >= self.stop { return nil }
        let v: i64 = self.cur
        self.cur +%= 1
        v
    }
}

private fun mutateParamEntities(ents: inout Span<Entity>) {
    var i: usize = 0
    while i < ents.count limit 64 {
        ents[i].id +%= 100
        ents[i].pos.x +%= 5
        ents[i].pos.y *%= 2
        i +%= 1
    }
}

test "First-class while loops with limit, invariant, break/continue, and while let" {
    var i: u64 = 0
    var sum: u64 = 0
    while i < 10 invariant i <= 10 limit 16 {
        i +%= 1
        if i == 5 { continue }
        sum +%= i
        if i == 8 { break }
    }
    // 1 + 2 + 3 + 4 + 6 + 7 + 8 = 31
    expect(sum == 31 && i == 8)

    // Nested while loops
    var outer: u64 = 0
    var pairs: u64 = 0
    while outer < 4 limit 8 {
        var inner: u64 = 0
        while inner < 3 limit 8 {
            pairs +%= 1
            inner +%= 1
        }
        outer +%= 1
    }
    expect(pairs == 12)

    // First-class `while let x = opt limit N`
    var ctr = Counter(cur: 1, stop: 6)
    var acc: i64 = 0
    while let v = ctr.next() limit 16 {
        acc +%= v
    }
    // 1 + 2 + 3 + 4 + 5 = 15
    expect(acc == 15 && ctr.cur == 6)
}

test "Orthogonal nested lvalue assignments: a.b[i] = x, a[i].b = x, a[i].b.c += x, a.b[i].c.d = x" {
    var scores = Span<u64>(stack: 4)
    var ents = Span<Entity>(stack: 3)
    ents[0] = Entity(id: 1, pos: Vec2(x: 10, y: 20))
    ents[1] = Entity(id: 2, pos: Vec2(x: 30, y: 40))
    ents[2] = Entity(id: 3, pos: Vec2(x: 50, y: 60))

    // Direct `a[i].b = x` and `a[i].b.c op= x` on local Span<Struct>
    ents[0].id = 11
    ents[1].pos.x = 33
    ents[2].pos.y +%= 7
    expect(ents[0].id == 11 && ents[1].pos.x == 33 && ents[2].pos.y == 67)

    // Same through function parameter Span<Struct>
    mutateParamEntities(&ents)
    expect(ents[0].id == 111 && ents[0].pos.x == 15 && ents[0].pos.y == 40)
    expect(ents[1].id == 102 && ents[1].pos.x == 38 && ents[1].pos.y == 80)

    // Struct-field `s.arr[i] = v`, `s.arr[i] +%= v`, `s.origin.x = v`, AND `s.entities[i].pos.x = v`
    var w = World(scores: scores, entities: ents, origin: Vec2(x: 1, y: 2))
    w.scores[0] = 50
    w.scores[0] +%= 25
    w.scores[3] = 99
    w.origin.x = 77
    w.origin.y +%= 8
    w.entities[2].id = 303
    w.entities[2].pos.x = 555
    w.entities[2].pos.y -%= 4
    let e2: Entity = w.entities[2]
    expect(w.scores[0] == 75 && w.scores[3] == 99)
    expect(w.origin.x == 77 && w.origin.y == 10)
    expect(e2.id == 303 && e2.pos.x == 555 && e2.pos.y == 130)

    // Struct-field collection subscript `h.table[k] = v` & compound `h.table[k] +%= v` (persisting across rehash!)
    var h = DictHolder(table: Dictionary<u64, u64>())
    h.table[10] = 100
    h.table[20] = 200
    h.table[10] +%= 55
    expect(h.table.getOr(10, fallback: 0) == 155 && h.table.getOr(20, fallback: 0) == 200)
    h.release()
}
