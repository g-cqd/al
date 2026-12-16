internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Testing

@Suite("SH-Prep 1 & 2: Closure .fnType, Binding Category Check, Per-Instance Actor Lock, local struct, Places & while")
struct SelfHostPrepTests {
    @Test("SH-Prep 1 [b6/a6]: Closure binding requires fnType, binding category check rejects Span=int & bool=fn")
    func closureTypingAndBindingCategoryChecks() throws {
        let src = """
            mod test.shprep1
            pub fun apply(_ f: (u64) -> u64, _ x: u64) -> u64 { f(x) }
            pub fun bad() -> u64 {
                let k: u64 = 7
                let g = { x in x +% k }
                let fake: Span<u64> = 4096
                let ok: bool = g
                apply(g, 1)
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(!checked.isValid)
        #expect(checked.diagnostics.contains { $0.message.contains("explicit function type annotation") })
        #expect(checked.diagnostics.contains { $0.message.contains("binding 'fake'") && $0.message.contains("span") })
        #expect(checked.diagnostics.contains { $0.message.contains("binding 'ok'") && $0.message.contains("bool") })

        // Properly annotated closure binding compiles and executes via ORC JIT cleanly!
        let good = """
            mod test.shprep1_ok
            pub fun apply(_ f: (u64) -> u64, _ x: u64) -> u64 { f(x) }
            pub fun main() -> i32 {
                let k: u64 = 40
                let g: (u64) -> u64 = { x in x +% k }
                let r: u64 = apply(g, 2)
                if r == 42 { 0 } else { 1 }
            }
            """
        let goodChecked = Checker.check(try Parser.parse(good))
        #expect(goodChecked.isValid, "unexpected errors: \(goodChecked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: goodChecked) == 0)
    }

    @Test("SH-Prep 1 [A3]: Non-global actors use per-instance embedded __al_actor_lock field (no global contention)")
    func perInstanceActorLock() throws {
        let src = """
            mod test.actor_inst
            pub actor Counter {
                pub var total: i64
                pub fun add(mut self, _ n: i64) -> i64 {
                    self.total += n
                    self.total
                }
            }
            pub async fun run() -> i64 {
                var a: Counter = Counter(total: 10)
                var b: Counter = Counter(total: 30)
                let x: i64 = await a.add(2)
                let y: i64 = await b.add(5)
                x + y
            }
            test "per-instance actor locks run independently" {
                await run() == 47
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked, platform: .darwinArm64)
        #expect(ir.contains("%struct.Counter = type { i64, i64, i64, i32 }"))
        #expect(ir.contains("call void @os_unfair_lock_lock(ptr %alock_p"))
        let linuxIR = LLVMEmitter.emit(checked, platform: .linuxX86_64)
        // Linux uses a 4-byte atomic cmpxchg lock inside the 8-byte embedded field (never 40-byte pthread_mutex_t OOB!).
        #expect(linuxIR.contains("cmpxchg ptr %alock_p"))
        #expect(!linuxIR.contains("call i32 @pthread_mutex_lock(ptr %alock_p"))
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes[0].passed, "outcomes: \(outcomes)")
    }

    @Test("SH-Prep 2: `while` loops, general nested place lvalues (a.b.c += v, self.items[i] += v), and `local struct`")
    func whileLoopsNestedPlacesAndLocalStruct() throws {
        let src = """
            mod test.shprep2

            pub struct Inner {
                pub var score: i32
            }

            pub struct Outer {
                pub var inner: Inner
            }

            pub local struct SliceCursor {
                pub var data: Span<u32>
                pub var pos: usize

                pub fun sumAll(mut self) -> u32 {
                    var acc: u32 = 0
                    while self.pos < self.data.count limit 64 {
                        self.data[self.pos] += 1
                        acc += self.data[self.pos]
                        self.pos += 1
                    }
                    acc
                }
            }

            pub fun main() -> i32 {
                var o: Outer = Outer(inner: Inner(score: 10))
                o.inner.score += 5
                o.inner.score *= 2

                var buf = Span<u32>(capacity: 4)
                buf[0] = 1
                buf[1] = 2
                buf[2] = 3
                buf[3] = 4
                var cur: SliceCursor = SliceCursor(data: buf, pos: 0)
                let total: u32 = cur.sumAll()
                // (1+1)+(2+1)+(3+1)+(4+1) = 14, and o.inner.score = (10+5)*2 = 30
                if o.inner.score == 30 && total == 14 && cur.pos == 4 { 0 } else { 1 }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)

        // Safety invariant: `local struct` MUST NOT escape by return or live inside an escapable struct!
        let escapeSrc = """
            mod test.local_esc
            pub local struct Cursor { pub var buf: Span<u8> }
            pub struct Bad { pub let c: Cursor }
            pub fun leak(_ c: Cursor) -> Cursor { c }
            """
        let escChecked = Checker.check(try Parser.parse(escapeSrc))
        #expect(!escChecked.isValid)
        #expect(escChecked.diagnostics.contains { $0.code == "span-escape" && $0.functionName == "Bad" })
        #expect(escChecked.diagnostics.contains { $0.code == "span-escape" && $0.functionName == "leak" })
    }
}
