internal import AlCheck
internal import AlDiagnostics
internal import AlEmitC
internal import AlEmitLLVM
internal import AlLSP
internal import AlLex
internal import AlLink
internal import AlLint
internal import AlPackage
internal import AlParse
internal import AlVerify
internal import Foundation

@main
struct AlCLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        #if os(macOS)
            if args.count >= 2, args[0] == "--internal-orc-worker", let resFD = Int32(args[1]) {
                AlTestRunner.runOrcWorkerLoop(resultFD: resFD)
            }
            let resolvedExe = Bundle.main.executablePath ?? CommandLine.arguments.first
            if let exePath = resolvedExe, FileManager.default.isExecutableFile(atPath: exePath) {
                AlTestRunner.orcWorkerExecutablePath = exePath
            }
            defer { AlTestRunner.shutdownOrcWorkerPool() }
        #endif
        guard !args.isEmpty else {
            if FileManager.default.fileExists(atPath: "src/lib.al") {
                runSingleFile(cmd: "run", filePath: "src/lib.al", args: ["run", "src/lib.al"])
                return
            }
            printUsage()
            exit(1)
        }

        if args.count == 1, args[0].hasSuffix(".al") {
            runSingleFile(cmd: "run", filePath: args[0], args: ["run", args[0]])
            return
        }

        let cmd = args[0]
        let certifyRUP = args.contains("--certify-rup") || args.contains("--certify")
        let noProofCache = args.contains("--no-proof-cache")
        let useProofCache = !noProofCache && !certifyRUP
        if noProofCache {
            ProofCache.shared.isEnabled = false
        }
        let proofCachePath = resolveProofCachePath()
        let wantsProofCache =
            cmd == "verify" || cmd == "test" || cmd == "build" || cmd == "run" || cmd == "doc"
            || cmd == "coverage" || cmd == "audit" || cmd == "obligations"
        if useProofCache && wantsProofCache {
            ProofCache.shared.load(fromPath: proofCachePath)
        }
        defer {
            if useProofCache && wantsProofCache, ProofCache.shared.stats.misses > 0 {
                try? ProofCache.shared.save(toPath: proofCachePath)
            }
        }

        if await dispatchSubcommand(cmd, rest: Array(args.dropFirst())) {
            return
        }

        guard let inputTarget = firstPositionalArgument(in: Array(args.dropFirst())) else {
            printUsage()
            exit(1)
        }
        if cmd == "test" || cmd == "lint" || cmd == "check" || cmd == "verify", isDirectory(inputTarget) {
            let sanitizeThread = parseSanitizeThread(args)
            let timeoutMs = parseTimeoutMs(args)
            let checkLeaks = args.contains("--check-leaks")
            runDirectoryCommand(
                cmd: cmd,
                dirPath: inputTarget,
                filter: optionValue(args, flag: "--filter"),
                proofCachePath: useProofCache ? proofCachePath : nil,
                certifyRUP: certifyRUP,
                allTargets: cmd == "check" && args.contains("--all-targets"),
                targetFacts: resolveTarget(forCommand: cmd, args: args),
                sanitizeThread: sanitizeThread,
                timeoutMs: timeoutMs,
                checkLeaks: checkLeaks
            )
            return
        }
        runSingleFile(cmd: cmd, filePath: inputTarget, args: args)
    }

    private static func firstPositionalArgument(in rest: [String]) -> String? {
        let flagsWithValues: Set<String> = [
            "-o", "--target", "--arch", "--filter", "--timeout", "--cache-dir", "--min-os", "--sanitize",
            "--format", "--baseline", "--update-baseline", "--accept", "--config", "--title"
        ]
        var i = 0
        while i < rest.count {
            let arg = rest[i]
            if flagsWithValues.contains(arg) {
                i += 2
                continue
            }
            if arg.hasPrefix("-") {
                i += 1
                continue
            }
            return arg
        }
        return nil
    }

    private static func dispatchSubcommand(_ cmd: String, rest: [String]) async -> Bool {
        switch cmd {
            case "lsp": exit(await AlLanguageService.runStandardStreams())
            case "pkg": runPackageCommand(rest)
            case "doc": runDocCommand(rest)
            case "dev": runDevCommand(rest)
            case "daemon": runDaemonCommand(rest)
            case "coverage": runCoverageCommand(rest)
            case "audit": runAuditCommand(rest)
            case "mutate": runMutateCommand(rest)
            case "deadcode": runDeadCodeCommand(rest)
            case "clones": runClonesCommand(rest)
            case "obligations": runObligationsCommand(rest)
            case "selfhost": runSelfHostCommand(rest)
            case "obfuscate": runObfuscateCommand(rest)
            case "style", "format", "fmt": runStyleCommand(subcommand: cmd, rest: rest)
            case "expand": runExpandCommand(rest)
            default: return false
        }
        return true
    }

    static func isDirectory(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    private static func runSingleFile(cmd: String, filePath: String, args: [String]) {
        guard let source = try? String(contentsOfFile: filePath, encoding: .utf8) else {
            writeStderr("al: cannot read '\(filePath)'\n")
            exit(1)
        }

        if cmd == "lex" {
            let res = Lexer.lex(source)
            print(
                "tokens: \(res.tokens.count), brace_pairs: \(res.braceJump.count), diagnostics: \(res.diagnostics.count)"
            )
            for diag in res.diagnostics { writeStderr("lex error @\(diag.offset): \(diag.message)\n") }
            return
        }

        do {
            try runPipeline(cmd: cmd, filePath: filePath, source: source, args: args)
        } catch {
            writeStderr("al error: \(error)\n")
            exit(1)
        }
    }

    private static func runPipeline(cmd: String, filePath: String, source: String, args: [String]) throws {
        let parsed = try Parser.parse(source)
        if cmd == "lint" {
            runLintCommand(source: source, mod: parsed)
            return
        }
        let (mod, importDiags) = ModuleLoader.resolveWithDiagnostics(parsed, filePath: filePath)
        if !importDiags.isEmpty {
            for d in importDiags { writeStderr("import error: \(d.message)\n") }
            exit(1)
        }
        if cmd == "check", args.contains("--all-targets") {
            runCheckAllTargets(module: mod, filePath: filePath)
            return
        }
        let checked = Checker.check(mod, target: resolveTarget(forCommand: cmd, args: args))
        if cmd == "check", usesFindingOptions(args) {
            // Structured reporting: SARIF/JSON, baselines, acceptances, @al:accept, --only-changed.
            reportFindings(
                checked.findings(file: filePath),
                tool: "check",
                files: [filePath],
                options: FindingOptions(args)
            )
            print("ok: \(mod.name.joined(separator: ".")) (\(mod.policy), \(checked.functionTypes.count) funs)")
            return
        }
        if !checked.isValid {
            for diag in checked.diagnostics {
                let scope = diag.functionName.map { " [\($0)]" } ?? ""
                let position = checked.location(of: diag).map { "\(filePath):\($0.line):\($0.column): " } ?? ""
                writeStderr("\(position)check error\(scope): \(diag.message)\n")
            }
            exit(1)
        }
        if cmd == "check" {
            print("ok: \(mod.name.joined(separator: ".")) (\(mod.policy), \(checked.functionTypes.count) funs)")
            return
        }
        let certifyRUP = args.contains("--certify-rup") || args.contains("--certify")
        let sanitizeThread = parseSanitizeThread(args)
        if cmd == "test" {
            try runTestCommand(
                checked: checked,
                source: source,
                filePath: filePath,
                filter: optionValue(args, flag: "--filter"),
                certifyRUP: certifyRUP,
                sanitizeThread: sanitizeThread,
                timeoutMs: parseTimeoutMs(args),
                checkLeaks: args.contains("--check-leaks")
            )
            return
        }

        let stepBudget = optionValue(args, flag: "--max-steps").flatMap(Int.init) ?? 1_000_000
        let report = Verifier.verify(checked, certifyRUP: certifyRUP, stepBudget: stepBudget)
        try writeVerifyReportIfRequested(report, args: args)
        reportVerification(report, quietProven: cmd == "run")
        guard report.allProven && (!certifyRUP || report.allRUPCertified) else { exit(1) }
        if cmd == "verify" { return }
        if cmd == "run" {
            if sanitizeThread {
                try runWithThreadSanitizer(checked: checked, filePath: filePath, args: args)
            } else {
                try runViaOrcJIT(checked: checked)
            }
            return
        }
        guard cmd == "build" else {
            printUsage()
            exit(1)
        }
        try emitTarget(checked, filePath: filePath, args: args, sanitizeThread: sanitizeThread, report: report)
    }

    private static func writeVerifyReportIfRequested(_ report: ModuleVerificationReport, args: [String]) throws {
        guard let reportPath = optionValue(args, flag: "--report") else { return }
        let json = report.toProfileReportJSON()
        if reportPath == "-" {
            print(json)
        } else {
            try Data(json.utf8).write(to: URL(fileURLWithPath: reportPath), options: .atomic)
        }
    }

    private static func runLintCommand(source: String, mod: ModuleFile) {
        let violations = AlLinter.lint(source: source, module: mod)
        if violations.isEmpty {
            print("lint ok: \(mod.name.joined(separator: ".")) (0 violations)")
            return
        }
        for v in violations {
            let sym = v.symbol.map { " [\($0)]" } ?? ""
            writeStderr("lint [\(v.rule)]\(sym): \(v.message)\n")
        }
        exit(1)
    }

    private static func reportVerification(_ report: ModuleVerificationReport, quietProven: Bool) {
        for receipt in report.receipts {
            // A constant is reported under the name the source gives it.
            let rec = (
                functionName: receipt.functionName.replacing("__const_", with: ""),
                obligationsChecked: receipt.obligationsChecked, status: receipt.status, smtHash: receipt.smtHash
            )
            switch rec.status {
                case .proven:
                    if !quietProven {
                        let label = rec.smtHash == "native-abi" ? "trusted (native FFI declaration)" : "proven"
                        print(
                            "\(label): \(rec.functionName) (\(rec.obligationsChecked) obligations, receipt: \(rec.smtHash))"
                        )
                    }
                case .deferred(let reason):
                    if report.policy >= .proven {
                        writeStderr(
                            "verify deferred [\(rec.functionName)]: \(reason) (unproven under '\(report.policy)' policy)\n"
                        )
                    } else if !quietProven {
                        print("deferred (\(reason)): \(rec.functionName) (runtime-checked, not formally proven)")
                    }
                case .counterexampleFound(let ob):
                    if receipt.counterexampleModel.isEmpty {
                        writeStderr("verify failed [\(rec.functionName)]: counterexample found for '\(ob)'\n")
                    } else {
                        let assignments = receipt.counterexampleModel.keys.sorted()
                            .compactMap { k in receipt.counterexampleModel[k].map { "\(k)=\($0)" } }
                            .joined(separator: ", ")
                        writeStderr(
                            "verify failed [\(rec.functionName)]: counterexample found for '\(ob)' (\(assignments))\n"
                        )
                    }
                case .solverError(let err):
                    writeStderr("verify error [\(rec.functionName)]: \(err)\n")
            }
        }
    }

    static func writeStderr(_ message: String) {
        FileHandle.standardError.write(Data(message.utf8))
    }

    static func optionValue(_ args: [String], flag: String) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }

    private static func printUsage() {
        writeStderr(
            """
            usage:
              al <lex|check|lint|verify|test|run|build> <file.al> [--target arm64|x86_64|llvm|llvm-linux|macho|elf|wasm|c] [--debug] [--sanitize=thread] [--filter <pat>] [-o <output>]
              al dev <seam_file.al> [--once] [--freeze] [--symbol <fn>] [--args a,b,c]
              al coverage <file_or_dir> [--json] [--rtm]
              al audit <file_or_dir> [--export-smt <dir>] [--strict-ct] [--json]
              al check <file.al> [--format text|json|sarif] [--baseline f] [--write-baseline f] [--accepted f] [--only-changed <ref>]
              al deadcode <file_or_dir>... [--dead-stores] [--format text|json|sarif] [--baseline f] [--write-baseline f] [--accepted f] [--only-changed <ref>]
              al clones <file_or_dir>... [--min-tokens N] [--exact-only] [--format text|json|sarif] [--baseline f] [--write-baseline f] [--accepted f] [--only-changed <ref>]
              al obligations <file_or_dir>... [--no-dead-stores] [--format text|json|sarif] [--baseline f] [--write-baseline f] [--accepted f] [--only-changed <ref>]
              al selfhost <build|check|lint|emit-obj|regen-seed> [file.al] [-o out.o] [--elf64]
              al style <check|format|lint|fix> [-i|--in-place] [--check] [--strict] [--config <file>] <file_or_dir>...
              al format [-i|--in-place] [--check] [--config <file>] <file_or_dir>...
              al pkg <build|check|tree|init|sbom> <dir> [--target macho|elf|llvm|wasm|arm64|x86_64]
              al doc <dir_or_file> [-o <out_dir>] [--title <title>] [--home-url <url>] [--repo-url <url>]

            """
        )
    }
}
