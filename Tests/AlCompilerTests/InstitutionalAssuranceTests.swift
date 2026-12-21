import AlCheck
import AlEmitLLVM
import AlLink
import AlPackage
import AlParse
import AlVerify
import Foundation
import Testing

@Suite("Institutional High-Assurance: Real-Time Effects, Trust Audit, SMT-LIB2, CT-IR, MC/DC RTM & SBOM")
struct InstitutionalAssuranceTests {
    @Test("effects no_alloc forbids direct AND transitive heap allocations")
    func enforcesNoAllocTransitively() throws {
        let src = """
            mod test.no_alloc
            pub fun helper_alloc(_ n: usize) -> usize {
                var b: Span<u8> = Span<u8>.allocate(count: n)
                defer { b.deallocate() }
                b.count
            }
            pub fun bad_direct(_ n: usize) -> usize
            spec { effects no_alloc } {
                var b: Span<u8> = Span<u8>.allocate(count: n)
                defer { b.deallocate() }
                b.count
            }
            pub fun bad_transitive(_ n: usize) -> usize
            spec { effects no_alloc } {
                helper_alloc(n)
            }
            pub fun good_stack(_ x: u64) -> u64
            spec { effects no_alloc } {
                var s: Span<u8> = Span<u8>(stack: 16)
                (s.count as u64) +% x
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.diagnostics.contains { $0.functionName == "bad_direct" && $0.message.contains("no_alloc") })
        #expect(checked.diagnostics.contains { $0.functionName == "bad_transitive" && $0.message.contains("no_alloc") })
        #expect(!checked.diagnostics.contains { $0.functionName == "good_stack" })
    }

    @Test("effects no_recursion forbids direct and mutual recursion via Tarjan SCC")
    func enforcesNoRecursionViaSCC() throws {
        let src = """
            mod test.no_rec
            pub fun ping(_ n: u32) -> u32
            spec { effects no_recursion } {
                n == 0 ? 0 : pong(n -% 1)
            }
            pub fun pong(_ n: u32) -> u32
            spec { effects no_recursion } {
                n == 0 ? 0 : ping(n -% 1)
            }
            pub fun leaf(_ n: u32) -> u32
            spec { effects no_recursion } {
                n +% 1
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.diagnostics.contains { $0.functionName == "ping" && $0.message.contains("no_recursion") })
        #expect(checked.diagnostics.contains { $0.functionName == "pong" && $0.message.contains("no_recursion") })
        #expect(!checked.diagnostics.contains { $0.functionName == "leaf" })
    }

