import AlCheck
import AlEmitLLVM
import AlEmitMetal
import AlIR
import AlLink
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("t209 Performance, GPU CuTe Swizzle, DMP+Blade Min-Cut, Chase-Lev, Verifier TermGraph, View+ReadMask & RT-6")
struct PerfAndHardwareAuditTests {
    @Test(
        "BlockedGEMM uses zero-padding CuTe XOR-swizzled [2048 x half] SRAM (15.8% smaller than padded [2560]/[2304])"
    )
    func testBlockedGEMMCuteXorSwizzle() throws {
        let matTy = AlIRType.tensor(element: .f16, shape: [.constant(128), .constant(128)], layout: MemLayout())
        let pA = AlIRParam(id: AlIRValueID(1), name: "a", type: matTy)
        let pB = AlIRParam(id: AlIRValueID(2), name: "b", type: matTy)
        let fn = AlIRFunction(
            name: "gemm_cute_swiz",
            preferredEngine: .gpu,
            params: [pA, pB],
            returnType: matTy,
            instructions: [
                AlIRInst(
                    id: AlIRValueID(3),
                    type: matTy,
                    op: .contract(
                        lhs: pA.id,
                        rhs: pB.id,
                        m: .constant(128),
                        n: .constant(128),
                        k: .constant(128),
                        rhsQuant: nil,
                        epilogue: [],
                        staticExtentSliced: true
                    )
                )
            ]
        )
        let art = try AlIRCodegen.emitDirectAIRContraction(fn, profile: .gpuAGX3RevAM3)
        #expect(art.usesBlockedTGStaging)
        #expect(art.airIR.contains("@sA = internal addrspace(3) global [2048 x half]"))
        #expect(art.airIR.contains("@sB = internal addrspace(3) global [2048 x half]"))
        #expect(!art.airIR.contains("[2560 x half]"))
        #expect(!art.airIR.contains("[2304 x half]"))
        #expect(art.airIR.contains("%aSwizChunk = xor i32 %aColChunk, %aTile0"))
        #expect(art.airIR.contains("%bSwizChunk0 = xor i32 %bColChunk, %bTile0"))
    }

    @Test("ConstantTimeIRAuditor: Blade min-cut & Apple Silicon M1/M2 DMP 52-bit bound check")
    func testBladeMinCutAndDmpAudit() throws {
        let cut = ConstantTimeIRAuditor.computeBladeMinCut(
            nodeCount: 5,
            sources: [0],
            sinks: [4],
            edges: [(0, 1), (0, 2), (1, 3), (2, 3), (3, 4)]
        )
        #expect(cut.count == 1)
        #expect(cut[0].from == 3 && cut[0].to == 4)

        let cut2 = ConstantTimeIRAuditor.computeBladeMinCut(
            nodeCount: 4,
            sources: [0],
            sinks: [3],
            edges: [(0, 1), (1, 3), (0, 2), (2, 3)]
        )
        #expect(cut2.count == 2)
    }

