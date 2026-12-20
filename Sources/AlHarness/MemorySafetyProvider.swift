internal import AlCheck
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Foundation

/// Axis C — Memory Safety, Linearity & Concurrency:
/// - Confirms non-proved `draft`/`safe` builds enforce exact-once linear consumption and exclusivity.
/// - Audits `TrustBoundaryAuditor` raw-memory/`unsafe`/native sites against explicit allowlist & ceilings.
/// - Executes `.al` test suites with `--check-leaks` (and `--sanitize=thread` in `full` profile).
public struct MemorySafetyProvider: CheckProvider {
    public let axis: HarnessAxis = .safety
    public let name: String = "memory_safety"

    public init() {}

    public func run(target: HarnessTargetSpec, context: HarnessContext) -> [CheckVerdict] {
        let start = ContinuousClock.now
        let files = HarnessAtomicIO.collectAlFiles(paths: target.paths, relativeTo: context.rootDir)
        var findings: [CheckFinding] = []

        verifyNonProvedLinearGate(findings: &findings)

        let trust = TrustBoundaryAuditor.audit(paths: files, baseDir: context.rootDir)
        let allowlist = Set(target.unsafeAllowlist)
        var unapprovedUnsafe = 0
        for fileReport in trust.files {
            for site in fileReport.rawMemorySites {
                let qualified = "\(fileReport.filePath)::\(site)"
                if !allowlist.contains(site) && !allowlist.contains(qualified)
                    && !allowlist.contains(fileReport.filePath)
                {
                    unapprovedUnsafe += 1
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
        if trust.totalRawMemorySites > target.thresholds.maxUnsafeSites {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisC.unsafeBudgetExceeded",
                    severity: .error,
                    file: target.paths.first ?? "harness.toml",
                    message:
                        "raw/unsafe site count \(trust.totalRawMemorySites) exceeds max_unsafe_sites=\(target.thresholds.maxUnsafeSites)"
                )
            )
        }
        if trust.totalNativeImports > target.thresholds.maxNativeImports {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisC.nativeBudgetExceeded",
                    severity: .error,
                    file: target.paths.first ?? "harness.toml",
                    message:
                        "native import count \(trust.totalNativeImports) exceeds max_native_imports=\(target.thresholds.maxNativeImports)"
                )
            )
        }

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
                summary:
                    "raw_sites=\(trust.totalRawMemorySites) (unapproved=\(unapprovedUnsafe)), native=\(trust.totalNativeImports), leak/tsan_tests=\(testsRun - testsFailed)/\(testsRun)",
                metrics: [
                    CheckMetric(
                        name: "unsafe_sites",
                        value: Double(trust.totalRawMemorySites),
                        unit: "count",
                        limit: Double(target.thresholds.maxUnsafeSites)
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

    /// Proves that `draft` (non-proved) compilation still rejects leaked linear values at check time.
    private func verifyNonProvedLinearGate(findings: inout [CheckFinding]) {
        let probe = """
            draft mod harness.linear_probe
            pub linear struct Token {
                pub let id: u64
            }
            pub fun leakToken() -> u64 {
                let t = Token(id: 1)
                42
            }
            """
        guard let parsed = try? Parser.parse(probe) else {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisC.probeParse",
                    severity: .error,
                    file: "<linear_probe>",
                    message: "internal linear safety probe failed to parse"
                )
            )
            return
        }
        let checked = Checker.check(parsed)
        if checked.isValid {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisC.draftLinearBypass",
                    severity: .error,
                    file: "<linear_probe>",
                    message: "draft mode accepted an unconsumed linear value without error"
                )
            )
        }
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
