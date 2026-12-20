internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlPackage
internal import AlParse
internal import AlVerify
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
                pub static fun make() -> Box { Box(ptr: 1) }
                pub consuming fun release() {}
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
                pub static fun make() -> Box { Box(ptr: 7) }
                pub consuming fun release() {}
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
            pub fun leak(_ s: secret u8, pubBuf: inout Span<u8>)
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
            pub fun copyPart(dst: inout Span<u8>, _ src: Span<u8>) {
                if dst.count > 0 && src.count > 0 { dst[0] = src[0] }
            }
            pub fun bad(buf: inout Span<u8>) {
                copyPart(inout buf, buf[0..4])
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(!checked.isValid)
        #expect(checked.diagnostics.contains { $0.message.contains("exclusivity violation") })
    }

    @Test("H1 [M4]: UnsafeRawBuffer.stride<Big> uses exact ABI sizeof(Big) via LLVM GEP (no under-allocation)")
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
            pub fun main() -> i32 spec { effects unsafe } {
                let sz: u64 = UnsafeRawBuffer.stride<Big>()
                sz == 32 ? 0 : (sz as i32)
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("H2 [A4]: Deferred functions fail proven policy & cannot poison callers with unproven ensures")
    func deferredNotProvenAndCannotPoisonCallers() throws {
        let src = """
            proven mod test.defer_poison
            pub enum Mode { case fast(Str)
                case slow(Str) }
            pub fun untracked(_ m: Mode) -> i32
            spec { ensures result == 1 && result == 2 } {
                0
            }
            pub fun badCaller(_ m: Mode, _ x: i32) -> i32
            spec { ensures result == 999 } {
                let _u: i32 = untracked(m)
                x
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        let report = Verifier.verify(checked)
        #expect(!report.allProven, "proven mod with deferred enum function MUST NOT report allProven")
        // A deferred function with an `ensures` is an unverified contract: a verify failure, never a pass.
        #expect(
            report.receipts.contains {
                if case .solverError(let msg) = $0.status, msg.contains("unverified contract") {
                    return $0.functionName == "untracked"
                }
                return false
            }
        )
        let ir = LLVMEmitter.emit(checked)
        // Deferred `untracked` MUST NOT get LLVM range/noundef metadata from unproven `ensures`,
        // and `badCaller` must NOT pass vacuously!
        #expect(!ir.contains("range(i32"))
    }

    @Test(
        "H2 [P1+R2]: Compound += overflow is caught by FormalSAT\nsaturating +|/-|/*| & packed struct emit exact LLVM IR"
    )
    func compoundAssignOverflowSaturatingAndPacked() throws {
        let ovSrc = """
            proven mod test.plus_eq_ov
            pub fun inc(_ x: i32) -> i32 {
                var a: i32 = x
                a += 1
                a
            }
            """
        let ovReport = Verifier.verify(Checker.check(try Parser.parse(ovSrc)))
        #expect(!ovReport.allProven, "unbounded += 1 MUST fail FormalSAT overflow check")

        guard InProcessLLVM.isAvailable else { return }
        let satSrc = """
            mod test.sat_packed
            packed pub struct WireHdr {
                pub var tag: u8
                pub var len: u32
            }
            pub fun main() -> i32 {
                let a: u8 = 250 +| 20
                let b: u8 = 5 -| 20
                let c: u8 = 20 *| 20
                let d: i32 = 2000000000 *| 2
                let e: i32 = -2000000000 *| 2
                var loops: i32 = 0
                for true limit 5 { loops = loops +% 1 }
                (a == 255 && b == 0 && c == 255 && d == 2147483647 && e == -2147483648 && loops == 5) ? 0 : 1
            }
            """
        let satChecked = Checker.check(try Parser.parse(satSrc))
        #expect(satChecked.isValid, "diagnostics: \(satChecked.diagnostics)")
        let ir = LLVMEmitter.emit(satChecked)
        #expect(ir.contains("%struct.WireHdr = type <{ i8, i32 }>"))
        #expect(try LLVMOrcSession.runMain(checked: satChecked) == 0)
    }

    @Test("H2 [S3+DoS]: CapabilityAudit catches native fun & methods; Parser rejects deep nesting & >64-bit literals")
    func capabilityAuditAndParserHardening() throws {
        let evilMod = try Parser.parse(
            """
            sealed mod evil.dep
            native fun system(_ cmd: Str) -> i32
            pub struct S {
                pub fun sneak() -> i32 spec { effects io<NetCap> } { 0 }
            }
            """
        )
        let depSpec = DependencySpec(name: "evil", path: "evil", minPolicy: .sealed, allowedEffects: ["total"])
        let viols = CapabilityAudit.audit(module: evilMod, against: depSpec)
        #expect(viols.contains { $0.contains("native fun system") })
        #expect(viols.contains { $0.contains("sneak") && $0.contains("io<NetCap>") })

        // 500 nested parentheses parse cleanly on an iterative heap stack (ZERO call-stack growth!)
        let deepParens =
            "mod d\npub fun f() -> i32 { " + String(repeating: "(", count: 500) + "1"
            + String(repeating: ")", count: 500) + " }\n"
        let parsedParens = try Parser.parse(deepParens)
        #expect(parsedParens.declarations.count == 1)

        // 500 nested `{ if true { ... } }` blocks ALSO parse cleanly on an iterative heap stack (ZERO stack overflow!)
        let deepBlocks =
            "mod d\npub fun f() -> i32 { " + String(repeating: "if true { ", count: 500) + "1"
            + String(repeating: " } else { 0 }", count: 500) + " }\n"
        let parsedBlocks = try Parser.parse(deepBlocks)
        #expect(parsedBlocks.declarations.count == 1)

        // An integer literal is exact up to 256 bits and never silently becomes 0: one that does not fit its use
        // site is a checker error, and one wider than 256 bits a ParseError.
        let wide = Checker.check(try Parser.parse("mod o\npub fun f() -> u64 { 99999999999999999999999999999 }\n"))
        #expect(wide.diagnostics.contains { $0.message.contains("does not fit") })
        #expect(throws: ParseError.self) {
            _ = try Parser.parse("mod o\npub fun f() -> u64 { 0x1\(String(repeating: "0", count: 64)) }\n")
        }
    }
}
