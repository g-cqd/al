/// Phase 39 E2E Regression Suite — Narrow-Integer Subscript Coercion (`u8`/`u16`/`u32` subscript indices),
/// Ergonomic Inline Capture-List Closures Directly Passed to `SpanOps` (`SpanOps.mapSum(xs, { [k] (_ x: i64) -> i64 in ... })`),
/// and Heterogeneous Cross-Module `Span<any Protocol>` Stack & Heap Containers (`0` leaks).
proven mod al.compiler.tests.sh49_phase39_subscripts_inline_closures_span_any

use al.std.core.functional

// 1. Narrow-integer (`u8` and `u16`) subscript index coercion (regression for Sudoku DigitMask[9] i64->i8 bug!)
pub struct BitMask16 {
    pub var bits: u16

    pub subscript(self, _ idx: u8) -> bool {
        ((self.bits >> (idx as u16)) & 1) != 0
    }

    pub mutating fun setBit(_ idx: u8) {
        self.bits = self.bits | ((1 as u16) << (idx as u16))
    }
}

pub struct TableU16 {
    pub var a: u64
    pub var b: u64

    pub subscript(self, _ slot: u16) -> u64 {
        slot == 0 ? self.a : self.b
    }

    pub subscript(mut self, _ slot: u16, _ newValue: u64) {
        if slot == 0 {
            self.a = newValue
        } else {
            self.b = newValue
        }
    }
}

// 2. Heterogeneous `Span<any IntTransform>` pipeline across local & imported conformers
pub struct TripleOp: IntTransform {
    pub let bias: i64
    pub fun call(_ x: i64) -> i64 { x *% 3 +% self.bias }
}

pub fun runPipeline(_ ops: Span<any IntTransform>, _ seed: i64) -> i64 {
    var v: i64 = seed
    for i in 0..ops.count {
        v = ops[i].call(v)
    }
    v
}

test "Phase 39: narrow-int subscripts (u8/u16), inline closures in SpanOps & Span<any Protocol>" {
    // 1. Narrow u8 / u16 subscript literals coerce cleanly without LLVM type mismatch
    var mask = BitMask16(bits: 0)
    mask.setBit(9)
    mask.setBit(2)
    expect(mask[9] && mask[2] && !mask[0] && !mask[7])

    var tbl = TableU16(a: 11, b: 22)
    expect(tbl[0] == 11 && tbl[1] == 22)
    tbl[1] = 99
    expect(tbl[1] == 99)

    // 2. Inline capture-list closures passed DIRECTLY to SpanOps without manual `any IntTransform(...)` wrapping!
    var xs = Span<i64>(stack: 4)
    xs[0] = 2
    xs[1] = 4
    xs[2] = 6
    xs[3] = 8
    let scale: i64 = 5
    let offset: i64 = 1
    let sum: i64 = SpanOps.mapSum(xs, { [scale, offset] (_ x: i64) -> i64 in x *% scale +% offset })
    // (11 + 21 + 31 + 41) = 104
    expect(sum == 104)

    let cutoff: i64 = 5
    let hiCount: usize = SpanOps.countWhere(xs, { [cutoff] (_ x: i64) -> bool in x >= cutoff })
    expect(hiCount == 2)

    // 3. Native heterogeneous Span<any IntTransform> (stack + heap, 0 leaks)
    var stackOps = Span<any IntTransform>(stack: 2)
    stackOps[0] = any IntTransform(TripleOp(bias: 1))
    stackOps[1] = any IntTransform(AffineTransform(scale: 2, bias: 5))
    // 4 -> 4*3+1=13 -> 13*2+5=31
    expect(runPipeline(stackOps, 4) == 31)

    var heapOps = Span<any IntTransform>(heap: 2)
    heapOps[0] = any IntTransform(AffineTransform(scale: 10, bias: 0))
    heapOps[1] = any IntTransform(TripleOp(bias: 2))
    // 3 -> 30 -> 92
    expect(runPipeline(heapOps, 3) == 92)
}
