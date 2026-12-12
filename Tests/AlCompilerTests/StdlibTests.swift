internal import AlCheck
internal import AlLink
internal import AlLint
internal import AlParse
internal import AlRuntime
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("al Standard Library (testing, concurrency, io, net, gpu) & Apple Silicon Runtime")
struct StdlibTests {
    private static let stdlibFiles = [
        "stdlib/testing/assert.al",
        "stdlib/testing/registry.al",
        "stdlib/testing/clock.al",
        "stdlib/testing/probe.al",
        "stdlib/testing/task_spy.al",
        "stdlib/testing/property.al",
        "stdlib/concurrency/parallel.al",
        "stdlib/concurrency/atomic.al",
        "stdlib/concurrency/sync.al",
        "stdlib/concurrency/task.al",
        "stdlib/concurrency/thread.al",
        "stdlib/io/posix.al",
        "stdlib/io/file.al",
        "stdlib/net/addr.al",
        "stdlib/net/tcp.al",
        "stdlib/gpu/metal.al",
        "stdlib/gpu/kernels.al"
    ]

    @Test("Every stdlib .al file passes AlLinter, FormalSAT inter-procedural proofs, and parallel al test")
    func stdlibLintVerifyAndInlineTests() throws {
        var totalObligations = 0
        var totalInlineTests = 0

        for rel in Self.stdlibFiles {
            let src = try String(contentsOf: TestSupport.repoRoot.appendingPathComponent(rel), encoding: .utf8)
            let mod = try Parser.parse(src)

            let lintViolations = AlLinter.lint(source: src, module: mod)
            #expect(lintViolations.isEmpty, "AlLinter violations in \(rel): \(lintViolations)")

            let checked = Checker.check(mod)
            #expect(checked.isValid, "Checker errors in \(rel): \(checked.diagnostics)")

            let report = Verifier.verify(checked)
            #expect(report.allProven, "FormalSAT failed in \(rel): \(report.receipts)")
            totalObligations += report.totalObligations

            let receiptJSON = report.toReceiptJSON()
            #expect(receiptJSON.contains("\"all_proven\": true"))

            let outcomes = try AlTestRunner.runTests(checked)
            for item in outcomes {
                #expect(item.passed, "inline test '\(item.name)' failed in \(rel)")
            }
            totalInlineTests += outcomes.count
        }

        // Confirm substantial real FormalSAT proof obligations & inline tests ran across stdlib/!
        #expect(totalObligations >= 35, "expected >=35 FormalSAT obligations in stdlib/, got \(totalObligations)")
        #expect(totalInlineTests >= 8, "expected >=8 inline stdlib tests, got \(totalInlineTests)")
    }

    @Test("FormalSAT proves loop termination (`limit` strictly decreases) AND catches non-terminating loops")
    func formalLoopTerminationProof() throws {
        let goodLoop = """
            proven mod test.term
            pub fun countdown(_ n: u32) -> u32
            spec {
                requires n <= 100
                ensures  true
            } {
                var i: u32 = n
                for i > 0 limit i {
                    i = i - 1
                }
                i
            }
            """
        let goodReport = Verifier.verify(Checker.check(try Parser.parse(goodLoop)))
        #expect(goodReport.allProven)

        // Buggy loop increments `i` instead of decrementing -> FormalSAT catches `loop_limit_decreases`!
        let badLoop = """
            proven mod test.badterm
            pub fun diverge(_ n: u32) -> u32
            spec {
                requires n > 0 && n < 100
                ensures  true
            } {
                var i: u32 = n
                for i > 0 limit i {
                    i = i + 1
                }
                i
            }
            """
        let badReport = Verifier.verify(Checker.check(try Parser.parse(badLoop)))
        #expect(!badReport.allProven)
    }

