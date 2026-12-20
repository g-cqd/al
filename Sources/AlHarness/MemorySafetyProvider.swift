internal import AlCheck
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Foundation

/// Axis C — Memory Safety, Linearity & Concurrency:
/// - Runs 4 orthogonal non-proved `draft`-mode safety probes proving fast dev builds unconditionally reject:
///   (1) linear resource leak, (2) linear double-consume, (3) simultaneous `inout` aliasing, (4) non-`Sendable` actor crossing.
/// - Audits `TrustBoundaryAuditor` raw-memory/`unsafe`/native sites against explicit allowlist, counts, and density/KLOC.
/// - Executes `.al` test suites with `--check-leaks` (and `--sanitize=thread` in `full` profile).
public struct MemorySafetyProvider: CheckProvider {
    public let axis: HarnessAxis = .safety
    public let name: String = "memory_safety"

    public init() {}

    public func run(target: HarnessTargetSpec, context: HarnessContext) -> [CheckVerdict] {
        let start = ContinuousClock.now
        let files = HarnessAtomicIO.collectAlFiles(paths: target.paths, relativeTo: context.rootDir)
        var findings: [CheckFinding] = []

        let probesPassed = verifyNonProvedSafetyProbes(findings: &findings)

        let totalLines = files.reduce(into: 0) { sum, path in
            if let text = try? String(contentsOfFile: path, encoding: .utf8) {
                sum += text.split(separator: "\n", omittingEmptySubsequences: false).count
            }
        }
        let kloc = max(0.001, Double(totalLines) / 1000.0)

        let trust = TrustBoundaryAuditor.audit(paths: files, baseDir: context.rootDir)
        let unsafeDensity = Double(trust.totalRawMemorySites) / kloc
        auditTrustBoundaries(
            trust: trust,
            unsafeDensity: unsafeDensity,
            target: target,
            findings: &findings
        )

        let (testsRun, testsFailed) = runLeakAndTSanTests(
            files: files,
            context: context,
            findings: &findings
        )

        return [
            CheckVerdict(
                axis: axis,
                targetID: target.id,
                checkName: name,
                status: findings.isEmpty ? .pass : .fail,
                durationMs: elapsedMs(since: start),
                summary: String(
                    format: "draft_probes=%d/4, raw_sites=%d (%.1f/kloc), native=%d, leak/tsan=%d/%d",
                    probesPassed,
                    trust.totalRawMemorySites,
                    unsafeDensity,
                    trust.totalNativeImports,
                    testsRun - testsFailed,
                    testsRun
                ),
                metrics: [
                    CheckMetric(name: "draft_safety_probes_rejected", value: Double(probesPassed), unit: "count"),
                    CheckMetric(
                        name: "unsafe_sites",
                        value: Double(trust.totalRawMemorySites),
                        unit: "count",
                        limit: Double(target.thresholds.maxUnsafeSites)
                    ),
                    CheckMetric(
                        name: "unsafe_density_per_kloc",
                        value: unsafeDensity,
                        unit: "sites/kloc",
                        limit: target.thresholds.maxUnsafePerKloc > 0 ? target.thresholds.maxUnsafePerKloc : nil
                    ),
                    CheckMetric(
                        name: "native_imports",
                        value: Double(trust.totalNativeImports),
                        unit: "count",
                        limit: Double(target.thresholds.maxNativeImports)
                    ),
                    CheckMetric(name: "runtime_tests_passed", value: Double(testsRun - testsFailed), unit: "count")
                ],
                findings: findings
            )
        ]
    }