    @Test("TrustBoundaryAuditor exports standalone SMT-LIB2 VCs and inventories FFI / raw memory surface")
    func auditsTrustBoundaryAndExportsSMT() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-audit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let financePath = TestSupport.repoRoot.appendingPathComponent("std/math/decimal.al").path
        let filePath = TestSupport.repoRoot.appendingPathComponent("std/io/file.al").path
        let report = TrustBoundaryAuditor.audit(
            paths: [financePath, filePath],
            baseDir: TestSupport.repoRoot.path,
            exportSMTDir: tmpDir.path
        )
        #expect(report.files.count == 2)
        #expect(report.totalExportedVCs >= 10)
        #expect(report.totalNativeImports >= 4)
        let smtFiles = try FileManager.default.contentsOfDirectory(atPath: tmpDir.path).filter { $0.hasSuffix(".smt2") }
        #expect(smtFiles.count == report.totalExportedVCs)
        if let first = smtFiles.first {
            let smt = try String(contentsOfFile: tmpDir.appendingPathComponent(first).path, encoding: .utf8)
            #expect(smt.contains("(set-logic QF_BV)") && smt.contains("(check-sat)"))
        }
        let json = try report.encodeJSON()
        #expect(json.contains("\"manifestHash\""))
    }

    @Test("ConstantTimeIRAuditor passes SHA-256 on macOS & Linux and rejects variable-latency division in CT code")
    func auditsConstantTimeIR() throws {
        let shaPath = TestSupport.repoRoot.appendingPathComponent("std/crypto/sha256.al").path
        let shaParsed = try Parser.parse(try String(contentsOfFile: shaPath, encoding: .utf8))
        let shaChecked = Checker.check(shaParsed)
        #expect(ConstantTimeIRAuditor.audit(checked: shaChecked, platform: .darwinArm64).isEmpty)
        #expect(ConstantTimeIRAuditor.audit(checked: shaChecked, platform: .linuxX86_64).isEmpty)

        let badCTSrc = """
            mod test.bad_ct
            pub fun leaky_div(_ a: u64, _ b: u64) -> u64
            spec {
                effects constant_time
                requires b != 0
            } {
                a / b
            }
            """
        let badChecked = Checker.check(try Parser.parse(badCTSrc))
        let violations = ConstantTimeIRAuditor.audit(checked: badChecked, platform: .darwinArm64)
        #expect(violations.contains { $0.functionName == "leaky_div" && $0.reason.contains("udiv") })
    }

    @Test("CoverageAnalyzer RTM & MC/DC tracks @req annotations across finance, units, crypto & DST modules")
    func generatesRTMAndMCDC() {
        let paths = [
            TestSupport.repoRoot.appendingPathComponent("std/math/decimal.al").path,
            TestSupport.repoRoot.appendingPathComponent("std/core/units.al").path,
            TestSupport.repoRoot.appendingPathComponent("std/crypto/sha256.al").path,
            TestSupport.repoRoot.appendingPathComponent("std/crypto/hmac.al").path,
            TestSupport.repoRoot.appendingPathComponent("std/testing/simulator.al").path
        ]
        let rtm = CoverageAnalyzer.analyzeRTMAndMCDC(paths: paths, baseDir: TestSupport.repoRoot.path)
        #expect(rtm.totalDecisions >= 10)
        #expect(rtm.totalAtomicConditions >= rtm.totalDecisions)
        #expect(rtm.requirements.contains { $0.requirementID == "FIN-001" && $0.formallyProven && $0.tested })
        #expect(rtm.requirements.contains { $0.requirementID == "AVIONICS-001" && $0.formallyProven && $0.tested })
        #expect(rtm.requirements.contains { $0.requirementID == "FIPS-180-4" && $0.tested })
        #expect(rtm.requirements.contains { $0.requirementID == "FIPS-198-1" && $0.tested })
        #expect(rtm.requirements.contains { $0.requirementID == "DST-001" && $0.formallyProven && $0.tested })
    }

    @Test("SbomGenerator emits valid CycloneDX 1.5 JSON for examples/log-indexer workspace")
    func generatesCycloneDXSBOM() throws {
        let pkgDir = TestSupport.repoRoot.appendingPathComponent("examples/log-indexer").path
        let json = try SbomGenerator.generateJSON(packageDir: pkgDir)
        #expect(json.contains("\"bomFormat\" : \"CycloneDX\""))
        #expect(json.contains("\"specVersion\" : \"1.5\""))
        #expect(json.contains("pkg:al/"))
        #expect(json.contains("al:capabilities"))
    }

    @Test(
        "Runtime @llvm.trap guards emit for unproven indexing/div, elide when proven, and exclusivity rejects mut aliasing"
    )
    func enforcesTrapsExclusivityActorReentrancyAndCTSelect() throws {
        let safeSrc = """
            mod test.traps_safe
            pub fun unchecked_get(_ xs: Span<u8>, _ idx: usize) -> u8 { xs[idx] }
            pub fun unchecked_div(_ a: u64, _ b: u64) -> u64 { a / b }
            """
        let safeIR = LLVMEmitter.emit(Checker.check(try Parser.parse(safeSrc)))
        #expect(safeIR.contains("declare void @llvm.trap()"))
        #expect(safeIR.contains("call void @llvm.trap()"))

        let provenSrc = """
            proven mod test.traps_proven
            pub fun proven_get(_ xs: Span<u8>, _ idx: usize) -> u8
            spec { requires idx < xs.count } { xs[idx] }
            """
        let provenIR = LLVMEmitter.emit(Checker.check(try Parser.parse(provenSrc)))
        #expect(!provenIR.contains("call void @llvm.trap()"))

        let aliasSrc = """
            mod test.exclusivity
            pub fun copy_into(_ src: Span<u8>, dst: inout Span<u8>) {}
            pub fun bad(_ n: usize) {
                var buf: Span<u8> = Span<u8>(stack: 16)
                copy_into(buf, &buf)
            }
            """
        let aliasChecked = Checker.check(try Parser.parse(aliasSrc))
        #expect(aliasChecked.diagnostics.contains { $0.message.contains("exclusivity violation") })

        let ctSelSrc = """
            mod test.ct_select
            pub fun pick(_ flag: bool, _ a: u64, _ b: u64) -> u64
            spec { effects constant_time } {
                ConstantTime.select(flag, a, b)
            }
            test "ConstantTime.select_u64 picks without branching" {
                pick(true, 42, 99) == 42 && pick(false, 42, 99) == 99
            }
            """
        let ctSelChecked = Checker.check(try Parser.parse(ctSelSrc))
        #expect(ctSelChecked.isValid)
        #expect(LLVMEmitter.emit(ctSelChecked, platform: .darwinArm64).contains("csel"))
        #expect(LLVMEmitter.emit(ctSelChecked, platform: .linuxX86_64).contains("cmovne"))
        let ctSelOutcomes = try AlTestRunner.runTests(ctSelChecked)
        #expect(ctSelOutcomes.count == 1 && ctSelOutcomes[0].passed)

        let reentrantActorSrc = """
            mod test.actor_reentrant
            isolated(main)
            pub fun inner(_ x: u64) -> u64 { x +% 1 }
            isolated(main)
            pub fun outer(_ x: u64) -> u64 { inner(x) +% 10 }
            isolated(main)
            test "same-executor reentrant actor call does not deadlock" {
                outer(5) == 16
            }
            """
        let actorChecked = Checker.check(try Parser.parse(reentrantActorSrc))
        #expect(actorChecked.isValid, "diags: \(actorChecked.diagnostics)")
        let actorOutcomes = try AlTestRunner.runTests(actorChecked)
        #expect(actorOutcomes.count == 1 && actorOutcomes[0].passed)
    }

    @Test("Sound loop havoc rejects false post-loop ensures, sealed quarantines RawBuf, and ARM64 Lane 1 emits MSR DIT")
    func enforcesLoopHavocSealedUnsafeAndArm64DIT() throws {
        // 1. Sound Boogie/Dafny loop havoc: modifying `x` inside a loop MUST invalidate pre-loop `x == 0`!
        let unsoundLoopSrc = """
            proven mod test.loop_havoc
            pub fun mutated_in_loop(_ n: usize) -> u32
            spec {
                ensures result == 0
            } {
                var x: u32 = 0
                for _i in 0..n { x = x +% 1 }
                x
            }
            """
        let loopReport = Verifier.verify(Checker.check(try Parser.parse(unsoundLoopSrc)))
        #expect(!loopReport.allProven, "loop havoc must reject false `ensures result == 0` after loop mutation!")

        // 2. Sealed module unconditionally forbids RawBuf/ObjC raw memory primitives
        let unguardedSealed = """
            sealed mod test.sealed_raw
            pub fun bad_raw(_ n: u64) -> u64 spec { ensures result == result } { UnsafeRawBuffer.alloc(bytes: n) }
            pub fun ok_pure(_ n: u64) -> u64 spec { ensures result == n } { n }
            """
        let sealedChecked = Checker.check(try Parser.parse(unguardedSealed))
        #expect(
            sealedChecked.diagnostics.contains {
                $0.functionName == "bad_raw" && $0.message.contains("forbids raw unsafe primitive")
            }
        )
        #expect(!sealedChecked.diagnostics.contains { $0.functionName == "ok_pure" })

        // 3. LLVM backend emits hardware timing-safe prologue/epilogue + csdb + speculative_load_hardening
        let ctArmSrc = """
            mod test.arm64_dit
            pub fun ct_mask(_ a: secret u64, _ b: secret u64) -> secret u64
            spec { effects constant_time } { a ^ b }
            """
        let ctChecked = Checker.check(try Parser.parse(ctArmSrc))
        let ctIR = LLVMEmitter.emit(ctChecked, platform: .darwinArm64)
        #expect(
            ctIR.contains("speculative_load_hardening") && ctIR.contains("@timingsafe_enable_if_supported")
                && ctIR.contains("\"csdb\"")
        )
        #expect(ConstantTimeIRAuditor.audit(checked: ctChecked, platform: .darwinArm64).isEmpty)
    }

    @Test("QF_ABV proves Span read-after-write & 64-bit usize catches 32-bit truncation")
    func verifiesQFABVAnd64BitUsize() throws {
        // 1. QF_ABV read-after-write: writing `val` to `buf[idx]` and reading `buf[idx]` proves `result == val`!
        let arrayProofSrc = """
            proven mod test.qfabv
            pub fun write_then_read(buf: inout Span<u32>, idx: usize, val: u32) -> u32
            spec {
                requires idx < buf.count
                ensures result == val
            } {
                buf[idx] = val
                buf[idx]
            }

            pub fun write_disjoint_preserves(buf: inout Span<u32>, val: u32) -> u32
            spec {
                requires buf.count >= 2
                ensures result == val
            } {
                buf[0] = val
                buf[1] = val ^ 0xFF
                buf[0]
            }
            """
        let arrChecked = Checker.check(try Parser.parse(arrayProofSrc))
        #expect(arrChecked.isValid, "diags: \(arrChecked.diagnostics)")
        let arrReport = Verifier.verify(arrChecked)
        #expect(arrReport.allProven, "QF_ABV read-after-write must prove: \(arrReport.receipts)")
        let arrExported = Verifier.exportSMTObligations(arrChecked)
        #expect(arrExported.contains { $0.smtLib2.contains("(set-logic QF_ABV)") && $0.smtLib2.contains("(store ") })

        // 2. QF_ABV rejects false postcondition after store
        let badArraySrc = """
            proven mod test.qfabv_bad
            pub fun bad_read(buf: inout Span<u32>, idx: usize, val: u32) -> u32
            spec {
                requires idx < buf.count
                ensures result == (val ^ 1)
            } {
                buf[idx] = val
                buf[idx]
            }
            """
        let badArrReport = Verifier.verify(Checker.check(try Parser.parse(badArraySrc)))
        #expect(!badArrReport.allProven, "QF_ABV must reject false content postcondition!")

        // 3. 64-bit usize catches 32-bit truncation bug!
        let trunc64Src = """
            proven mod test.usize64_trunc
            pub fun trunc_bug(_ x: usize) -> u64
            spec {
                ensures result == (x as u64)
            } {
                (x as u64) & 0xFFFFFFFF
            }
            """
        let truncReport = Verifier.verify(Checker.check(try Parser.parse(trunc64Src)))
        #expect(!truncReport.allProven, "64-bit usize must catch 32-bit masking truncation!")
    }
}
