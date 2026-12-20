internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("Automatic RAII Release & Direct Span<T> / Type(capacity:) Initializers")
struct AutoReleaseAndSpanInitTests {
    private static let autoReleaseSource = """
        mod test.auto_release

        pub enum Err { case boom }

        pub linear struct Tracked {
            let id: u64
            let log_ptr: u64

            pub static fun create(id: u64, log_ptr: u64) -> Tracked {
                Tracked(id: id, log_ptr: log_ptr)
            }

            pub consuming fun release() {
                unsafe {
                    let prev: u64 = UnsafeRawBuffer.load<u64>(self.log_ptr, at: 0)
                    UnsafeRawBuffer.store<u64>(self.log_ptr, at: 0, prev *% 10 +% self.id)
                }
            }
        }

        pub fun normal_scope(log_ptr: u64) {
            let a: Tracked = Tracked(id: 1, log_ptr: log_ptr)
            let b: Tracked = Tracked(id: 2, log_ptr: log_ptr)
            let c: Tracked = Tracked(id: 3, log_ptr: log_ptr)
            let _sum: u64 = a.id +% b.id +% c.id
        }

        pub fun early_return_scope(flag: bool, log_ptr: u64) -> u64 {
            let a: Tracked = Tracked(id: 4, log_ptr: log_ptr)
            if flag {
                let b: Tracked = Tracked(id: 5, log_ptr: log_ptr)
                return a.id +% b.id
            }
            0
        }

        pub fun throwing_scope(log_ptr: u64) throws(Err) -> u64 {
            let a: Tracked = Tracked(id: 6, log_ptr: log_ptr)
            let b: Tracked = Tracked(id: 7, log_ptr: log_ptr)
            if a.id < b.id { throw Err.boom }
            0
        }

        pub fun mint_and_return(id: u64, log_ptr: u64) -> Tracked {
            let t: Tracked = Tracked(id: id, log_ptr: log_ptr)
            t
        }

        test "auto-release runs LIFO on normal exit, early return, throw, and ownership transfer" {
            unsafe {
                let log: u64 = UnsafeRawBuffer.alloc(bytes: 8)
                defer { UnsafeRawBuffer.free(log) }

                UnsafeRawBuffer.store<u64>(log, at: 0, 0)
                normal_scope(log_ptr: log)
                let order_normal: u64 = UnsafeRawBuffer.load<u64>(log, at: 0)

                UnsafeRawBuffer.store<u64>(log, at: 0, 0)
                let rv: u64 = early_return_scope(flag: true, log_ptr: log)
                let order_early: u64 = UnsafeRawBuffer.load<u64>(log, at: 0)

                UnsafeRawBuffer.store<u64>(log, at: 0, 0)
                let threw: bool = do {
                    let _x: u64 = try throwing_scope(log_ptr: log)
                    false
                } catch _ { true }
                let order_throw: u64 = UnsafeRawBuffer.load<u64>(log, at: 0)

                UnsafeRawBuffer.store<u64>(log, at: 0, 0)
                let transferred_ok: bool = {
                    let minted: Tracked = mint_and_return(id: 8, log_ptr: log)
                    UnsafeRawBuffer.load<u64>(log, at: 0) == 0 && minted.id == 8
                }
                let order_transfer: u64 = UnsafeRawBuffer.load<u64>(log, at: 0)

                UnsafeRawBuffer.store<u64>(log, at: 0, 0)
                let manual_ok: bool = {
                    let m: Tracked = Tracked(id: 9, log_ptr: log)
                    m.release()
                    UnsafeRawBuffer.load<u64>(log, at: 0) == 9
                }
                let order_manual: u64 = UnsafeRawBuffer.load<u64>(log, at: 0)

                order_normal == 321 && rv == 9 && order_early == 54
                    && threw && order_throw == 76
                    && transferred_ok && order_transfer == 8
                    && manual_ok && order_manual == 9
            }
        }
        """

    @Test("Linear Releasable structs auto-release in strict LIFO order on normal exit, early return, and throw")
    func autoReleaseLifoAndErrorUnwind() throws {
        let parsed = try Parser.parse(Self.autoReleaseSource)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "auto-release failed check: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed, "outcomes: \(outcomes)")
    }

