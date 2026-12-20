internal import AlHarness
internal import Foundation
internal import Testing

#if canImport(Darwin)
    internal import Darwin
#elseif canImport(Glibc)
    internal import Glibc
#endif

@Suite("AlHarness 6-axis planted-fault & objective verification suite")
struct AlHarnessTests {
    @Test("Manifest TOML/JSON parsing, atomic 0600 POSIX write, and JSON/SARIF/Markdown rendering")
    func manifestAtomicWriteAndRenderers() throws {
        let toml = """
            [harness]
            schema_version = 1
            name = "unit-probe"
            timeout_seconds = 30

            [targets.core]
            paths = ["ok.al"]
            axes = ["A", "B", "C", "D", "E", "F"]
            profiles = ["fast"]
            unsafe_allowlist = []

            [targets.core.thresholds]
            min_policy = "proven"
            max_unsafe_sites = 0
            """
        let manifest = try HarnessManifest.parseTOML(toml)
        #expect(manifest.name == "unit-probe")
        #expect(manifest.targets.count == 1)
        #expect(manifest.targets[0].axes.count == 6)

        try HarnessAtomicIO.withIsolatedTempDir(prefix: "al-harness-io") { dir in
            let outPath = "\(dir)/report.json"
            try HarnessAtomicIO.writeAtomically("{\"ok\":true}\n", toPath: outPath)
            var st = stat()
            #expect(lstat(outPath, &st) == 0)
            #expect((st.st_mode & 0o777) == 0o600)

            let symPath = "\(dir)/sym.json"
            try FileManager.default.createSymbolicLink(atPath: symPath, withDestinationPath: outPath)
            var refusedSymlink = false
            do {
                try HarnessAtomicIO.writeAtomically("evil", toPath: symPath)
            } catch {
                refusedSymlink = true
            }
            #expect(refusedSymlink)
        }
    }

    @Test("Axis A planted fault: semicolon or policy floor violation fails closed")
    func axisACatchesPlantedSyntaxAndPolicyFaults() throws {
        try HarnessAtomicIO.withIsolatedTempDir(prefix: "al-axisA") { dir in
            let badSemi = "\(dir)/semi.al"
            try HarnessAtomicIO.writeAtomically(
                "proven mod p.semi\npub fun f() -> u64 { let x: u64 = 1; x }\n",
                toPath: badSemi
            )
            let lowPolicy = "\(dir)/low.al"
            try HarnessAtomicIO.writeAtomically(
                "draft mod p.low\npub fun f() -> u64 { 1 }\n",
                toPath: lowPolicy
            )
            let manifest = HarnessManifest(
                name: "axisA-fault",
                targets: [
                    HarnessTargetSpec(
                        id: "semi",
                        paths: ["semi.al"],
                        axes: [.language],
                        thresholds: HarnessThresholds(minPolicy: "proven")
                    ),
                    HarnessTargetSpec(
                        id: "low",
                        paths: ["low.al"],
                        axes: [.language],
                        thresholds: HarnessThresholds(minPolicy: "proven")
                    )
                ]
            )
            let report = HarnessRunner(providers: [LanguageIntegrityProvider()])
                .run(
                    manifest: manifest,
                    rootDir: dir,
                    profile: .fast
                )
            #expect(!report.allPassed)
            let rules = Set(report.verdicts.flatMap(\.findings).map(\.ruleID))
            #expect(rules.contains("harness.axisA.parseError"))
            #expect(rules.contains("harness.axisA.policyFloor"))
        }
    }

