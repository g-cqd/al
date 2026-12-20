internal import AlCheck
internal import AlDiagnostics
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("Security & Soundness Audit Remediation (H4: Iterative Blocks, Arbitrary Enums, IFC/Types, Effects & SOTA)")
struct AuditRemediationH4Tests {
    @Test("H4 [Recursion-Free Parser]: 500 nested if/else, 500 else-if chains, and 500 nested blocks parse iteratively")
    func deepBlocksAndIfChainsParseIteratively() throws {
        let nestedIfs =
            "mod d\npub fun f() -> i32 { " + String(repeating: "if true { ", count: 500) + "42"
            + String(repeating: " } else { 0 }", count: 500) + " }\n"
        let p1 = try Parser.parse(nestedIfs)
        #expect(p1.declarations.count == 1)

        var elseIfChain = "mod d\npub fun g(_ x: i32) -> i32 { if x == 0 { 0 }"
        for i in 1 ... 400 { elseIfChain += " else if x == \(i) { \(i) }" }
        elseIfChain += " else { -1 } }\n"
        let p2 = try Parser.parse(elseIfChain)
        #expect(p2.declarations.count == 1)

        let nestedBraces =
            "mod d\npub fun h() -> i32 { " + String(repeating: "{ ", count: 500) + "7"
            + String(repeating: " }", count: 500) + " }\n"
        let p3 = try Parser.parse(nestedBraces)
        #expect(p3.declarations.count == 1)
    }

