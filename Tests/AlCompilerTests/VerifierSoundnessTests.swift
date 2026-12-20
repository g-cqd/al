import AlCheck
import AlParse
import AlVerify
import Foundation
import Testing

/// Regression tests for values the SMT encoder cannot model. Each one used to be lowered to the
/// constant `0`, which let a false `ensures result == 0` be reported as proven.
@Suite("Verifier soundness: unmodelled values are havocked, never constant")
struct VerifierSoundnessTests {
    private func verify(_ src: String) throws -> ModuleVerificationReport {
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diags: \(checked.diagnostics)")
        return Verifier.verify(checked)
    }

    private func status(_ report: ModuleVerificationReport, _ fn: String) -> VerificationStatus? {
        report.receipts.first { $0.functionName == fn }?.status
    }

    @Test("A native call result is unconstrained unless the native spec says otherwise")
    func nativeCallIsHavocked() throws {
        let unconstrained = try verify(
            """
            proven mod t.native_havoc
            native fun rand_u32() -> u32
            pub fun f() -> u32
            spec { ensures result == 0 } {
                rand_u32()
            }
            """
        )
        #expect(status(unconstrained, "f") != .proven, "native result must not be assumed to be 0")

        let contracted = try verify(
            """
            proven mod t.native_contract
            native fun bounded() -> u32
            spec { ensures result < 10 }
            pub fun g() -> u32
            spec { ensures result < 10 } {
                bounded()
            }
            """
        )
        #expect(status(contracted, "g") == .proven, "the native ensures clause is assumed on the result")
    }

    @Test("A call past the inline depth is unconstrained, not zero")
    func deepCallIsHavocked() throws {
        let report = try verify(
            """
            proven mod t.deep_havoc
            fun d4(_ x: u32) -> u32 { x +% 7 }
            fun d3(_ x: u32) -> u32 { d4(x) }
            fun d2(_ x: u32) -> u32 { d3(x) }
            fun d1(_ x: u32) -> u32 { d2(x) }
            pub fun top(_ x: u32) -> u32
            spec { ensures result == 0 } {
                d1(x)
            }
            """
        )
        #expect(status(report, "top") != .proven)
    }

    @Test("Float comparisons are unconstrained, so a branch on them cannot be proven away")
    func floatComparisonIsHavocked() throws {
        let report = try verify(
            """
            proven mod t.float_havoc
            pub fun pick(_ x: u32) -> u32
            spec { ensures result == 0 } {
                let f: f32 = x as f32
                if f > 1.0 { 7 } else { 0 }
            }
            """
        )
        #expect(status(report, "pick") != .proven)
    }

    @Test("Assignments inside if and switch branches reach the code after the join")
    func branchAssignmentsAreMerged() throws {
        let report = try verify(
            """
            proven mod t.joins
            pub fun after_if(_ c: bool) -> u32
            spec { ensures result == 0 } {
                var x: u32 = 0
                if c { x = 5 }
                x
            }
            pub fun after_switch(_ k: u32) -> u32
            spec { ensures result == 0 } {
                var x: u32 = 0
                switch k {
                    case 1 { x = 9 }
                    default { x = 0 }
                }
                x
            }
            pub fun merged_ok(_ c: bool, _ k: u32) -> u32
            spec { ensures result <= 9 } {
                var x: u32 = 0
                if c { x = 5 }
                switch k {
                    case 1 { x = 9 }
                    default { }
                }
                x
            }
            """
        )
        #expect(status(report, "after_if") != .proven)
        #expect(status(report, "after_switch") != .proven)
        #expect(status(report, "merged_ok") == .proven)
    }

    @Test("Early-exit branches are checked: their return value and their body obligations")
    func earlyExitBranchesAreChecked() throws {
        let report = try verify(
            """
            proven mod t.exits
            pub fun early(_ c: bool) -> u32
            spec { ensures result == 0 } {
                if c { return 5 }
                0
            }
            pub fun oob(_ xs: Span<u8>, _ i: usize) -> u8
            spec { requires xs.count > 0 } {
                if i >= xs.count { return xs[i] }
                xs[i]
            }
            pub fun clamp(_ v: u32, _ hi: u32) -> u32
            spec { ensures result <= hi } {
                if v > hi { return hi }
                v
            }
            """
        )
        #expect(status(report, "early") != .proven)
        #expect(status(report, "oob") != .proven)
        #expect(status(report, "clamp") == .proven)
    }

    @Test("A loop left by break does not assume its exit condition; range invariants are used")
    func loopExitsAndRangeInvariants() throws {
        let report = try verify(
            """
            proven mod t.loops
            pub fun brk(_ n: u32) -> u32
            spec {
                requires n <= 100
                ensures result >= n
            } {
                var i: u32 = 0
                for i < n limit n - i {
                    if i == 3 { break }
                    i = i + 1
                }
                i
            }
            pub fun count_up(_ n: usize) -> usize
            spec {
                requires n <= 1000
                ensures result == n
            } {
                var c: usize = 0
                for i in 0..n invariant c == i { c = c + 1 }
                c
            }
            """
        )
        #expect(status(report, "brk") != .proven)
        #expect(status(report, "count_up") == .proven)
    }

    @Test("A mut self method call on a local struct updates its fields")
    func mutSelfMethodCallsWriteBack() throws {
        let report = try verify(
            """
            proven mod t.methods
            struct Counter {
                var v: u32
                pub mutating fun bump()
                spec { requires self.v < 100 } {
                    self.v = self.v + 1
                }
            }
            pub fun twice() -> u32
            spec { ensures result == 2 } {
                var c: Counter = Counter(v: 0)
                c.bump()
                c.bump()
                c.v
            }
            pub fun unchanged() -> u32
            spec { ensures result == 0 } {
                var c: Counter = Counter(v: 0)
                c.bump()
                c.v
            }
            """
        )
        #expect(status(report, "twice") == .proven)
        #expect(status(report, "unchanged") != .proven)
    }

