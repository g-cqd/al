internal import AlCheck
internal import AlEmitLLVM
internal import AlEmitMetal
internal import AlParse
internal import AlVerify
import Testing

@Suite("Security Audit Regression Suite (CRIT-01..09, HIGH-10..11, MED-03)")
struct SecurityAuditRegressionTests {
    @Test("CRIT-01 & MED-03: saturating mul/signed addSat/subSat and unary -x INT_MIN cannot falsely verify")
    func crit01AndMed03ArithmeticSoundness() throws {
        let badMulSat = """
            proven mod test.crit01_mul
            pub fun badMulSat() -> u8 spec { ensures result == 144 } { 200 *| 2 }
            """
        let c1 = Checker.check(try Parser.parse(badMulSat))
        #expect(c1.isValid)
        #expect(!Verifier.verify(c1).allProven)

        let badSignedAdd = """
            proven mod test.crit01_sadd
            pub fun badSignedAddSat() -> i32 spec { ensures result == -1 } { 100 +| -1 }
            """
        let c2 = Checker.check(try Parser.parse(badSignedAdd))
        #expect(c2.isValid)
        #expect(!Verifier.verify(c2).allProven)

        let badNeg = """
            proven mod test.med03_neg
            pub fun badNeg(_ x: i32) -> i32 spec { effects no_alloc, no_recursion } { -x }
            """
        let c3 = Checker.check(try Parser.parse(badNeg))
        #expect(c3.isValid)
        #expect(!Verifier.verify(c3).allProven)
    }

    @Test("CRIT-02 & CRIT-05: subslice inout Span aliasing and stack Span escape into inout are rejected")
    func crit02AndCrit05SpanSafety() throws {
        let aliasSrc = """
            proven mod test.crit02_alias
            pub fun checkInout(a: inout Span<u8>, b: inout Span<u8>) -> u8
            spec { requires a.count >= 4 && b.count >= 4 } {
                a[0] = 1
                b[0] = 2
                a[0]
            }
            pub fun caller() -> u8 {
                var buf: Span<u8> = Span<u8>(stack: 8)
                var s1: Span<u8> = buf[0..4]
                var s2: Span<u8> = buf[0..4]
                checkInout(&s1, &s2)
            }
            """
        let cAlias = Checker.check(try Parser.parse(aliasSrc))
        #expect(!cAlias.isValid)
        #expect(cAlias.diagnostics.contains { $0.message.contains("exclusivity violation") })

        let escSrc = """
            proven mod test.crit05_escape
            pub fun escapeViaInout(out: inout Span<u8>) {
                var local: Span<u8> = Span<u8>(stack: 16)
                local[0] = 77
                out = local
            }
            """
        let cEsc = Checker.check(try Parser.parse(escSrc))
        #expect(!cEsc.isValid)
        #expect(cEsc.diagnostics.contains { $0.message.contains("stack-backed Span") })
    }

    @Test(
        "CRIT-07: assert(cond) emits verify obligation + runtime trap; trap() emits llvm.trap; secret assert rejected"
    )
    func crit07AssertAndTrap() throws {
        let badAssert = """
            proven mod test.crit07_assert
            pub fun checkAssert(_ x: u64) -> u64 spec { effects no_alloc, no_recursion } {
                assert(x == 999)
                x
            }
            """
        let c1 = Checker.check(try Parser.parse(badAssert))
        #expect(c1.isValid)
        #expect(!Verifier.verify(c1).allProven)

        let trapSrc = """
            draft mod test.crit07_trap
            pub fun mustTrap() -> u64 {
                trap()
                42
            }
            """
        let c2 = Checker.check(try Parser.parse(trapSrc))
        #expect(c2.isValid)
        let ir = LLVMEmitter.emit(c2, platform: .darwinArm64)
        #expect(ir.contains("call void @llvm.trap()"))
        #expect(ir.contains("unreachable"))

        let secAssert = """
            safe mod test.crit07_sec
            pub fun badSec(b: secret bool) spec { effects constant_time } {
                assert(b)
            }
            """
        let c3 = Checker.check(try Parser.parse(secAssert))
        #expect(!c3.isValid)
    }

    @Test("CRIT-08, HIGH-10, HIGH-11: secret short-circuit &&, nested secret DMP, and untrusted Span[u] rejected")
    func crit08High10High11() throws {
        let secAnd = """
            safe mod test.crit08
            pub fun secretAnd(a: secret bool, b: secret bool) -> secret bool
            spec { effects constant_time } {
                a && b
            }
            """
        #expect(!Checker.check(try Parser.parse(secAnd)).isValid)

        let untrustedIdx = """
            safe mod test.high11
            pub fun badIdx(_ buf: Span<u8>, u: untrusted usize) -> u8 { buf[u] }
            """
        #expect(!Checker.check(try Parser.parse(untrustedIdx)).isValid)

        let nestedDmp = """
            safe mod test.high10
            pub struct InnerKey { pub let k: secret u64 }
            pub struct OuterBox { pub let inner: InnerKey }
            pub fun storeNested(box: OuterBox, buf: inout Span<secret u64>)
            spec {
                effects constant_time, no_alloc, no_recursion
                requires buf.count >= 1
            } {
                buf[0] = box.inner.k
            }
            """
        let cNested = Checker.check(try Parser.parse(nestedDmp))
        #expect(cNested.isValid)
        let irNoSplit = LLVMEmitter.emit(cNested, platform: .darwinArm64, splitSecretsForDMP: false)
        let violations = ConstantTimeIRAuditor.audit(
            llvmIR: irNoSplit,
            checked: cNested,
            platform: .darwinArm64
        )
        #expect(violations.contains { $0.reason.contains("DMP") })
    }

