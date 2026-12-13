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
            writeStderr("usage: al audit <file_or_dir> [--export-smt <dir>] [--strict-ct] [--json]\n")
            exit(1)
        }
        let asJSON = args.contains("--json")
        let strictCT = args.contains("--strict-ct")
        let runAGX = args.contains("--agx")
        let agxArch = optionValue(args, flag: "--arch") ?? "applegpu_g15g"
        let runMutate = args.contains("--mutate")
        let mutTier =
            optionValue(args, flag: "--operator-tier").flatMap(AlOperatorTier.init(rawValue:)) ?? .experimental
        let minMutScore = optionValue(args, flag: "--minimum-score").flatMap(Double.init)
        let exportSMTDir = optionValue(args, flag: "--export-smt")
        let externalSolver = optionValue(args, flag: "--external-solver")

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
            do {
                print(try report.encodeJSON())
            } catch {
                writeStderr("al audit json error: \(error)\n")
                exit(1)
            }
        } else {
            print(report.formatText())
            if let dir = exportSMTDir {
                print("exported \(report.totalExportedVCs) standalone SMT-LIB2 VC files to \(dir)")
                if let solver = externalSolver {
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
                for v in ctViolations {
                    writeStderr("CT IR violation [\(v.functionName)]: \(v.reason)\n")
                }
            }
            if runMutate {
                runMutationGate(paths: paths, tier: mutTier, minScore: minMutScore)
            }
            if runAGX {
                runAGXAuditGate(paths: paths, arch: agxArch)
            }
        }

        if strictCT && !ctViolations.isEmpty {
            exit(1)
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

    private static func runAGXAuditGate(paths: [String], arch: String) {
        for path in paths {
            guard let src = try? String(contentsOfFile: path, encoding: .utf8),
                let parsed = try? Parser.parse(src)
            else { continue }
            let checked = Checker.check(ModuleLoader.resolve(parsed, filePath: path))
            if let rep = try? MetalAIRToolchain.auditAGX(checked, arch: arch) {
                print(rep.formatText())
            }
        }
    }

    private static func collectAuditAlFiles(in dirPath: String) -> [String] {
        guard let enumerator = FileManager.default.enumerator(atPath: dirPath) else { return [] }
        var out: [String] = []
        while let rel = enumerator.nextObject() as? String {
            if rel.hasSuffix(".al") {
                out.append((dirPath as NSString).appendingPathComponent(rel))
            }
        }
        return out.sorted()
    }
}
