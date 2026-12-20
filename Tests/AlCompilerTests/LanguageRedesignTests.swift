import AlCheck
import AlEmitC
import AlEmitLLVM
import AlLink
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("t208 Language Redesign (T?/nil/??/if let/guard let, Refinements, Span Return & Struct, u64) & RT-5 Regressions")
struct LanguageRedesignTests {
    @Test("Tagged T?, nil, ??, if let, guard let, == nil & Dictionary.get -> V? (zero sentinel ambiguity)")
    func testTaggedOptionalsAndDictionaryGet() throws {
        let root = TestSupport.repoRoot
        let src = """
            mod probe.t208_opt
            use al.std.collections.dictionary

            pub fun findEven(_ x: u64) -> u64? {
                if (x & 1) == 0 { return x }
                nil
            }
            pub fun withCoalesce(_ x: u64) -> u64 { findEven(x) ?? 99 }
            pub fun withGuardLet(_ x: u64) -> u64 {
                guard let v = findEven(x) else { return 777 }
                v +% 10
            }
            pub fun withIfLet(_ x: u64) -> u64 {
                if let v = findEven(x) { v +% 1 } else { 555 }
            }
            pub fun main() -> i32 {
                let a: u64? = nil
                let b: u64? = 0
                let okNil: bool = (a == nil) && (b != nil) && ((b ?? 42) == 0) && ((a ?? 42) == 42)
                let okFns: bool = withCoalesce(4) == 4 && withCoalesce(5) == 99
                    && withGuardLet(4) == 14 && withGuardLet(5) == 777
                    && withIfLet(4) == 5 && withIfLet(5) == 555
                var d: [u64: u64] = [10: 0, 20: 200]
                let g10: u64? = d.get(10)
                let g99: u64? = d.get(99)
                let okDict: bool = (g10 != nil) && ((g10 ?? 9) == 0) && (g99 == nil) && ((g99 ?? 9) == 9)
                (okNil && okFns && okDict) ? 0 : 1
            }
            """
        let mod = ModuleLoader.resolve(try Parser.parse(src), searchRoots: [root.path])
        let checked = Checker.check(mod)
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("Verified refinement subtypes: FormalSAT proves valid Port ops & rejects constant violation")
    func testRefinementSubtypes() throws {
        let goodSrc = """
            proven mod probe.t208_ref
            pub type Port = u16 where value >= 1 && value <= 65535
            pub fun nextPort(_ p: Port) -> Port
            spec {
                effects no_alloc, no_recursion
                requires p < 65535
            } { p + 1 }
            pub fun main() -> i32 spec { effects no_alloc, no_recursion } {
                let p: Port = 80
                nextPort(p) == 81 ? 0 : 1
            }
            """
        let goodChecked = Checker.check(try Parser.parse(goodSrc))
        #expect(goodChecked.isValid, "unexpected errors: \(goodChecked.diagnostics)")
        let report = Verifier.verify(goodChecked)
        #expect(report.allProven, "expected all proven, got: \(report.receipts)")
        #expect(try LLVMOrcSession.runMain(checked: goodChecked) == 0)

        let badSrc = """
            mod probe.t208_ref_bad
            pub type Port = u16 where value >= 1 && value <= 65535
            pub fun bad() -> u16 { let p: Port = 0
                p }
            """
        let badChecked = Checker.check(try Parser.parse(badSrc))
        #expect(!badChecked.isValid)
        #expect(badChecked.diagnostics.contains { $0.message.contains("violates refinement predicate") })
    }

    @Test("Single-input Span return tying, escape rejection, borrow propagation & Span<Struct>")
    func testSingleInputSpanReturnAndStructSpan() throws {
        let root = TestSupport.repoRoot
        let goodSrc = """
            mod probe.t208_span
            use al.std.text.string
            pub struct Point { pub let x: u64
                pub let y: u64 }
            pub fun sliceTail(_ buf: Span<u8>) -> Span<u8> {
                if buf.count > 1 { buf[1..buf.count] } else { buf }
            }
            pub fun sumPoints(_ pts: Span<Point>) -> u64 {
                var total: u64 = 0
                for i in 0..pts.count {
                    let p: Point = pts[i]
                    total = total +% p.x +% p.y
                }
                total
            }
            pub fun main() -> i32 {
                let s: String = "ABCD"
                let t: Span<u8> = sliceTail(s.utf8)
                (t.count == 3 && t[0] == 66 && t[2] == 68) ? 0 : 1
            }
            """
        let goodChecked = Checker.check(ModuleLoader.resolve(try Parser.parse(goodSrc), searchRoots: [root.path]))
        #expect(goodChecked.isValid, "unexpected errors: \(goodChecked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: goodChecked) == 0)

        let badSrc = """
            mod probe.t208_span_bad
            use al.std.text.string
            pub fun escapeLocal(_ buf: Span<u8>) -> Span<u8> {
                var local: Span<u8> = Span<u8>(stack: 8)
                local
            }
            pub fun idSpan(_ buf: Span<u8>) -> Span<u8> { buf }
            pub fun borrowLaunder() -> i32 {
                var s: String = "0123456789ABCDEFGH"
                let t: Span<u8> = idSpan(s.utf8)
                s.release()
                t[0] as i32
            }
            """
        let badChecked = Checker.check(ModuleLoader.resolve(try Parser.parse(badSrc), searchRoots: [root.path]))
        #expect(!badChecked.isValid)
        #expect(
            badChecked.diagnostics.contains { $0.functionName == "escapeLocal" && $0.message.contains("local storage") }
        )
        #expect(
            badChecked.diagnostics.contains {
                $0.functionName == "borrowLaunder" && $0.message.contains("dangling span view 't'")
            }
        )
    }

    @Test("u64 > Int64.max C11 & LLVM literals and lossless widening predicate")
    func testBigU64LiteralsAndWidening() throws {
        let src = """
            proven mod probe.t208_u64
            pub fun bigVals() -> u64 spec { effects no_alloc, no_recursion } {
                let a: u64 = 0x8000_0000_0000_0000
                let b: u64 = 18446744073709551615
                (b -% a) +% 1
            }
            pub fun main() -> i32 spec { effects no_alloc, no_recursion } {
                bigVals() == 0x8000_0000_0000_0000 ? 0 : 1
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid)
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
        let cSrc = CEmitter.emit(checked)
        #expect(cSrc.contains("0x8000000000000000ULL"))
        #expect(cSrc.contains("18446744073709551615ULL"))
        #expect(AlType.u8.canLosslesslyWiden(to: .u64))
        #expect(AlType.u8.canLosslesslyWiden(to: .i32))
        #expect(!AlType.i32.canLosslesslyWiden(to: .u64))
        #expect(!AlType.u64.canLosslesslyWiden(to: .u32))
    }

    @Test("RT-5 Regressions: loop v.buf borrow UAF, var Span reassign, enum-guard Span switch & early-return verify")
    func testRt5Regressions() throws {
        let root = TestSupport.repoRoot
        let badLoop = """
            mod probe.rt5_1
            use al.std.text.string
            pub local struct View { pub var buf: Span<u8> }
            pub fun main() -> i32 {
                var dummy: Span<u8> = Span<u8>(stack: 16)
                var v: View = View(buf: dummy)
                var s: String = "0123456789ABCDEF"
                var leaked: u8 = 0
                for i in 0..2 {
                    if i == 1 && v.buf.count > 8 { leaked = v.buf[8] }
                    if i == 0 { v.buf = s.utf8
                        s.append(33) }
                }
                leaked as i32
            }
            """
        let badChecked = Checker.check(ModuleLoader.resolve(try Parser.parse(badLoop), searchRoots: [root.path]))
        #expect(!badChecked.isValid)
        #expect(badChecked.diagnostics.contains { $0.message.contains("dangling span view 'v'") })

        let goodRt5 = """
            mod probe.rt5_good
            use al.std.text.string
            pub enum Opt { case some(u64)
                case none }
            pub fun chooseOpt(_ o: Opt) -> u8 {
                let s1: String = "AAAA"
                let s2: String = "BBBB"
                let v: Span<u8> = switch o {
                    case .some(let n) if n > 0 { s1.utf8 }
                    default { s2.utf8 }
                }
                v[0]
            }
            pub fun pick(_ c: bool) -> u8 {
                let s2: String = "world"
                let v: Span<u8> = if c { return 99 } else { s2.utf8 }
                v[0]
            }
            pub fun main() -> i32 {
                var dummy: Span<u8> = Span<u8>(stack: 16)
                var v: Span<u8> = dummy
                let s: String = "0123456789ABCDEF"
                v = s.utf8
                let ok1: bool = v[0] == 48 && chooseOpt(.some(5)) == 65 && chooseOpt(.some(0)) == 66
                let ok2: bool = pick(true) == 99 && pick(false) == 119
                (ok1 && ok2) ? 0 : 1
            }
            """
        let goodChecked = Checker.check(ModuleLoader.resolve(try Parser.parse(goodRt5), searchRoots: [root.path]))
        #expect(goodChecked.isValid, "unexpected errors: \(goodChecked.diagnostics)")
        let report = Verifier.verify(goodChecked)
        #expect(!report.receipts.contains { if case .solverError = $0.status { true } else { false } })
        #expect(try LLVMOrcSession.runMain(checked: goodChecked) == 0)
    }
}