    @Test("Actor isolation (#MainActor, custom global actor, #concurrent), lock-across-await & mul overflow")
    func actorIsolationAndSyncSafety() throws {
        // 1. Custom global actor + #concurrent hopping with `await` passes cleanly
        let validActors = """
            mod test.actors
            pub global actor DatabaseActor {
                let pool_id: u32
            }
            isolated(DatabaseActor)
            pub async fun query_row(_ id: u32) -> u32 { id }
            concurrent
            pub async fun fetch_async(_ id: u32, _ on_done: isolated(main) async (u32) -> u32) -> u32 {
                async let row: u32 = query_row(id)
                await row
            }
            """
        let validCheck = Checker.check(try Parser.parse(validActors))
        #expect(validCheck.isValid, "unexpected errors: \(validCheck.diagnostics)")

        // 2. Calling isolated(DatabaseActor) synchronously from concurrent WITHOUT `await` -> compile error!
        let missingAwait = """
            mod test.badactor
            pub global actor DatabaseActor { let id: u32 }
            isolated(DatabaseActor)
            pub fun write_row(_ id: u32) -> u32 { id }
            concurrent
            pub async fun bad_caller(_ id: u32) -> u32 {
                write_row(id)
            }
            """
        let badActorCheck = Checker.check(try Parser.parse(missingAwait))
        #expect(
            badActorCheck.diagnostics.contains {
                $0.message.contains("isolated(DatabaseActor)") && $0.message.contains("await")
            }
        )

        // 3. Holding a linear `Lock` handle across an `await` suspension point -> compile error!
        let lockAcrossAwait = """
            mod test.deadlock
            isolated(main)
            pub async fun ui_ping() -> u32 { 1 }
            concurrent
            pub async fun bad_lock(move lock: Lock) -> u32 {
                let r: u32 = await ui_ping()
                let _ = move lock
                r
            }
            """
        let lockCheck = Checker.check(try Parser.parse(lockAcrossAwait))
        #expect(lockCheck.diagnostics.contains { $0.message.contains("Lock") && $0.message.contains("await") })