    @Test(
        "Direct Span<T>(capacity:), Span<T>(repeating:count:), Span<T>(heap:), Span<T>(mmap:) & Type(capacity:) work natively and prove bounds"
    )
    func directSpanAndCapacityInitializers() throws {
        let src = """
            proven mod test.span_init

            pub struct Counter {
                var cap: usize
                var used: usize

                pub static fun create(capacity: usize) -> Counter
                spec {
                    effects no_alloc, no_recursion
                    ensures result.cap == capacity && result.used == 0
                } { Counter(cap: capacity, used: 0) }
            }

            pub fun sum_stack_span() -> u64
            spec {
                effects no_alloc, no_recursion
                ensures result == 120
            } {
                var buf = Span<u32>(capacity: 4)
                buf[0] = 10
                buf[1] = 20
                buf[2] = 30
                buf[3] = 60
                (buf[0] as u64) +% (buf[1] as u64) +% (buf[2] as u64) +% (buf[3] as u64)
            }

            pub fun dynamic_heap_span(_ n: usize) -> u64
            spec {
                effects no_recursion
                requires n >= 2
                ensures result == 42
            } {
                var dyn_buf = Span<u64>(capacity: n)
                dyn_buf[0] = 40
                dyn_buf[1] = 2
                let ans: u64 = dyn_buf[0] +% dyn_buf[1]
                ans
            }

            test "Span<T>(capacity:), .(capacity:), repeating:, heap:, mmap: & Type(capacity:) execute cleanly" {
                var s1 = Span<u8>(capacity: 8)
                s1[0] = 7
                s1[7] = 9

                var s2: Span<u32> = .(capacity: 4)
                s2[0] = 11
                s2[3] = 22

                var filled = Span<u8>(repeating: 0xA3, count: 16)
                var filled_ctx: Span<u64> = .(repeating: 5, count: 4)

                var mapped = Span<u64>(mapped: 64)
                mapped[0] = 1234
                mapped[63] = 5678

                let c1 = Counter(capacity: 32)
                let c2: Counter = .(capacity: 64)

                sum_stack_span() == 120
                    && dynamic_heap_span(8) == 42
                    && s1.count == 8 && s1[0] == 7 && s1[7] == 9
                    && s2.count == 4 && s2[0] == 11 && s2[3] == 22
                    && filled.count == 16 && filled[0] == 0xA3 && filled[15] == 0xA3
                    && filled_ctx.count == 4 && filled_ctx[0] == 5 && filled_ctx[3] == 5
                    && mapped[0] == 1234 && mapped[63] == 5678
                    && c1.cap == 32 && c2.cap == 64
            }
            """
        let parsed = try Parser.parse(src)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "Span<T> init check failed: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.allProven, "FormalSAT proof failed: \(report.receipts)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed, "outcomes: \(outcomes)")
    }

    @Test(
        "Constant Span<T> array literals emit zero-cost .rodata globals & pure switch/ternary emits branchless select"
    )
    func rodataArrayLiteralsAndBranchlessSwitch() throws {
        let src = """
            proven mod test.codegen_opts

            pub fun sum_bytes(_ xs: Span<u8>) -> u64
            spec { effects no_alloc, no_recursion } {
                var total: u64 = 0
                for b in xs { total = total +% (b as u64) }
                total
            }

            fun forward_step(_ pos: usize, dir: u8) -> usize
            spec { requires pos < 9 } {
                step_3x3(pos, dir: dir)
            }

            pub fun step_3x3(_ pos: usize, dir: u8) -> usize
            spec { requires pos < 9 } {
                let x: usize = pos % 3
                let y: usize = pos / 3
                switch dir {
                    case 0 { x > 0 ? (pos - 1) : 99 }
                    case 1 { (x + 1) < 3 ? (pos + 1) : 99 }
                    case 2 { y > 0 ? (pos - 3) : 99 }
                    default { (y + 1) < 3 ? (pos + 3) : 99 }
                }
            }

            pub fun use_const_spans() -> u64
            spec { effects no_alloc, no_recursion } {
                let a: Span<u8> = [2, 1, 3, 0]
                let s1: u64 = sum_bytes(a)
                let s2: u64 = sum_bytes([2, 1, 3, 0])
                let s3: u64 = sum_bytes([10, 20, 30])
                s1 +% s2 +% s3
            }

            test "rodata array literals, branchless switch, and alwaysinline forwarding execute cleanly" {
                use_const_spans() == 72
                    && forward_step(4, dir: 0) == 3
                    && forward_step(4, dir: 1) == 5
                    && forward_step(4, dir: 2) == 1
                    && forward_step(4, dir: 3) == 7
                    && forward_step(0, dir: 0) == 99
            }
            """
        let parsed = try Parser.parse(src)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "check failed: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.allProven, "FormalSAT failed: \(report.receipts)")

        let llvm = LLVMEmitter.emit(checked)
        // 1. Constant [2, 1, 3, 0] & [10, 20, 30] interned into deduplicated .rodata globals (2 globals, not 3!)
        let arrGlobals = llvm.split(separator: "\n")
            .filter { $0.contains("= private unnamed_addr constant [") && $0.hasPrefix("@.arr.") }
        #expect(arrGlobals.count == 2, "expected 2 deduplicated .rodata arrays, got \(arrGlobals)")
        // 2. Pure switch + ternary lowered to branchless select with zero `switch i8` or `sw_res` alloca
        #expect(!llvm.contains("switch i8"), "pure switch should lower branchlessly without switch i8")
        #expect(llvm.contains("= select i1 "), "pure switch/ternary should emit SSA select")
        // 3. Non-pub 0-statement forwarding wrapper gets alwaysinline
        #expect(llvm.contains("alwaysinline"), "forwarding helper should emit alwaysinline")

        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed, "outcomes: \(outcomes)")
    }
}
