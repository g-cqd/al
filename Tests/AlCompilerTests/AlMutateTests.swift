import AlCheck
import AlEmitLLVM
import AlMutate
import AlParse
import Foundation
import Testing

@Suite("AlMutate Litmus-Grade Dual-Oracle Mutation Testing & LLVM Mutant Schemata")
struct AlMutateTests {
    @Test("Operator tiers, domain filtering, static subsumption & duplicate expression AST paths")
    func tiersDomainsSubsumptionAndUniquePaths() throws {
        let src = """
            mod demo.plan

            pub fun dup_and_subsumed(_ a: u32, _ b: u32, _ flag: bool) -> u32 {
                let x: u32 = a +% b
                let y: u32 = a +% b
                let c: bool = !(a < b) && (flag == true)
                if c { x } else { y }
            }
            """
        let mod = try Parser.parse(src)

        let stablePlan = AlMutationPlanner.plan(
            resolvedModule: mod,
            filePath: "demo.al",
            options: AlPlanOptions(tier: .stable, subsumption: .minimal)
        )
        let standardPlan = AlMutationPlanner.plan(
            resolvedModule: mod,
            filePath: "demo.al",
            options: AlPlanOptions(tier: .standard, subsumption: .minimal)
        )
        let expNoSub = AlMutationPlanner.plan(
            resolvedModule: mod,
            filePath: "demo.al",
            options: AlPlanOptions(tier: .experimental, subsumption: .none)
        )
        let expMinimal = AlMutationPlanner.plan(
            resolvedModule: mod,
            filePath: "demo.al",
            options: AlPlanOptions(tier: .experimental, subsumption: .minimal)
        )

        #expect(stablePlan.sites.count < standardPlan.sites.count)
        #expect(standardPlan.sites.count < expMinimal.sites.count)
        // Minimal subsumption prunes `!(a < b)`, `flag == true`, and `swap-ternary` vs `negate-condition`
        #expect(expMinimal.subsumedCount >= 3)
        #expect(expMinimal.sites.count < expNoSub.sites.count)

        // Two identical `a +% b` subexpressions get distinct IDs & distinct AST paths!
        let arithSites = standardPlan.sites.filter { $0.rule == .replaceArithmetic }
        #expect(arithSites.count == 2)
        #expect(arithSites[0].id != arithSites[1].id)
        #expect(arithSites[0].astPath != arithSites[1].astPath)

        // Domain filter isolates memory domain (`replace-wrapping-arithmetic`)
        let memOnly = AlMutationPlanner.plan(
            resolvedModule: mod,
            filePath: "demo.al",
            options: AlPlanOptions(tier: .experimental, domains: [.memory])
        )
        #expect(!memOnly.sites.isEmpty)
        #expect(memOnly.sites.allSatisfy { $0.domain == .memory })
    }

    @Test("AlEquivalenceProver proves algebraic equivalence via FormalSAT & rejects unmodeled floats soundly")
    func equivalenceProverSoundnessAndGate() throws {
        let eqSrc = """
            safe mod demo.equiv

            pub fun add_zero(_ x: u32) -> u32
            spec {
                requires x <= 1000
                ensures  result == x
            } {
                x + 0
            }

            pub fun float_math(_ x: f32) -> f32 {
                x + 1.0
            }
            """
        let mod = try Parser.parse(eqSrc)
        let checked = Checker.check(mod)
        #expect(checked.isValid)

        // `x + 0` mutated to `x - 0` is mathematically equivalent ∀ x <= 1000!
        let plan = AlMutationPlanner.plan(
            resolvedModule: mod,
            filePath: "eq.al",
            options: AlPlanOptions(tier: .standard, allowedRules: [.replaceArithmetic])
        )
        let addZeroSite = try #require(plan.sites.first { $0.functionName == "add_zero" })
        let eqRes = AlEquivalenceProver.checkEquivalence(site: addZeroSite, in: mod, checked: checked)
        if case .provenEquivalent(let smtHash) = eqRes {
            #expect(!smtHash.isEmpty)
        } else {
            Issue.record("Expected x + 0 vs x - 0 to be provenEquivalent, got \(eqRes)")
        }

        // Soundness gate: float function MUST return .unknown (NEVER false provenEquivalent via bvConst(0)!)
        let floatSite = try #require(plan.sites.first { $0.functionName == "float_math" })
        let floatRes = AlEquivalenceProver.checkEquivalence(site: floatSite, in: mod, checked: checked)
        #expect(floatRes == .unknown, "Unmodeled f32 MUST NOT false-trigger provenEquivalent!")
    }