    @Test("CRIT-09: --target wasm32 verifies usize at 32-bit width")
    func crit09Wasm32PointerWidthVerification() throws {
        let src = """
            proven mod test.crit09_wasm32
            pub fun usize64Assumption(_ a: usize, _ b: usize) -> usize
            spec {
                effects no_alloc, no_recursion
                requires a == 3_000_000_000 && b == 2_000_000_000
                ensures result == 5_000_000_000
            } {
                a + b
            }
            """
        let wasmTarget = TargetFacts(os: .wasm, arch: .wasm32, environment: .device, isDebug: false)
        let checked = Checker.check(try Parser.parse(src), target: wasmTarget)
        #expect(checked.isValid)
        #expect(!Verifier.verify(checked).allProven)
    }

    @Test(
        "AL-SEC-05: FaialGPURaceChecker catches all 4 bypasses (alias tid, stride collision, loop back-edge, simdgroupBarrier)"
    )
    func alSec05GpuRaceBypasses() throws {
        // 1. Local alias of `tid` into divergent barrier
        let aliasBarrier = """
            safe mod test.gpu_alias
            target(metal)
            pub fun k(tid: usize, buf: inout Span<u32>) {
                let idx: usize = tid
                if idx < 16 {
                    threadgroupBarrier()
                }
            }
            """
        let f1 = FaialGPURaceChecker.audit(Checker.check(try Parser.parse(aliasBarrier)))
        #expect(f1.contains { $0.message.contains("barrier divergence") })

        // 2. Stride collision (`tid * 2` vs `tid`)
        let strideRace = """
            safe mod test.gpu_stride
            target(metal)
            pub fun k(tid: usize, buf: inout Span<u32>) {
                buf[tid *% 2] = 1
                let _v: u32 = buf[tid]
            }
            """
        let f2 = FaialGPURaceChecker.audit(Checker.check(try Parser.parse(strideRace)))
        #expect(f2.contains { $0.message.contains("read-write data race") })

        // 3. Loop back-edge race without trailing barrier
        let backEdgeRace = """
            safe mod test.gpu_loop
            target(metal)
            pub fun k(tid: usize, buf: inout Span<u32>) {
                for _i in 0..4 {
                    let _v: u32 = buf[tid +% 1]
                    threadgroupBarrier()
                    buf[tid] = 1
                }
            }
            """
        let f3 = FaialGPURaceChecker.audit(Checker.check(try Parser.parse(backEdgeRace)))
        #expect(f3.contains { $0.message.contains("read-write data race") })

        // 4. `simdgroupBarrier` does NOT synchronize cross-SIMD-group threadgroup accesses
        let simdBarrier = """
            safe mod test.gpu_simd_bar
            target(metal)
            pub fun k(tid: usize, buf: inout Span<u32>) {
                buf[tid] = 1
                simdgroupBarrier()
                let _v: u32 = buf[tid +% 1]
            }
            """
        let f4 = FaialGPURaceChecker.audit(Checker.check(try Parser.parse(simdBarrier)))
        #expect(f4.contains { $0.message.contains("read-write data race") })
    }

    @Test("AL-SEC-06 & AL-SEC-02: FloatErrorBounds outward rounding + GPU FTZ floor & raw ARM64 barrier opcodes")
    func alSec06FloatFtzAndArm64Opcodes() {
        let tiny = FloatErrorInterval.exact(0x1p-130)
        let sumGradual = FloatErrorInterval.add(tiny, tiny, precision: .f32, subnormalPolicy: .ieeeGradual)
        let sumFtz = FloatErrorInterval.add(tiny, tiny, precision: .f32, subnormalPolicy: .flushToZero)
        #expect(sumFtz.maxAbsError > sumGradual.maxAbsError)
        #expect(FloatPrecision.f32.underflowFloor(policy: .flushToZero) == 0x1p-126)
        #expect(FloatPrecision.f16.underflowFloor(policy: .flushToZero) == 0x1p-14)
        let a = FloatErrorInterval.exact(1.0)
        let b = FloatErrorInterval.exact(0x1p-60)
        let f64Sum = FloatErrorInterval.add(a, b, precision: .f64)
        #expect(f64Sum.lo < 1.0 && f64Sum.hi > 1.0)
        #expect(ConstantTimeIRAuditor.isRawArm64TimingBarrierOpcode(0xd503_30ff))
        #expect(ConstantTimeIRAuditor.isRawArm64TimingBarrierOpcode(0xd503_415f))
        #expect(!ConstantTimeIRAuditor.isRawArm64TimingBarrierOpcode(0xD503_201F))
    }
}
