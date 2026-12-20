internal import AlHarness
internal import Foundation
internal import Testing

@Suite("AlHarness SOTA v2 planted-fault verification suite")
struct AlHarnessSotaTests {
    @Test("Axis A Trojan Source BiDi override character fails closed")
    func axisACatchesTrojanSourceBidi() throws {
        try HarnessAtomicIO.withIsolatedTempDir(prefix: "al-bidi") { dir in
            let trojan = "\(dir)/trojan.al"
            try HarnessAtomicIO.writeAtomically(
                "safe mod p.trojan\n// hidden \u{202E}return 0\u{202C}\npub fun f() -> u64 { 1 }\n",
                toPath: trojan
            )
            let manifest = HarnessManifest(
                name: "bidi-fault",
                targets: [HarnessTargetSpec(id: "t", paths: ["trojan.al"], axes: [.language])]
            )
            let report = HarnessRunner(providers: [LanguageIntegrityProvider()])
                .run(
                    manifest: manifest,
                    rootDir: dir,
                    profile: .fast
                )
            #expect(!report.allPassed)
            #expect(report.verdicts.flatMap(\.findings).contains { $0.ruleID == "harness.axisA.trojanSourceBidi" })
        }
    }

    @Test("Axis B MutDafny spec-clause mutation floor catches slack postcondition")
    func axisBCatchesSlackSpecViaMutDafny() throws {
        try HarnessAtomicIO.withIsolatedTempDir(prefix: "al-mutdafny") { dir in
            let slack = "\(dir)/slack.al"
            try HarnessAtomicIO.writeAtomically(
                """
                proven mod p.slack
                pub fun inc(_ x: u64) -> u64
                spec {
                    requires x < 100
                    ensures result >= x
                } {
                    x + 1
                }
                """,
                toPath: slack
            )
            let manifest = HarnessManifest(
                name: "spec-mut",
                targets: [
                    HarnessTargetSpec(
                        id: "s",
                        paths: ["slack.al"],
                        axes: [.proof],
                        thresholds: HarnessThresholds(
                            minPolicy: "proven",
                            minMutationKillPercent: 0.0,
                            minSpecMutationKillPercent: 90.0
                        )
                    )
                ]
            )
            let report = HarnessRunner(providers: [ProofQualityProvider()])
                .run(
                    manifest: manifest,
                    rootDir: dir,
                    profile: .fast
                )
            #expect(!report.allPassed)
            #expect(report.verdicts.flatMap(\.findings).contains { $0.ruleID == "harness.axisB.specMutationKillFloor" })
        }
    }

    @Test("Axis B seeded differential generator agrees across LLVM-O0, LLVM-O3, and C11")
    func axisBSeededGeneratorAgreesAcrossBackends() {
        for seed: UInt64 in [0x1111_2222, 0x3333_4444] {
            let gen = DifferentialOracleProvider.generateSeededProgram(seed: seed)
            let outcome = DifferentialOracleProvider.runSingle(
                name: gen.name,
                source: gen.source,
                entrySymbol: "oracleEntry"
            )
            #expect(outcome.agreed, "seeded program \(gen.name) disagreed: \(outcome.detail)")
        }
    }

    @Test("Axis C all 4 non-proved draft safety probes are rejected unconditionally")
    func axisCRejectsAllFourDraftSafetyProbes() throws {
        try HarnessAtomicIO.withIsolatedTempDir(prefix: "al-draft4") { dir in
            try HarnessAtomicIO.writeAtomically(
                "safe mod p.ok\npub fun id(_ x: u64) -> u64 { x }\n",
                toPath: "\(dir)/ok.al"
            )
            let manifest = HarnessManifest(
                name: "draft4",
                targets: [HarnessTargetSpec(id: "ok", paths: ["ok.al"], axes: [.safety])]
            )
            let report = HarnessRunner(providers: [MemorySafetyProvider()])
                .run(
                    manifest: manifest,
                    rootDir: dir,
                    profile: .fast
                )
            #expect(report.allPassed)
            let metric = report.verdicts.first?.metrics.first { $0.name == "draft_safety_probes_rejected" }
            #expect(metric?.value == 4.0)
        }
    }

    @Test("Axis D empirical Welch t-test detects planted early-exit timing leak vs constant-time probe")
    func axisDWelchTTestCatchesLeakyComparator() {
        let leaky = TimingLeakProbe.run(
            source: TimingLeakProbe.leakyCompareSource,
            trials: 60,
            maxAbsT: 4.5
        )
        #expect(!leaky.passed, "expected early-exit comparator to fail Welch t-test: \(leaky.detail)")
        #expect(leaky.absWelchT > 4.5, "expected |t| > 4.5 for 16KiB early-exit comparator, got \(leaky.detail)")

        let ct = TimingLeakProbe.run(
            source: TimingLeakProbe.ctCompareSource,
            trials: 60,
            maxAbsT: 20.0
        )
        #expect(
            ct.absWelchT < leaky.absWelchT,
            "CT |t| (\(ct.absWelchT)) should be far smaller than leaky |t| (\(leaky.absWelchT))"
        )
    }

    @Test("Axis E bootstrap 95% CI, Welch t-statistic, tail amplification, and throughput math")
    func axisEStatisticalMathIsAccurate() {
        let a: [Double] = [100, 101, 102, 100, 99, 101, 100, 102, 101, 100]
        let b: [Double] = [200, 202, 199, 201, 200, 198, 203, 201, 200, 199]
        let tDiff = abs(PerformanceStats.welchTStatistic(a, b))
        #expect(tDiff > 50.0)
        let tSame = abs(PerformanceStats.welchTStatistic(a, a))
        #expect(tSame < 0.001)

        let summary = PerformanceStats.summarize(samplesNs: a)
        #expect(summary.ci95LowNs <= summary.p50Ns)
        #expect(summary.p50Ns <= summary.ci95HighNs)
        #expect(summary.tailAmplification >= 1.0 && summary.tailAmplification < 1.1)

        let mbps = PerformanceStats.throughputMBPerSec(bytes: 1_048_576, latencyNs: 1_000_000.0)
        #expect(abs(mbps - 1000.0) < 0.1)
    }
}
