internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlLint
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("al Standard Library (testing, concurrency, crypto, io, net, gpu, simd)")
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
        "stdlib/concurrency/session.al",
        "stdlib/crypto/constant_time.al",
        "stdlib/crypto/blake2b.al",
        "stdlib/crypto/argon2.al",
        "stdlib/io/posix.al",
        "stdlib/io/file.al",
        "stdlib/net/addr.al",
        "stdlib/net/tcp.al",
        "stdlib/gpu/metal.al",
        "stdlib/gpu/kernels.al",
        "stdlib/simd/simd.al",
        "stdlib/memory/arena.al",
        "stdlib/collections/vec.al",
        "stdlib/collections/map.al",
        "stdlib/text/utf8.al"
    ]

    @Test("Every stdlib .al file passes AlLinter, FormalSAT inter-procedural proofs, and parallel al test")
    func stdlibLintVerifyAndInlineTests() throws {
        var totalObligations = 0
        var totalInlineTests = 0

        for rel in Self.stdlibFiles {
            let fileURL = TestSupport.repoRoot.appendingPathComponent(rel)
            let src = try String(contentsOf: fileURL, encoding: .utf8)
            let parsed = try Parser.parse(src)

            let lintViolations = AlLinter.lint(source: src, module: parsed)
            #expect(lintViolations.isEmpty, "AlLinter violations in \(rel): \(lintViolations)")

            let mod = ModuleLoader.resolve(parsed, filePath: fileURL.path)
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

    @Test(
        "Generic monomorphization (Box<u32>/Box<u64>) AND 8-thread stress test on hardware Atomic<u64> + os_unfair_lock Mutex<u64>"
    )
    func genericsAndEightThreadHardwareConcurrencyStress() throws {
        // 1. Real zero-cost generic struct monomorphization (`Box<u32>` + `Box<u64>`)
        let genSrc = """
            mod test.generics

            pub struct Box<T> {
                var item: T

                pub fun create(_ v: T) -> Box<T> { Box<T>(item: v) }
                pub fun get(self) -> T { self.item }
                pub fun set(mut self, _ v: T) { self.item = v }
            }

            test "Box<u32> and Box<u64> specialize independently with zero boxing" {
                var b32: Box<u32> = Box<u32>.create(10)
                var b64: Box<u64> = Box<u64>.create(10000000000)
                b32.set(42)
                b64.set(20000000000)
                b32.get() == 42 && b64.get() == 20000000000
            }
            """
        let genChecked = Checker.check(try Parser.parse(genSrc))
        #expect(genChecked.isValid, "unexpected errors: \(genChecked.diagnostics)")
        let genIR = LLVMEmitter.emit(genChecked)
        #expect(genIR.contains("%struct.Box__u32 = type { i32 }"))
        #expect(genIR.contains("%struct.Box__u64 = type { i64 }"))
        let genOutcomes = try AlTestRunner.runTests(genChecked)
        #expect(genOutcomes.count == 1 && genOutcomes[0].passed)

        // 2. Real 8-thread POSIX stress test hammering pure-al Atomic<u64> (ARM64 LSE LDADDAL)
        //    AND pure-al Mutex<u64> (Darwin os_unfair_lock_lock / os_unfair_lock_unlock)!
        let concSrc = """
            mod test.mt_stress

            pub struct Atomic<T> {
                var value: T
            }

            pub struct Mutex<T> {
                var lock_word: u32
                var value: T
            }

            pub fun hammer_atomic(mut counter: Atomic<u64>, _ iters: u64) {
                for _ in 0..iters {
                    let _ = counter.fetch_add(1)
                }
            }

            pub fun hammer_mutex(mut m: Mutex<u64>, _ iters: u64) {
                for _ in 0..iters {
                    let _ = m.with_lock { v in
                        v += 1
                        v
                    }
                }
            }
            """
        let concChecked = Checker.check(try Parser.parse(concSrc))
        #expect(concChecked.isValid, "unexpected errors: \(concChecked.diagnostics)")
        let concIR = LLVMEmitter.emit(concChecked)
        #expect(concIR.contains("atomicrmw add ptr"))
        #expect(concIR.contains("call void @os_unfair_lock_lock(ptr"))
        #expect(concIR.contains("call void @os_unfair_lock_unlock(ptr"))

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-mt-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let llPath = tmpDir.appendingPathComponent("conc.ll").path
        let driverPath = tmpDir.appendingPathComponent("driver.c").path
        let binPath = tmpDir.appendingPathComponent("mt_stress").path
        try concIR.write(toFile: llPath, atomically: true, encoding: .utf8)

        let driverC = """
            #include <pthread.h>
            #include <stdint.h>
            #include <stdio.h>

            typedef struct { uint64_t value; } al_atomic_u64_t;
            typedef struct { uint32_t lock_word; uint64_t value; } al_mutex_u64_t;

            extern void hammer_atomic(al_atomic_u64_t *c, uint64_t iters);
            extern void hammer_mutex(al_mutex_u64_t *m, uint64_t iters);

            static al_atomic_u64_t g_atomic = { 0 };
            static al_mutex_u64_t g_mutex = { 0, 0 };

            static void *worker(void *arg) {
                (void)arg;
                hammer_atomic(&g_atomic, 50000);
                hammer_mutex(&g_mutex, 50000);
                return NULL;
            }

            int main(void) {
                pthread_t th[8];
                for (int i = 0; i < 8; ++i) pthread_create(&th[i], NULL, worker, NULL);
                for (int i = 0; i < 8; ++i) pthread_join(th[i], NULL);
                printf("%llu %llu\\n", (unsigned long long)g_atomic.value, (unsigned long long)g_mutex.value);
                return (g_atomic.value == 400000ULL && g_mutex.value == 400000ULL) ? 0 : 1;
            }
            """
        try driverC.write(toFile: driverPath, atomically: true, encoding: .utf8)
        try LinkerDriver.linkExecutable(inputs: [driverPath, llPath], outputPath: binPath, optimization: "-O2")

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binPath)
        let pipe = Pipe()
        proc.standardOutput = pipe
        try proc.run()
        proc.waitUntilExit()
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        #expect(proc.terminationStatus == 0, "8-thread race detected! output: \(out)")
        #expect(out == "400000 400000")
    }

    @Test("FormalSAT proves Span<T> bounds, catches out-of-bounds bugs, enforces protocol laws & hits ProofCache")
    func spanBoundsProtocolLawsAndProofCache() throws {
        // 1. Safe Span loop (`0..a.len` with `a.len == b.len`) -> FormalSAT proves `span_index_in_bounds`!
        let safeSpan = """
            proven mod test.spanok
            pub fun sum_xor(_ a: Span<u8>, _ b: Span<u8>) -> u8
            spec {
                requires a.len == b.len
                ensures  true
            } {
                var acc: u8 = 0
                for i in 0..a.len {
                    acc |= a[i] ^ b[i]
                }
                acc
            }
            """
        let safeChecked = Checker.check(try Parser.parse(safeSpan))
        let safeReport = Verifier.verify(safeChecked)
        #expect(safeReport.allProven, "expected safe Span loop to prove: \(safeReport.receipts)")
        #expect(safeReport.totalObligations >= 2)

        // Running Verifier a second time hits ProofCache!
        let beforeHits = ProofCache.shared.stats.hits
        _ = Verifier.verify(safeChecked)
        #expect(ProofCache.shared.stats.hits > beforeHits)

        // 2. Buggy Span indexing (`a[i + 1]` inside `0..a.len`) -> FormalSAT catches `span_index_in_bounds`!
        let badSpan = """
            proven mod test.spanbad
            pub fun oob_read(_ a: Span<u8>) -> u8
            spec {
                requires a.len > 0 && a.len < 100
                ensures  true
            } {
                var acc: u8 = 0
                for i in 0..a.len {
                    acc |= a[i + 1]
                }
                acc
            }
            """
        let badSpanReport = Verifier.verify(Checker.check(try Parser.parse(badSpan)))
        #expect(!badSpanReport.allProven)

        // 3. Protocol behavioral law (`ensures result == 0` on `protocol Zeroable`) enforced on conforming struct!
        let badProtoLaw = """
            proven mod test.protolaw
            pub protocol Zeroable {
                fun zero() -> u64
                spec { ensures result == 0 }
            }
            pub struct BrokenZero: Zeroable {
                let raw: u64
                pub fun zero() -> u64
                spec { ensures true } { 1 }
            }
            """
        let lawReport = Verifier.verify(Checker.check(try Parser.parse(badProtoLaw)))
        #expect(!lawReport.allProven)
    }

    @Test(
        "AemiFormal.Symbolic IC3 proves safe sessions, catches reachable forbidden states, exhaustive enum switch & disk ProofCache"
    )
    func sessionIC3ExhaustiveEnumAndDiskProofCache() throws {
        // 1. Safe session proven unboundedly by AemiFormal.Symbolic IC3/PDR!
        let goodSession = """
            mod test.sessok
            pub session Handshake {
                state init -> hello | done
                state hello -> verified | done
                state verified -> done
                state done
                forbid compromised
            }
            """
        let goodReport = Verifier.verify(Checker.check(try Parser.parse(goodSession)))
        #expect(goodReport.allProven, "expected IC3 to prove safe session: \(goodReport.receipts)")
        #expect(goodReport.receipts.contains { $0.functionName == "session.Handshake" && $0.smtHash.hasPrefix("ic3:") })

        // 2. Buggy session where `forbid compromised` IS reachable -> IC3 catches counterexample!
        let badSession = """
            mod test.sessbad
            pub session LeakyHandshake {
                state init -> hello
                state hello -> compromised
                state compromised
                forbid compromised
            }
            """
        let badReport = Verifier.verify(Checker.check(try Parser.parse(badSession)))
        #expect(!badReport.allProven, "expected IC3 to find counterexample reaching 'compromised'")

        // 3. Non-exhaustive switch on an enum without `default` -> compile error listing missing case!
        let nonExhaustive = """
            mod test.nonex
            pub enum Color {
                case red
                case green
                case blue
            }
            pub fun to_code(_ c: Color) -> i32 {
                switch c {
                    case .red   { 1 }
                    case .green { 2 }
                }
            }
            """
        let nonExCheck = Checker.check(try Parser.parse(nonExhaustive))
        #expect(
            nonExCheck.diagnostics.contains {
                $0.message.contains("non-exhaustive switch") && $0.message.contains("blue")
            }
        )

        // 4. Disk-backed ProofCache persistence (.al-cache/proofs.json) round-trip!
        let cachePath = FileManager.default.temporaryDirectory
            .appendingPathComponent("al-proof-cache-\(UUID().uuidString)/proofs.json").path
        defer { try? FileManager.default.removeItem(atPath: (cachePath as NSString).deletingLastPathComponent) }
        try ProofCache.shared.save(toPath: cachePath)
        ProofCache.shared.clear()
        let reloaded = ProofCache.shared.load(fromPath: cachePath)
        #expect(reloaded >= 1)
    }

    @Test(
        "Pure-al TaskGroup.run, global actor os_unfair_lock serialization & Darwin dispatch_semaphore execute with zero C harness"
    )
    func pureAlTaskGroupActorLockAndSemaphore() throws {
        let src = """
            mod test.pure_runtime

            pub global actor CounterActor {
                let id: u32
                pub fun step(_ x: u32) -> u32 { x + 1 }
            }

            pub struct Atomic<T> {
                var value: T
                pub fun create(_ v: T) -> Atomic<T> { Atomic<T>(value: v) }
            }

            pub struct Semaphore {
                let handle: u64
                let capacity: u32
            }

            pub struct TaskGroup<T> {
                var in_flight: u32
            }

            test "8 pure-al TaskGroup threads synchronize via Semaphore, Atomic<u64>, and serialized CounterActor" {
                var sem: Semaphore = Semaphore.create(initial: 0, capacity: 8)
                var done: Atomic<u64> = Atomic<u64>.create(0)
                TaskGroup<u64>.run(workers: 8) { wid in
                    let _ = CounterActor.step(wid as u32)
                    let _ = done.fetch_add(1)
                    let _ = sem.signal()
                }
                for _ in 0..8 {
                    let _ = sem.wait()
                }
                sem.destroy()
                done.load() == 8
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked)
        #expect(ir.contains("@__al_actor_lock_CounterActor = internal global i32 0"))
        #expect(ir.contains("call void @os_unfair_lock_lock(ptr @__al_actor_lock_CounterActor)"))
        #expect(ir.contains("call i32 @pthread_create("))
        #expect(ir.contains("call i32 @pthread_join("))
        #expect(ir.contains("call ptr @dispatch_semaphore_create("))
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test("Cross-file `use` imports resolve transitive stdlib dependencies and enforce `private` isolation")
    func crossFileUseImportsAndPrivacy() throws {
        let src = """
            mod test.use_consumer

            use al.std.crypto.constant_time
            use al.std.crypto.blake2b

            pub fun hashes_equal() -> bool {
                var msg: Span<u8> = StackBuf.alloc(3)
                msg[0] = 97; msg[1] = 98; msg[2] = 99
                var d1: Span<u8> = StackBuf.alloc(32)
                var d2: Span<u8> = StackBuf.alloc(32)
                Blake2b.hash(msg, byte_len: 3, mut d1, digest_len: 32)
                Blake2b.hash(msg, byte_len: 3, mut d2, digest_len: 32)
                ConstantTime.equal_bytes(d1, d2)
            }

            test "imported Blake2b and ConstantTime compile and run across module boundary" {
                hashes_equal()
            }
            """
        let parsed = try Parser.parse(src)
        #expect(parsed.imports.map(\.qualifiedName) == ["al.std.crypto.constant_time", "al.std.crypto.blake2b"])
        let resolved = ModuleLoader.resolve(
            parsed,
            searchRoots: [TestSupport.repoRoot.appendingPathComponent("stdlib").path]
        )
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }

    @Test("Comptime generic parameter (#W: usize) monomorphizes, verifies in FormalSAT, and folds constants in LLVM IR")
    func comptimeGenericSpecialization() throws {
        let src = """
            proven mod test.comptime_grid

            pub struct Grid<#W: usize> {
                pub fun cell_count() -> usize
                spec { ensures result == #W * #W } {
                    #W * #W
                }

                pub fun row_of(_ idx: usize) -> usize
                spec {
                    requires idx < #W * #W
                    ensures  result < #W
                } {
                    idx / #W
                }

                pub fun col_of(_ idx: usize) -> usize
                spec {
                    requires idx < #W * #W
                    ensures  result < #W
                } {
                    idx % #W
                }
            }

            suite "Comptime Grid<3> & Grid<4>" {
                test "Grid<3> and Grid<4> specialize independently with exact bounds" {
                    Grid<3>.cell_count() == 9
                        && Grid<4>.cell_count() == 16
                        && Grid<3>.row_of(7) == 2
                        && Grid<3>.col_of(7) == 1
                        && Grid<4>.row_of(13) == 3
                        && Grid<4>.col_of(13) == 1
                }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.allProven, "FormalSAT failed on comptime specializations: \(report.receipts)")
        #expect(report.receipts.contains { $0.functionName == "Grid__3.row_of" })
        #expect(report.receipts.contains { $0.functionName == "Grid__4.col_of" })

        let ir = LLVMEmitter.emit(checked)
        #expect(ir.contains("@Grid__3__row_of("))
        #expect(ir.contains("udiv i64 %idx, 3"))
        #expect(ir.contains("@Grid__4__col_of("))
        #expect(ir.contains("urem i64 %idx, 4"))
        // ComptimeFolder folds `#W * #W` -> constant `9` and `16`, total pure functions carry `memory(none)`,
        // and FormalSAT-proven `ensures result <= K` emits LLVM `range(iN 0, K+1)`!
        #expect(ir.contains("ret i64 9"))
        #expect(ir.contains("ret i64 16"))
        #expect(ir.contains("memory(none)"))
        #expect(ir.contains("noundef"))

        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)

        // Pure protocol generics (`struct ProtoGrid<W: GridDim>`) WITHOUT any `#` annotation
        // ALSO automatically infer `Dim3.width() == 3` & `Dim4.width() == 4`, fold constants & prove in FormalSAT!
        let pureGenericSrc = """
            mod test.pure_generic_grid

            pub protocol GridDim {
                fun width() -> usize
            }
            pub struct Dim3: GridDim { pub fun width() -> usize { 3 } }
            pub struct Dim4: GridDim { pub fun width() -> usize { 4 } }

            pub struct ProtoGrid<W: GridDim> {
                pub fun cells() -> usize
                spec { ensures result == W.width() * W.width() } {
                    W.width() * W.width()
                }
                pub fun is_odd_grid() -> bool {
                    if (W.width() & 1) == 1 { true } else { false }
                }
            }

            test "pure generic ProtoGrid<Dim3> and ProtoGrid<Dim4> fold automatically with zero # syntax" {
                ProtoGrid<Dim3>.cells() == 9
                    && ProtoGrid<Dim4>.cells() == 16
                    && ProtoGrid<Dim3>.is_odd_grid()
                    && !ProtoGrid<Dim4>.is_odd_grid()
            }
            """
        let pgChecked = Checker.check(try Parser.parse(pureGenericSrc))
        #expect(pgChecked.isValid, "unexpected errors: \(pgChecked.diagnostics)")
        let pgReport = Verifier.verify(pgChecked)
        #expect(pgReport.allProven, "FormalSAT failed on pure generic specializations: \(pgReport.receipts)")
        let pgIR = LLVMEmitter.emit(pgChecked)
        #expect(pgIR.contains("@ProtoGrid__Dim3__cells("))
        #expect(pgIR.contains("ret i64 9"))
        #expect(pgIR.contains("ret i64 16"))
        #expect(pgIR.contains("ret i1 true"))
        #expect(pgIR.contains("ret i1 false"))
        #expect(pgIR.contains("noundef zeroext i1 @ProtoGrid__Dim3__is_odd_grid("))
        let pgOutcomes = try AlTestRunner.runTests(pgChecked)
        #expect(pgOutcomes.count == 1 && pgOutcomes[0].passed)

        // Verify `native "al" fun` expands Span<T> to `(ptr, i64)` while `native "C" fun` uses single `ptr`!
        let abiSrc = """
            mod test.native_abi
            native "al" fun al_span_helper(_ buf: Span<u8>) -> bool
            native "C" fun c_buf_helper(_ buf: Span<u8>, _ len: usize) -> i32
            pub fun bridge(_ buf: Span<u8>) -> i32 {
                if al_span_helper(buf) { c_buf_helper(buf, buf.len) } else { 0 }
            }
            """
        let abiIR = LLVMEmitter.emit(Checker.check(try Parser.parse(abiSrc)))
        #expect(abiIR.contains("declare zeroext i1 @al_span_helper(ptr, i64)"))
        #expect(abiIR.contains("declare i32 @c_buf_helper(ptr, i64)"))
        #expect(abiIR.contains("call i1 @al_span_helper(ptr %buf_ptr, i64 %buf_len)"))
        #expect(abiIR.contains("call i32 @c_buf_helper(ptr %buf_ptr, i64 %buf_len)"))
    }
}
