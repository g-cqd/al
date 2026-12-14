internal import AemiJSON
internal import AlCheck
internal import AlMutate
internal import AlParse
internal import Foundation

extension AlCLI {
    static func runMutateCommand(_ args: [String]) {
        guard let sub = args.first else {
            printMutateUsage()
            exit(1)
        }
        let rest = Array(args.dropFirst())
        switch sub {
            case "plan": runMutatePlan(rest)
            case "run": runMutateRun(rest)
            case "analyze": runMutateAnalyze(rest)
            case "accept": runMutateAccept(rest)
            case "clean": runMutateClean(rest)
            default:
                writeStderr("unknown mutate subcommand '\(sub)'\n")
                printMutateUsage()
                exit(1)
        }
    }

    private static func printMutateUsage() {
        writeStderr(
            """
            usage:
              al mutate plan <path...> [--operator-tier stable|standard|experimental] [--domain logic,security,memory,spec] [--subsumption minimal|none] [--diff-base <ref>] [--function <name>] [--format text|json]
              al mutate run <path...> [--oracle proof|test|both] [--operator-tier ...] [--domain ...] [--subsumption minimal|none] [--prove-equivalence] [--no-prove-equivalence] [--diff-base <ref>] [--only-id <id>] [--function <name>] [--timeout-ms <ms>] [--result-store <dir>] [--accepted <file>] [--output <run.json>] [--format text|json|agent|github-summary|html|sarif] [--minimum-score <pct>] [--minimum-proof-score <pct>] [--maximum-score-drop <pp> --baseline <run.json>] [--gate new-survivors] [--strict] [--no-dependent-tests]
              al mutate analyze --results <run.json> [--format text|json|agent|github-summary|html|sarif]
              al mutate accept <mutant-id> --from <run.json> --reason "<text>" [--accepted .al-mutate-accepted.json]
              al mutate clean [--result-store .al-mutate-cache]

            """
        )
    }

    private struct MutatePlanSiteJSON: Encodable {
        let id: String
        let file: String
        let line: Int
        let column: Int
        let function: String
        let rule: String
        let domain: String
        let tier: String
        let description: String
    }

    private struct MutatePlanPayloadJSON: Encodable {
        let totalSites: Int
        let subsumed: Int
        let truncated: Int
        let sites: [MutatePlanSiteJSON]
    }

    private struct PlanTotals {
        let sites: Int
        let subsumed: Int
        let truncated: Int
        let files: Int
    }

    private static func printPlan(
        asJSON: Bool,
        totals: PlanTotals,
        entries: [MutatePlanSiteJSON],
        lines: [String]
    ) {
        if asJSON {
            let payload = MutatePlanPayloadJSON(
                totalSites: totals.sites,
                subsumed: totals.subsumed,
                truncated: totals.truncated,
                sites: entries
            )
            var encoder = AemiJSON.JSONEncoder()
            encoder.prettyPrinted = true
            encoder.options.keyOrder = .sorted
            if let data = try? encoder.encode(payload) {
                print(String(decoding: data, as: UTF8.self))
            }
        } else {
            print(
                "al mutate plan: \(totals.sites) sites across \(totals.files) file(s) (\(totals.subsumed) subsumed"
                    + (totals.truncated > 0 ? ", \(totals.truncated) over --max-per-function not planned)" : ")")
            )
            for line in lines { print(line) }
        }
    }

    private static func runMutatePlan(_ args: [String]) {
        let paths = collectMutateTargetFiles(from: args)
        guard !paths.isEmpty else {
            writeStderr("usage: al mutate plan <file-or-dir...>\n")
            exit(1)
        }
        let opts = parsePlanOptions(args)
        let diffBase = optionValue(args, flag: "--diff-base")
        let asJSON = optionValue(args, flag: "--format") == "json" || args.contains("--json")

        var totalSites = 0
        var totalSubsumed = 0
        var totalTruncated = 0
        var jsonEntries: [MutatePlanSiteJSON] = []
        var textLines: [String] = []

        var unanalyzed: [AlUnanalyzedFile] = []
        for path in paths {
            let resolved: ModuleFile
            do {
                resolved = try AlMutationEngine.loadModule(path: path).resolved
            } catch {
                unanalyzed.append(error)
                continue
            }
            let changed = diffBase.flatMap { AlGitDiffScope.changedLines(for: path, diffBase: $0) }
            let fileOpts = AlPlanOptions(
                tier: opts.tier,
                domains: opts.domains,
                allowedRules: opts.allowedRules,
                subsumption: opts.subsumption,
                maxMutantsPerFunction: opts.maxMutantsPerFunction,
                functionFilter: opts.functionFilter,
                onlyID: opts.onlyID,
                changedLines: changed
            )
            let plan = AlMutationPlanner.plan(resolvedModule: resolved, filePath: path, options: fileOpts)
            totalSites += plan.sites.count
            totalSubsumed += plan.subsumedCount
            totalTruncated += plan.truncatedCount
            for s in plan.sites {
                if asJSON {
                    jsonEntries.append(
                        MutatePlanSiteJSON(
                            id: s.id,
                            file: s.filePath,
                            line: s.line,
                            column: s.column,
                            function: s.functionName,
                            rule: s.rule.rawValue,
                            domain: s.domain.rawValue,
                            tier: s.tier.rawValue,
                            description: s.description
                        )
                    )
                } else {
                    textLines.append(
                        "  [\(s.id)] \(s.filePath):\(s.line):\(s.column) \(s.functionName) (\(s.rule.rawValue)): \(s.description)"
                    )
                }
            }
        }

        printPlan(
            asJSON: asJSON,
            totals: PlanTotals(
                sites: totalSites,
                subsumed: totalSubsumed,
                truncated: totalTruncated,
                files: paths.count
            ),
            entries: jsonEntries,
            lines: textLines
        )
        for file in unanalyzed {
            writeStderr("not analyzed: \(file.path): \(file.reason)\n")
        }
        if !unanalyzed.isEmpty { exit(1) }
    }

