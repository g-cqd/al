internal import AlCheck
internal import AlLink
internal import AlParse
internal import Testing

@Suite("Linear Resource Safety (move self + defer LIFO) & Apple Silicon Metal GPU")
struct LinearDeferAndMetalTests {
    @Test("Linear struct consumed via defer { h.release() } passes Checker and forbids leaks & double-release")
    func linearDeferConsumptionAndLeakRejection() throws {
        let validSrc = """
            mod test.linear_ok
            pub linear struct Handle {
                let fd: i32
                pub static fun open(_ fd: i32) -> Handle { Handle(fd: fd) }
                pub fun read() -> i32 { self.fd }
                pub consuming fun close() {}
            }
            pub fun good() -> i32 {
                let h: Handle = Handle.open(7)
                defer { h.close() }
                h.read()
            }
            """
        let validChecked = Checker.check(try Parser.parse(validSrc))
        #expect(validChecked.isValid, "expected defer { h.close() } to satisfy linearity: \(validChecked.diagnostics)")

        let leakSrc = """
            mod test.linear_leak
            pub linear struct Handle {
                let fd: i32
                pub static fun open(_ fd: i32) -> Handle { Handle(fd: fd) }
                pub consuming fun close() {}
            }
            pub fun leaked() -> i32 {
                let h: Handle = Handle.open(7)
                0
            }
            """
        let leakChecked = Checker.check(try Parser.parse(leakSrc))
        #expect(!leakChecked.isValid)
        #expect(leakChecked.diagnostics.contains { $0.message.contains("never consumed") })

        let doubleReleaseSrc = """
            mod test.linear_double
            pub linear struct Handle {
                let fd: i32
                pub static fun open(_ fd: i32) -> Handle { Handle(fd: fd) }
                pub consuming fun close() {}
            }
            pub fun double_free() -> i32 {
                let h: Handle = Handle.open(7)
                defer { h.close() }
                h.close()
                0
            }
            """
        let doubleChecked = Checker.check(try Parser.parse(doubleReleaseSrc))
        #expect(!doubleChecked.isValid)
        #expect(
            doubleChecked.diagnostics.contains {
                $0.message.contains("cannot be moved more than once") || $0.message.contains("already-moved")
            }
        )
    }

    @Test("Returning a linear struct transfers ownership to the caller without false leak diagnostics")
    func returningLinearStructTransfersOwnership() throws {
        let src = """
            mod test.linear_return
            pub linear struct Token {
                let id: u64
                pub static fun mint(_ id: u64) -> Token {
                    let t: Token = Token(id: id)
                    t
                }
                pub consuming fun burn() {}
            }
            pub fun consume() -> u64 {
                let t: Token = Token.mint(99)
                defer { t.burn() }
                t.id
            }
            test "linear struct mint -> return -> defer burn compiles and executes" {
                consume() == 99
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected diagnostics: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test("LIFO defer executes in exact reverse order on both normal return and early return")
    func lifoDeferRuntimeOrder() throws {
        let src = """
            mod test.defer_lifo
            pub fun trace(early: bool, out: inout Span<u64>) -> u64 {
                defer { out[0] = out[0] *% 10 +% 3 }
                defer { out[0] = out[0] *% 10 +% 2 }
                defer { out[0] = out[0] *% 10 +% 1 }
                if early { return 10 }
                20
            }
            test "three nested defers fire 1 -> 2 -> 3 on normal and early return" {
                var a: Span<u64> = Span<u64>(stack: 1)
                a[0] = 0
                var b: Span<u64> = Span<u64>(stack: 1)
                b[0] = 0
                let r1: u64 = trace(early: false, inout a)
                let r2: u64 = trace(early: true, inout b)
                r1 == 20 && a[0] == 123 && r2 == 10 && b[0] == 123
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid)
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }
}
