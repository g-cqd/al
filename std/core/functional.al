/// Higher-Order Zero-Alloc `Span` Combinators & Function-Object Protocols (`proven mod`).
///
/// Works seamlessly with Phase 36–37 explicit capture-list closures (`{ [a, b] (_ x: i64) -> i64 in ... }`)
/// and value function objects via `IntTransform` / `IntPredicate` — zero heap allocation, zero GC!
///
/// ```al
/// var xs = Span<i64>(stack: 4)
/// xs[0] = 1
/// xs[1] = 2
/// xs[2] = 3
/// xs[3] = 4
/// let mul: any IntTransform = any IntTransform(AffineTransform(scale: 10, bias: 0))
/// expect(SpanOps.mapSum(xs, mul) == 100)
/// ```
proven mod al.std.core.functional

/// Single-argument pure integer transform (`(i64) -> i64`).
pub protocol IntTransform {
    fun call(_ x: i64) -> i64
}

/// Single-argument pure integer predicate (`(i64) -> bool`).
pub protocol IntPredicate {
    fun call(_ x: i64) -> bool
}

/// Built-in identity / affine transform (`x * scale +% bias`).
pub struct AffineTransform: IntTransform {
    pub let scale: i64
    pub let bias: i64

    /// Computes `x *% self.scale +% self.bias`.
    pub fun call(_ x: i64) -> i64
    spec { effects no_alloc, no_recursion } {
        x *% self.scale +% self.bias
    }
}

/// Built-in threshold predicate (`x >= minValue`).
pub struct ThresholdPredicate: IntPredicate {
    pub let minValue: i64

    /// Returns `true` iff `x >= self.minValue`.
    pub fun call(_ x: i64) -> bool
    spec { effects no_alloc, no_recursion } {
        x >= self.minValue
    }
}

/// Zero-alloc higher-order combinators over `Span<i64>` using `any IntTransform` / `any IntPredicate`.
pub struct SpanOps {
    /// Applies `transform` in place to every element of `buf`.
    pub static fun mapInPlace(_ buf: inout Span<i64>, _ transform: any IntTransform)
    spec { effects no_alloc, no_recursion } {
        for i in 0..buf.count {
            buf[i] = transform.call(buf[i])
        }
    }

    /// Maps every element of `xs` through `transform` and returns the wrapping sum.
    pub static fun mapSum(_ xs: Span<i64>, _ transform: any IntTransform) -> i64
    spec { effects no_alloc, no_recursion } {
        var total: i64 = 0
        for i in 0..xs.count {
            total +%= transform.call(xs[i])
        }
        total
    }

    /// Counts how many elements of `xs` satisfy `predicate`.
    pub static fun countWhere(_ xs: Span<i64>, _ predicate: any IntPredicate) -> usize
    spec { effects no_alloc, no_recursion } {
        var matched: usize = 0
        for i in 0..xs.count {
            if predicate.call(xs[i]) {
                matched +%= 1
            }
        }
        matched
    }

    /// Copies elements of `xs` matching `predicate` into `out`, returning the number written.
    pub static fun filterInto(_ xs: Span<i64>, _ predicate: any IntPredicate, out: inout Span<i64>) -> usize
    spec { effects no_alloc, no_recursion } {
        var n: usize = 0
        for i in 0..xs.count {
            if n < out.count && predicate.call(xs[i]) {
                out[n] = xs[i]
                n +%= 1
            }
        }
        n
    }
}

test "SpanOps executes zero-alloc mapInPlace, mapSum, countWhere & filterInto with any IntTransform/IntPredicate" {
    var xs = Span<i64>(stack: 5)
    xs[0] = 1
    xs[1] = 2
    xs[2] = 3
    xs[3] = 4
    xs[4] = 5
    let affine: any IntTransform = any IntTransform(AffineTransform(scale: 3, bias: 1))
    expect(SpanOps.mapSum(xs, affine) == 50)
    SpanOps.mapInPlace(&xs, affine)
    expect(xs[0] == 4 && xs[4] == 16)
    let isLarge: any IntPredicate = any IntPredicate(ThresholdPredicate(minValue: 10))
    expect(SpanOps.countWhere(xs, isLarge) == 3)
    var kept = Span<i64>(stack: 5)
    let kn: usize = SpanOps.filterInto(xs, isLarge, &kept)
    expect(kn == 3 && kept[0] == 10 && kept[1] == 13 && kept[2] == 16)
}
