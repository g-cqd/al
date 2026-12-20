internal import AlCheck
internal import AlLink
internal import AlParse
internal import Testing

@Suite("Zero-Cost Typed throws(E), throw, try, do/catch & defer(on_error)")
struct TypedThrowsTests {
    @Test("Typed throws(E) propagates values, catches payload errors & runs defer + defer(on_error) in LIFO order")
    func typedThrowsCatchAndDeferOnError() throws {
        let src = """
            mod test.typed_throws
            pub enum ParseErr {
                case empty
                case bad_byte(u32)
            }
            pub fun parse_code(_ x: u32, log: inout Span<u64>) throws(ParseErr) -> u32 {
                defer { log[0] = log[0] *% 10 +% 2 }
                defer(on_error) { log[0] = log[0] *% 10 +% 1 }
                if x == 0 { throw ParseErr.empty }
                if x > 100 { throw ParseErr.bad_byte(x) }
                x *% 3
            }
            pub fun wrapper(_ x: u32, log: inout Span<u64>) throws(ParseErr) -> u32 {
                let v: u32 = try parse_code(x, inout log)
                v +% 1
            }
            throws test "happy path skips defer(on_error) and returns unwrapped u32" {
                var log: Span<u64> = Span<u64>(stack: 1)
                log[0] = 0
                let v: u32 = try wrapper(10, inout log)
                v == 31 && log[0] == 2
            }
            test "do/catch catches typed ParseErr payload and fires both defer(on_error) and defer (12)" {
                var log: Span<u64> = Span<u64>(stack: 1)
                log[0] = 0
                let caught: u32 = do {
                    let _v: u32 = try wrapper(250, inout log)
                    0
                } catch err {
                    switch err {
                        case .empty { 1 }
                        case .bad_byte(b) { b }
                    }
                }
                caught == 250 && log[0] == 12
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 2 && outcomes.allSatisfy(\.passed))
    }

    @Test("throws test fails cleanly when an uncaught error is thrown instead of crashing")
    func uncaughtThrowFailsThrowsTest() throws {
        let src = """
            mod test.throws_fail
            pub enum Boom { case exploded }
            pub fun fail_now() throws(Boom) -> u32 {
                throw Boom.exploded
            }
            throws test "uncaught throw returns false" {
                let _v: u32 = try fail_now()
                true
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid)
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && !outcomes[0].passed)
    }

    @Test("Checker rejects missing 'try', uncaught throwing call, and mismatched typed error throws")
    func checkerEnforcesTypedThrowsContracts() throws {
        let missingTry = """
            mod test.missing_try
            pub enum E { case fail }
            pub fun f() throws(E) -> u32 { 1 }
            pub fun g() throws(E) -> u32 { f() }
            """
        let c1 = Checker.check(try Parser.parse(missingTry))
        #expect(!c1.isValid && c1.diagnostics.contains { $0.message.contains("requires 'try'") })

        let uncaught = """
            mod test.uncaught
            pub enum E { case fail }
            pub fun f() throws(E) -> u32 { 1 }
            pub fun g() -> u32 { try f() }
            """
        let c2 = Checker.check(try Parser.parse(uncaught))
        #expect(!c2.isValid && c2.diagnostics.contains { $0.message.contains("do { ... } catch") })

        let mismatched = """
            mod test.mismatch
            pub enum E1 { case a }
            pub enum E2 { case b }
            pub fun f() throws(E1) -> u32 {
                throw E2.b
            }
            """
        let c3 = Checker.check(try Parser.parse(mismatched))
        #expect(!c3.isValid && c3.diagnostics.contains { $0.message.contains("cannot throw") })
    }
}
