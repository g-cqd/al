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
                var b: Span<u8> = HeapBuf.alloc(n)
                defer { HeapBuf.free(b) }
                b.count
            }
            pub fun bad_direct(_ n: usize) -> usize
            spec { effects no_alloc } {
                var b: Span<u8> = HeapBuf.alloc(n)
                defer { HeapBuf.free(b) }
                b.count
            }
            pub fun bad_transitive(_ n: usize) -> usize
            spec { effects no_alloc } {
                helper_alloc(n)
            }
            pub fun good_stack(_ x: u64) -> u64
            spec { effects no_alloc } {
                var s: Span<u8> = StackBuf.alloc(16)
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

        let financePath = TestSupport.repoRoot.appendingPathComponent("stdlib/finance/decimal.al").path
        let filePath = TestSupport.repoRoot.appendingPathComponent("stdlib/io/file.al").path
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
        let shaPath = TestSupport.repoRoot.appendingPathComponent("stdlib/crypto/sha256.al").path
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
            TestSupport.repoRoot.appendingPathComponent("stdlib/finance/decimal.al").path,
            TestSupport.repoRoot.appendingPathComponent("stdlib/core/units.al").path,
            TestSupport.repoRoot.appendingPathComponent("stdlib/crypto/sha256.al").path,
            TestSupport.repoRoot.appendingPathComponent("stdlib/crypto/hmac.al").path,
            TestSupport.repoRoot.appendingPathComponent("stdlib/testing/simulator.al").path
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
            pub fun copy_into(_ src: Span<u8>, mut dst: Span<u8>) {}
            pub fun bad(_ n: usize) {
                var buf: Span<u8> = StackBuf.alloc(16)
                copy_into(buf, mut buf)
            }
            """
        let aliasChecked = Checker.check(try Parser.parse(aliasSrc))
        #expect(aliasChecked.diagnostics.contains { $0.message.contains("exclusivity violation") })

        let ctSelSrc = """
            mod test.ct_select
            pub fun pick(_ flag: bool, _ a: u64, _ b: u64) -> u64
            spec { effects constant_time } {
                ConstantTime.select_u64(flag, a, b)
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
            pub fun bad_raw(_ n: u64) -> u64 spec { ensures result == result } { RawBuf.alloc(bytes: n) }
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
        let ctIR = LLVMEmitter.emit(ctChecked)
        #expect(
            ctIR.contains("speculative_load_hardening") && ctIR.contains("@timingsafe_enable_if_supported")
                && ctIR.contains("\"csdb\"")
        )
        #expect(ConstantTimeIRAuditor.audit(checked: ctChecked).isEmpty)
    }

    @Test("QF_ABV proves Span read-after-write & 64-bit usize catches 32-bit truncation")
    func verifiesQFABVAnd64BitUsize() throws {
        // 1. QF_ABV read-after-write: writing `val` to `buf[idx]` and reading `buf[idx]` proves `result == val`!
        let arrayProofSrc = """
            proven mod test.qfabv
            pub fun write_then_read(mut buf: Span<u32>, idx: usize, val: u32) -> u32
            spec {
                requires idx < buf.count
                ensures result == val
            } {
                buf[idx] = val
                buf[idx]
            }

            pub fun write_disjoint_preserves(mut buf: Span<u32>, val: u32) -> u32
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
            pub fun bad_read(mut buf: Span<u32>, idx: usize, val: u32) -> u32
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

    @Test("Void callee requires is enforced at call sites & O(1) interval∩tnum tnum_step detects empty intersections")
    func enforcesVoidCalleeRequiresAndTnumStep() throws {
        // 1. Soundness regression: calling a void callee without satisfying its `requires` MUST fail!
        let badVoidCallSrc = """
            proven mod test.void_req_bad
            fun need(_ x: u32)
            spec {
                requires x > 0
            } {
                let _y: u32 = 10 / x
            }
            pub fun bad_caller(_ x: u32) -> u32
            spec { ensures result == x } {
                need(x)
                x
            }
            """
        let badReport = Verifier.verify(Checker.check(try Parser.parse(badVoidCallSrc)))
        #expect(!badReport.allProven, "Void callee `requires x > 0` MUST be rejected when caller does not prove x > 0!")

        let goodVoidCallSrc = """
            proven mod test.void_req_good
            fun need(_ x: u32)
            spec {
                requires x > 0
            } {
                let _y: u32 = 10 / x
            }
            pub fun good_caller(_ x: u32) -> u32
            spec {
                requires x > 0
                ensures result == x
            } {
                need(x)
                x
            }
            """
        let goodReport = Verifier.verify(Checker.check(try Parser.parse(goodVoidCallSrc)))
        #expect(goodReport.allProven, "Satisfied void callee `requires` should verify cleanly: \(goodReport.receipts)")

        // 2. O(1) tnum_step exact interval ∩ bitmask emptiness check (Nov 2026 arXiv:2611.23584)
        // Even numbers only (bit 0 fixed to 0: value=0, mask=~1):
        let evenIn5to5 = AbstractBV(width: 8, lo: 5, hi: 5, value: 0, mask: 0xFE)
        #expect(evenIn5to5.isEmpty, "No even integer lies in [5, 5]")
        #expect(evenIn5to5.tnumStep(atLeast: 5) == 6)

        // Numbers with bit 2 set (value=4, mask=0xFB) in [1, 3] is empty; first >= 1 is 4!
        let bit2Set = AbstractBV(width: 8, lo: 1, hi: 3, value: 4, mask: 0xFB)
        #expect(bit2Set.isEmpty)
        #expect(bit2Set.tnumStep(atLeast: 1) == 4)
        #expect(!AbstractBV(width: 8, lo: 1, hi: 4, value: 4, mask: 0xFB).isEmpty)
    }

    @Test("iOS Simulator DIT lowering, valid LLVM DWARF --debug calls, and undeclared generic type rejection")
    func verifiesIosSimDitDebugInfoAndUndeclaredGenericType() throws {
        // 1. T5: iOS Simulator uses direct ARM64 PSTATE.DIT inline asm (no missing timingsafe_enable_if_supported)
        let ctSrc = """
            proven mod test.ios_sim_ct
            pub fun ct_xor(_ a: secret u64, _ b: secret u64) -> secret u64
            spec { effects constant_time; ensures result == (a ^ b) } { a ^ b }
            """
        let ctChecked = Checker.check(try Parser.parse(ctSrc))
        let simIR = LLVMEmitter.emit(ctChecked, platform: .iosArm64Simulator)
        #expect(simIR.contains("target triple = \"arm64-apple-ios18.0-simulator\""))
        #expect(simIR.contains("mrs $0, dit") && simIR.contains("msr dit, #1") && simIR.contains("msr dit, $0"))
        #expect(!simIR.contains("timingsafe_enable_if_supported"))

        let iosIR = LLVMEmitter.emit(ctChecked, platform: .iosArm64)
        #expect(iosIR.contains("target triple = \"arm64-apple-ios18.0\""))
        #expect(iosIR.contains("timingsafe_enable_if_supported"))

        // 2. T4: --debug emits !DILocation on call sites so LLVM verifier & clang produce real __DWARF sections!
        let callSrc = """
            mod test.dbg_calls
            fun helper(_ x: u32) -> u32 { x +% 1 }
            pub fun entry(_ x: u32) -> u32 { helper(x) }
            """
        let dbgIR = LLVMEmitter.emit(Checker.check(try Parser.parse(callSrc)), debugSourcePath: "/tmp/dbg_calls.al")
        #expect(dbgIR.contains("!DILocation("))
        #expect(dbgIR.contains("call i32 @helper(i32 %x), !dbg !"))

        // 3. T10: Calling a method on an undeclared generic type (`Mutex<u64>`) is rejected at `al check`!
        let undeclSrc = """
            safe mod test.undeclared_generic
            pub fun bad(mut m: Mutex<u64>) -> u64 {
                m.with_lock { v in v }
            }
            """
        let undeclChecked = Checker.check(try Parser.parse(undeclSrc))
        #expect(!undeclChecked.isValid)
        #expect(undeclChecked.diagnostics.contains { $0.message.contains("undeclared generic type 'Mutex__u64'") })
    }

    @Test("MutationAuditor kills strong specs (100%) and exposes weak vacuous specs as survivors")
    func verifiesFormalProofMutationAuditor() throws {
        let strongSrc = """
            proven mod test.mut_strong
            pub fun add_exact(_ a: u32, _ b: u32) -> u32
            spec {
                requires a <= 1000 && b <= 1000
                ensures  result == a + b
            } {
                a + b
            }
            """
        let strongRep = MutationAuditor.audit(module: try Parser.parse(strongSrc))
        #expect(strongRep.totalMutants == 1 && strongRep.killedMutants == 1 && strongRep.survivors.isEmpty)

        let weakSrc = """
            proven mod test.mut_weak
            pub fun weak_spec(_ a: u32, _ b: u32) -> u32
            spec {
                requires a <= 1000 && b <= 1000
                ensures  result >= 0
            } {
                a +% b
            }
            """
        let weakRep = MutationAuditor.audit(module: try Parser.parse(weakSrc))
        #expect(weakRep.totalMutants >= 1 && !weakRep.survivors.isEmpty)

        // K1 soundness regression: unverified `draft` specs MUST NEVER emit LLVM `range(...)` UB hints!
        let draftSpecSrc = """
            draft mod test.draft_no_range
            pub fun lie(_ x: u8) -> u8
            spec { ensures result <= 3 } { x }
            """
        let draftIR = LLVMEmitter.emit(Checker.check(try Parser.parse(draftSpecSrc)))
        #expect(!draftIR.contains("range(i8"), "Unverified draft specs must NOT emit LLVM range() hints!")

        let provenSpecSrc = """
            proven mod test.proven_range
            pub fun truth(_ x: u8) -> u8
            spec { ensures result <= 3 } { x & 3 }
            """
        let provenIR = LLVMEmitter.emit(Checker.check(try Parser.parse(provenSpecSrc)))
        #expect(provenIR.contains("range(i8 0, 4)"), "Verified proven spec should still emit LLVM range(i8 0, 4)")
    }

    @Test(
        "Computed properties (get/set + FormalSAT + immutability + SCC acyclicity), chained modifiers & trailing blocks"
    )
    func verifiesComputedPropertiesChainedModifiersAndTrailingBlocks() throws {
        // 1. Read-only & read-write computed properties + FormalSAT verification + native execution
        let propSrc = """
            proven mod test.computed_props
            pub struct Meter {
                pub var raw: u32

                pub var doubled: u32
                spec {
                    requires self.raw <= 500
                    ensures  result == self.raw * 2
                } {
                    self.raw * 2
                }

                pub var percent: u32 {
                    get
                    spec {
                        requires self.raw <= 100
                        ensures  result == self.raw
                    } {
                        self.raw
                    }
                    set(v)
                    spec {
                        requires v <= 100
                    } {
                        self.raw = v
                    }
                }

                pub fun add_raw(self, _ delta: u32) -> Meter
                spec {
                    requires self.raw <= 100 && delta <= 100
                    ensures  result.raw == self.raw + delta
                } {
                    Meter(raw: self.raw + delta)
                }
            }

            pub fun use_valid() -> u32
            spec { ensures result == 110 } {
                var m: Meter = Meter(raw: 10)
                m.percent = 40
                m.percent += 15
                m.doubled
            }

            pub fun with_block(_ f: () -> u32) -> u32
            spec { ensures result == result } {
                f()
            }

            suite "Computed properties, chained modifiers & trailing blocks" {
                test "get, set, compound +=, chained struct calls & trailing block closure execute cleanly" {
                    let base: u32 = use_valid()
                    let chained: u32 = Meter(raw: 10).add_raw(5).add_raw(7).doubled
                    let scoped: u32 = with_block {
                        40 + 2
                    }
                    base == 110 && chained == 44 && scoped == 42
                }
            }
            """
        let parsed = try Parser.parse(propSrc)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "diags: \(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.allProven, "receipts: \(report.receipts)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes.allSatisfy(\.passed))

        // 2. FormalSAT MUST reject violating setter `requires v <= 100`
        let badSetterSrc = """
            proven mod test.computed_bad_set
            pub struct Pct {
                pub var raw: u32
                pub var percent: u32 {
                    get { self.raw }
                    set(v)
                    spec { requires v <= 100 } {
                        self.raw = v
                    }
                }
            }
            pub fun overflow_set() -> u32
            spec { ensures result == 1 } {
                var p: Pct = Pct(raw: 0)
                p.percent = 150
                1
            }
            """
        let badSetReport = Verifier.verify(Checker.check(try Parser.parse(badSetterSrc)))
        #expect(!badSetReport.allProven, "Setter precondition v <= 100 MUST reject p.percent = 150!")

        // 3. AlCheck MUST reject writing read-only computed property, mutating on `let`, and cyclic getters!
        let roWriteSrc = """
            safe mod test.computed_ro
            pub struct Box {
                pub let x: u32
                pub var y: u32 { self.x }
            }
            pub fun bad() -> u32 {
                var b: Box = Box(x: 1)
                b.y = 2
                b.y
            }
            """
        let roChecked = Checker.check(try Parser.parse(roWriteSrc))
        #expect(
            !roChecked.isValid && roChecked.diagnostics.contains { $0.message.contains("read-only computed property") }
        )

        let letMutSrc = """
            safe mod test.computed_let
            pub struct Box {
                pub var x: u32
                pub var y: u32 {
                    get { self.x }
                    set(v) { self.x = v }
                }
            }
            pub fun bad() -> u32 {
                let b: Box = Box(x: 1)
                b.y = 2
                b.y
            }
            """
        let letChecked = Checker.check(try Parser.parse(letMutSrc))
        #expect(!letChecked.isValid && letChecked.diagnostics.contains { $0.message.contains("immutable 'let'") })

        let cycSrc = """
            safe mod test.computed_cyc
            pub struct Loop {
                pub var a: u32 { self.b }
                pub var b: u32 { self.a }
            }
            """
        let cycChecked = Checker.check(try Parser.parse(cycSrc))
        #expect(!cycChecked.isValid && cycChecked.diagnostics.contains { $0.message.contains("no_recursion") })
    }
}
