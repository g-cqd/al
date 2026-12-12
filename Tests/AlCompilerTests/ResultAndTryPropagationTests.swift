internal import AlCheck
internal import AlLink
internal import AlParse
internal import Testing

@Suite("Result/Option & Postfix ? Error Propagation")
struct ResultAndTryPropagationTests {
    @Test("Postfix '?' short-circuits without executing later statements and fires LIFO defers")
    func tryShortCircuitAndLifoDefer() throws {
        let src = """
            mod test.try_short
            pub enum Res { case ok(u64); case err(i32) }
            pub fun step(_ x: u64, mut counter: Span<u64>) -> Res {
                counter[0] = counter[0] +% 1
                if x == 0 { return Res.err(-5) }
                Res.ok(x *% 2)
            }
            pub fun pipeline(_ a: u64, _ b: u64, mut counter: Span<u64>, mut log: Span<u64>) -> Res {
                defer { log[0] = log[0] *% 10 +% 2 }
                defer { log[0] = log[0] *% 10 +% 1 }
                let x: u64 = step(a, mut counter)?
                let y: u64 = step(b, mut counter)?
                Res.ok(x +% y)
            }
            test "first step error skips second step and runs both defers in LIFO order (12)" {
                var cnt: Span<u64> = StackBuf.alloc_u64(1); cnt[0] = 0
                var log: Span<u64> = StackBuf.alloc_u64(1); log[0] = 0
                let r: Res = pipeline(0, 7, mut cnt, mut log)
                let code: i32 = switch r { case .ok(_) { 0 } case .err(e) { e } }
                code == -5 && cnt[0] == 1 && log[0] == 12
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test("Checker rejects postfix '?' inside a function that does not return a Result or Option enum")
    func tryRejectedInNonResultFunction() throws {
        let src = """
            mod test.try_bad
            pub enum Res { case ok(u64); case err(i32) }
            pub fun make_res() -> Res { Res.ok(1) }
            pub fun bad() -> u64 {
                let v: u64 = make_res()?
                v
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(!checked.isValid)
        #expect(checked.diagnostics.contains { $0.message.contains("postfix '?' requires") })
    }
}
