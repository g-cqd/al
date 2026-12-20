import AlCheck
import AlEmitLLVM
import AlLink
import AlParse
import AlVerify
import Foundation
import Testing

@Suite(
    "t213 + t220 + t221 + RT-12: Dynamic Struct Refinements, Parser Fuzz Safety, Seam Hot-Reload, Array<Struct/Linear> & CT Edge Cases"
)
struct RefinementParserHotReloadTests {
    @Test("t213 (C-4): FormalSAT rejects dynamic struct-field refinement violations & proves valid dynamic Port writes")
    func testDynamicStructFieldRefinements() throws {
        let badDynSrc = """
            proven mod probe.t213_bad_dyn
            pub type Port = u16 where value >= 1 && value <= 65535
            pub struct Config { pub var port: Port }
            pub fun badInit(_ x: u16) -> u16
            spec { effects no_alloc, no_recursion
                requires x == 0 } {
                var c: Config = Config(port: x)
                c.port
            }
            pub fun badAssign(_ x: u16) -> u16
            spec { effects no_alloc, no_recursion
                requires x == 0 } {
                var c: Config = Config(port: 80)
                c.port = x
                c.port
            }
            """
        let badChecked = Checker.check(try Parser.parse(badDynSrc))
        #expect(badChecked.isValid, "unexpected errors: \(badChecked.diagnostics)")
        let badReport = Verifier.verify(badChecked)
        #expect(!badReport.allProven)
        #expect(badReport.receipts.contains { $0.functionName == "badInit" && $0.status != .proven })
        #expect(badReport.receipts.contains { $0.functionName == "badAssign" && $0.status != .proven })

        let goodDynSrc = """
            proven mod probe.t213_good_dyn
            pub type Port = u16 where value >= 1 && value <= 65535
            pub struct Config { pub var port: Port }
            pub fun setValid(_ x: u16) -> u16
            spec { effects no_alloc, no_recursion
                requires x >= 1 && x <= 65535 } {
                var c: Config = Config(port: x)
                c.port = x
                c.port
            }
            pub fun main() -> i32 spec { effects no_alloc, no_recursion } {
                setValid(443) == 443 ? 0 : 1
            }
            """
        let goodChecked = Checker.check(try Parser.parse(goodDynSrc))
        #expect(goodChecked.isValid, "unexpected errors: \(goodChecked.diagnostics)")
        let goodReport = Verifier.verify(goodChecked)
        #expect(goodReport.allProven, "expected all proven, got: \(goodReport.receipts)")
        #expect(try LLVMOrcSession.runMain(checked: goodChecked) == 0)
    }

