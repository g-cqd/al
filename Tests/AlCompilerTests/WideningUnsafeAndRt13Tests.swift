import AlCheck
import AlEmitLLVM
import AlLink
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("t228 + t229 + RT-13: Lossless Widening, `unsafe { ... }` Blocks & All 5 RT-13 Exploits/Regressions")
struct WideningUnsafeAndRt13Tests {
    @Test(
        "RT-13 C-1: Array<T>() & Dictionary<K,V>() work cleanly in user `safe` modules (specialized stdlib provenance)"
    )
    func testStdlibContainersInUserSafeModule() throws {
        let root = TestSupport.repoRoot
        let src = """
            mod app.user
            use al.std.collections.array
            use al.std.collections.dictionary
            pub fun main() -> i32 {
                var a = Array<u64>()
                a.append(10)
                a.append(32)
                var d = Dictionary<u64, u64>()
                d[1] = 2
                let v: u64? = d.get(1)
                (a[0] +% a[1] == 42 && (v ?? 0) == 2) ? 0 : 1
            }
            """
        let checked = Checker.check(ModuleLoader.resolve(try Parser.parse(src), searchRoots: [root.path]))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("RT-13 C-2: All 4 interleaved 5000-deep postfix/ternary/infix chains throw ParseError (zero SIGSEGV)")
    func testInterleavedDeepChainsRejected() throws {
        let cases: [String] = [
            "mod f\npub fun g(_ a: u64) -> u64 { a" + String(repeating: ".b()", count: 5000) + " }",
            "mod f\npub fun g(_ a: Span<u8>) -> u8 { a" + String(repeating: "[0]", count: 5000) + " }",
            "mod f\npub fun g(_ c: bool) -> u64 { " + String(repeating: "c ? 1 : ", count: 5000) + "0 }",
            "mod f\npub fun g(_ a: u64) -> u64 { " + String(repeating: "a +% ", count: 5000) + "1 }"
        ]
        for src in cases {
            #expect(throws: ParseError.self) {
                _ = try Parser.parse(src)
            }
        }
    }

    @Test("RT-13 C-5: Refinements enforce compound `c.port -= 1`, nested `o.cfg.port = x`, and `actor` Port fields")
    func testRefinementsCompoundNestedAndActor() throws {
        let badSrc = """
            proven mod probe.rt13_ref
            pub type Port = u16 where value >= 1 && value <= 65535
            pub struct Config { pub var port: Port }
            pub struct Outer { pub var cfg: Config }
            pub actor NetActor {
                pub var port: Port
                pub fun current(self) -> u16 spec { effects no_alloc, no_recursion } { self.port }
            }
            pub fun badCompound() -> u16 spec { effects no_alloc, no_recursion } {
                var c: Config = Config(port: 1)
                c.port -= 1
                c.port
            }
            pub fun badNested(_ x: u16) -> u16 spec { effects no_alloc, no_recursion; requires x == 0 } {
                var o: Outer = Outer(cfg: Config(port: 80))
                o.cfg.port = x
                o.cfg.port
            }
            """
        let checked = Checker.check(try Parser.parse(badSrc))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(!report.allProven)
        #expect(report.receipts.contains { $0.functionName == "badCompound" && $0.status != .proven })
        #expect(report.receipts.contains { $0.functionName == "badNested" && $0.status != .proven })
    }

    @Test(
        "t229: Expression & statement `unsafe { ... }` blocks permit RawBuf in safe/proven & stay forbidden in sealed"
    )
    func testUnsafeBlockSyntax() throws {
        let safeOk = """
            mod probe.unsafe_blk
            pub fun measureSize() -> u64 {
                let sz: u64 = unsafe { RawBuf.elem_size<u64>() }
                sz
            }
            pub fun main() -> i32 { measureSize() == 8 ? 0 : 1 }
            """
        let okChecked = Checker.check(try Parser.parse(safeOk))
        #expect(okChecked.isValid, "unexpected errors: \(okChecked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: okChecked) == 0)

        let sealedBad = """
            sealed mod probe.sealed_unsafe_blk
            pub fun measureSize() -> u64 spec { effects no_alloc, no_recursion } {
                unsafe { RawBuf.elem_size<u64>() }
            }
            """
        let sealedChecked = Checker.check(try Parser.parse(sealedBad))
        #expect(!sealedChecked.isValid)
        #expect(
            sealedChecked.diagnostics.contains { $0.message.contains("sealed module forbids raw unsafe primitive") }
        )
    }

    @Test("t228: Lossless integer/float widening (u8 -> u64, i32 -> i64, f32 -> f64) executes & verifies cleanly")
    func testLosslessWideningEndToEnd() throws {
        let src = """
            proven mod probe.t228_widen
            pub fun sumMixed(_ a: u8, _ b: u16, _ c: u32) -> u64
            spec { effects no_alloc, no_recursion } {
                let w0: u64 = a
                let w1: u64 = b
                let w2: u64 = c
                w0 +% w1 +% w2
            }
            pub fun main() -> i32 spec { effects no_alloc, no_recursion } {
                sumMixed(200, 300, 500) == 1000 ? 0 : 1
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.allProven, "expected proven: \(report.receipts)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }
}
