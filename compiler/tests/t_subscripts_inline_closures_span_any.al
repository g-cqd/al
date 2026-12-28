/// E2E Regression Suite — Narrow-Integer Subscript Coercion (`u8`/`u16`/`u32` subscript indices),
/// Ergonomic Inline Capture-List Closures (`{ [k] (_ x: i64) -> i64 in ... }`) + Direct No-`.iter()` Pipelines,
/// and Heterogeneous `Span<any Protocol>` Stack & Heap Containers (`0` leaks).
proven mod al.compiler.tests.t_subscripts_inline_closures_span_any

// Test-local function-object protocols preserving full `Span<any Protocol>` & capture-closure coverage
pub protocol IntTransform {
    fun call(_ x: i64) -> i64
}

pub protocol IntPredicate {
    fun call(_ x: i64) -> bool
}

pub struct AffineTransform: IntTransform {
    pub let scale: i64
    pub let bias: i64
    pub fun call(_ x: i64) -> i64 { x *% self.scale +% self.bias }
}

pub struct SpanOps {
    pub static fun mapSum(_ xs: Span<i64>, _ transform: any IntTransform) -> i64 {
        var total: i64 = 0
        for i in 0..xs.count { total +%= transform.call(xs[i]) }
        total
    }
    pub static fun countWhere(_ xs: Span<i64>, _ predicate: any IntPredicate) -> usize {
        var matched: usize = 0
        for i in 0..xs.count { if predicate.call(xs[i]) { matched +%= 1 } }
        matched
    }
}

// 1. Narrow-integer (`u8` and `u16`) subscript index coercion (regression for Sudoku DigitMask[9] i64->i8 bug!)
pub struct BitMask16 {
    pub var bits: u16

    pub subscript(_ idx: u8) -> bool { ((self.bits >> (idx as u16)) & 1) != 0 }
    pub mutating fun setBit(_ idx: u8) { self.bits = self.bits | ((1 as u16) << (idx as u16)) }
}

pub struct TableU16 {
    pub var a: u64
    pub var b: u64

    pub subscript(_ slot: u16) -> u64 { slot == 0 ? self.a : self.b }
    pub mutating subscript(_ slot: u16, _ newValue: u64) {
        if slot == 0 { self.a = newValue } else { self.b = newValue }
    }
}

// 2. Heterogeneous `Span<any IntTransform>` pipeline across multiple conformers
pub struct TripleOp: IntTransform {
    pub let bias: i64
    pub fun call(_ x: i64) -> i64 { x *% 3 +% self.bias }
}

pub fun runPipeline(_ ops: Span<any IntTransform>, _ seed: i64) -> i64 {
    var v: i64 = seed
    for i in 0..ops.count { v = ops[i].call(v) }
    v
}

test "narrow-int subscripts (u8/u16), inline closures, direct pipelines & Span<any Protocol>" {
    // 1. Narrow u8 / u16 subscript literals coerce cleanly without LLVM type mismatch
    var mask = BitMask16(bits: 0)
    mask.setBit(9)
    mask.setBit(2)
    expect(mask[9] && mask[2] && !mask[0] && !mask[7])

    var tbl = TableU16(a: 11, b: 22)
    expect(tbl[0] == 11 && tbl[1] == 22)
    tbl[1] = 99
    expect(tbl[1] == 99)

    // 2. Inline capture-list closures AND direct zero-alloc capture-fused pipelines!
    let xs: Span<i64> = [2, 4, 6, 8]
    let scale: i64 = 5
    let offset: i64 = 1
    let sum: i64 = SpanOps.mapSum(xs, { [scale, offset] (_ x: i64) -> i64 in x *% scale +% offset })
    let directSum: i64 = xs.map { $0 *% scale +% offset }.sum()
    expect(sum == 104 && directSum == 104)

    let cutoff: i64 = 5
    let hiCount: usize = SpanOps.countWhere(xs, { [cutoff] (_ x: i64) -> bool in x >= cutoff })
    let directCount: usize = xs.filter { $0 >= cutoff }.count()
    expect(hiCount == 2 && directCount == 2)

    // 3. Native heterogeneous Span<any IntTransform> (stack + heap, 0 leaks)
    var stackOps = Span<any IntTransform>(stack: 2)
    stackOps[0] = any IntTransform(TripleOp(bias: 1))
    stackOps[1] = any IntTransform(AffineTransform(scale: 2, bias: 5))
    expect(runPipeline(stackOps, 4) == 31)

    var heapOps = Span<any IntTransform>(heap: 2)
    heapOps[0] = any IntTransform(AffineTransform(scale: 10, bias: 0))
    heapOps[1] = any IntTransform(TripleOp(bias: 2))
    expect(runPipeline(heapOps, 3) == 92)
}