    @Test(
        "t220 (RT-9): All 6 adversarial 5000-deep inputs & unclosed nested block comment throw clean ParseError (zero SIGSEGV/hang)"
    )
    func testAdversarialParserDepthAndUnclosedComment() throws {
        let cases: [String] = [
            "mod f\npub fun g() -> i32 { " + String(repeating: "{", count: 5000) + " 1 "
                + String(repeating: "}", count: 5000) + " }",
            "mod f\npub fun g(_ x: " + String(repeating: "Span<", count: 5000) + "u8"
                + String(repeating: ">", count: 5000) + ") -> i32 { 0 }",
            "mod f\npub fun g(_ a: u64) -> u64 { " + String(repeating: "~", count: 5000) + "a }",
            "mod f\npub fun g() -> i32 { let x = " + String(repeating: "[", count: 5000) + "1"
                + String(repeating: "]", count: 5000) + "; 0 }",
            "mod f\npub fun g(_ a: u64) -> u64 { a" + String(repeating: ".b", count: 5000) + " }",
            "mod f\npub fun g(_ x: u64" + String(repeating: "?", count: 5000) + ") -> i32 { 0 }",
            "mod f\n/* /* unclosed nested block comment"
        ]
        for src in cases {
            #expect(throws: ParseError.self) {
                _ = try Parser.parse(src)
            }
        }
    }

    @Test(
        "t221 (RT-9): HotReloadSchema detects packed/enum/actor changes & SeamDispatchTable retains retired JIT sessions"
    )
    func testSeamHotReloadSchemaAndRetiredSessionSafety() throws {
        let v1 = Checker.check(
            try Parser.parse(
                """
                seam mod probe.seam_v1
                pub struct Packet { pub let a: u8
                    pub let b: u64 }
                pub enum State { case idle
                    case busy(u64) }
                pub fun compute(_ a: i32, _ b: i32, _ c: i32) -> i32 { a +% b +% c }
                """
            )
        )
        let vPacked = Checker.check(
            try Parser.parse(
                """
                seam mod probe.seam_v1
                pub packed struct Packet { pub let a: u8
                    pub let b: u64 }
                pub enum State { case idle
                    case busy(u64) }
                pub fun compute(_ a: i32, _ b: i32, _ c: i32) -> i32 { a +% b +% c }
                """
            )
        )
        let vEnumChanged = Checker.check(
            try Parser.parse(
                """
                seam mod probe.seam_v1
                pub struct Packet { pub let a: u8
                    pub let b: u64 }
                pub enum State { case idle
                    case busy(u64)
                    case failed(u32) }
                pub fun compute(_ a: i32, _ b: i32, _ c: i32) -> i32 { a +% b +% c }
                """
            )
        )
        let v2Same = Checker.check(
            try Parser.parse(
                """
                seam mod probe.seam_v1
                pub struct Packet { pub let a: u8
                    pub let b: u64 }
                pub enum State { case idle
                    case busy(u64) }
                pub fun compute(_ a: i32, _ b: i32, _ c: i32) -> i32 { (a +% b +% c) *% 2 }
                """
            )
        )
        let v3Same = Checker.check(
            try Parser.parse(
                """
                seam mod probe.seam_v1
                pub struct Packet { pub let a: u8
                    pub let b: u64 }
                pub enum State { case idle
                    case busy(u64) }
                pub fun compute(_ a: i32, _ b: i32, _ c: i32) -> i32 { (a +% b +% c) *% 3 }
                """
            )
        )

        let table = SeamDispatchTable()
        _ = try table.patch(checked: v1)
        let gen0Ptr = try #require(table.entryPointer(for: "compute"))

        // Toggling `packed struct` or changing `enum` layout MUST require a migrate lens!
        #expect(throws: LinkError.self) { _ = try table.patch(checked: vPacked) }
        #expect(throws: LinkError.self) { _ = try table.patch(checked: vEnumChanged) }

        // Patching twice flips slot 0 -> 1 -> 0; gen0Ptr MUST remain safely callable (no JIT code UAF)!
        _ = try table.patch(checked: v2Same)
        _ = try table.patch(checked: v3Same)
        #expect(try table.callI32x3("compute", 1, 2, 3) == 18)
        typealias FnI32x3 = @convention(c) (Int32, Int32, Int32) -> Int32
        #expect(unsafeBitCast(gen0Ptr, to: FnI32x3.self)(1, 2, 3) == 6)
    }

    @Test("t221 (RT-9): Array<Linear> rejected & Array<Struct> subscript + pop() -> T? execute cleanly")
    func testArrayLinearRejectedAndArrayStructRuns() throws {
        let root = TestSupport.repoRoot
        let badLinSrc = """
            mod probe.t221_arr_lin
            use al.std.collections.array
            use al.std.text.string
            pub fun main() -> i32 {
                var arr = Array<String>()
                let s: String = "0123456789ABCDEFGH"
                arr.append(s)
                0
            }
            """
        let badChecked = Checker.check(ModuleLoader.resolve(try Parser.parse(badLinSrc), searchRoots: [root.path]))
        #expect(!badChecked.isValid)
        #expect(badChecked.diagnostics.contains { $0.message.contains("cannot instantiate 'Array' with linear type") })

        let goodStructSrc = """
            mod probe.t221_arr_struct
            use al.std.collections.array
            pub struct Pair { pub var a: u64
                pub var b: u64 }
            pub fun main() -> i32 {
                var arr = Array<Pair>()
                arr.append(Pair(a: 10, b: 20))
                arr.append(Pair(a: 30, b: 40))
                let first: Pair = arr[0]
                let popped: Pair? = arr.pop()
                let okPop: bool = if let p = popped { p.a == 30 && p.b == 40 } else { false }
                let _empty1: Pair? = arr.pop()
                let empty2: Pair? = arr.pop()
                (first.a == 10 && first.b == 20 && okPop && empty2 == nil) ? 0 : 1
            }
            """
        let goodChecked = Checker.check(ModuleLoader.resolve(try Parser.parse(goodStructSrc), searchRoots: [root.path]))
        #expect(goodChecked.isValid, "unexpected errors: \(goodChecked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: goodChecked) == 0)
    }

    @Test("RT-12: Indirect fn-param call in constant_time rejected & struct-wrapped secret DMP store caught")
    func testRt12ConstantTimeEdgeCases() throws {
        let fpSrc = """
            mod probe.rt12_ct_fp
            pub fun variableTimeDiv(_ a: u64, _ b: u64) -> u64 { a / b }
            pub fun ctCallParam(_ f: (u64, u64) -> u64, _ a: u64, _ b: u64) -> u64
            spec { effects constant_time, no_alloc, no_recursion } { f(a, b) }
            """
        let fpChecked = Checker.check(try Parser.parse(fpSrc))
        #expect(!fpChecked.isValid)
        #expect(fpChecked.diagnostics.contains { $0.message.contains("non-constant-time function '<indirect:f>'") })

        let dmpStructSrc = """
            proven mod probe.rt12_dmp_s
            pub struct WrappedSecret { pub let raw: secret u64 }
            pub fun storeWrapped(_ w: WrappedSecret, out: inout Span<secret u64>)
            spec { effects constant_time, no_alloc, no_recursion
                requires out.count >= 1 } {
                out[0] = w.raw
            }
            """
        let dmpChecked = Checker.check(try Parser.parse(dmpStructSrc))
        #expect(dmpChecked.isValid, "unexpected errors: \(dmpChecked.diagnostics)")
        let viols = ConstantTimeIRAuditor.audit(checked: dmpChecked, platform: .darwinArm64)
        #expect(viols.contains { $0.reason.contains("DMP (GoFetch)") })
    }
}
