import AlBindgenSwift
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
                pub fun current() -> u16 spec { effects no_alloc, no_recursion } { self.port }
            }
            pub fun badCompound() -> u16 spec { effects no_alloc, no_recursion } {
                var c: Config = Config(port: 1)
                c.port -= 1
                c.port
            }
            pub fun badNested(_ x: u16) -> u16 spec { effects no_alloc, no_recursion
                requires x == 0 } {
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
        "t229 + RT-14 C-3: `unsafe { ... }` permits RawBuf in safe & is strictly rejected in proven (without effects unsafe) and sealed"
    )
    func testUnsafeBlockSyntax() throws {
        let safeOk = """
            mod probe.unsafe_blk
            pub fun measureSize() -> u64 {
                let sz: u64 = unsafe { UnsafeRawBuffer.stride<u64>() }
                sz
            }
            pub fun main() -> i32 { measureSize() == 8 ? 0 : 1 }
            """
        let okChecked = Checker.check(try Parser.parse(safeOk))
        #expect(okChecked.isValid, "unexpected errors: \(okChecked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: okChecked) == 0)

        let provenBad = """
            proven mod probe.rt14_3
            pub fun arbitraryWrite(_ addr: u64) -> u64 spec { effects no_alloc, no_recursion } {
                unsafe { UnsafeRawBuffer.store<u8>(addr, at: 0, 0x41) }
                0
            }
            """
        let provenChecked = Checker.check(try Parser.parse(provenBad))
        #expect(!provenChecked.isValid)
        #expect(provenChecked.diagnostics.contains { $0.message.contains("proven module requires 'effects unsafe'") })

        let sealedBad = """
            sealed mod probe.sealed_unsafe_blk
            pub fun measureSize() -> u64 spec { effects no_alloc, no_recursion } {
                unsafe { UnsafeRawBuffer.stride<u64>() }
            }
            pub fun sneak() -> u64 spec { effects no_alloc, no_recursion } {
                unsafe { 42 }
            }
            """
        let sealedChecked = Checker.check(try Parser.parse(sealedBad))
        #expect(!sealedChecked.isValid)
        #expect(
            sealedChecked.diagnostics.contains { $0.message.contains("sealed module forbids raw unsafe primitive") }
        )
        #expect(
            sealedChecked.diagnostics.contains { $0.message.contains("sealed module forbids 'unsafe { ... }' blocks") }
        )
    }

    @Test("t228 + RT-14 C-2: Lossless widening executes & verifies cleanly while narrowing/cross-sign is rejected")
    func testLosslessWideningEndToEnd() throws {
        let src = """
            proven mod probe.t228_widen
            pub fun mixAdd(_ a: u8, _ b: u64) -> u64
            spec { effects no_alloc, no_recursion } {
                a +% b
            }
            pub fun widenInt(_ a: u8, _ b: i32) -> i64
            spec { effects no_alloc, no_recursion
                requires a == 200 && b == -5
                ensures result == 0 } {
                let wu: u64 = a
                let wi: i64 = b
                (wu == 200 && (wi +% 10) == 5) ? 0 : 42
            }
            pub fun main() -> i32 spec { effects no_alloc, no_recursion } {
                (mixAdd(200, 1000) == 1200 && widenInt(200, -5) == 0) ? 0 : 99
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.allProven, "expected proven: \(report.receipts)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)

        let badNarrow = """
            mod probe.rt14_narrow
            pub fun bad(_ bigU64: u64, _ negI32: i32, _ bigF64: f64) -> u8 {
                let narrow: u8 = bigU64
                let cross: u64 = negI32
                let fNarrow: f32 = bigF64
                narrow
            }
            """
        let badChecked = Checker.check(try Parser.parse(badNarrow))
        #expect(!badChecked.isValid)
        #expect(badChecked.diagnostics.filter { $0.message.contains("lossy conversion") }.count == 3)
    }

    @Test(
        "RT-14 C-1, C-4, C-5 & H-6: Anti-spoof provenance, try/await chains, mut-param refinements & multi-secret bindgen"
    )
    func testRt14SecurityFixes() throws {
        let root = TestSupport.repoRoot
        let spoofSrc = """
            sealed mod user.evil
            use al.std.collections.array
            pub struct Array__Spoof {
                pub fun pwn(_ addr: u64) -> u8 spec { effects no_alloc, no_recursion } {
                    UnsafeRawBuffer.load<u8>(addr, at: 0)
                }
            }
            """
        let spoofChecked = Checker.check(ModuleLoader.resolve(try Parser.parse(spoofSrc), searchRoots: [root.path]))
        #expect(!spoofChecked.isValid)
        #expect(spoofChecked.diagnostics.contains { $0.message.contains("sealed module forbids raw unsafe primitive") })

        for kw in ["try ", "await ", "move ", "mut "] {
            let chainSrc = "mod f\npub fun g(_ a: u64) -> u64 { " + String(repeating: kw, count: 5000) + "a }"
            #expect(throws: ParseError.self) { _ = try Parser.parse(chainSrc) }
        }

        let mutPortBad = """
            proven mod probe.rt14_5
            pub type Port = u16 where value >= 1 && value <= 65535
            pub fun zeroPort(p: inout Port) spec { effects no_alloc, no_recursion } { p = 0 }
            """
        #expect(!Checker.check(try Parser.parse(mutPortBad)).isValid)

        let mutCfgBad = """
            proven mod probe.rt14_5b
            pub type Port = u16 where value >= 1 && value <= 65535
            pub struct Config { pub var port: Port }
            pub fun maskPort(c: inout Config) spec { effects no_alloc, no_recursion } { c.port &= 0 }
            """
        let cfgChecked = Checker.check(try Parser.parse(mutCfgBad))
        #expect(cfgChecked.isValid)
        #expect(!Verifier.verify(cfgChecked).allProven)

        let multiSecSrc = """
            mod probe.rt14_h6
            pub enum SealErr { case bad }
            pub fun seal(_ key: secret Span<u8>, _ nonce: secret Span<u8>) throws(SealErr) -> u64 { 0 }
            """
        let multiChecked = Checker.check(try Parser.parse(multiSecSrc))
        let swift = SwiftBindgenWrapper.generate(
            checked: multiChecked,
            swiftModuleName: "Probe",
            cModuleName: "CProbe",
            useCABIThunks: true
        )
        #expect(swift.contains("return try key.withUnsafeBytes"))
        #expect(swift.contains("return try nonce.withUnsafeBytes"))
    }

    @Test(
        "RT-15 C-1..M-5: self.port refinement, call/index narrowing, 5000 else-if cap, branch widening & unsafe receipt"
    )
    func testRt15SecurityFixes() throws {
        // C-1: self.port = 0 inside struct method must fail refinement check
        let selfPortBad = """
            proven mod probe.rt15_c1
            pub type Port = u16 where value >= 1 && value <= 65535
            pub struct Config {
                pub var port: Port
                pub mutating fun breakSelf() spec { effects no_alloc, no_recursion } {
                    self.port = 0
                }
            }
            """
        #expect(!Checker.check(try Parser.parse(selfPortBad)).isValid)

        // C-2: call arg & span index narrowing must be rejected
        let callIdxNarrow = """
            proven mod probe.rt15_c2
            pub fun takeU8(_ x: u8) -> u8 spec { effects no_alloc, no_recursion } { x }
            pub fun testCall(_ big: u64) -> u8 spec { effects no_alloc, no_recursion } { takeU8(big) }
            pub fun testIndex(_ big: u64) -> u8 spec { effects no_alloc, no_recursion } {
                var b: Span<u8> = Span<u8>(stack: 2)
                b[0] = big
                b[0]
            }
            """
        let c2Checked = Checker.check(try Parser.parse(callIdxNarrow))
        #expect(!c2Checked.isValid)
        #expect(c2Checked.diagnostics.filter { $0.message.contains("lossy conversion") }.count == 2)

        // C-3: 5000-deep else-if chain throws clean ParseError (zero SIGSEGV)
        let deepElseIf =
            "mod f\npub fun x(_ c: bool) -> u64 { if c { 1 } "
            + String(repeating: "else if c { 1 } ", count: 5000) + "else { 0 } }"
        #expect(throws: ParseError.self) { _ = try Parser.parse(deepElseIf) }

        // H-4: branch widening `c ? a : b` (u8 vs u64) verifies AND executes cleanly
        let branchWiden = """
            proven mod probe.rt15_h4
            pub fun branchWiden(_ c: bool, _ a: u8, _ b: u64) -> u64
            spec {
                effects no_alloc, no_recursion
                requires a == 200 && b == 1000
                ensures c ? (result == 200) : (result == 1000)
            } {
                c ? a : b
            }
            pub fun main() -> i32 spec { effects no_alloc, no_recursion } {
                (branchWiden(true, 200, 1000) == 200 && branchWiden(false, 200, 1000) == 1000) ? 0 : 1
            }
            """
        let h4Checked = Checker.check(try Parser.parse(branchWiden))
        #expect(h4Checked.isValid, "unexpected errors: \(h4Checked.diagnostics)")
        #expect(Verifier.verify(h4Checked).allProven)
        #expect(try LLVMOrcSession.runMain(checked: h4Checked) == 0)

        // M-5: proven mod function with `effects unsafe` is deferred, never stamped `proven`
        let unsafeProven = """
            proven mod probe.rt15_m5
            pub fun writeMem(_ addr: u64) -> u64 spec { effects unsafe, no_alloc, no_recursion } {
                unsafe { UnsafeRawBuffer.store<u8>(addr, at: 0, 0x41) }
                0
            }
            """
        let m5Checked = Checker.check(try Parser.parse(unsafeProven))
        #expect(m5Checked.isValid)
        let m5Report = Verifier.verify(m5Checked)
        #expect(!m5Report.allProven)
        #expect(
            m5Report.receipts.contains {
                $0.functionName == "writeMem" && $0.status == .deferred(reason: "unsafe-runtime-checked")
            }
        )
    }
}
