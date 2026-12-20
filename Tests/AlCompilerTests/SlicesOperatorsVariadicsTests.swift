internal import AlCheck
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Testing

@Suite("Subscript Slicing, Sequence/Collection Protocols, Custom Operators, Variadics & Decomposition")
struct SlicesOperatorsVariadicsTests {
    @Test("Subscript slicing sugar (a[lo..hi], a[lo..=hi], a[..hi], a[lo..], a[..], chained) executes natively")
    func subscriptSlicingSugarNativeExecution() throws {
        let src = """
            mod test.slicing
            pub fun sum_span(_ xs: Span<u64>) -> u64 {
                var acc: u64 = 0
                for x in xs {
                    acc = acc +% x
                }
                acc
            }
            test "all slice forms and chained slicing work zero-copy" {
                var buf: Span<u64> = Span<u64>(stack: 6)
                buf[0] = 10
                buf[1] = 20
                buf[2] = 30
                buf[3] = 40
                buf[4] = 50
                buf[5] = 60
                let mid = buf[1..4]
                let inc = buf[1..=4]
                let head = buf[..3]
                let tail = buf[4..]
                let all = buf[..]
                let nested = buf[1..6][1..3]
                let direct = sum_span(buf[2..5])
                mid.count == 3 && mid[0] == 20 && mid[2] == 40
                    && inc.count == 4 && inc[3] == 50
                    && head.count == 3 && sum_span(head) == 60
                    && tail.count == 2 && sum_span(tail) == 110
                    && all.count == 6 && sum_span(all) == 210
                    && nested.count == 2 && nested[0] == 30 && nested[1] == 40
                    && direct == 120
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test("FormalSAT proves safe slices, rejects out-of-bounds slices, and Checker rejects secret slice bounds")
    func formalSATSliceVerificationAndSecretGuard() throws {
        let safeSrc = """
            proven mod test.slice_proven
            pub fun safe_window(_ buf: Span<u64>, lo: usize, hi: usize) -> u64
            spec {
                requires lo <= hi && hi <= buf.count && hi - lo >= 1
            } {
                let win = buf[lo..hi]
                win[0]
            }
            """
        let safeChecked = Checker.check(try Parser.parse(safeSrc))
        #expect(safeChecked.isValid, "unexpected diagnostics: \(safeChecked.diagnostics)")
        let safeReport = Verifier.verify(safeChecked)
        #expect(safeReport.allProven, "expected safe slice to verify: \(safeReport)")

        let badSrc = """
            proven mod test.slice_oob
            pub fun bad_inclusive(_ buf: Span<u64>) -> u64
            spec {
                requires buf.count == 4
            } {
                let win = buf[0..=4]
                win[0]
            }
            """
        let badChecked = Checker.check(try Parser.parse(badSrc))
        let badReport = Verifier.verify(badChecked)
        #expect(!badReport.allProven, "FormalSAT must reject buf[0..=4] on len 4")

        let secretSrc = """
            mod test.slice_secret
            pub fun leak(_ buf: Span<u8>, idx: secret usize) -> Span<u8> {
                buf[idx..4]
            }
            """
        let secretChecked = Checker.check(try Parser.parse(secretSrc))
        #expect(!secretChecked.isValid)
        #expect(secretChecked.diagnostics.contains { $0.message.contains("secret value cannot be used as a slice") })
    }

    @Test("Custom operators (==, !=, <, <=, >, >=, +, -, unary -) & protocol conformances execute natively")
    func customOperatorsAndProtocolConformances() throws {
        let src = """
            mod test.custom_ops
            pub protocol Equatable {
                operator fun ==(self, _ other: Self) -> bool
            }
            pub protocol Comparable: Equatable {
                operator fun <(self, _ other: Self) -> bool
            }
            pub struct Vec2: Comparable {
                let x: i64
                let y: i64

                pub operator fun ==(self, _ other: Vec2) -> bool {
                    self.x == other.x && self.y == other.y
                }
                pub operator fun <(self, _ other: Vec2) -> bool {
                    (self.x *% self.x +% self.y *% self.y) < (other.x *% other.x +% other.y *% other.y)
                }
                pub operator fun +(self, _ other: Vec2) -> Vec2 {
                    Vec2(x: self.x +% other.x, y: self.y +% other.y)
                }
                pub operator fun -(self, _ other: Vec2) -> Vec2 {
                    Vec2(x: self.x -% other.x, y: self.y -% other.y)
                }
                pub operator fun -(self) -> Vec2 {
                    Vec2(x: 0 -% self.x, y: 0 -% self.y)
                }
            }
            test "custom ==, !=, <, <=, >, >=, +, -, unary - execute natively" {
                let a = Vec2(x: 3, y: 4)
                let b = Vec2(x: 3, y: 4)
                let c = Vec2(x: 6, y: 8)
                let sum = a + b
                let diff = c - a
                let neg = -a
                a == b && a != c && a < c && a <= b && c > a && c >= b
                    && sum == c && diff == a && neg.x == (0 -% 3) && neg.y == (0 -% 4)
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test(
        "Swift-style Sequence/IteratorProtocol & Collection/MutableCollection/Sliceable work with for-in & subscripts"
    )
    func swiftStyleSequenceAndCollectionProtocols() throws {
        let src = """
            mod test.seq_coll
            pub protocol IteratorProtocol {
                associatedtype Element
                mutating fun next() -> Element?
            }
            pub protocol Sequence {
                associatedtype Element
                associatedtype Iterator
                fun makeIterator() -> Iterator
            }
            pub protocol Collection {
                associatedtype Element
                fun count() -> usize
                subscript(self, _ idx: usize) -> Element
            }
            pub struct StepIter: IteratorProtocol {
                type Element = u64
                var cur: u64
                let stop: u64
                pub mutating fun next() -> u64? {
                    if self.cur >= self.stop { return nil }
                    let v: u64 = self.cur
                    self.cur = self.cur +% 2
                    v
                }
            }
            pub struct EvenSeq: Sequence {
                type Element = u64
                type Iterator = StepIter
                let upper: u64
                pub fun makeIterator() -> StepIter { StepIter(cur: 0, stop: self.upper) }
            }
            pub struct Triple: Collection {
                type Element = u64
                var a: u64
                var b: u64
                var c: u64
                pub fun count() -> usize { 3 }
                pub subscript(self, _ idx: usize) -> u64 {
                    if idx == 0 { return self.a }
                    if idx == 1 { return self.b }
                    self.c
                }
                pub subscript(mut self, _ idx: usize, _ val: u64) {
                    if idx == 0 { self.a = val }
                    else if idx == 1 { self.b = val }
                    else { self.c = val }
                }
            }
            test "for-in works on custom Sequence (IteratorProtocol) and custom Collection + mutable subscript" {
                let seq = EvenSeq(upper: 10)
                var even_sum: u64 = 0
                for v in seq { even_sum = even_sum +% v }

                var t = Triple(a: 10, b: 20, c: 30)
                t[1] = 25
                var t_sum: u64 = 0
                for x in t { t_sum = t_sum +% x }
                let [p0, p1, p2] = t
                even_sum == 20 && t[1] == 25 && t_sum == 65 && p0 == 10 && p1 == 25 && p2 == 30
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test("Variadic parameters (T...) with 0/N args + zero-copy spread (...slice) and partial iterable decomposition")
    func variadicsSpreadAndPartialDecomposition() throws {
        let src = """
            mod test.variadic_decomp
            pub struct Pair {
                let left: u64
                let right: u64
            }
            pub fun sum_all(_ xs: u64...) -> u64 {
                var acc: u64 = 0
                for x in xs { acc = acc +% x }
                acc
            }
            pub fun scaled_tail(_ factor: u64, _ xs: u64...) -> u64 {
                let [first, ...remaining] = xs
                var rem_sum: u64 = 0
                for x in remaining { rem_sum = rem_sum +% x }
                first +% (rem_sum *% factor)
            }
            test "variadic packing, empty variadic, spread, partial decomposition & struct decomposition" {
                let s0 = sum_all()
                let s4 = sum_all(1, 2, 3, 4)
                let st = scaled_tail(10, 5, 2, 3)

                var arr: Span<u64> = Span<u64>(stack: 5)
                arr[0] = 10
                arr[1] = 20
                arr[2] = 30
                arr[3] = 40
                arr[4] = 50
                let [first, ...remaining] = arr
                let [head, ...middle, last] = arr
                let [...prefix, tail_elem] = arr
                let [_, second, ...after_two] = arr
                let spread_sum = sum_all(...remaining)
                let slice_spread = sum_all(...arr[1..4])

                let pt = Pair(left: 7, right: 9)
                let (lx, rx) = pt

                s0 == 0 && s4 == 10 && st == 55
                    && first == 10 && remaining.count == 4 && spread_sum == 140
                    && head == 10 && middle.count == 3 && middle[1] == 30 && last == 50
                    && prefix.count == 4 && tail_elem == 50
                    && second == 20 && after_two.count == 3 && after_two[0] == 30
                    && slice_spread == 90
                    && lx == 7 && rx == 9
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }
}

@Suite("Comptime Slice/Range Invariants & QF_ABV Shifted-Element Slice Axiom")
struct ComptimeSliceRangeAndQFABVTests {
    @Test("First-class Range, comptime slice/range invariant rejection & QF_ABV shifted-element slice value proof")
    func comptimeSliceRangeInvariantsAndQFABVContentAxiom() throws {
        // 1. First-class Range (`let r = 1..4`, `buf[r]`, `for i in r`, `r.start`, `r.end`, `r.count`)
        let rangeSrc = """
            mod test.first_class_range
            test "first-class Range works in slicing, for-in, and start/end/len" {
                let buf = [10, 20, 30, 40, 50]
                let r = 1..4
                let win = buf[r]
                var idx_sum: usize = 0
                for i in r { idx_sum = idx_sum +% i }
                r.start == 1 && r.end == 4 && r.count == 3
                    && win.count == 3 && win[0] == 20 && win[2] == 40
                    && idx_sum == 6
            }
            """
        let rangeChecked = Checker.check(try Parser.parse(rangeSrc))
        #expect(rangeChecked.isValid, "unexpected diagnostics: \(rangeChecked.diagnostics)")
        let rangeOutcomes = try AlTestRunner.runTests(rangeChecked)
        #expect(rangeOutcomes.count == 1 && rangeOutcomes[0].passed)

        // 2. Eager compile-time slice & range invariant rejection in `al check` (even in non-proven modules!)
        let oobChecked = Checker.check(
            try Parser.parse(
                """
                mod test.comptime_slice_oob
                pub fun bad() -> usize {
                    var buf: Span<u64> = Span<u64>(stack: 4)
                    let win = buf[0..=4]
                    win.count
                }
                """
            )
        )
        #expect(!oobChecked.isValid)
        #expect(oobChecked.diagnostics.contains { $0.message.contains("compile-time slice out of bounds") })

        let invertedRangeChecked = Checker.check(
            try Parser.parse(
                """
                mod test.comptime_range_inv
                pub fun bad() -> usize {
                    let r = 5..2
                    r.count
                }
                """
            )
        )
        #expect(!invertedRangeChecked.isValid)
        #expect(
            invertedRangeChecked.diagnostics.contains { $0.message.contains("compile-time range invariant violated") }
        )

        // 3. QF_ABV quantifier-free shifted-element slice axiom: FormalSAT proves win[1] == buf[lo + 1]
        //    AND nested slice buf[lo..hi][1..3][0] == buf[lo + 1] automatically!
        let contentSrc = """
            proven mod test.slice_content_axiom
            pub fun verify_shifted_content(_ buf: Span<u64>, lo: usize, hi: usize) -> bool
            spec {
                requires lo <= hi && hi <= buf.count && hi - lo >= 3
                ensures  result == true
            } {
                let win = buf[lo..hi]
                let inner = win[1..3]
                win[0] == buf[lo] && win[1] == buf[lo + 1] && inner[0] == buf[lo + 1]
            }
            """
        let contentChecked = Checker.check(try Parser.parse(contentSrc))
        #expect(contentChecked.isValid, "unexpected diagnostics: \(contentChecked.diagnostics)")
        let contentReport = Verifier.verify(contentChecked)
        #expect(contentReport.allProven, "expected QF_ABV shifted-element slice axiom to prove: \(contentReport)")
    }

    @Test("All 6 ExpressibleBy*Literal protocols (Integer, Float, Bool, String, Array, Dictionary) execute natively")
    func expressibleByLiteralProtocolsNativeExecution() throws {
        let src = """
            mod test.expressible_literals
            pub protocol ExpressibleByIntegerLiteral { static fun fromIntegerLiteral(_ value: i64) -> Self }
            pub protocol ExpressibleByFloatLiteral { static fun fromFloatLiteral(_ value: f64) -> Self }
            pub protocol ExpressibleByBooleanLiteral { static fun fromBooleanLiteral(_ value: bool) -> Self }
            pub protocol ExpressibleByStringLiteral { static fun fromStringLiteral(_ value: Str) -> Self }
            pub protocol ExpressibleByArrayLiteral {
                associatedtype ArrayLiteralElement
                static fun empty() -> Self
                mutating fun append(_ element: ArrayLiteralElement)
            }
            pub protocol ExpressibleByDictionaryLiteral {
                associatedtype Key
                associatedtype Value
                static fun empty() -> Self
                mutating fun set(_ key: Key, _ value: Value)
            }

            pub struct Dist: ExpressibleByIntegerLiteral {
                let meters: i64
                pub static fun fromIntegerLiteral(_ value: i64) -> Dist { Dist(meters: value) }
            }
            pub struct Gain: ExpressibleByFloatLiteral {
                let db: f64
                pub static fun fromFloatLiteral(_ value: f64) -> Gain { Gain(db: value) }
            }
            pub struct SwitchFlag: ExpressibleByBooleanLiteral {
                let on: bool
                pub static fun fromBooleanLiteral(_ value: bool) -> SwitchFlag { SwitchFlag(on: value) }
            }
            pub struct TwoCharTag: ExpressibleByStringLiteral {
                let b0: u8
                let b1: u8
                pub static fun fromStringLiteral(_ value: Str) -> TwoCharTag spec { effects unsafe } {
                    TwoCharTag(b0: UnsafeRawBuffer.stringByte(value, at: 0), b1: UnsafeRawBuffer.stringByte(value, at: 1))
                }
            }
            pub struct SumBag: ExpressibleByArrayLiteral {
                type ArrayLiteralElement = u64
                var total: u64
                var cnt: usize
                pub static fun empty() -> SumBag { SumBag(total: 0, cnt: 0) }
                pub mutating fun append(_ element: u64) {
                    self.total = self.total +% element
                    self.cnt = self.cnt +% 1
                }
            }
            pub struct PairConfig: ExpressibleByDictionaryLiteral {
                type Key = u64
                type Value = u64
                var ksum: u64
                var vsum: u64
                pub static fun empty() -> PairConfig { PairConfig(ksum: 0, vsum: 0) }
                pub mutating fun set(_ key: u64, _ value: u64) {
                    self.ksum = self.ksum +% key
                    self.vsum = self.vsum +% value
                }
            }

            pub fun default_dist() -> Dist { 42 }

            test "custom types initialize directly from integer, float, bool, string, array & dict literals" {
                let d: Dist = 250
                let d2: Dist = default_dist()
                let g: Gain = 1.5
                var fl: SwitchFlag = false
                fl = true
                let tagOk: bool = unsafe { let tag: TwoCharTag = "AL"
                    tag.b0 == 65 && tag.b1 == 76 }
                var bag: SumBag = [10, 20, 30]
                var cfg: PairConfig = [1: 100, 2: 200]
                d.meters == 250 && d2.meters == 42 && g.db > 1.0 && fl.on && tagOk
                    && bag.cnt == 3 && bag.total == 60 && cfg.ksum == 3 && cfg.vsum == 300
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test("Zero-copy Span<u8> = \"Hello\" carries compile-time length & FormalSAT proof + OOB rejection")
    func stringLiteralSpanConversionAndComptimeBounds() throws {
        let okSrc = """
            proven mod test.str_span_ok
            pub fun check_hello() -> bool
            spec { ensures result == true } {
                let value: Span<u8> = "Hello"
                let sub = value[1..4]
                value.count == 5 && sub.count == 3
            }
            """
        let okChecked = Checker.check(try Parser.parse(okSrc))
        #expect(okChecked.isValid, "unexpected diagnostics: \(okChecked.diagnostics)")
        let okReport = Verifier.verify(okChecked)
        #expect(okReport.allProven, "expected Span<u8> = \"Hello\" length proof to verify: \(okReport)")

        let oobChecked = Checker.check(
            try Parser.parse(
                """
                mod test.str_span_oob
                pub fun bad() -> usize {
                    let value: Span<u8> = "Hello"
                    value[0..10].count
                }
                """
            )
        )
        #expect(!oobChecked.isValid)
        #expect(oobChecked.diagnostics.contains { $0.message.contains("compile-time slice out of bounds") })
    }
}
