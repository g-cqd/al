internal import AemiDigest
internal import AlCheck
internal import AlEmitLLVM
internal import AlLint
internal import AlParse
internal import AlProcess
internal import Foundation

/// Axis A — Language, Determinism & Front-End Integrity:
/// - Stage-0 parse + module resolution + type/policy check (enforces semicolon & legacy rejection).
/// - Trojan Source (Boucher & Anderson, USENIX Security 2023) BiDi control-character rejection.
/// - `AlLinter` style compliance on every `.al` file.
/// - Reproducible LLVM IR determinism check (Lamb & Zacchiroli, IEEE Software 2021): emitting IR twice
///   on `darwinArm64` and `linuxX86_64` must produce byte-identical SHA-256 digests.
/// - Optional Wheeler DDC parity (`bootstrap/selfhost_verify.sh`) in `full` profile.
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
        var reproMismatches = 0
        var bidiHits = 0

        for path in files {
            let outcome = checkFile(
                path: path,
                rootDir: context.rootDir,
                minPolicy: minPolicy,
                checkRepro: target.thresholds.requireReproducibleBuild,
                findings: &findings
            )
            if outcome.checked { checkedCount += 1 }
            lintViolations += outcome.lintCount
            reproMismatches += outcome.reproMismatches
            bidiHits += outcome.bidiHits
        }

        var verdicts = [
            CheckVerdict(
                axis: axis,
                targetID: target.id,
                checkName: name,
                status: findings.isEmpty ? .pass : .fail,
                durationMs: elapsedMs(since: start),
                summary:
                    "\(checkedCount)/\(files.count) checked, lint=\(lintViolations), bidi=\(bidiHits), ir_repro_drift=\(reproMismatches)",
                metrics: [
                    CheckMetric(name: "files_checked", value: Double(checkedCount), unit: "files"),
                    CheckMetric(name: "lint_violations", value: Double(lintViolations), unit: "count", limit: 0),
                    CheckMetric(name: "trojan_bidi_hits", value: Double(bidiHits), unit: "count", limit: 0),
                    CheckMetric(name: "ir_repro_mismatches", value: Double(reproMismatches), unit: "count", limit: 0)
                ],
                findings: findings
            )
        ]

        if context.profile == .full, let alBin = context.alBinaryPath, target.id == "bootstrap" {
            verdicts.append(runBootstrapDDCCheck(alBin: alBin, target: target, context: context))
        }
        return verdicts
    }

    private struct FileOutcome {
        let checked: Bool
        let lintCount: Int
        let reproMismatches: Int
        let bidiHits: Int
    }

    private func checkFile(
        path: String,
        rootDir: String,
        minPolicy: SafetyPolicy,
        checkRepro: Bool,
        findings: inout [CheckFinding]
    ) -> FileOutcome {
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
            return FileOutcome(checked: false, lintCount: 0, reproMismatches: 0, bidiHits: 0)
        }
        let bidi = Self.findTrojanBidiLines(in: source)
        for line in bidi {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisA.trojanSourceBidi",
                    severity: .error,
                    file: rel,
                    line: line,
                    message: "forbidden Unicode bidirectional control character (Trojan Source, USENIX Security 2023)"
                )
            )
        }
        let parsed: ModuleFile
        do {
            parsed = try Parser.parse(source)
        } catch {
            findings.append(
                CheckFinding(ruleID: "harness.axisA.parseError", severity: .error, file: rel, message: error.message)
            )
            return FileOutcome(checked: false, lintCount: 0, reproMismatches: 0, bidiHits: bidi.count)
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
        let reproMismatches =
            checkRepro && checked.isValid ? checkIRReproducibility(checked: checked, rel: rel, findings: &findings) : 0
        return FileOutcome(
            checked: true,
            lintCount: violations.count,
            reproMismatches: reproMismatches,
            bidiHits: bidi.count
        )
    }

    private func checkIRReproducibility(checked: CheckedModule, rel: String, findings: inout [CheckFinding]) -> Int {
        var mismatches = 0
        for plat in [LLVMEmitter.TargetPlatform.darwinArm64, .linuxX86_64] {
            let h1 = ContentDigest.sha256Hex(Array(LLVMEmitter.emit(checked, platform: plat).utf8))
            let h2 = ContentDigest.sha256Hex(Array(LLVMEmitter.emit(checked, platform: plat).utf8))
            if h1 != h2 {
                mismatches += 1
                findings.append(
                    CheckFinding(
                        ruleID: "harness.axisA.nondeterministicIR",
                        severity: .error,
                        file: rel,
                        message: "non-deterministic LLVM IR on \(plat) (\(h1.prefix(12)) != \(h2.prefix(12)))"
                    )
                )
            }
        }
        return mismatches
    }

    /// Detects Unicode bidirectional override/isolate controls (Trojan Source, CVE-2021-42574).
    public static func findTrojanBidiLines(in source: String) -> [Int] {
        var lines: [Int] = []
        var lineNum = 1
        var lineFlagged = false
        for scalar in source.unicodeScalars {
            if scalar == "\n" {
                lineNum += 1
                lineFlagged = false
                continue
            }
            let v = scalar.value
            let isBidi =
                (v >= 0x202A && v <= 0x202E)
                || (v >= 0x2066 && v <= 0x2069)
                || v == 0x200E || v == 0x200F || v == 0x061C
            if isBidi && !lineFlagged {
                lines.append(lineNum)
                lineFlagged = true
            }
        }
        return lines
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