    private static func runMutateRun(_ args: [String]) {
        let paths = collectMutateTargetFiles(from: args)
        guard !paths.isEmpty else {
            writeStderr("usage: al mutate run <file-or-dir...>\n")
            exit(1)
        }
        let oracle = optionValue(args, flag: "--oracle").flatMap(AlOracleMode.init(rawValue:)) ?? .both
        let planOpts = parsePlanOptions(args)
        let proveEq = !args.contains("--no-prove-equivalence")
        let timeoutMs = optionValue(args, flag: "--timeout-ms").flatMap(Int.init) ?? 30_000
        let batchLimit = optionValue(args, flag: "--batch-limit").flatMap(Int.init) ?? 256
        let storePath = optionValue(args, flag: "--result-store")
        let acceptedPath =
            optionValue(args, flag: "--accepted")
            ?? (FileManager.default.fileExists(atPath: ".al-mutate-accepted.json") ? ".al-mutate-accepted.json" : nil)
        let diffBase = optionValue(args, flag: "--diff-base")
        let outputPath = optionValue(args, flag: "--output")
        let format =
            optionValue(args, flag: "--format").flatMap(AlMutationReportFormat.init(rawValue:))
            ?? (args.contains("--json") ? .json : .text)

        let config = AlMutationRunConfig(
            oracle: oracle,
            planOptions: planOpts,
            proveEquivalence: proveEq,
            batchLimit: batchLimit,
            timeoutMs: timeoutMs,
            storePath: storePath,
            acceptedPath: acceptedPath,
            diffBase: diffBase,
            dependentTests: !args.contains("--no-dependent-tests")
        )
        let report = AlMutationEngine.run(filePaths: paths, config: config)

        if let outputPath {
            let jsonText = AlMutationReporter.render(report, format: .json)
            do {
                try jsonText.write(toFile: outputPath, atomically: true, encoding: .utf8)
            } catch {
                writeStderr("failed writing run report to '\(outputPath)': \(error)\n")
                exit(1)
            }
        }

        print(AlMutationReporter.render(report, format: format))

        let gate = AlMutationQualityGate(
            minimumScore: optionValue(args, flag: "--minimum-score").flatMap(Double.init),
            minimumProofScore: optionValue(args, flag: "--minimum-proof-score").flatMap(Double.init),
            maximumScoreDrop: optionValue(args, flag: "--maximum-score-drop").flatMap(Double.init),
            failOnNewSurvivors: optionValue(args, flag: "--gate") == "new-survivors",
            strict: args.contains("--strict")
        )
        var baseline: AlMutationRunReport?
        if let basePath = optionValue(args, flag: "--baseline") {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: basePath)),
                let decoded = try? AemiJSON.JSONDecoder().decode(AlMutationRunReport.self, from: data)
            else {
                writeStderr("failed reading baseline report '\(basePath)'\n")
                exit(1)
            }
            baseline = decoded
        }
        let eval = gate.evaluate(current: report, baseline: baseline)
        if !eval.passed {
            for f in eval.failures { writeStderr("quality gate failed: \(f)\n") }
            exit(1)
        }
    }

    private static func runMutateAnalyze(_ args: [String]) {
        guard let resultsPath = optionValue(args, flag: "--results"),
            let data = try? Data(contentsOf: URL(fileURLWithPath: resultsPath)),
            let report = try? AemiJSON.JSONDecoder().decode(AlMutationRunReport.self, from: data)
        else {
            writeStderr(
                "usage: al mutate analyze --results <run.json> [--format text|json|agent|github-summary|html|sarif]\n"
            )
            exit(1)
        }
        let format = optionValue(args, flag: "--format").flatMap(AlMutationReportFormat.init(rawValue:)) ?? .text
        print(AlMutationReporter.render(report, format: format))
    }

    private static func runMutateAccept(_ args: [String]) {
        guard let mutantID = args.first, !mutantID.hasPrefix("--"),
            let fromPath = optionValue(args, flag: "--from"),
            let reason = optionValue(args, flag: "--reason"), !reason.isEmpty
        else {
            writeStderr(
                "usage: al mutate accept <mutant-id> --from <run.json> --reason \"<text>\" [--accepted .al-mutate-accepted.json]\n"
            )
            exit(1)
        }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: fromPath)),
            let report = try? AemiJSON.JSONDecoder().decode(AlMutationRunReport.self, from: data),
            let outcome = report.outcomes.first(where: { $0.id == mutantID })
        else {
            writeStderr("mutant '\(mutantID)' not found in '\(fromPath)'\n")
            exit(1)
        }
        let accPath = optionValue(args, flag: "--accepted") ?? ".al-mutate-accepted.json"
        var file = AlAcceptedMutantsFile.load(from: accPath)
        let entry = AlAcceptedMutantEntry(
            id: outcome.id,
            anchor: AlMutationAnchor(
                filePath: outcome.filePath,
                functionName: outcome.functionName,
                rule: outcome.rule,
                line: outcome.line,
                original: outcome.original,
                replacement: outcome.replacement
            ),
            reason: reason
        )
        file.addOrUpdate(entry)
        do {
            try file.save(to: accPath)
            print("accepted mutant [\(outcome.id)] in \(accPath)")
        } catch {
            writeStderr("failed saving '\(accPath)': \(error)\n")
            exit(1)
        }
    }

    private static func runMutateClean(_ args: [String]) {
        let storePath = optionValue(args, flag: "--result-store") ?? ".al-mutate-cache"
        do {
            try AlMutationStore.clean(at: storePath)
            print("cleaned mutation cache at \(storePath)")
        } catch {
            writeStderr("failed cleaning '\(storePath)': \(error)\n")
            exit(1)
        }
    }

    private static func parsePlanOptions(_ args: [String]) -> AlPlanOptions {
        let tier = optionValue(args, flag: "--operator-tier").flatMap(AlMutateTier.init(rawValue:)) ?? .standard
        let subsumption =
            optionValue(args, flag: "--subsumption").flatMap(AlSubsumptionMode.init(rawValue:)) ?? .minimal
        let maxPerFn = optionValue(args, flag: "--max-per-function").flatMap(Int.init) ?? 32
        var domains = Set(AlMutationDomain.allCases)
        if let rawDomains = optionValue(args, flag: "--domain") {
            let parsed = rawDomains.split(separator: ",").compactMap { AlMutationDomain(rawValue: String($0)) }
            if !parsed.isEmpty { domains = Set(parsed) }
        }
        var allowedRules: Set<AlMutateRule>?
        if let rawOps = optionValue(args, flag: "--operators") {
            let parsed = rawOps.split(separator: ",").compactMap { AlMutateRule(rawValue: String($0)) }
            if !parsed.isEmpty { allowedRules = Set(parsed) }
        }
        return AlPlanOptions(
            tier: tier,
            domains: domains,
            allowedRules: allowedRules,
            subsumption: subsumption,
            maxMutantsPerFunction: maxPerFn,
            functionFilter: optionValue(args, flag: "--function"),
            onlyID: optionValue(args, flag: "--only-id")
        )
    }

    private static func collectMutateTargetFiles(from args: [String]) -> [String] {
        let flagsWithValue: Set<String> = [
            "--oracle", "--operator-tier", "--domain", "--operators", "--subsumption",
            "--diff-base", "--only-id", "--function", "--timeout-ms", "--batch-limit",
            "--result-store", "--accepted", "--output", "--format", "--minimum-score",
            "--minimum-proof-score", "--maximum-score-drop", "--baseline", "--gate",
            "--max-per-function", "--results", "--from", "--reason"
        ]
        var rawTargets: [String] = []
        var i = 0
        while i < args.count {
            let a = args[i]
            if flagsWithValue.contains(a) {
                i += 2
                continue
            }
            if a.hasPrefix("--") {
                i += 1
                continue
            }
            rawTargets.append(a)
            i += 1
        }
        var out: [String] = []
        for target in rawTargets {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: target, isDirectory: &isDir), isDir.boolValue {
                out.append(contentsOf: collectAlFiles(in: target))
            } else if target.hasSuffix(".al") {
                out.append(target)
            }
        }
        return Array(Set(out)).sorted()
    }
}
