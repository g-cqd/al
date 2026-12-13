import AlCheck
import AlParse
import AlVerify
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
            spec { requires xs.len > 0 } {
                if i >= xs.len { return xs[i] }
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
                pub fun bump(mut self)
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
                var buf: Span<u32> = StackBuf.alloc_u32(8)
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
        #expect(json.contains("\"all_rup_certified\": true"))
        #expect(json.contains("\"rup_certified\": true"))
        for rec in certReport.receipts where rec.obligationsChecked > 0 {
            #expect(rec.smtHash.count == 64, "smtHash must be 64-hex FIPS 180-4 SHA-256")
        }
    }
}
