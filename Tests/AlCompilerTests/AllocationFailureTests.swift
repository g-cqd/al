import AlCheck
import AlLink
import AlParse
import AlVerify
import Testing

/// A failed buffer allocation must trap, never yield a span whose base is null (or `MAP_FAILED`) while its length
/// claims the requested element count; and the verifier must model every buffer kind with its real element type.
@Suite("Buffer allocation failure traps; verifier models buffer element types exactly", .serialized)
struct AllocationFailureTests {
    private static let heap = """
        mod probe.alloc
        pub fun heapWrite(_ n: usize, _ at: usize) -> u8 {
            var buf: Span<u8> = Span<u8>.allocate(count: n)
            if at < n {
                buf[at] = 7
            }
            let r: u8 = at < n ? buf[at] : 0
            buf.deallocate()
            r
        }
        """

    private static let mapped = """
        draft mod probe.mapped
        pub fun mapped(_ n: usize, _ at: usize) -> u64 {
            var m: Span<u64> = Span<u64>(mapped: n)
            if at < n {
                m[at] = 9
            }
            let r: u64 = at < n ? m[at] : 0
            r
        }
        """

    private func run(_ source: String) throws -> [Bool] {
        try AlTestRunner.runTests(Checker.check(try Parser.parse(source))).map(\.passed)
    }

    /// The isolated crash message of a trapping test. The runner reports death by signal N cleanly in
    /// `AlTestOutcome.failureMessage`, so a deliberate trap (`SIGTRAP (signal 5)`) is distinguishable from a
    /// memory fault (`SIGSEGV (signal 11)`, `SIGBUS (signal 10)`).
    private func crashMessage(_ source: String) -> String {
        do {
            let outcomes = try AlTestRunner.runTests(Checker.check(try Parser.parse(source)))
            if let failed = outcomes.first(where: { !$0.passed }), let msg = failed.failureMessage {
                return msg
            }
            return "did not crash"
        } catch let error as LinkError {
            return error.message
        } catch {
            return "\(error)"
        }
    }

    private static func isTrap(_ message: String) -> Bool {
        // ARM64 lowers @llvm.trap() to `brk #1` (SIGTRAP); x86-64 lowers @llvm.trap() to `ud2` (SIGILL).
        message.contains("SIGTRAP (signal 5)") || message.contains("SIGILL (signal 4)")
    }

    @Test("Normal and zero-length heap allocations still work")
    func heapSucceeds() throws {
        #expect(try run(Self.heap + "\ntest \"ok\" { heapWrite(64, 3) == 7 && heapWrite(0, 0) == 0 }\n") == [true])
    }

    @Test("A heap allocation the system cannot satisfy traps instead of writing through a null base")
    func heapFailureTraps() throws {
        let message = crashMessage(Self.heap + "\ntest \"huge\" { heapWrite(1 << 62, 4096) == 7 }\n")
        #expect(Self.isTrap(message), "\(message)")
    }

    @Test("Normal mappings still work")
    func mappingSucceeds() throws {
        #expect(try run(Self.mapped + "\ntest \"ok\" { mapped(4096, 100) == 9 }\n") == [true])
    }

    @Test("A mapping whose byte size overflows traps instead of mapping fewer bytes than the span claims")
    func mappingSizeOverflowTraps() throws {
        let message = crashMessage(Self.mapped + "\ntest \"wrap\" { mapped((1 << 61) + 1, 1 << 24) == 9 }\n")
        #expect(Self.isTrap(message), "\(message)")
    }

    @Test("The verifier models i64 buffers as i64, not bytes, and knows the length of a mapped span")
    func verifierElementTypes() throws {
        let signed = """
            proven mod probe.v64
            pub fun signedSlot() -> i64
            spec {
                ensures result == RESULT
            } {
                var b: Span<i64> = Span<i64>(stack: 4)
                b[1] = -5
                b[1]
            }
            """
        let right = Verifier.verify(Checker.check(try Parser.parse(signed.replacing("RESULT", with: "-5"))))
        #expect(right.allProven)
        let asByte = Verifier.verify(Checker.check(try Parser.parse(signed.replacing("RESULT", with: "251"))))
        #expect(!asByte.allProven)

        let mappedIndex = """
            mod probe.mm
            pub fun mapped(_ at: usize) -> u64 {
                var m: Span<u64> = Span<u64>(mapped: 64)
                if at < 64 {
                    m[at] = 9
                }
                let r: u64 = at < 64 ? m[at] : 0
                    r
            }
            """
        #expect(Verifier.verify(Checker.check(try Parser.parse(mappedIndex))).allProven)
    }
}
