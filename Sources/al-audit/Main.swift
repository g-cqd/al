internal import AlAuditKernel
internal import Foundation

@main
struct AlAuditMain {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard !args.isEmpty else {
            printUsage()
            exit(1)
        }
        switch args[0] {
            case "verify-smt":
                runVerifySMT(Array(args.dropFirst()))
            case "diff":
                runDiff(Array(args.dropFirst()))
            case "show":
                runShow(Array(args.dropFirst()))
            default:
                printUsage()
                exit(1)
        }
    }

    private static func writeStderr(_ message: String) {
        FileHandle.standardError.write(Data(message.utf8))
    }

    private static func runVerifySMT(_ args: [String]) {
        guard !args.isEmpty else {
            writeStderr("al-audit verify-smt: expected one or more .smt2 paths\n")
            exit(1)
        }
        var stepBudget = 5_000_000
        var paths: [String] = []
        var idx = 0
        while idx < args.count {
            if args[idx] == "--max-steps", idx + 1 < args.count, let parsed = Int(args[idx + 1]) {
                stepBudget = max(1_000, parsed)
                idx += 2
            } else {
                paths.append(args[idx])
                idx += 1
            }
        }
        var failed = 0
        for path in paths {
            guard let source = try? String(contentsOfFile: path, encoding: .utf8) else {
                writeStderr("FAIL \(path): unable to read file\n")
                failed += 1
                continue
            }
            let outcome = KernelAuditor.verifySMTObligation(source: source, path: path, stepBudget: stepBudget)
            if outcome.unsat && outcome.rupVerified {
                print("OK   \(path) sha256=\(outcome.smtSha256.prefix(16)) \(outcome.detail)")
            } else {
                writeStderr("FAIL \(path) sha256=\(outcome.smtSha256.prefix(16)) \(outcome.detail)\n")
                failed += 1
            }
        }
        if failed > 0 { exit(1) }
    }

    private static func runDiff(_ args: [String]) {
        var baselinePath: String?
        var candidatePath: String?
        var allowHashChange = false
        var idx = 0
        while idx < args.count {
            switch args[idx] {
                case "--baseline" where idx + 1 < args.count:
                    baselinePath = args[idx + 1]
                    idx += 2
                case "--allow-spec-hash-change":
                    allowHashChange = true
                    idx += 1
                default:
                    if candidatePath == nil { candidatePath = args[idx] }
                    idx += 1
            }
        }
        guard let base = baselinePath, let cand = candidatePath,
            let baseData = try? Data(contentsOf: URL(fileURLWithPath: base)),
            let candData = try? Data(contentsOf: URL(fileURLWithPath: cand)),
            let baseManifest = try? KernelAuditor.decodeManifest(from: baseData),
            let candManifest = try? KernelAuditor.decodeManifest(from: candData)
        else {
            writeStderr(
                "al-audit diff: usage: al-audit diff --baseline <base.json> <candidate.json> [--allow-spec-hash-change]\n"
            )
            exit(1)
        }
        let findings = KernelAuditor.diffAgainstBaseline(
            baseline: baseManifest,
            candidate: candManifest,
            allowSpecHashChange: allowHashChange
        )
        if findings.isEmpty {
            print("OK   \(candManifest.module): no completeness or trust-boundary regressions vs \(base)")
            return
        }
        for finding in findings {
            writeStderr("FAIL [\(finding.function)] \(finding.message)\n")
        }
        exit(1)
    }

    private static func runShow(_ args: [String]) {
        guard let path = args.first,
            let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
            let manifest = try? KernelAuditor.decodeManifest(from: data)
        else {
            writeStderr("al-audit show: expected readable receipt JSON path\n")
            exit(1)
        }
        print(
            "module: \(manifest.module) policy=\(manifest.policy) proven=\(manifest.allProven) rup=\(manifest.allRupCertified)"
        )
        print(
            "obligations=\(manifest.totalObligations) rup_certs=\(manifest.rupCertificatesVerified) ct=\(manifest.ctGuarantee)"
        )
        for fn in manifest.functions {
            print(
                "  fn \(fn.name): status=\(fn.status) obligations=\(fn.obligations) rup=\(fn.rupCertified) hash=\(fn.smtHash.prefix(16))"
            )
        }
        if let sites = manifest.unsafeSites, !sites.isEmpty {
            print("unsafe_sites (\(sites.count)):")
            for site in sites { print("  - \(site)") }
        }
        if let types = manifest.unsafeSendableTypes, !types.isEmpty {
            print("unsafe_sendable (\(types.count)):")
            for ty in types { print("  - \(ty)") }
        }
    }

    private static func printUsage() {
        writeStderr(
            """
            al-audit — elaborator-free kernel auditor (links ONLY pure-al CAlBootstrap SHA-256 + SmtSolver + RupChecker, and AemiJSON)
            Commands:
              al-audit verify-smt <file.smt2>... [--max-steps N]
              al-audit diff --baseline <base.json> <candidate.json> [--allow-spec-hash-change]
              al-audit show <receipt.json>

            """
        )
    }
}