        // 4. Unbounded `*` multiplication overflow is caught by FormalSAT!
        let badMul = """
            proven mod test.mulovf
            pub fun square(_ x: u32) -> u32
            spec { ensures true } {
                x * x
            }
            """
        let mulReport = Verifier.verify(Checker.check(try Parser.parse(badMul)))
        #expect(!mulReport.allProven)
    }

    @Test("Struct-level isolated(main), concurrent/nonisolated opt-outs, protocol/extend & serialized suite")
    func structIsolationProtocolsAndSerializedSuite() throws {
        // 1. Struct-level `isolated(main)` propagates to methods, while `nonisolated` and `concurrent` opt out!
        let structIso = """
            mod test.structiso
            isolated(main)
            pub struct ViewModel {
                let version: u32
                pub fun render(_ v: u32) -> u32 { v + 1 }
                nonisolated pub fun pure_tag() -> u32 { 7 }
                concurrent pub async fun load_bg(_ v: u32) -> u32 {
                    let t: u32 = ViewModel.pure_tag()
                    await ViewModel.render(v + t)
                }
            }
            """
        let okCheck = Checker.check(try Parser.parse(structIso))
        #expect(okCheck.isValid, "unexpected errors: \(okCheck.diagnostics)")

        // Calling `ViewModel.render` synchronously from `concurrent` WITHOUT `await` -> compile error!
        let badStructCall = """
            mod test.badstructiso
            isolated(main)
            pub struct ViewModel {
                let version: u32
                pub fun render(_ v: u32) -> u32 { v }
            }
            concurrent
            pub async fun bad_bg() -> u32 {
                ViewModel.render(1)
            }
            """
        let badCheck = Checker.check(try Parser.parse(badStructCall))
        #expect(badCheck.diagnostics.contains { $0.message.contains("isolated(main)") && $0.message.contains("await") })

        // 2. Protocol conformance verified across inline `: Proto` and retroactive `extend Type: Proto`!
        let missingReq = """
            mod test.protofail
            pub protocol Hashable { fun hash(_ v: u32) -> u32 }
            pub struct Item: Hashable { let id: u32 }
            """
        let protoFail = Checker.check(try Parser.parse(missingReq))
        #expect(protoFail.diagnostics.contains { $0.message.contains("does not conform to protocol 'Hashable'") })

        let extendedProto = """
            mod test.protoext
            pub protocol Hashable { fun hash(_ v: u32) -> u32 }
            pub struct Item { let id: u32 }
            extend Item: Hashable {
                pub fun hash(_ v: u32) -> u32 { v ^ 0x55 }
            }
            serialized suite "Extended Conformance" {
                test "hash via extend" { Item.hash(0) == 0x55 }
            }
            """
        let extChecked = Checker.check(try Parser.parse(extendedProto))
        #expect(extChecked.isValid, "unexpected errors: \(extChecked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(extChecked)
        #expect(outcomes.count == 1)
        #expect(outcomes[0].passed && outcomes[0].isSerialized)
    }

    @Test("Backtick-escaped reserved words (`type`, `let`, `in`, `default`, `async`) work as identifiers end-to-end")
    func backtickEscapedIdentifiers() throws {
        let src = """
            proven mod test.backticks

            pub struct Record {
                let `type`: i32
                let `default`: i32

                pub fun `switch`(_ `in`: i32, _ `async`: i32) -> i32
                spec {
                    requires `in` >= 0 && `in` <= 100
                    requires `async` >= 0 && `async` <= 100
                    ensures  result == `in` + `async`
                } {
                    let `let`: i32 = `in` + `async`
                    `let`
                }
            }

            test "backtick identifiers execute natively" {
                Record.`switch`(17, 25) == 42
            }
            """
        let mod = try Parser.parse(src)
        let checked = Checker.check(mod)
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.allProven, "FormalSAT failed on backtick identifiers: \(report.receipts)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test("Composite struct layout, constructors, self/mut self instance methods & let-field immutability")
    func compositeStructLayoutAndInstanceMethods() throws {
        let src = """
            mod test.structs

            pub struct Counter {
                var count: u32
                let step: u32

                pub fun make(step: u32) -> Counter {
                    Counter(count: 0, step: step)
                }

                pub fun value(self) -> u32 {
                    self.count
                }

                pub fun increment(mut self) -> u32 {
                    self.count += self.step
                    self.count
                }
            }

            suite "Counter" {
                test "Counter constructs, mutates via mut self, and reads fields" for step in [1, 5, 10] {
                    var c: Counter = Counter.make(step: step as u32)
                    let v1: u32 = c.increment()
                    let v2: u32 = c.increment()
                    v1 == (step as u32) && v2 == ((step as u32) * 2) && c.value() == v2 && c.step == (step as u32)
                }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 3 && outcomes.allSatisfy { $0.passed })

        // Attempting to mutate an immutable `let` field must be rejected by Checker!
        let badMut = """
            mod test.badmut
            pub struct Counter {
                let step: u32
                pub fun break_it(mut self) {
                    self.step = 99
                }
            }
            """
        let badCheck = Checker.check(try Parser.parse(badMut))
        #expect(badCheck.diagnostics.contains { $0.message.contains("immutable 'let' field 'step'") })
    }

    @Test("POSIX file I/O and POSIX loopback TCP + Darwin kqueue execute live")
    func posixIOAndLoopbackTCP() throws {
        // 1. POSIX file write + read round-trip
        let tmpPath = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-posix-\(UUID().uuidString).bin").path
        defer { try? FileManager.default.removeItem(atPath: tmpPath) }
        let payload = Array("al-posix-io-verified-2026".utf8)
        try AlPosixIO.writeFile(path: tmpPath, bytes: payload)
        let readBack = try AlPosixIO.readFile(path: tmpPath)
        #expect(readBack == payload)

        // 2. POSIX loopback TCP listener + client + Darwin kqueue readiness!
        let (listenerFD, port) = try AlPosixNet.listenLoopback()
        defer { AlPosixNet.closeFD(listenerFD) }
        let clientFD = try AlPosixNet.connectLoopback(port: port)
        defer { AlPosixNet.closeFD(clientFD) }
        #expect(try AlPosixNet.waitReadable(fd: listenerFD, timeoutMs: 1000))
        let serverFD = try AlPosixNet.acceptConnection(listenerFD: listenerFD)
        defer { AlPosixNet.closeFD(serverFD) }

        let msg = Array("ping-over-posix-kqueue".utf8)
        try AlPosixNet.sendAll(fd: clientFD, bytes: msg)
        #expect(try AlPosixNet.waitReadable(fd: serverFD, timeoutMs: 1000))
        let received = try AlPosixNet.recvBytes(fd: serverFD, maxBytes: 64)
        #expect(received == msg)
    }

    #if os(macOS)
        @Test("Apple Silicon Metal GPU Unified Memory executes vec_add_u32 over 1,048,576 elements")
        func appleSiliconMetalUnifiedMemoryCompute() throws {
            let count = 1_048_576
            let (stats, first, last) = try AlMetalGPU.runVecAddU32(count: count, threadsPerGroup: 256, iterations: 16)
            #expect(stats.alignedBytes == count * 4)
            #expect(stats.threadgroups == 4096)
            #expect(first == 1)  // 0 + (0*2 + 1)
            let expectedLast = UInt32(count - 1) &+ UInt32((count - 1) * 2 + 1)
            #expect(last == expectedLast)
            #expect(stats.bandwidthGBs > 1.0)
        }
    #endif
}