    @Test("Axis B planted fault: broken ensures, weakened spec baseline diff, and differential oracle")
    func axisBCatchesPlantedProofFaultAndWeakenedSpec() throws {
        try HarnessAtomicIO.withIsolatedTempDir(prefix: "al-axisB") { dir in
            let goodFile = "\(dir)/good.al"
            try HarnessAtomicIO.writeAtomically(
                """
                proven mod p.good
                pub fun add1(_ x: u64) -> u64
                spec {
                    requires x < 100
                    ensures result == x + 1
                } {
                    x + 1
                }
                """,
                toPath: goodFile
            )
            let badFile = "\(dir)/bad.al"
            try HarnessAtomicIO.writeAtomically(
                """
                proven mod p.bad
                pub fun liar(_ x: u64) -> u64
                spec {
                    requires x < 100
                    ensures result == x + 1
                } {
                    x + 2
                }
                """,
                toPath: badFile
            )
            let runner = HarnessRunner(providers: [ProofQualityProvider()])

            // Good module passes & emits canonical spec hash baseline.
            let goodManifest = HarnessManifest(
                name: "axisB-good",
                targets: [
                    HarnessTargetSpec(
                        id: "core",
                        paths: ["good.al"],
                        axes: [.proof],
                        thresholds: HarnessThresholds(minPolicy: "proven", minMutationKillPercent: 50.0)
                    )
                ]
            )
            let baseReport = runner.run(manifest: goodManifest, rootDir: dir, profile: .fast)
            #expect(baseReport.allPassed)
            #expect(!(baseReport.verdicts.first?.specHashes.isEmpty ?? true))

            // Broken body fails closed with counterexample.
            let badManifest = HarnessManifest(
                name: "axisB-bad",
                targets: [HarnessTargetSpec(id: "core", paths: ["bad.al"], axes: [.proof])]
            )
            let badReport = runner.run(manifest: badManifest, rootDir: dir, profile: .fast)
            #expect(!badReport.allPassed)
            #expect(badReport.verdicts.flatMap(\.findings).contains { $0.ruleID == "harness.axisB.counterexample" })

            // Weakening ensures changes canonical SMT hash -> baseline diff catches it!
            try HarnessAtomicIO.writeAtomically(
                """
                proven mod p.good
                pub fun add1(_ x: u64) -> u64
                spec {
                    requires x < 100
                    ensures result >= x
                } {
                    x + 1
                }
                """,
                toPath: goodFile
            )
            let weakenedReport = runner.run(
                manifest: goodManifest,
                rootDir: dir,
                profile: .fast,
                baseline: baseReport
            )
            #expect(!weakenedReport.allPassed)
            #expect(weakenedReport.baselineDeltas.contains { $0.regressed && $0.key.hasPrefix("spec_hash.") })

            // Differential oracle agrees on valid arithmetic across LLVM-O0, LLVM-O3, C11.
            let diffVerdicts = DifferentialOracleProvider()
                .run(
                    target: HarnessTargetSpec(id: "diff", paths: ["good.al"], axes: [.proof]),
                    context: HarnessContext(
                        rootDir: dir,
                        profile: .fast,
                        timeoutSeconds: 30,
                        host: HarnessAtomicIO.captureHostTelemetry()
                    )
                )
            #expect(diffVerdicts.first?.status == .pass)
        }
    }

    @Test("Axis C planted fault: unapproved unsafe raw-memory site fails closed")
    func axisCCatchesUnapprovedUnsafeSite() throws {
        try HarnessAtomicIO.withIsolatedTempDir(prefix: "al-axisC") { dir in
            let unsafeFile = "\(dir)/raw.al"
            try HarnessAtomicIO.writeAtomically(
                """
                safe mod p.raw
                pub fun peek(_ addr: u64) -> u8
                spec { effects unsafe } {
                    unsafe { UnsafeRawBuffer.loadU8(addr, 0) }
                }
                """,
                toPath: unsafeFile
            )
            let manifest = HarnessManifest(
                name: "axisC-fault",
                targets: [
                    HarnessTargetSpec(
                        id: "raw",
                        paths: ["raw.al"],
                        axes: [.safety],
                        unsafeAllowlist: [],
                        thresholds: HarnessThresholds(maxUnsafeSites: 0)
                    )
                ]
            )
            let report = HarnessRunner(providers: [MemorySafetyProvider()])
                .run(
                    manifest: manifest,
                    rootDir: dir,
                    profile: .fast
                )
            #expect(!report.allPassed)
            let rules = Set(report.verdicts.flatMap(\.findings).map(\.ruleID))
            #expect(rules.contains("harness.axisC.unapprovedUnsafe"))
            #expect(rules.contains("harness.axisC.unsafeBudgetExceeded"))
        }
    }