    @Test("Dual-oracle classifies killedByBoth, killedByTest (spec gap), survived, uncovered & killedByTimeout")
    func dualOracleVerdictsAndTimeoutIsolation() throws {
        let src = """
            safe mod demo.oracles

            pub fun strong_add(_ a: u32, _ b: u32) -> u32
            spec {
                requires a <= 100 && b <= 100
                ensures  result == a + b
            } {
                a + b
            }

            pub fun weak_add(_ a: u32, _ b: u32) -> u32
            spec {
                requires a <= 100 && b <= 100
                ensures  result >= 0
            } {
                a +% b
            }

            pub fun dead_code(_ x: u32) -> u32 {
                x +% 7
            }

            pub fun count_down(_ n: u32) -> u32 {
                var i: u32 = n
                for i > 0 limit 4_000_000_000 {
                    i = i -% 1
                }
                i
            }

            suite "DualOracle" {
                test "exercises strong, weak, and loop" {
                    strong_add(3, 4) == 7 && weak_add(3, 4) == 7 && count_down(5) == 0
                }
            }
            """
        let mod = try Parser.parse(src)
        let report = AlMutationEngine.runOnModule(
            mod,
            filePath: "demo_oracles.al",
            config: AlMutationRunConfig(
                oracle: .both,
                planOptions: AlPlanOptions(tier: .standard, subsumption: .minimal),
                proveEquivalence: true,
                timeoutMs: 600
            )
        )

        // 1. strong_add (`+ -> -`): killed by BOTH FormalSAT AND runtime test!
        let strongOut = try #require(report.outcomes.first { $0.functionName == "strong_add" })
        #expect(strongOut.verdict == .killedByBoth)

        // 2. weak_add (`+% -> -%`): survived weak FormalSAT spec, caught by runtime test -> specWeakness!
        let weakOut = try #require(report.outcomes.first { $0.functionName == "weak_add" })
        #expect(weakOut.verdict == .killedByTest && weakOut.specWeakness)

        // 3. dead_code: never reached in sequential baseline coverage -> uncovered in 0 extra runs!
        let deadOut = try #require(report.outcomes.first { $0.functionName == "dead_code" })
        #expect(deadOut.verdict == .uncovered)

        // 4. count_down (`i > 0` -> `i >= 0`): `limit` stops a runaway loop at run time, so the limit is set far
        //    beyond what the 600 ms budget allows and the mutant is killed by the SIGKILL timeout.
        let loopOut = try #require(
            report.outcomes.first { $0.functionName == "count_down" && $0.rule == .replaceRelational }
        )
        #expect(loopOut.verdict == .killedByTimeout)

