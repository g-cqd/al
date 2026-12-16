internal import AlCheck
internal import AlEmitLLVM
internal import AlEmitMetal
internal import AlMutate
internal import AlParse
internal import AlVerify
internal import Foundation

extension AlCLI {
    static func runAuditCommand(_ args: [String]) {
        guard let targetPath = args.first else {
            writeStderr("usage: al audit <file_or_dir> [--export-smt <dir>] [--strict-ct] [--json] [--sendable]\n")
            exit(1)
        }
        if args.contains("--sendable") {
            runSendableAudit(targetPath)
            return
        }
        let asJSON = args.contains("--json")
        let strictCT = args.contains("--strict-ct")
        let exportSMTDir = optionValue(args, flag: "--export-smt")

        var isDir: ObjCBool = false
        let paths: [String]
        let baseDir: String?
        if FileManager.default.fileExists(atPath: targetPath, isDirectory: &isDir), isDir.boolValue {
            paths = collectAuditAlFiles(in: targetPath)
            baseDir = targetPath
        } else {
            paths = [targetPath]
            baseDir = nil
        }

        let report = TrustBoundaryAuditor.audit(
            paths: paths,
            baseDir: baseDir,
            exportSMTDir: exportSMTDir
        )

        var ctViolations: [ConstantTimeIRViolation] = []
        for path in paths {
            guard let src = try? String(contentsOfFile: path, encoding: .utf8),
                let parsed = try? Parser.parse(src)
            else { continue }
            let checked = Checker.check(ModuleLoader.resolve(parsed, filePath: path))
            ctViolations.append(contentsOf: ConstantTimeIRAuditor.audit(checked: checked))
        }

        if asJSON {
            emitAuditJSON(report)
        } else {
            emitAuditText(
                report: report,
                paths: paths,
                ctViolations: ctViolations,
                args: args
            )
        }

        if strictCT && !ctViolations.isEmpty {
            exit(1)
        }
    }

    private static func emitAuditJSON(_ report: TrustBoundaryReport) {
        do {
            print(try report.encodeJSON())
        } catch {
            writeStderr("al audit json error: \(error)\n")
            exit(1)
        }
    }

    private static func emitAuditText(
        report: TrustBoundaryReport,
        paths: [String],
        ctViolations: [ConstantTimeIRViolation],
        args: [String]
    ) {
        print(report.formatText())
        if let dir = optionValue(args, flag: "--export-smt") {
            print("exported \(report.totalExportedVCs) standalone SMT-LIB2 VC files to \(dir)")
            if let solver = optionValue(args, flag: "--external-solver") {
                let ext = TrustBoundaryAuditor.verifyExternalSMT(directory: dir, solverCommand: solver)
                if ext.failed.isEmpty {
                    print("external solver (\(solver)): PASS (\(ext.checked)/\(ext.checked) unsat)")
                } else {
                    for item in ext.failed { writeStderr("external solver mismatch: \(item)\n") }
                    exit(1)
                }
            }
        }
        if ctViolations.isEmpty {
            print(
                "constant-time IR audit: PASS (0 violations across \(report.totalConstantTimeFunctions) CT functions)"
            )
        } else {
            for v in ctViolations { writeStderr("CT IR violation [\(v.functionName)]: \(v.reason)\n") }
        }
        if args.contains("--mutate") {
            let mutTier =
                optionValue(args, flag: "--operator-tier").flatMap(AlOperatorTier.init(rawValue:)) ?? .experimental
            let minMutScore = optionValue(args, flag: "--minimum-score").flatMap(Double.init)
            runMutationGate(paths: paths, tier: mutTier, minScore: minMutScore)
        }
        if args.contains("--agx") {
            let agxPlatform: MetalPlatform? = args.contains("--ios") ? .iOS : nil
            let agxArch = optionValue(args, flag: "--arch") ?? (agxPlatform == .iOS ? "applegpu_g16p" : "applegpu_g15g")
            runAGXAuditGate(paths: paths, arch: agxArch, platform: agxPlatform)
        }
        if args.contains("--ane") {
            runANEAuditGate(paths: paths, arch: optionValue(args, flag: "--arch") ?? "h15g")
        }
    }

    private static func runMutationGate(paths: [String], tier: AlOperatorTier, minScore: Double?) {
        let mappedTier = AlMutateTier(rawValue: tier.rawValue) ?? .experimental
        let config = AlMutationRunConfig(
            oracle: .proof,
            planOptions: AlPlanOptions(
                tier: mappedTier,
                domains: [.logic, .memory],
                subsumption: .minimal,
                maxMutantsPerFunction: 8
            ),
            proveEquivalence: true
        )
        let report = AlMutationEngine.run(filePaths: paths, config: config)
        print(AlMutationReporter.render(report, format: .text))
        let eval = AlMutationQualityGate(minimumScore: minScore).evaluate(current: report)
        if !eval.passed {
            for f in eval.failures { writeStderr("mutation quality gate failed: \(f)\n") }
            exit(1)
        }
    }

    private static func runAGXAuditGate(paths: [String], arch: String, platform: MetalPlatform?) {
        for path in paths {
            guard let src = try? String(contentsOfFile: path, encoding: .utf8),
                let parsed = try? Parser.parse(src)
            else { continue }
            let checked = Checker.check(ModuleLoader.resolve(parsed, filePath: path))
            if let rep = try? MetalAIRToolchain.auditAGX(checked, arch: arch, platform: platform) {
                print(rep.formatText())
            }
        }
    }

    private static func runANEAuditGate(paths: [String], arch: String) {
        for path in paths {
            guard let src = try? String(contentsOfFile: path, encoding: .utf8),
                let parsed = try? Parser.parse(src)
            else { continue }
            let checked = Checker.check(ModuleLoader.resolve(parsed, filePath: path))
            if let rep = try? ANEToolchain.auditANE(checked, arch: arch) {
                print(rep.formatText())
            }
        }
    }

    /// `al audit <dir> --sendable`: the public types that do not state `Sendable`, and whether they could.
    private static func runSendableAudit(_ targetPath: String) {
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: targetPath, isDirectory: &isDir)
        let paths = exists && isDir.boolValue ? collectAuditAlFiles(in: targetPath) : [targetPath]
        for path in paths.sorted() {
            guard let src = try? String(contentsOfFile: path, encoding: .utf8),
                let parsed = try? Parser.parse(src)
            else { continue }
            let audit = Checker.auditSendable(Checker.check(ModuleLoader.resolve(parsed, filePath: path)))
            for name in audit.candidates {
                if let held = audit.addressHolders[name] {
                    print("address   \(path): \(name) — holds an address as u64: \(held.joined(separator: ", "))")
                } else {
                    print("candidate \(path): \(name)")
                }
            }
            for (name, why) in audit.blocked.sorted(by: { $0.key < $1.key }) {
                print("blocked   \(path): \(name) — \(why)")
            }
            for name in audit.generic { print("generic   \(path): \(name)") }
        }
    }

    private static func collectAuditAlFiles(in dirPath: String) -> [String] {
        collectAlFiles(in: dirPath)
    }
}