    @Test("Axis D planted fault: tampered package manifest fails closed & hostile fuzz + CT audit run cleanly")
    func axisDCatchesPlantedSecurityFault() throws {
        try HarnessAtomicIO.withIsolatedTempDir(prefix: "al-axisD") { dir in
            let badPkg = "\(dir)/bad_pkg"
            try FileManager.default.createDirectory(atPath: badPkg, withIntermediateDirectories: true)
            try HarnessAtomicIO.writeAtomically("not valid [ toml ===\n", toPath: "\(badPkg)/al.toml")
            let manifest = HarnessManifest(
                name: "axisD-fault",
                targets: [HarnessTargetSpec(id: "pkg", paths: ["bad_pkg"], axes: [.security])]
            )
            let report = HarnessRunner(providers: [SecurityHardeningProvider()])
                .run(
                    manifest: manifest,
                    rootDir: dir,
                    profile: .fast
                )
            #expect(!report.allPassed)
            #expect(report.verdicts.flatMap(\.findings).contains { $0.ruleID == "harness.axisD.pkgError" })
            #expect(report.verdicts[0].metrics.contains { $0.name == "hostile_fuzz_cases" && $0.value >= 10 })
        }
    }

    @Test("Axis E & F planted faults: tail regression, loadavg noise gate, opt-decline ceiling, binary/RSS ceilings")
    func axesEAndFCatchPlantedPerfAndEfficiencyRegressions() throws {
        // Tail stats & regression detection.
        let base = PerformanceStats.summarize(samplesNs: [100, 102, 104, 105, 110, 115, 120, 125, 130, 140])
        #expect(base.p50Ns == 110)
        #expect(base.p99Ns == 140)
        #expect(PerformanceStats.didRegress(baselineNs: base.p99Ns, currentNs: 200, maxRegressionRatio: 0.15))
        #expect(!PerformanceStats.didRegress(baselineNs: base.p99Ns, currentNs: 145, maxRegressionRatio: 0.15))

        let busyHost = HostTelemetry(os: "macos", arch: "arm64", coreCount: 8, loadAvg1m: 12.5, timestampUTC: "now")
        #expect(!PerformanceStats.isHostQuiet(host: busyHost, maxLoadRatio: 1.0))

        // EfficiencyProvider catches impossibly tight binary-size & RSS ceilings!
        try HarnessAtomicIO.withIsolatedTempDir(prefix: "al-axisF") { dir in
            let okFile = "\(dir)/ok.al"
            try HarnessAtomicIO.writeAtomically(
                "safe mod p.ok\npub fun add(_ a: u64, _ b: u64) -> u64 { a +% b }\n",
                toPath: okFile
            )
            let manifest = HarnessManifest(
                name: "axisF-fault",
                targets: [
                    HarnessTargetSpec(
                        id: "tight",
                        paths: ["ok.al"],
                        axes: [.efficiency],
                        thresholds: HarnessThresholds(maxBinaryBytes: 1, maxRssBytes: 1)
                    )
                ]
            )
            let report = HarnessRunner(providers: [EfficiencyProvider()])
                .run(
                    manifest: manifest,
                    rootDir: dir,
                    profile: .fast
                )
            #expect(!report.allPassed)
            let rules = Set(report.verdicts.flatMap(\.findings).map(\.ruleID))
            #expect(rules.contains("harness.axisF.binaryBudgetExceeded"))
            #expect(rules.contains("harness.axisF.rssBudgetExceeded"))

            // SARIF and Markdown renderers succeed and include findings.
            let sarif = HarnessRenderer.renderSARIF(report)
            let md = HarnessRenderer.renderMarkdown(report)
            #expect(sarif.contains("harness.axisF.binaryBudgetExceeded"))
            #expect(md.contains("[FAIL]"))
        }
    }
}
