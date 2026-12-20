internal import AlCheck
internal import AlLink
internal import AlParse
internal import Testing

@Suite("Protocol-Constrained Generic Functions & Higher-Order Closures (T) -> U")
struct HigherOrderAndGenericFnTests {
    @Test("Generic protocol-constrained free function dispatches across conforming types & rejects non-conformers")
    func genericProtocolConstrainedFreeFunction() throws {
        let src = """
            mod test.proto_generic_fn
            pub protocol Device {
                static fun page_size() -> usize
                static fun align_page(_ n: usize) -> usize
            }
            pub struct GpuDev: Device {
                pub static fun page_size() -> usize { 16384 }
                pub static fun align_page(_ n: usize) -> usize { (n + 16383) & (~16383) }
            }
            pub struct CpuDev: Device {
                pub static fun page_size() -> usize { 128 }
                pub static fun align_page(_ n: usize) -> usize { (n + 127) & (~127) }
            }
            pub fun alloc_aligned<D: Device>(_ bytes: usize) -> usize {
                D.align_page(bytes) + D.page_size()
            }
            test "alloc_aligned<GpuDev> and alloc_aligned<CpuDev> monomorphize and execute natively" {
                alloc_aligned<GpuDev>(1) == 32768 && alloc_aligned<CpuDev>(1) == 256
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)

        // Non-conforming type must be rejected by Checker!
        let badSrc = """
            mod test.proto_bad
            pub protocol Device { static fun page_size() -> usize }
            pub struct Plain { let x: u32 }
            pub fun inspect<D: Device>() -> usize { D.page_size() }
            pub fun caller() -> usize { inspect<Plain>() }
            """
        let badChecked = Checker.check(try Parser.parse(badSrc))
        #expect(!badChecked.isValid)
        #expect(badChecked.diagnostics.contains { $0.message.contains("does not conform to protocol 'Device'") })
    }

    @Test("Higher-order map, filter_count & fold execute inline closures and named functions natively")
    func higherOrderClosuresMapFilterFold() throws {
        let src = """
            mod test.higher_order
            pub fun map_u64(xs: inout Span<u64>, _ f: (u64) -> u64) {
                for i in 0..xs.count {
                    xs[i] = f(xs[i])
                }
            }
            pub fun filter_count_u64(_ xs: Span<u64>, _ pred: (u64) -> bool) -> usize {
                var n: usize = 0
                for i in 0..xs.count {
                    if pred(xs[i]) { n += 1 }
                }
                n
            }
            pub fun fold_u64(_ xs: Span<u64>, initial: u64, _ combine: (u64, u64) -> u64) -> u64 {
                var acc: u64 = initial
                for i in 0..xs.count {
                    acc = combine(acc, xs[i])
                }
                acc
            }
            pub fun triple(_ x: u64) -> u64 { x *% 3 }

            test "inline closures { x in ... } and named function pointers compose map + filter_count + fold" {
                var xs: Span<u64> = Span<u64>(stack: 4)
                xs[0] = 1
                xs[1] = 2
                xs[2] = 3
                xs[3] = 4
                map_u64(inout xs, { x in x *% 2 +% 1 })   // [3, 5, 7, 9]
                let big: usize = filter_count_u64(xs, { x in x >= 6 }) // 2 (7, 9)
                let total: u64 = fold_u64(xs, initial: 0, { a, b in a +% b }) // 24
                map_u64(inout xs, triple) // [9, 15, 21, 27]
                big == 2 && total == 24 && xs[0] == 9 && xs[3] == 27
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test("Capturing closures capture immutable AND mutable outer locals via zero-alloc { fn_ptr, env_ptr }")
    func capturingClosuresImmutableAndMutable() throws {
        let src = """
            mod test.capturing_closures
            pub fun apply_each(_ xs: Span<u64>, _ visitor: (u64) -> void) {
                for i in 0..xs.count {
                    visitor(xs[i])
                }
            }
            pub fun transform_all(xs: inout Span<u64>, _ f: (u64) -> u64) {
                for i in 0..xs.count {
                    xs[i] = f(xs[i])
                }
            }
            test "closures capture immutable scale/bias AND mutate outer var total cleanly" {
                var xs: Span<u64> = Span<u64>(stack: 4)
                xs[0] = 1
                xs[1] = 2
                xs[2] = 3
                xs[3] = 4
                let scale: u64 = 10
                let bias: u64 = 1
                transform_all(inout xs, { x in x *% scale +% bias }) // [11, 21, 31, 41]
                var total: u64 = 0
                apply_each(xs, { v in total = total +% v })
                total == 104 && xs[0] == 11 && xs[3] == 41
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }
}