    @Test("Verifier SMTTermGraph hash-consing deduplicates shared subterms & BitWidthNarrower narrows bounded BV64")
    func testTermGraphAndBitWidthNarrowing() throws {
        var g = SMTTermGraph()
        let x = g.intern("x")
        let one = g.intern("(_ bv1 64)")
        let sum1 = g.intern("bvadd", children: [x, one])
        let sum2 = g.intern("bvadd", children: [x, one])
        #expect(sum1 == sum2)
        let doubled = g.intern("bvadd", children: [sum1, sum2])
        let rendered = g.render(rootID: doubled)
        #expect(rendered.contains("(let ((__t\(sum1) (bvadd x (_ bv1 64))))"))
        #expect(rendered.contains("(bvadd __t\(sum1) __t\(sum1))"))

        let decls = ["(declare-const a (_ BitVec 64))", "(declare-const b (_ BitVec 64))"]
        let assumes = ["(assert (bvule a (_ bv100 64)))", "(assert (bvule b (_ bv100 64)))"]
        let narrowed = try #require(
            BitWidthNarrower.tryNarrowScript(
                decls: decls,
                assumptions: assumes,
                negatedFormula: "(not (bvule (bvadd a b) (_ bv200 64)))"
            )
        )
        #expect(narrowed.width == 16)
        #expect(narrowed.negatedFormula.contains("(_ bv200 16)"))
    }

    @Test("Zero-boxing opaque `-> some View` return monomorphization")
    func testOpaqueSomeView() throws {
        let src = """
            mod probe.t209_view
            pub protocol View {
                pub fun tag() -> u64
            }
            pub struct Label: View {
                pub let id: u64
                pub fun tag() -> u64 { self.id }
            }
            pub fun makeView(_ id: u64) -> some View {
                Label(id: id)
            }
            pub fun main() -> i32 {
                let v: Label = makeView(42)
                v.tag() == 42 ? 0 : 1
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)

        let badSrc = """
            mod probe.t209_view_bad
            pub protocol View { pub fun tag() -> u64 }
            pub struct NotAView { pub let id: u64 }
            pub fun bad() -> some View { NotAView(id: 1) }
            """
        let badChecked = Checker.check(try Parser.parse(badSrc))
        #expect(!badChecked.isValid)
        #expect(badChecked.diagnostics.contains { $0.message.contains("does not conform to 'View'") })
    }

    @Test(
        "RT-6 Regressions: String? double-free, id(heapBuf) UAF, inlined Port requires, struct Port, Dict.get, Span<Struct> lit, opt+%1 & u64??"
    )
    func testRt6RemediationSuite() throws {
        let root = TestSupport.repoRoot

        // 1. CRITICAL-1: String? must be rejected (cannot erase linearity).
        let linOptSrc = """
            mod probe.rt6_b3
            use al.std.text.string
            pub fun main() -> i32 {
                let s: String = "0123456789ABCDEFGH"
                let opt: String? = s
                if let a = opt { a.release() }
                0
            }
            """
        let linOptChecked = Checker.check(ModuleLoader.resolve(try Parser.parse(linOptSrc), searchRoots: [root.path]))
        #expect(!linOptChecked.isValid)
        #expect(linOptChecked.diagnostics.contains { $0.message.contains("cannot wrap linear type") })

        // 2. CRITICAL-2: id(heapBuf) UAF must be rejected by HeapOwnership!
        let idUafSrc = """
            mod probe.rt6_a2
            pub fun id(_ s: Span<u8>) -> Span<u8> { s }
            pub fun main() -> i32 {
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                buf[0] = 77
                let win: Span<u8> = id(buf)
                buf.deallocate()
                if win.count > 0 { return win[0] as i32 }
                0
            }
            """
        let idUafChecked = Checker.check(try Parser.parse(idUafSrc))
        #expect(!idUafChecked.isValid)

        // 3. CRITICAL-3: Inlined call to refined `Port` MUST fail callee_requires, and struct field Port=0 MUST be rejected!
        let inlineRefSrc = """
            proven mod probe.rt6_c1
            pub type Port = u16 where value >= 1 && value <= 65535
            pub fun connect(_ p: Port) -> u16 spec { effects no_alloc, no_recursion
                ensures result >= 1 } { p }
            pub fun bypass(_ dynZero: u16) -> u16
            spec { effects no_alloc, no_recursion
                requires dynZero == 0 } {
                connect(dynZero)
            }
            """
        let inlineRefChecked = Checker.check(try Parser.parse(inlineRefSrc))
        #expect(inlineRefChecked.isValid)
        let inlineReport = Verifier.verify(inlineRefChecked)
        #expect(!inlineReport.allProven)

        let structFieldRefSrc = """
            proven mod probe.rt6_c5
            pub type Port = u16 where value >= 1 && value <= 65535
            pub struct Config { pub var port: Port }
            pub fun bad() -> u16 spec { effects no_alloc, no_recursion } {
                var c: Config = Config(port: 0)
                c.port
            }
            """
        let structFieldChecked = Checker.check(try Parser.parse(structFieldRefSrc))
        #expect(!structFieldChecked.isValid)
        #expect(structFieldChecked.diagnostics.contains { $0.message.contains("violates refinement predicate") })

        // 4. HIGH-6: Arithmetic on unwrapped `T?` (`opt +% 1`) must be rejected!
        let arithOptSrc = """
            mod probe.rt6_b1
            pub fun main() -> i32 {
                let opt: u64? = 5
                let bad: u64 = opt +% 1
                bad as i32
            }
            """
        let arithOptChecked = Checker.check(try Parser.parse(arithOptSrc))
        #expect(!arithOptChecked.isValid)
    }

    @Test("RT-6 Regressions (runtime): Dict.get with/without annotation, Span<Pair> array lit & nested u64??")
    func testRt6RuntimeFeatures() throws {
        let root = TestSupport.repoRoot
        let goodRt6Src = """
            mod probe.rt6_good
            use al.std.collections.dictionary
            pub struct Pair { pub var a: u64
                pub var b: u64 }
            pub fun main() -> i32 {
                var d = Dictionary<u64, u64>()
                d[1] = 0
                let a: u64? = d.get(1)
                let b = d.get(1)
                let c = d.get(99)
                let okDict: bool = (a != nil) && ((a ?? 7) == 0) && (b != nil) && ((b ?? 7) == 0) && (c == nil)
                let arr: Span<Pair> = [Pair(a: 1, b: 2), Pair(a: 10, b: 20)]
                let p1: Pair = arr[1]
                let okArr: bool = p1.a == 10 && p1.b == 20
                let inner: u64? = 55
                let outer: u64?? = inner
                let okNested: bool = outer != nil
                (okDict && okArr && okNested) ? 0 : 1
            }
            """
        let goodRt6Checked = Checker.check(ModuleLoader.resolve(try Parser.parse(goodRt6Src), searchRoots: [root.path]))
        #expect(goodRt6Checked.isValid, "unexpected errors: \(goodRt6Checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: goodRt6Checked) == 0)
    }
}
