internal import AlCheck
internal import AlLink
internal import AlParse
internal import Foundation
internal import Testing

@Suite("Protocols: Hashable hash(into:), SipHash-1-3 Dictionary, IteratorProtocol next()->T? (t243)")
struct ProtocolsHashableAndIteratorTests {
    @Test("Custom Hashable struct & stdlib CivilDate / SocketAddressV4 work as Dictionary keys with SipHash-1-3")
    func hashableStructKeysInDictionary() throws {
        let src = """
            mod test.hashable_dict
            use al.std.core.ops
            use al.std.collections.dictionary
            use al.std.time.civil
            use al.std.net.addr

            pub struct Point: Hashable {
                let x: i32
                let y: i32

                pub operator fun ==(self, _ other: Point) -> bool
                spec { effects no_alloc, no_recursion } {
                    self.x == other.x && self.y == other.y
                }

                pub fun hash(into hasher: mut Hasher) {
                    hasher.combine(self.x)
                    hasher.combine(self.y)
                }
            }

            test "Dictionary<Point, u64>, Dictionary<CivilDate, u64>, Dictionary<SocketAddressV4, u64> & remove/rehash" {
                var pts = Dictionary<Point, u64>()
                for i in 0..30 {
                    let p = Point(x: i as i32, y: (i *% 3) as i32)
                    pts[p] = (i as u64) *% 100
                }
                let p5 = Point(x: 5, y: 15)
                let p29 = Point(x: 29, y: 87)
                let missing = Point(x: 99, y: 99)
                let old5: u64? = pts.remove(p5)
                let after5: u64? = pts.get(p5)
                pts[p5] = 5555

                var dates = Dictionary<CivilDate, u64>(capacity: 16, k0: 11, k1: 22)
                let d1 = CivilDate(year: 2026, month: 4, day: 15)
                let d2 = CivilDate(year: 1970, month: 1, day: 1)
                dates[d1] = 1
                dates[d2] = 2

                var addrs = Dictionary<SocketAddressV4, u32>()
                let s1 = SocketAddressV4(ip: 0x7F000001, port: 8080)
                let s2 = SocketAddressV4(ip: 0x7F000001, port: 443)
                addrs[s1] = 80
                addrs[s2] = 443

                pts.count == 30
                    && (old5 ?? 0) == 500
                    && after5 == nil
                    && pts[p5] == 5555
                    && pts[p29] == 2900
                    && !pts.contains(missing)
                    && dates[d1] == 1 && dates[d2] == 2
                    && addrs[s1] == 80 && addrs[s2] == 443
            }
            """
        let parsed = try Parser.parse(src)
        let loaded = ModuleLoader.resolve(parsed, searchRoots: [TestSupport.repoRoot.path])
        let checked = Checker.check(loaded)
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed, "outcomes: \(outcomes)")
    }

    @Test("Dictionary tombstone churn reclaims deleted slots in place without unbounded capacity growth")
    func dictionaryTombstoneChurnReclamation() throws {
        let src = """
            mod test.dict_churn
            use al.std.collections.dictionary

            test "repeated insert and remove reuses tombstones and stays bounded in capacity" {
                var d = Dictionary<u64, u64>(capacity: 16)
                d[1] = 100
                d[2] = 200
                for round in 0..80 {
                    let k: u64 = (round as u64) +% 1000
                    d[k] = k *% 2
                    let _ = d.remove(k)
                }
                d.count == 2 && d[1] == 100 && d[2] == 200 && d.capacity == 16
            }
            """
        let loaded = ModuleLoader.resolve(try Parser.parse(src), searchRoots: [TestSupport.repoRoot.path])
        let checked = Checker.check(loaded)
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed, "outcomes: \(outcomes)")
    }

    @Test("Non-Hashable structs, f32/f64, and Str are rejected as Dictionary keys")
    func nonHashableDictionaryKeysRejected() throws {
        let src = """
            mod test.bad_dict_keys
            use al.std.collections.dictionary

            pub struct Plain { let v: u64 }

            pub fun probe() -> usize {
                var a = Dictionary<Plain, u64>()
                var b = Dictionary<f64, u64>()
                var c = Dictionary<Str, u64>()
                a.count + b.count + c.count
            }
            """
        let loaded = ModuleLoader.resolve(try Parser.parse(src), searchRoots: [TestSupport.repoRoot.path])
        let checked = Checker.check(loaded)
        #expect(!checked.isValid)
        let dictErrors = checked.diagnostics.filter { $0.message.contains("Dictionary key type") }
        #expect(dictErrors.count >= 3, "expected 3 Dictionary key diagnostics, got: \(checked.diagnostics)")
    }

    @Test("IteratorProtocol next() -> Element? supports break, continue, nested loops, and wrong-signature rejection")
    func iteratorProtocolOptionalNext() throws {
        let src = """
            mod test.iter_opt
            use al.std.collections.sequence

            pub struct FibIter: IteratorProtocol {
                type Element = u64
                var a: u64
                var b: u64
                var remaining: usize

                pub mutating fun next() -> u64? {
                    if self.remaining == 0 { return nil }
                    let out: u64 = self.a
                    let nextVal: u64 = self.a +% self.b
                    self.a = self.b
                    self.b = nextVal
                    self.remaining -= 1
                    out
                }
            }

            pub struct FibSeq: Sequence {
                type Element = u64
                type Iterator = FibIter
                let terms: usize

                pub fun makeIterator() -> FibIter {
                    FibIter(a: 0, b: 1, remaining: self.terms)
                }
            }

            test "for-in over optional IteratorProtocol handles continue, break, and nested iteration" {
                // Fib(0..8) = 0, 1, 1, 2, 3, 5, 8, 13; skip odd, stop before > 10 -> 0 + 2 + 8 = 10
                var evenSum: u64 = 0
                for v in FibSeq(terms: 8) limit 16 {
                    if v > 10 { break }
                    if (v & 1) == 1 { continue }
                    evenSum = evenSum +% v
                }

                // Nested Sequence iteration: 3 * (0 + 1 + 2 + 3) = 18
                var nested: u64 = 0
                for _outer in CountSequence(limitValue: 3) limit 8 {
                    for inner in CountSequence(limitValue: 4) limit 8 {
                        nested = nested +% inner
                    }
                }
                evenSum == 10 && nested == 18
            }
            """
        let loaded = ModuleLoader.resolve(try Parser.parse(src), searchRoots: [TestSupport.repoRoot.path])
        let checked = Checker.check(loaded)
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed, "outcomes: \(outcomes)")

        let badIter = """
            mod test.bad_iter
            use al.std.collections.sequence

            pub struct BadIter: IteratorProtocol {
                type Element = u64
                pub mutating fun next() -> u64 { 0 }
            }
            """
        let badLoaded = ModuleLoader.resolve(try Parser.parse(badIter), searchRoots: [TestSupport.repoRoot.path])
        let badChecked = Checker.check(badLoaded)
        #expect(!badChecked.isValid, "non-optional next() -> u64 must fail IteratorProtocol conformance")
    }
}
