internal import AlCheck
internal import AlEmitLLVM
internal import AlLex
internal import AlPackage
internal import AlParse
internal import AlVerify
internal import Foundation

/// Axis D — Security & Microarchitectural Side-Channel Hardening:
/// - Audits `ConstantTimeIRAuditor` on BOTH `darwinArm64` (`splitSecretsForDMP: true` — SplittingSecrets µASC 2026)
///   AND `linuxX86_64` for every `constant_time`/`secret` module.
/// - Runs empirical compiled `-O3` Welch's t-test (`TimingLeakProbe`, Gerlach et al. LNCS 2026).
/// - Runs a 16-class hostile lexer/parser fuzz battery (deep nesting, invalid UTF-8, BiDi, NULs, bombs).
/// - Audits package dependency/lockfile integrity (`DependencyGraph.check`) and `ProofCache` cross-build isolation.
public struct SecurityHardeningProvider: CheckProvider {
    public let axis: HarnessAxis = .security
    public let name: String = "security_hardening"

    public init() {}

    public func run(target: HarnessTargetSpec, context: HarnessContext) -> [CheckVerdict] {
        let start = ContinuousClock.now
        let files = HarnessAtomicIO.collectAlFiles(paths: target.paths, relativeTo: context.rootDir)
        var findings: [CheckFinding] = []
        let (ctFilesAudited, ctViolations) = auditConstantTimeIR(
            files: files,
            rootDir: context.rootDir,
            findings: &findings
        )

        let quiet = PerformanceStats.isHostQuiet(host: context.host, maxLoadRatio: target.thresholds.maxLoadRatio)
        let timing = TimingLeakProbe.run(
            trials: context.profile == .full ? 120 : 50,
            maxAbsT: target.thresholds.maxCtWelchT,
            timeoutSeconds: min(context.timeoutSeconds, 30)
        )
        if !timing.passed {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisD.timingLeakWelchT",
                    severity: quiet ? .error : .warning,
                    file: "<ct_timing_probe>",
                    message: "empirical Welch t-test exceeded bound: \(timing.detail) (quietHost=\(quiet))"
                )
            )
        }

        let fuzzCases = runHostileParserFuzz(findings: &findings)
        auditPackageManifests(paths: target.paths, rootDir: context.rootDir, findings: &findings)
        verifyProofCacheSecurity(findings: &findings)

        let hasErrors = findings.contains { $0.severity == .error }
        return [
            CheckVerdict(
                axis: axis,
                targetID: target.id,
                checkName: name,
                status: hasErrors ? .fail : .pass,
                durationMs: elapsedMs(since: start),
                summary:
                    "ct_files=\(ctFilesAudited) (arm64+dmp & x86 violations=\(ctViolations)), welch|t|=\(String(format: "%.2f", timing.absWelchT)), fuzz=\(fuzzCases) ok",
                metrics: [
                    CheckMetric(name: "ct_violations", value: Double(ctViolations), unit: "count", limit: 0),
                    CheckMetric(
                        name: "ct_welch_abs_t",
                        value: timing.absWelchT,
                        unit: "t-stat",
                        limit: target.thresholds.maxCtWelchT
                    ),
                    CheckMetric(name: "hostile_fuzz_cases", value: Double(fuzzCases), unit: "cases")
                ],
                findings: findings
            )
        ]
    }

    private func auditConstantTimeIR(
        files: [String],
        rootDir: String,
        findings: inout [CheckFinding]
    ) -> (audited: Int, violations: Int) {
        var audited = 0
        var violationCount = 0
        for path in files {
            guard let source = try? String(contentsOfFile: path, encoding: .utf8),
                source.contains("constant_time") || source.contains("secret "),
                let parsed = try? Parser.parse(source)
            else { continue }
            let checked = Checker.check(ModuleLoader.resolve(parsed, filePath: path))
            guard checked.isValid else { continue }
            audited += 1
            let rel = path.hasPrefix(rootDir + "/") ? String(path.dropFirst(rootDir.count + 1)) : path
            for (plat, splitDMP) in [(LLVMEmitter.TargetPlatform.darwinArm64, true), (.linuxX86_64, false)] {
                let violations = ConstantTimeIRAuditor.audit(
                    checked: checked,
                    platform: plat,
                    splitSecretsForDMP: splitDMP
                )
                violationCount += violations.count
                for v in violations {
                    findings.append(
                        CheckFinding(
                            ruleID: "harness.axisD.ct",
                            severity: .error,
                            file: rel,
                            message: "[\(plat)/\(v.functionName)] \(v.reason)"
                        )
                    )
                }
            }
        }
        return (audited, violationCount)
    }

    private func runHostileParserFuzz(findings: inout [CheckFinding]) -> Int {
        let invalidUTF8 = String(decoding: Data([0xFF, 0xFE, 0x80, 0xC0, 0xAF, 0xED, 0xA0, 0x80]), as: UTF8.self)
        let hostileInputs: [(label: String, payload: String)] = [
            ("empty", ""),
            ("nul_bytes", "mod a.b\n\0\0\0pub fun f() { \0 }"),
            (
                "deep_parens",
                "mod a.b\npub fun f() -> u64 { " + String(repeating: "(", count: 600) + "1"
                    + String(repeating: ")", count: 600) + " }"
            ),
            (
                "deep_braces",
                "mod a.b\npub fun f() { " + String(repeating: "{ ", count: 600) + String(repeating: "} ", count: 600)
                    + "}"
            ),
            (
                "deep_brackets",
                "mod a.b\npub fun f() { let x = " + String(repeating: "[", count: 320) + "1"
                    + String(repeating: "]", count: 320) + " }"
            ),
            ("huge_ident", "mod a.b\npub fun " + String(repeating: "x", count: 32_768) + "() { }"),
            ("unclosed_raw_str", "mod a.b\npub fun f() { let s = ####\"unterminated"),
            ("raw_hash_bomb", "mod a.b\npub fun f() { let s = " + String(repeating: "#", count: 512) + "\"hi\" }"),
            ("interp_bomb", "mod a.b\npub fun f() { let s = \"" + String(repeating: "\\(", count: 200) + "\" }"),
            ("huge_int", "mod a.b\npub fun f() -> u64 { 999999999999999999999999999999999999999 }"),
            ("bad_float", "mod a.b\npub fun f() -> f64 { 1.2.3.4e9999999999 }"),
            ("semicolon_spam", "mod a.b\n" + String(repeating: ";", count: 4096)),
            ("unicode_bidi", "mod a.b\n// \u{202E}evil\u{202C}\npub fun f() -> u64 { 1 }"),
            ("invalid_utf8", "mod a.b\n// \(invalidUTF8)\npub fun f() -> u64 { 1 }"),
            ("unclosed_comment", "mod a.b\n/* unclosed /* nested comment"),
            (
                "deep_generics",
                "mod a.b\npub fun f(_ x: " + String(repeating: "Option<", count: 300) + "u64"
                    + String(repeating: ">", count: 300) + ") { }"
            )
        ]
        for item in hostileInputs {
            _ = Lexer.lex(item.payload)
            do {
                let parsed = try Parser.parse(item.payload)
                _ = Checker.check(parsed)
            } catch {
                _ = error.message
            }
        }
        if (try? Parser.parse(hostileInputs[2].payload)) != nil {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisD.unboundedNesting",
                    severity: .error,
                    file: "<hostile_fuzz>",
                    message: "parser accepted 600-deep nested parentheses without enforcing nesting bound"
                )
            )
        }
        return hostileInputs.count
    }

    private func auditPackageManifests(paths: [String], rootDir: String, findings: inout [CheckFinding]) {
        for raw in paths {
            let full = raw.hasPrefix("/") ? raw : "\(rootDir)/\(raw)"
            guard FileManager.default.fileExists(atPath: "\(full)/al.toml") else { continue }
            do {
                let report = try DependencyGraph.check(packageDir: full)
                for violation in report.violations {
                    findings.append(
                        CheckFinding(
                            ruleID: "harness.axisD.pkgViolation",
                            severity: .error,
                            file: raw,
                            message: violation
                        )
                    )
                }
            } catch {
                findings.append(
                    CheckFinding(ruleID: "harness.axisD.pkgError", severity: .error, file: raw, message: error.message)
                )
            }
        }
    }

    private func verifyProofCacheSecurity(findings: inout [CheckFinding]) {
        HarnessAtomicIO.withIsolatedTempDir(prefix: "al-harness-cachesec") { dir in
            let cachePath = "\(dir)/proofs.json"
            let key = "\(ProofCache.schemaVersion)::fast::1::abcd::ob"
            let writer = ProofCache()
            writer.store(.proven, for: key)
            do {
                try writer.save(toPath: cachePath, buildStamp: "stamp-1")
            } catch {
                findings.append(
                    CheckFinding(
                        ruleID: "harness.axisD.cacheWriteFailed",
                        severity: .error,
                        file: cachePath,
                        message: "ProofCache.save failed: \(error)"
                    )
                )
                return
            }
            if ProofCache().load(fromPath: cachePath, buildStamp: "stamp-2") != 0 {
                findings.append(
                    CheckFinding(
                        ruleID: "harness.axisD.cacheCrossBuildLeak",
                        severity: .error,
                        file: cachePath,
                        message: "ProofCache accepted an envelope from a different build stamp"
                    )
                )
            }
        }
    }

    private func elapsedMs(since start: ContinuousClock.Instant) -> Double {
        let d = start.duration(to: ContinuousClock.now)
        return Double(d.components.seconds) * 1000.0 + Double(d.components.attoseconds) / 1e15
    }
}
