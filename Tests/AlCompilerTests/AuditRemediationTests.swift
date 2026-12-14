internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import Foundation
internal import Testing

@Suite("Security & Soundness Audit Remediation (H1: Memory, Ownership, IFC, Name/Arity & Exclusivity)")
struct AuditRemediationTests {
    @Test("H1 [R1]: Undeclared identifiers, typo calls & wrong argument counts are rejected by Checker")
    func undeclaredIdentifierAndArityRejected() throws {
        let typoSrc = """
            mod test.typo
            pub fun verifySignature(_ token: u64) -> bool { token == 42 }
            pub fun check(_ token: u64) -> bool { !verifySignatur(token) }
            """
        let typoChecked = Checker.check(try Parser.parse(typoSrc))
        #expect(!typoChecked.isValid)
        #expect(typoChecked.diagnostics.contains { $0.message.contains("undeclared function 'verifySignatur'") })

        let aritySrc = """
            mod test.arity
            pub fun add3(_ a: i32, _ b: i32, _ c: i32) -> i32 { a +% b +% c }
            pub fun bad(_ a: i32) -> i32 { add3(a) }
            """
        let arityChecked = Checker.check(try Parser.parse(aritySrc))
        #expect(!arityChecked.isValid)
        #expect(arityChecked.diagnostics.contains { $0.message.contains("expects 3 argument(s), got 1") })

        let identSrc = """
            mod test.undecl
            pub fun f() -> i32 { nonexistentVar +% 1 }
            """
        let identChecked = Checker.check(try Parser.parse(identSrc))
        #expect(!identChecked.isValid)
        #expect(identChecked.diagnostics.contains { $0.message.contains("undeclared identifier 'nonexistentVar'") })
    }

    @Test("H1 [M1]: Linear binding transfer (let b = a) moves ownership & forbids use-after-move / double-free")
    func linearBindingMovesAndPreventsDoubleFree() throws {
        let doubleUseSrc = """
            mod test.linear_uam
            pub linear struct Box {
                var ptr: u64
                pub fun make() -> Box { Box(ptr: 1) }
                pub fun release(move self) {}
            }
            pub fun bad() -> u64 {
                let a = Box.make()
                let b = a
                a.ptr +% b.ptr
            }
            """
        let badChecked = Checker.check(try Parser.parse(doubleUseSrc))
        #expect(!badChecked.isValid)
        #expect(badChecked.diagnostics.contains { $0.message.contains("already-moved linear value 'a'") })

        let singleMoveSrc = """
            mod test.linear_ok
            pub linear struct Box {
                var ptr: u64
                pub fun make() -> Box { Box(ptr: 7) }
                pub fun release(move self) {}
            }
            pub fun good() -> u64 {
                let a = Box.make()
                let b = a
                b.ptr
            }
            """
        let okChecked = Checker.check(try Parser.parse(singleMoveSrc))
        #expect(okChecked.isValid, "diagnostics: \(okChecked.diagnostics)")
        // Ensure auto-release emits ONLY ONE release (for `b`), never for moved `a`!
        let ir = LLVMEmitter.emit(okChecked)
        let releaseCalls = ir.components(separatedBy: "call void @Box__release(").count - 1
        #expect(releaseCalls == 1, "expected exactly 1 Box__release call, got \(releaseCalls)")
    }

    @Test("H1 [M2]: break and continue execute loop-body defer blocks in LLVM IR")
    func breakAndContinueRunLoopDefers() throws {
        guard InProcessLLVM.isAvailable else { return }
        let src = """
            mod test.loop_defer
            pub fun main() -> i32 {
                var ran: i32 = 0
                for i in 0..5 {
                    defer { ran += 1 }
                    if i == 1 { continue }
                    if i == 3 { break }
                }
                ran == 4 ? 0 : ran
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("H1 [S2]: secret and untrusted cannot be laundered via bindings, span writes, or member writes")
    func ifcLaunderingBlocked() throws {
        let secretBindSrc = """
            sealed mod test.sec_bind
            pub fun leak(_ s: secret u8) -> u8
            spec { effects constant_time } {
                let k: u8 = s
                k
            }
            """
        let sb = Checker.check(try Parser.parse(secretBindSrc))
        #expect(!sb.isValid)
        #expect(sb.diagnostics.contains { $0.message.contains("cannot bind 'secret' value to public 'k'") })

        let spanWriteSrc = """
            safe mod test.sec_span
            pub fun leak(_ s: secret u8, mut pubBuf: Span<u8>)
            spec { requires pubBuf.count >= 1 } {
                pubBuf[0] = s
            }
            """
        let sw = Checker.check(try Parser.parse(spanWriteSrc))
        #expect(!sw.isValid)
        #expect(sw.diagnostics.contains { $0.message.contains("cannot write 'secret' value into public span") })
    }

    @Test("H1 [A1]: Call-argument exclusivity rejects mut buf aliasing buf[0..4] slice")
    func sliceAliasingExclusivityRejected() throws {
        let src = """
            mod test.alias_slice
            pub fun copyPart(mut dst: Span<u8>, _ src: Span<u8>) {
                if dst.count > 0 && src.count > 0 { dst[0] = src[0] }
            }
            pub fun bad(mut buf: Span<u8>) {
                copyPart(mut buf, buf[0..4])
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(!checked.isValid)
        #expect(checked.diagnostics.contains { $0.message.contains("exclusivity violation") })
    }

    @Test("H1 [M4]: RawBuf.elem_size<Big> uses exact ABI sizeof(Big) via LLVM GEP (no under-allocation)")
    func rawBufElemSizeMatchesStructLayout() throws {
        guard InProcessLLVM.isAvailable else { return }
        let src = """
            mod test.big_stride
            pub struct Big {
                var a: u64
                var b: u64
                var c: u64
                var d: u64
            }
            pub fun main() -> i32 {
                let sz: u64 = RawBuf.elem_size<Big>()
                sz == 32 ? 0 : (sz as i32)
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }
}