    private func auditTrustBoundaries(
        trust: TrustBoundaryReport,
        unsafeDensity: Double,
        target: HarnessTargetSpec,
        findings: inout [CheckFinding]
    ) {
        let allowlist = Set(target.unsafeAllowlist)
        for fileReport in trust.files {
            for site in fileReport.rawMemorySites {
                let qualified = "\(fileReport.filePath)::\(site)"
                if !allowlist.contains(site) && !allowlist.contains(qualified)
                    && !allowlist.contains(fileReport.filePath)
                {
                    findings.append(
                        CheckFinding(
                            ruleID: "harness.axisC.unapprovedUnsafe",
                            severity: .error,
                            file: fileReport.filePath,
                            message: "unapproved raw/unsafe site '\(site)' not in target unsafe_allowlist"
                        )
                    )
                }
            }
        }
        let fallbackFile = target.paths.first ?? "harness.toml"
        if trust.totalRawMemorySites > target.thresholds.maxUnsafeSites {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisC.unsafeBudgetExceeded",
                    severity: .error,
                    file: fallbackFile,
                    message:
                        "raw/unsafe site count \(trust.totalRawMemorySites) exceeds max_unsafe_sites=\(target.thresholds.maxUnsafeSites)"
                )
            )
        }
        if target.thresholds.maxUnsafePerKloc > 0 && unsafeDensity > target.thresholds.maxUnsafePerKloc {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisC.unsafeDensityExceeded",
                    severity: .error,
                    file: fallbackFile,
                    message: String(
                        format: "unsafe density %.2f/kloc exceeds max_unsafe_per_kloc=%.2f",
                        unsafeDensity,
                        target.thresholds.maxUnsafePerKloc
                    )
                )
            )
        }
        if trust.totalNativeImports > target.thresholds.maxNativeImports {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisC.nativeBudgetExceeded",
                    severity: .error,
                    file: fallbackFile,
                    message:
                        "native import count \(trust.totalNativeImports) exceeds max_native_imports=\(target.thresholds.maxNativeImports)"
                )
            )
        }
    }

    private static let draftSafetyProbes: [(name: String, src: String)] = [
        (
            "linear_leak",
            """
            draft mod harness.probe_leak
            pub linear struct Tok { pub let id: u64 }
            pub fun leak() -> u64 { let t = Tok(id: 1)\n 42 }
            """
        ),
        (
            "linear_double_consume",
            """
            draft mod harness.probe_dbl
            pub linear struct Tok { pub let id: u64 }
            pub fun take(_ t: consuming Tok) -> u64 { t.id }
            pub fun bad() -> u64 {
                let t = Tok(id: 1)
                let a = take(consume t)
                let b = take(consume t)
                a + b
            }
            """
        ),
        (
            "inout_exclusivity",
            """
            draft mod harness.probe_alias
            pub fun bump(_ a: inout u64, _ b: inout u64) { a = a +% 1\n b = b +% 2 }
            pub fun bad() -> u64 { var x: u64 = 1\n bump(inout x, inout x)\n x }
            """
        ),
        (
            "non_sendable_actor_crossing",
            """
            draft mod harness.probe_sendable
            pub struct LocalBox { pub var raw: Span<u8> }
            pub actor Sink {
                pub var count: u64
                pub mutating fun accept(_ box: LocalBox) { count = count +% 1 }
            }
            """
        )
    ]

    /// Four orthogonal probes guaranteeing `draft` (non-proved) builds never sacrifice memory/race safety.
    private func verifyNonProvedSafetyProbes(findings: inout [CheckFinding]) -> Int {
        var rejected = 0
        for probe in Self.draftSafetyProbes {
            guard let parsed = try? Parser.parse(probe.src) else {
                findings.append(
                    CheckFinding(
                        ruleID: "harness.axisC.probeParse",
                        severity: .error,
                        file: "<probe:\(probe.name)>",
                        message: "internal safety probe '\(probe.name)' failed to parse"
                    )
                )
                continue
            }
            if Checker.check(parsed).isValid {
                findings.append(
                    CheckFinding(
                        ruleID: "harness.axisC.draftSafetyBypass",
                        severity: .error,
                        file: "<probe:\(probe.name)>",
                        message: "draft mode failed to reject '\(probe.name)' safety violation"
                    )
                )
            } else {
                rejected += 1
            }
        }
        return rejected
    }

    private func runLeakAndTSanTests(
        files: [String],
        context: HarnessContext,
        findings: inout [CheckFinding]
    ) -> (run: Int, failed: Int) {
        var totalRun = 0
        var totalFailed = 0
        for path in files {
            guard let source = try? String(contentsOfFile: path, encoding: .utf8),
                source.contains("test \""),
                let parsed = try? Parser.parse(source)
            else { continue }
            let resolved = ModuleLoader.resolve(parsed, filePath: path)
            let checked = Checker.check(resolved)
            guard checked.isValid else { continue }
            let rel =
                path.hasPrefix(context.rootDir + "/")
                ? String(path.dropFirst(context.rootDir.count + 1))
                : path
            do {
                let outcomes = try AlTestRunner.runTests(
                    checked,
                    sanitizeThread: context.profile == .full,
                    timeoutMs: context.timeoutSeconds * 1000,
                    checkLeaks: true
                )
                for o in outcomes {
                    totalRun += 1
                    if !o.passed {
                        totalFailed += 1
                        findings.append(
                            CheckFinding(
                                ruleID: "harness.axisC.runtimeTestFailed",
                                severity: .error,
                                file: rel,
                                message: "test '\(o.name)' failed: \(o.failureMessage ?? "unknown")"
                            )
                        )
                    }
                }
            } catch {
                totalRun += 1
                totalFailed += 1
                findings.append(
                    CheckFinding(
                        ruleID: "harness.axisC.testRunnerError",
                        severity: .error,
                        file: rel,
                        message: "AlTestRunner failed: \(error.message)"
                    )
                )
            }
        }
        return (totalRun, totalFailed)
    }

    private func elapsedMs(since start: ContinuousClock.Instant) -> Double {
        let d = start.duration(to: ContinuousClock.now)
        return Double(d.components.seconds) * 1000.0 + Double(d.components.attoseconds) / 1e15
    }
}
