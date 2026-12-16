import AlCheck
import AlEmitLLVM
import AlLink
import AlParse
import Foundation
import Testing

@Suite("t211 Concurrency & Throw Safety: Mutex.withLock Unwind/Linux Spinlock (C-3) & Linear Throw Leaks (C-5)")
struct ConcurrencyAndThrowSafetyTests {
    @Test("C-3: Mutex.withLock unlocks on early return & throw (no deadlock) and uses 4-byte atomic spinlock on Linux")
    func testMutexWithLockUnwindAndLinuxSpinlock() throws {
        let root = TestSupport.repoRoot
        let src = """
            mod probe.t211_mtx
            use al.std.concurrency.sync
            pub enum MyErr { case boom }
            pub fun fail() throws(MyErr) -> u64 { throw .boom }
            pub fun earlyReturn(m: inout Mutex<u64>, _ flag: bool) -> u64 {
                m.withLock { val in
                    if flag { return 99 }
                    val
                }
                0
            }
            pub fun earlyThrow(m: inout Mutex<u64>) throws(MyErr) -> u64 {
                m.withLock { val in
                    let x: u64 = try fail()
                    val +% x
                }
            }
            pub fun main() -> i32 {
                var m: Mutex<u64> = Mutex<u64>(41)
                let r1: u64 = earlyReturn(inout m, true)
                let caught: u64 = do { try earlyThrow(inout m) } catch _ { 7 }
                // If either earlyReturn or earlyThrow failed to unlock, this next withLock would deadlock!
                let r2: u64 = m.withLock { val in val +% 1 }
                (r1 == 99 && caught == 7 && r2 == 42) ? 0 : 1
            }
            """
        let checked = Checker.check(ModuleLoader.resolve(try Parser.parse(src), searchRoots: [root.path]))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)

        // Verify Linux x86-64 IR uses 4-byte atomic cmpxchg spinlock (NOT 40-byte pthread_mutex_lock on i32!).
        let linuxIR = LLVMEmitter.emit(checked, platform: .linuxX86_64)
        #expect(linuxIR.contains("cmpxchg ptr"))
        #expect(linuxIR.contains("store atomic i32 0, ptr"))
        #expect(!linuxIR.contains("call i32 @pthread_mutex_lock("))
        #expect(!linuxIR.contains("call i32 @pthread_mutex_unlock("))
    }

    @Test("C-5: Rejects linear String leaks on try/throw unwind paths while accepting defer/RAII cleanup")
    func testLinearResourceLeakOnTryAndThrow() throws {
        let root = TestSupport.repoRoot
        let badSrc = """
            mod probe.t211_lin_bad
            use al.std.text.string
            pub enum MyErr { case boom }
            pub fun fail() throws(MyErr) -> u64 { throw .boom }
            pub fun leakyTop() throws(MyErr) -> u64 {
                let s: String = "0123456789ABCDEFGH"
                let x: u64 = try fail()
                s.release()
                x
            }
            pub fun leakyDo() -> u64 {
                do {
                    let s: String = "0123456789ABCDEFGH"
                    let x: u64 = try fail()
                    s.release()
                    x
                } catch _ {
                    0
                }
            }
            """
        let badChecked = Checker.check(ModuleLoader.resolve(try Parser.parse(badSrc), searchRoots: [root.path]))
        #expect(!badChecked.isValid)
        #expect(
            badChecked.diagnostics.contains { $0.functionName == "leakyTop" && $0.message.contains("leaked on throw") }
        )
        #expect(
            badChecked.diagnostics.contains { $0.functionName == "leakyDo" && $0.message.contains("leaked on throw") }
        )

        let goodSrc = """
            mod probe.t211_lin_good
            use al.std.text.string
            pub enum MyErr { case boom }
            pub fun fail() throws(MyErr) -> u64 { throw .boom }
            pub fun safeWithDefer() throws(MyErr) -> u64 {
                let s: String = "0123456789ABCDEFGH"
                defer { s.release() }
                try fail()
            }
            pub fun safeWithRaii() throws(MyErr) -> u64 {
                let s: String = "0123456789ABCDEFGH"
                let n: usize = s.count
                let x: u64 = try fail()
                x +% (n as u64)
            }
            pub fun main() -> i32 {
                let a: u64 = do { try safeWithDefer() } catch _ { 11 }
                let b: u64 = do { try safeWithRaii() } catch _ { 22 }
                (a == 11 && b == 22) ? 0 : 1
            }
            """
        let goodChecked = Checker.check(ModuleLoader.resolve(try Parser.parse(goodSrc), searchRoots: [root.path]))
        #expect(goodChecked.isValid, "unexpected errors: \(goodChecked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: goodChecked) == 0)
    }

    @Test(
        "RT-11 C-2: Rejects double-free of outer linear String across do { s.release(); try fail() } catch { s.release() }"
    )
    func testRt11DoCatchLinearDoubleFreeRejected() throws {
        let root = TestSupport.repoRoot
        let dfSrc = """
            mod probe.rt11_df
            use al.std.text.string
            pub enum MyErr { case boom }
            pub fun fail() throws(MyErr) -> u64 { throw .boom }
            pub fun main() -> i32 {
                let s: String = "0123456789ABCDEFGH"
                let _r: u64 = do {
                    s.release()
                    try fail()
                } catch _ {
                    s.release()
                    0
                }
                0
            }
            """
        let dfChecked = Checker.check(ModuleLoader.resolve(try Parser.parse(dfSrc), searchRoots: [root.path]))
        #expect(!dfChecked.isValid)
        #expect(dfChecked.diagnostics.contains { $0.message.contains("already-moved linear value 's'") })
    }
}
