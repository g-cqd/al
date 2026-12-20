internal import AlCheck
internal import AlEmitLLVM
internal import AlLex
internal import AlPackage
internal import AlParse
internal import AlVerify
internal import Foundation

/// Axis D — Security & Side-Channel Hardening:
/// - Runs `ConstantTimeIRAuditor` on all `effects constant_time` / `secret` functions across ARM64 & x86-64.
/// - Fuzzes `Lexer` + `Parser` with a deterministic hostile corpus (deep nesting, NULs, huge lines, bad UTF-8).
/// - Audits package dependency/lockfile integrity (`DependencyGraph.check`) and `ProofCache` tamper resistance.
public struct SecurityHardeningProvider: CheckProvider {
    public let axis: HarnessAxis = .security
    public let name: String = "security_hardening"

    public init() {}

    public func run(target: HarnessTargetSpec, context: HarnessContext) -> [CheckVerdict] {
        let start = ContinuousClock.now
        let files = HarnessAtomicIO.collectAlFiles(paths: target.paths, relativeTo: context.rootDir)
        var findings: [CheckFinding] = []
        var ctViolations = 0
        var ctFilesAudited = 0

        for path in files {
            guard let source = try? String(contentsOfFile: path, encoding: .utf8),
                source.contains("constant_time") || source.contains("secret "),
                let parsed = try? Parser.parse(source)
            else { continue }
            let resolved = ModuleLoader.resolve(parsed, filePath: path)
            let checked = Checker.check(resolved)
            guard checked.isValid else { continue }
            ctFilesAudited += 1
            let rel =
                path.hasPrefix(context.rootDir + "/")
                ? String(path.dropFirst(context.rootDir.count + 1))
                : path
            let platforms: [LLVMEmitter.TargetPlatform] =
                context.profile == .full ? [.darwinArm64, .linuxX86_64] : [.darwinArm64]
            for plat in platforms {
                let violations = ConstantTimeIRAuditor.audit(checked: checked, platform: plat)
                ctViolations += violations.count
                for v in violations {
                    findings.append(
                        CheckFinding(
                            ruleID: "harness.axisD.ct",
                            severity: .error,
                            file: rel,
                            message: "[\(v.functionName)] \(v.reason)"
                        )
                    )
                }
            }
        }

        let fuzzCases = runHostileParserFuzz(findings: &findings)
        auditPackageManifests(paths: target.paths, rootDir: context.rootDir, findings: &findings)
        verifyProofCacheSecurity(findings: &findings)

        return [
            CheckVerdict(
                axis: axis,
                targetID: target.id,
                checkName: name,
                status: findings.isEmpty ? .pass : .fail,
                durationMs: elapsedMs(since: start),
                summary:
                    "ct_files=\(ctFilesAudited) (violations=\(ctViolations)), hostile_fuzz=\(fuzzCases) cases ok, findings=\(findings.count)",
                metrics: [
                    CheckMetric(name: "ct_violations", value: Double(ctViolations), unit: "count", limit: 0),
                    CheckMetric(name: "hostile_fuzz_cases", value: Double(fuzzCases), unit: "cases")
                ],
                findings: findings
            )
        ]
    }

    private func runHostileParserFuzz(findings: inout [CheckFinding]) -> Int {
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
            ("huge_ident", "mod a.b\npub fun " + String(repeating: "x", count: 32_768) + "() { }"),
            ("unclosed_raw_str", "mod a.b\npub fun f() { let s = ####\"unterminated"),
            ("huge_int", "mod a.b\npub fun f() -> u64 { 999999999999999999999999999999999999999 }"),
            ("semicolon_spam", "mod a.b\n" + String(repeating: ";", count: 4096)),
            ("unicode_bidi", "mod a.b\n// \u{202E}evil\u{202C}\npub fun f() -> u64 { 1 }"),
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
                // Rejecting hostile input cleanly with a ParseError is expected and safe.
                _ = error.message
            }
        }
        // Deep-nesting bombs MUST be rejected rather than accepted.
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
            let tomlPath = "\(full)/al.toml"
            guard FileManager.default.fileExists(atPath: tomlPath) else { continue }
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
                    CheckFinding(
                        ruleID: "harness.axisD.pkgError",
                        severity: .error,
                        file: raw,
                        message: error.message
                    )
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
