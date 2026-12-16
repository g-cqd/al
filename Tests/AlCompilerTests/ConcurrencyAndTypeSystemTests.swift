internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlLint
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("Concurrency, Actor Isolation, Struct Layouts & Hardware Sync")
struct ConcurrencyAndTypeSystemTests {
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
            pub async fun bad_lock(lock: consuming Lock) -> u32 {
                let r: u32 = await ui_ping()
                let _ = consume lock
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
                pub static fun render(_ v: u32) -> u32 { v + 1 }
                nonisolated pub static fun pure_tag() -> u32 { 7 }
                concurrent pub async static fun load_bg(_ v: u32) -> u32 {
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
                pub static fun render(_ v: u32) -> u32 { v }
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
            pub protocol Hashable { static fun hash(_ v: u32) -> u32 }
            pub struct Item: Hashable { let id: u32 }
            """
        let protoFail = Checker.check(try Parser.parse(missingReq))
        #expect(protoFail.diagnostics.contains { $0.message.contains("does not conform to protocol 'Hashable'") })

        let extendedProto = """
            mod test.protoext
            pub protocol Hashable { static fun hash(_ v: u32) -> u32 }
            pub struct Item { let id: u32 }
            extend Item: Hashable {
                pub static fun hash(_ v: u32) -> u32 { v ^ 0x55 }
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

                pub static fun `switch`(_ `in`: i32, _ `async`: i32) -> i32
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

                pub static fun make(step: u32) -> Counter {
                    Counter(count: 0, step: step)
                }

                pub fun value() -> u32 {
                    self.count
                }

                pub mutating fun increment() -> u32 {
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
                pub mutating fun break_it() {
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

                pub static fun create(_ v: T) -> Box<T> { Box<T>(item: v) }
                pub fun get() -> T { self.item }
                pub mutating fun set(_ v: T) { self.item = v }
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

            pub fun hammer_atomic(counter: inout Atomic<u64>, _ iters: u64) {
                for _ in 0..iters {
                    let _ = counter.fetchAdd(1)
                }
            }

            pub fun hammer_mutex(m: inout Mutex<u64>, _ iters: u64) {
                for _ in 0..iters {
                    let _ = m.withLock { v in
                        v += 1
                        v
                    }
                }
            }
            """
        let concChecked = Checker.check(try Parser.parse(concSrc))
        #expect(concChecked.isValid, "unexpected errors: \(concChecked.diagnostics)")
        let concIR = LLVMEmitter.emit(concChecked, platform: .darwinArm64)
        #expect(concIR.contains("atomicrmw add ptr"))
        #expect(concIR.contains("call void @os_unfair_lock_lock(ptr"))
        #expect(concIR.contains("call void @os_unfair_lock_unlock(ptr"))

        #if os(macOS)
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
        #endif
    }

    @Test(
        "Pure-al TaskGroup.run, global actor os_unfair_lock serialization & Darwin dispatch_semaphore execute with zero C harness"
    )
    func pureAlTaskGroupActorLockAndSemaphore() throws {
        let src = """
            mod test.pure_runtime

            pub global actor CounterActor {
                let id: u32
                pub static isolated(CounterActor) fun step(_ x: u32) -> u32 { x + 1 }
            }

            pub struct Atomic<T> {
                var value: T
                pub static fun create(_ v: T) -> Atomic<T> { Atomic<T>(value: v) }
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
                var done: Atomic<u64> = Atomic<u64>(0)
                TaskGroup<u64>.run(workers: 8) { wid in
                    let _ = CounterActor.step(wid as u32)
                    let _ = done.fetchAdd(1)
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
        let ir = LLVMEmitter.emit(checked, platform: .darwinArm64)
        #expect(ir.contains("@__al_actor_lock_CounterActor = internal global i32 0"))
        #expect(ir.contains("call void @os_unfair_lock_lock(ptr @__al_actor_lock_CounterActor)"))
        #expect(ir.contains("call i32 @pthread_create("))
        #expect(ir.contains("call i32 @pthread_join("))
        #expect(ir.contains("call ptr @dispatch_semaphore_create("))
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed)
    }
}