    @Test("H4 [M6]: Arbitrary-size struct enum payloads, enum-in-struct fields, equality & >256 case rejection")
    func arbitrarySizeEnumPayloadsAndLimits() throws {
        let src = """
            mod test.bigenum
            pub struct Big4 {
                pub let a: u64
                pub let b: u64
                pub let c: u64
                pub let d: u64
            }
            pub enum Payload {
                case big(Big4)
                case small(i32)
                case empty
            }
            pub struct Holder {
                pub let tag: i32
                pub let item: Payload
            }
            pub fun extractSum(_ h: Holder) -> u64 {
                switch h.item {
                    case .big(v) { v.a + v.b + v.c + v.d }
                    case .small(n) { n as u64 }
                    case .empty { 0 }
                }
            }
            pub fun main() -> i32 {
                let p1: Payload = Payload.big(Big4(a: 10, b: 20, c: 30, d: 40))
                let p2: Payload = Payload.big(Big4(a: 10, b: 20, c: 30, d: 40))
                let p3: Payload = Payload.big(Big4(a: 10, b: 20, c: 30, d: 99))
                let h: Holder = Holder(tag: 1, item: p1)
                let sum: u64 = extractSum(h)
                if sum == 100 && p1 == p2 && p1 != p3 { 0 } else { 1 }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let ir = LLVMEmitter.emit(checked)
        #expect(ir.contains("%enum.Payload = type { i8, [4 x i64] }"))
        #expect(ir.contains("%struct.Holder = type { i32, %enum.Payload }"))
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)

        var manyCases = "mod test.e257\npub enum Huge {\n"
        for i in 0 ..< 257 { manyCases += "    case c\(i)\n" }
        manyCases += "}\n"
        let hugeChecked = Checker.check(try Parser.parse(manyCases))
        #expect(!hugeChecked.isValid)
        #expect(hugeChecked.diagnostics.contains { $0.message.contains("exceeding the 256-case u8 tag limit") })
    }

    @Test("H4 [M5+M1+S2]: StackBuf 64KiB cap, constructor IFC & linear consume, and secret return check")
    func stackBufCapConstructorIFCAndSecretReturn() throws {
        let src = """
            mod test.h4safety
            pub linear struct Token { pub let id: u64
                pub consuming fun drop() {} }
            pub struct Box { pub let x: u8 }
            pub struct Holder { pub let tok: Token }
            pub enum Wrap { case val(u8)
                case none }

            pub fun hugeStack() -> u8 {
                var buf = Span<u8>(stack: 200000)
                buf[0]
            }
            pub fun leakStruct(_ s: secret u8) -> Box { Box(x: s) }
            pub fun leakEnum(_ s: secret u8) -> Wrap { Wrap.val(s) }
            pub fun leakReturn(_ s: secret u8) -> u8 { return s }
            pub fun dupLinear(_ t: move Token) -> Holder {
                let h: Holder = Holder(tok: t)
                t.drop()
                h
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(!checked.isValid)
        #expect(checked.diagnostics.contains { $0.message.contains("exceeds the 65536-byte stack frame limit") })
        #expect(checked.diagnostics.contains { $0.message.contains("cannot initialize public field 'Box.x'") })
        #expect(checked.diagnostics.contains { $0.message.contains("cannot construct public enum payload 'Wrap.val'") })
        #expect(checked.diagnostics.contains { $0.message.contains("cannot return 'secret' value") })
        #expect(checked.diagnostics.contains { $0.message.contains("already-moved linear value 't'") })
    }

    @Test("H4 [R1]: Unknown struct member, closure arity mismatch, and concrete type mismatch rejected")
    func strictMemberClosureArityAndTypeChecks() throws {
        let src = """
            mod test.r1strict
            pub struct Point { pub let x: i32
                pub let y: i32 }
            pub struct Other { pub let z: i32 }
            pub fun badMember(_ p: Point) -> i32 { p.bogus }
            pub fun badClosure(_ f: (i32, i32) -> i32) -> i32 { f(1) }
            pub fun badTypes() -> i32 {
                let n: u64 = "hello"
                let p: Point = Other(z: 1)
                p.x + (n as i32)
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(!checked.isValid)
        #expect(checked.diagnostics.contains { $0.message.contains("type 'Point' has no member 'bogus'") })
        #expect(checked.diagnostics.contains { $0.message.contains("closure 'f' expects 2 argument(s), got 1") })
        #expect(checked.diagnostics.contains { $0.message.contains("type mismatch in binding 'n'") })
        #expect(checked.diagnostics.contains { $0.message.contains("type mismatch in binding 'p'") })
    }

    @Test("H4 [S3+A5]: Transitive io<Cap> propagation enforced and >64 native handles tracked without cap")
    func transitiveIOCapabilityAndUnboundedHandles() throws {
        let ioSrc = """
            proven mod test.iocaps
            pub fun writeNet(_ x: i32) -> i32 spec { effects io<NetCap>
                ensures result == x } { x }
            pub fun sneakPure(_ x: i32) -> i32 spec { ensures result == x } { writeNet(x) }
            """
        let ioChecked = Checker.check(try Parser.parse(ioSrc))
        #expect(!ioChecked.isValid)
        #expect(
            ioChecked.diagnostics.contains {
                $0.functionName == "sneakPure" && $0.message.contains("io<NetCap>")
            }
        )

        // Open 68 raw native handles, closing 0..66 but leaking handle #67 (beyond the old 64-handle limit!)
        var body = "mod test.h68\nnative fun open(_ p: Str, _ f: i32) -> i32\nnative fun close(_ fd: i32) -> i32\n"
        body += "pub fun openMany() -> i32 {\n"
        for i in 0 ..< 68 {
            body += "    let fd\(i): i32 = open(\"/tmp/a\", 0)\n"
            if i < 67 { body += "    let _ = close(fd\(i))\n" }
        }
        body += "    0\n}\n"
        let hChecked = Checker.check(try Parser.parse(body))
        let findings = Obligations.analyze(hChecked, file: "test.al")
        #expect(findings.contains { $0.message.contains("fd67") })
    }

    @Test("H4 [SOTA+P2]: Blade CT skips memory clobber & constant-index masks; Array literal pre-allocates capacity")
    func bladeConstantTimeAndArrayLiteralPresizing() throws {
        let ctSrc = """
            mod test.blade
            pub fun ctConstAndDyn(_ buf: Span<u8>, _ idx: usize) -> u8
            spec { effects constant_time } {
                buf[0] ^ buf[idx]
            }
            """
        let ctChecked = Checker.check(try Parser.parse(ctSrc))
        #expect(ctChecked.isValid)
        let ctIR = LLVMEmitter.emit(ctChecked, platform: .darwinArm64)
        // Dynamic index still has %slh_idx + csdb (1 per emitted outer/inner CT clone),
        // while constant index buf[0] avoids redundant SLH mask!
        let outerBody = ctIR.components(separatedBy: "define internal ").first ?? ctIR
        #expect(outerBody.components(separatedBy: "= select i1 %slh_in").count - 1 == 1)
        #expect(ctIR.components(separatedBy: "= select i1 %slh_in").count - 1 == 2)
        #expect(ctIR.contains("asm sideeffect \"csdb\", \"\"()"))

        let arrSrc = """
            mod test.arrpre
            pub struct BoxArr {
                pub let cap: usize
                pub static fun empty() -> BoxArr { BoxArr(cap: 0) }
                pub static fun create(capacity: usize) -> BoxArr { BoxArr(cap: capacity) }
                pub mutating fun append(_ v: u64) {}
            }
            pub fun mk() -> usize {
                var a: BoxArr = [10, 20, 30, 40]
                a.cap
            }
            """
        let arrChecked = Checker.check(try Parser.parse(arrSrc))
        #expect(arrChecked.isValid, "unexpected errors: \(arrChecked.diagnostics)")
        let arrIR = LLVMEmitter.emit(arrChecked)
        #expect(arrIR.contains("@BoxArr__create(i64 4)"))
    }

    @Test(
        "C3+C4+C5: VellSSLH load masking, 0-graded ghost erasure/non-interference, RoboKAT .relaxed ban & sound noalias"
    )
    func vellSSLHGhostErasureRoboKATAndSoundNoalias() throws {
        let ctSrc = """
            proven mod test.vell_sslh
            pub struct Box {
                pub var v: u32
                pub fun peek() -> u32
                spec { effects no_alloc, no_recursion
                    ensures result == self.v } {
                    self.v
                }
                pub mutating fun set_v(_ x: u32)
                spec { effects no_alloc, no_recursion } {
                    self.v = x
                }
            }

            pub fun ct_read(_ buf: Span<u8>, _ idx: usize) -> u8
            spec {
                effects constant_time, no_alloc, no_recursion
                requires idx < buf.count
            } {
                buf[idx]
            }
            """
        let ctChecked = Checker.check(try Parser.parse(ctSrc))
        #expect(ctChecked.isValid)
        let ctIR = LLVMEmitter.emit(ctChecked, platform: .darwinArm64)
        #expect(ctIR.contains("%slh_idx"), "VellSSLH must mask index data-flow before span load in constant_time fn")
        #expect(ctIR.contains("asm sideeffect \"csdb\""), "VellSSLH must serialize speculation via csdb on ARM64")
        #expect(ctIR.contains("@Box__peek(ptr readonly "), "immutable self borrow must emit readonly")
        #expect(!ctIR.contains("@Box__peek(ptr noalias"), "immutable self borrow must NOT emit unsound noalias")
        #expect(ctIR.contains("@Box__set_v(ptr noalias "), "exclusive mut self borrow SHOULD emit sound noalias")
        let ctViolations = ConstantTimeIRAuditor.audit(checked: ctChecked, platform: .darwinArm64)
        #expect(ctViolations.isEmpty, "ConstantTimeIRAuditor violations: \(ctViolations)")

        let ghostBad = """
            proven mod test.ghost_bad
            pub fun leak_ghost(_ x: u32) -> u32
            spec { effects no_alloc, no_recursion } {
                ghost let snap: u32 = x
                snap
            }
            """
        let ghostBadChecked = Checker.check(try Parser.parse(ghostBad))
        #expect(!ghostBadChecked.isValid)
        #expect(ghostBadChecked.diagnostics.contains { $0.message.contains("0-graded ghost binding 'snap'") })

        let ghostGood = """
            proven mod test.ghost_good
            pub fun inc_with_ghost(_ x: u32) -> u32
            spec {
                effects no_alloc, no_recursion
                requires x < 100
                ensures  result == x + 1
            } {
                ghost let __ghost_witness_999: u32 = x + 1
                x + 1
            }
            """
        let ghostGoodChecked = Checker.check(try Parser.parse(ghostGood))
        #expect(ghostGoodChecked.isValid)
        #expect(Verifier.verifyCertified(ghostGoodChecked).allProven)
        let ghostIR = LLVMEmitter.emit(ghostGoodChecked)
        #expect(!ghostIR.contains("__ghost_witness_999"), "0-graded ghost binding must be 100% erased from LLVM IR")

        let relaxedBad = """
            proven mod test.robokat_bad
            pub fun bad_relaxed(_ order: u32) -> u32
            spec { effects no_alloc, no_recursion } {
                let x: u32 = load_atomic(.relaxed)
                x + order
            }
            pub fun load_atomic(_ m: u32) -> u32
            spec { effects no_alloc, no_recursion } { m }
            """
        let relaxedChecked = Checker.check(try Parser.parse(relaxedBad))
        #expect(!relaxedChecked.isValid)
        #expect(relaxedChecked.diagnostics.contains { $0.message.contains("RoboKAT soundness violation") })
    }
}
