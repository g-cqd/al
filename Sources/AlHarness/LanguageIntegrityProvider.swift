internal import AlCheck
internal import AlLint
internal import AlParse
internal import AlProcess
internal import Foundation

/// Axis A — Language & Front-End Integrity:
/// - Stage-0 parse + module resolution + type/policy check (verifies semicolon & legacy rejection).
/// - `AlLinter` style compliance on every `.al` file.
/// - Optional Wheeler DDC / seed parity in `full` profile when `alBinaryPath` is provided.
public struct LanguageIntegrityProvider: CheckProvider {
    public let axis: HarnessAxis = .language
    public let name: String = "language_integrity"

    public init() {}

    public func run(target: HarnessTargetSpec, context: HarnessContext) -> [CheckVerdict] {
        let start = ContinuousClock.now
        let files = HarnessAtomicIO.collectAlFiles(paths: target.paths, relativeTo: context.rootDir)
        guard !files.isEmpty else {
            return [
                CheckVerdict(
                    axis: axis,
                    targetID: target.id,
                    checkName: name,
                    status: .fail,
                    durationMs: elapsedMs(since: start),
                    summary: "no .al files matched target paths \(target.paths)",
                    findings: [
                        CheckFinding(
                            ruleID: "harness.axisA.emptyTarget",
                            severity: .error,
                            file: target.paths.first ?? "harness.toml",
                            message: "target '\(target.id)' matched zero .al source files"
                        )
                    ]
                )
            ]
        }

        let minPolicy = parsePolicy(target.thresholds.minPolicy)
        var findings: [CheckFinding] = []
        var checkedCount = 0
        var lintViolations = 0

        for path in files {
            let outcome = checkFile(path: path, rootDir: context.rootDir, minPolicy: minPolicy, findings: &findings)
            if outcome.checked { checkedCount += 1 }
            lintViolations += outcome.lintCount
        }

        var verdicts = [
            CheckVerdict(
                axis: axis,
                targetID: target.id,
                checkName: name,
                status: findings.isEmpty ? .pass : .fail,
                durationMs: elapsedMs(since: start),
                summary:
                    "\(checkedCount)/\(files.count) files parsed/checked, \(lintViolations) lint violation(s), \(findings.count) finding(s)",
                metrics: [
                    CheckMetric(name: "files_checked", value: Double(checkedCount), unit: "files"),
                    CheckMetric(name: "lint_violations", value: Double(lintViolations), unit: "count", limit: 0)
                ],
                findings: findings
            )
        ]

        if context.profile == .full, let alBin = context.alBinaryPath, target.id == "bootstrap" {
            verdicts.append(runBootstrapDDCCheck(alBin: alBin, target: target, context: context))
        }
        return verdicts
    }

    private func checkFile(
        path: String,
        rootDir: String,
        minPolicy: SafetyPolicy,
        findings: inout [CheckFinding]
    ) -> (checked: Bool, lintCount: Int) {
        let rel = relativePath(path, root: rootDir)
        guard let source = try? String(contentsOfFile: path, encoding: .utf8) else {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisA.unreadable",
                    severity: .error,
                    file: rel,
                    message: "unable to read UTF-8 source file"
                )
            )
            return (false, 0)
        }
        let parsed: ModuleFile
        do {
            parsed = try Parser.parse(source)
        } catch {
            findings.append(
                CheckFinding(ruleID: "harness.axisA.parseError", severity: .error, file: rel, message: error.message)
            )
            return (false, 0)
        }
        if parsed.policy < minPolicy {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisA.policyFloor",
                    severity: .error,
                    file: rel,
                    message: "module policy '\(parsed.policy)' is below floor '\(minPolicy)'"
                )
            )
        }
        let resolved = ModuleLoader.resolve(parsed, filePath: path)
        let checked = Checker.check(resolved)
        for diag in checked.diagnostics {
            findings.append(
                CheckFinding(ruleID: "harness.axisA.typeError", severity: .error, file: rel, message: diag.message)
            )
        }
        let violations = AlLinter.lint(source: source, module: parsed)
        for v in violations {
            findings.append(
                CheckFinding(ruleID: "harness.axisA.lint.\(v.rule)", severity: .error, file: rel, message: v.message)
            )
        }
        return (true, violations.count)
    }

    private func runBootstrapDDCCheck(
        alBin: String,
        target: HarnessTargetSpec,
        context: HarnessContext
    ) -> CheckVerdict {
        let start = ContinuousClock.now
        let script = "\(context.rootDir)/bootstrap/selfhost_verify.sh"
        guard FileManager.default.isExecutableFile(atPath: script) else {
            return CheckVerdict(
                axis: axis,
                targetID: target.id,
                checkName: "bootstrap_ddc",
                status: .skipped,
                durationMs: elapsedMs(since: start),
                summary: "bootstrap/selfhost_verify.sh not present"
            )
        }
        let res = AlProcess.run(
            "/usr/bin/env",
            args: ["AL0=\(alBin)", "/bin/bash", script],
            timeoutSeconds: max(context.timeoutSeconds, 120)
        )
        let ok = !res.timedOut && res.status == 0
        var findings: [CheckFinding] = []
        if !ok {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisA.ddcFailed",
                    severity: .error,
                    file: "bootstrap/selfhost_verify.sh",
                    message: String(res.combinedOutput.prefix(300))
                )
            )
        }
        return CheckVerdict(
            axis: axis,
            targetID: target.id,
            checkName: "bootstrap_ddc",
            status: ok ? .pass : .fail,
            durationMs: elapsedMs(since: start),
            summary: ok
                ? "Wheeler DDC Stage-1 == Stage-2 == C11 verified" : "selfhost_verify failed (exit \(res.status))",
            findings: findings
        )
    }

    private func parsePolicy(_ raw: String) -> SafetyPolicy {
        switch raw.lowercased() {
            case "draft": return .draft
            case "proven": return .proven
            case "sealed": return .sealed
            default: return .safe
        }
    }

    private func relativePath(_ full: String, root: String) -> String {
        full.hasPrefix(root + "/") ? String(full.dropFirst(root.count + 1)) : full
    }

    private func elapsedMs(since start: ContinuousClock.Instant) -> Double {
        let d = start.duration(to: ContinuousClock.now)
        return Double(d.components.seconds) * 1000.0 + Double(d.components.attoseconds) / 1e15
    }
}