    @Test("C1: RUP-certified UNSAT proof certificates, FIPS 180-4 SHA-256 ProofCache & QF_ABV const-zero arrays")
    func rupCertifiedProofsSha256AndConstZeroArrays() throws {
        // 1. Verify FIPS 180-4 SHA-256 test vectors on ProofCache.sha256Hex.
        #expect(
            ProofCache.sha256Hex("")
                == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
        #expect(
            ProofCache.sha256Hex("abc")
                == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )

        // 2. Verify RUPChecker-certified UNSAT proofs + QF_ABV ((as const ...)) zero-initialized StackBuf!
        ProofCache.shared.clear()
        let src = """
            proven mod t.c1_cert
            pub fun clamped_add(_ a: u32, _ b: u32) -> u32
            spec {
                effects no_alloc, no_recursion
                requires a <= 1000 && b <= 1000
                ensures  result == a + b && result <= 2000
            } {
                a + b
            }

            pub fun stackbuf_zero_and_store() -> u32
            spec {
                effects no_alloc, no_recursion
                ensures result == 99
            } {
                var buf: Span<u32> = Span<u32>(stack: 8)
                let z0: u32 = buf[0]
                buf[3] = 99
                z0 + buf[3] + buf[7]
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid)
        let certReport = Verifier.verifyCertified(checked)
        #expect(certReport.allProven)
        #expect(certReport.allRUPCertified)
        #expect(certReport.totalRUPCertificatesVerified >= 2)
        let json = certReport.toReceiptJSON()
        let parsedJSON = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        #expect(parsedJSON?["all_rup_certified"] as? Bool == true)
        let fnsJSON = parsedJSON?["functions"] as? [[String: Any]]
        #expect(fnsJSON?.allSatisfy { $0["rup_certified"] as? Bool == true } == true)
        for rec in certReport.receipts where rec.obligationsChecked > 0 {
            #expect(rec.smtHash.count == 64, "smtHash must be 64-hex FIPS 180-4 SHA-256")
        }
    }

    @Test("Post-mortem regression: chained if/else/switch + span writes stay O(N) without 2^N pathGuard explosion")
    func chainedControlFlowTseitinNoStateExplosion() throws {
        let src = """
            proven mod t.tseitin_linear
            pub fun write_many(out: inout Span<u8>, tag: u8, mode: u8, flag: bool) -> usize
            spec {
                effects no_alloc, no_recursion
                requires out.count >= 64
                ensures  result <= 64
            } {
                var p: usize = 0
                if tag == 1 { out[0] = 1
                    p = 1 } else { out[0] = 2
                    p = 1 }
                if mode == 1 { out[1] = 3
                    p = p + 1 } else if mode == 2 { out[1] = 4
                    p = p + 1 } else { out[1] = 5
                    p = p + 1 }
                switch tag {
                    case 0 { out[2] = 10
                        p = p + 1 }
                    case 1 { out[2] = 11
                        p = p + 1 }
                    case 2 { out[2] = 12
                        p = p + 1 }
                    case 3 { out[2] = 13
                        p = p + 1 }
                    default { out[2] = 14
                        p = p + 1 }
                }
                if flag { out[3] = 20
                    p = p + 1 } else { out[3] = 21
                    p = p + 1 }
                if tag == 2 { out[4] = 30
                    p = p + 1 } else { out[4] = 31
                    p = p + 1 }
                if mode == 3 { out[5] = 40
                    p = p + 1 } else { out[5] = 41
                    p = p + 1 }
                if !flag { out[6] = 50
                    p = p + 1 } else { out[6] = 51
                    p = p + 1 }
                p
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid)
        ProofCache.shared.clear()
        let report = Verifier.verify(checked)
        #expect(report.allProven)
        // Also ensure exported VCs stay compact (O(N), NOT 2^N hundreds of KB!).
        let vcs = Verifier.exportSMTObligations(checked)
        let maxVCBytes = vcs.map { $0.smtLib2.utf8.count }.max() ?? 0
        #expect(maxVCBytes < 16_384, "VC exploded to \(maxVCBytes) bytes (expected < 16 KB with Tseitin naming)")
    }

    @Test("Bounded inputs do not make wrapping intermediates narrow: chained +% and ~x/-% keep 64-bit meaning")
    func noUnsoundNarrowing() throws {
        let src = """
            proven mod probe.narrowing
            pub fun six(_ x: u64) -> u64
            spec { requires x <= 50
                ensures (x == 50) ==> (result == 44) } {
                x +% x +% x +% x +% x +% x
            }
            pub fun notsub(_ x: u64) -> u64
            spec { requires x <= 1
                ensures (x == 0) ==> (result == 5) } {
                (~x) -% 50 -% 50 -% 50 -% 50 -% 50
            }
            pub fun honest(_ x: u64) -> u64
            spec { requires x <= 50
                ensures result == x * 6 } {
                x +% x +% x +% x +% x +% x
            }
            """
        let statuses = Dictionary(
            uniqueKeysWithValues: Verifier.verify(Checker.check(try Parser.parse(src))).receipts
                .map {
                    ($0.functionName, $0.status)
                }
        )
        #expect(statuses["six"] == .counterexampleFound(obligation: "ensures[0]"), "got \(statuses)")
        #expect(statuses["notsub"] == .counterexampleFound(obligation: "ensures[0]"), "got \(statuses)")
        #expect(statuses["honest"] == .proven, "got \(statuses)")
    }
}