        // Peak temp disk stays tiny (< 20 MB; typically < 200 KB)
        #expect(report.peakTempDiskBytes > 0 && report.peakTempDiskBytes < 20 * 1024 * 1024)
    }

    @Test(
        "Batched LLVM schema emits volatile mutant selector, disables range() UB hints & packs 20+ mutants in 1 build"
    )
    func batchedLLVMSchemaParityAndSafety() throws {
        var fns = ""
        var checks: [String] = []
        for i in 1 ... 12 {
            fns += """
                pub fun f\(i)(_ x: u32) -> u32
                spec {
                    requires x <= 100
                    ensures  result <= 200
                } {
                    let a: u32 = x + \(i)
                    a + \(i)
                }

                """
            checks.append("f\(i)(10) == \(10 + 2 * i)")
        }
        let src = """
            proven mod demo.batch24
            \(fns)
            suite "Batch" {
                test "all 12 functions" {
                    \(checks.joined(separator: " && "))
                }
            }
            """
        let mod = try Parser.parse(src)
        let checked = Checker.check(mod)
        #expect(checked.isValid)

        let plan = AlMutationPlanner.plan(
            resolvedModule: mod,
            filePath: "batch.al",
            options: AlPlanOptions(tier: .standard, allowedRules: [.replaceArithmetic])
        )
        #expect(plan.sites.count == 24)

        // Verify schema IR invariants (volatile load + external globals + no `range(` UB hints on mutated bodies)
        let variants = plan.sites.map {
            MutationSchemaVariant(
                siteIndex: $0.siteIndex,
                qualifiedFunctionName: $0.functionName,
                mutatedFunction: $0.mutatedFunction
            )
        }
        let ir = LLVMEmitter.emitMutationSchema(checked, variants: variants, totalSites: plan.sites.count)
        #expect(ir.contains("@__al_active_mutant_id = external global i32"))
        #expect(ir.contains("load volatile i32, ptr @__al_active_mutant_id"))
        #expect(!ir.contains("range(i32"))

        // Run all 24 mutants in 1 single LLVM schema compilation
        let batchRes = AlSchemaRunner.runBatch(checked: checked, sites: plan.sites, timeoutMs: 2_000)
        #expect(batchRes.baselinePassed)
        #expect(batchRes.peakDiskBytes < 20 * 1024 * 1024)
        for site in plan.sites {
            let v = batchRes.verdicts[site.siteIndex]
            #expect(v != nil && v != .passed && v != .uncovered, "Mutant \(site.functionName) must fail batch test")
        }
    }

    @Test(
        "Result store achieves 100% cache hit, acceptance file handles stale entries, quality gate enforces comparability & all 6 reporters render"
    )
    func storeAcceptancesQualityGateAndReporters() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("al-mut-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let srcPath = tmp.appendingPathComponent("sample.al").path
        let storePath = tmp.appendingPathComponent("cache").path
        let accPath = tmp.appendingPathComponent(".al-mutate-accepted.json").path

        let src = """
            mod demo.store
            pub fun add1(_ x: u32) -> u32 { x +% 1 }
            suite "S" {
                test "t" { add1(1) == 2 }
            }
            """
        try src.write(toFile: srcPath, atomically: true, encoding: .utf8)

        let cfg = AlMutationRunConfig(
            oracle: .both,
            planOptions: AlPlanOptions(tier: .standard),
            proveEquivalence: true,
            storePath: storePath
        )
        let run1 = AlMutationEngine.run(filePaths: [srcPath], config: cfg)
        #expect(run1.cacheHits == 0 && run1.killedMutants == 1)

        // Immediate re-run hits cache 100% with 0 disk build
        let run2 = AlMutationEngine.run(filePaths: [srcPath], config: cfg)
        #expect(run2.cacheHits == run1.totalMutants && run2.peakTempDiskBytes == 0)

        // Acceptance file suppresses matching mutant and detects stale entry when removed
        let firstOutcome = try #require(run1.outcomes.first)
        var accFile = AlAcceptedMutantsFile()
        accFile.addOrUpdate(
            AlAcceptedMutantEntry(
                id: firstOutcome.id,
                anchor: AlMutationAnchor(
                    filePath: srcPath,
                    functionName: firstOutcome.functionName,
                    rule: firstOutcome.rule,
                    line: firstOutcome.line,
                    original: firstOutcome.original,
                    replacement: firstOutcome.replacement
                ),
                reason: "intentional test acceptance"
            )
        )
        accFile.addOrUpdate(
            AlAcceptedMutantEntry(
                id: "deadbeef00000000",
                anchor: AlMutationAnchor(
                    filePath: srcPath,
                    functionName: "gone_fn",
                    rule: .replaceArithmetic,
                    line: 99,
                    original: "+",
                    replacement: "-"
                ),
                reason: "stale entry"
            )
        )
        try accFile.save(to: accPath)
        let runAcc = AlMutationEngine.run(
            filePaths: [srcPath],
            config: AlMutationRunConfig(
                oracle: .both,
                planOptions: AlPlanOptions(tier: .standard),
                acceptedPath: accPath
            )
        )
        #expect(runAcc.acceptedMutants == 1)
        #expect(runAcc.staleAcceptances == ["deadbeef00000000"])

        // Git unified diff hunk parser
        let diff = "@@ -10,0 +11,3 @@\n+a\n+b\n+c\n@@ -40 +43 @@\n"
        #expect(AlGitDiffScope.parseUnifiedDiffAddedLines(diff) == [11, 12, 13, 43])

        // Quality gate: enforces minimumScore & rejects incomparable baselines
        let gatePass = AlMutationQualityGate(minimumScore: 95).evaluate(current: run1)
        #expect(gatePass.passed)

        let incompatibleBase = AlMutationRunReport(
            schemaVersion: run1.schemaVersion,
            oracle: .proof,
            tier: run1.tier,
            domains: run1.domains,
            subsumption: run1.subsumption,
            files: run1.files,
            outcomes: run1.outcomes,
            subsumedCount: 0,
            staleAcceptances: [],
            cacheHits: 0,
            peakTempDiskBytes: 0,
            elapsedMillis: 0
        )
        let gateBadBase = AlMutationQualityGate(maximumScoreDrop: 1.0)
            .evaluate(
                current: run1,
                baseline: incompatibleBase
            )
        #expect(!gateBadBase.passed && gateBadBase.failures.contains { $0.contains("incomparable") })

        // All 6 reporters render valid non-empty output
        for fmt in AlMutationReportFormat.allCases {
            let rendered = AlMutationReporter.render(run1, format: fmt)
            #expect(!rendered.isEmpty)
            if fmt == .html { #expect(rendered.contains("<!doctype html>")) }
            if fmt == .sarif { #expect(rendered.contains("\"version\"")) }
        }
    }
}
