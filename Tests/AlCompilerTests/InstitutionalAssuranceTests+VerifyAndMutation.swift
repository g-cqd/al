import AlCheck
import AlEmitLLVM
import AlLink
import AlPackage
import AlParse
import AlVerify
import Foundation
import Testing

extension InstitutionalAssuranceTests {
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
            spec { effects constant_time
                ensures result == (a ^ b) } { a ^ b }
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
            pub fun bad(m: inout Mutex<u64>) -> u64 {
                m.withLock { v in v }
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

                pub fun add_raw(_ delta: u32) -> Meter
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

            suite "Computed properties, chained modifiers & trailing blocks" {
                test "get, set, compound +=, chained struct calls & trailing block closure execute cleanly" {
                    let base: u32 = use_valid()
                    let chained: u32 = Meter(raw: 10).add_raw(5).add_raw(7).doubled
                    base == 110 && chained == 44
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
