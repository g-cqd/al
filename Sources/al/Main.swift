internal import AlCheck
internal import AlEmitArm64
internal import AlEmitC
internal import AlEmitLLVM
internal import AlEmitObject
internal import AlEmitWasm
internal import AlEmitX86_64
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
        if cmd == "lsp" {
            let code = await AlLanguageService.runStandardStreams()
            exit(code)
        }
        if cmd == "pkg" {
            runPackageCommand(Array(args.dropFirst()))
            return
        }
        if cmd == "doc" {
            runDocCommand(Array(args.dropFirst()))
            return
        }
        if cmd == "dev" {
            runDevCommand(Array(args.dropFirst()))
            return
        }
        if cmd == "coverage" {
            runCoverageCommand(Array(args.dropFirst()))
            return
        }
        if cmd == "audit" {
            runAuditCommand(Array(args.dropFirst()))
            return
        }
        if cmd == "mutate" {
            runMutateCommand(Array(args.dropFirst()))
            return
        }
        if cmd == "selfhost" {
            runSelfHostCommand(Array(args.dropFirst()))
            return
        }

        guard args.count >= 2 else {
            printUsage()
            exit(1)
        }
        if cmd == "test" || cmd == "lint", isDirectory(args[1]) {
            runDirectoryCommand(cmd: cmd, dirPath: args[1], filter: optionValue(args, flag: "--filter"))
            return
        }
        runSingleFile(cmd: cmd, filePath: args[1], args: args)
    }

    private static func isDirectory(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    private static func runDirectoryCommand(cmd: String, dirPath: String, filter: String? = nil) {
        let files = collectAlFiles(in: dirPath)
        var totalTests = 0
        var totalPassed = 0
        var totalObligations = 0
        var anyFailure = false

        for file in files {
            guard let source = try? String(contentsOfFile: file, encoding: .utf8) else { continue }
            do {
                let parsed = try Parser.parse(source)
                if cmd == "lint" {
                    let violations = AlLinter.lint(source: source, module: parsed)
                    if violations.isEmpty {
                        print("[LINT OK] \(file)")
                    } else {
                        anyFailure = true
                        for v in violations { writeStderr("lint [\(v.rule)] \(file): \(v.message)\n") }
                    }
                    continue
                }
                let (mod, importDiags) = ModuleLoader.resolveWithDiagnostics(parsed, filePath: file)
                guard importDiags.isEmpty else {
                    anyFailure = true
                    for d in importDiags { writeStderr("import error (\(file)): \(d.message)\n") }
                    continue
                }
                let checked = Checker.check(mod)
                guard checked.isValid else {
                    anyFailure = true
                    writeStderr("check failed: \(file)\n")
                    continue
                }
                let report = Verifier.verify(checked)
                totalObligations += report.receipts.reduce(0) { $0 + $1.obligationsChecked }
                guard report.allProven else {
                    anyFailure = true
                    writeStderr("verify failed: \(file)\n")
                    continue
                }
                let outcomes = try AlTestRunner.runTests(checked, filter: filter)
                for item in outcomes {
                    totalTests += 1
                    if item.passed { totalPassed += 1 } else { anyFailure = true }
                    print(
                        "[\(item.passed ? "PASS" : "FAIL")] \(item.traitSummary)\(file) :: \(item.name) (\(item.durationMicros) us)"
                    )
                }
            } catch {
                anyFailure = true
                writeStderr("al error (\(file)): \(error)\n")
            }
        }
        if cmd == "test" {
            print(
                "summary: \(totalPassed)/\(totalTests) tests passed, \(totalObligations) FormalSAT obligations proven across \(files.count) files"
            )
        }
        if anyFailure { exit(1) }
    }

    private static func collectAlFiles(in dirPath: String) -> [String] {
        guard let enumerator = FileManager.default.enumerator(atPath: dirPath) else { return [] }
        var out: [String] = []
        while let rel = enumerator.nextObject() as? String {
            if rel.hasSuffix(".al") {
                out.append((dirPath as NSString).appendingPathComponent(rel))
            }
        }
        return out.sorted()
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
        let checked = Checker.check(mod)
        if !checked.isValid {
            for diag in checked.diagnostics {
                let scope = diag.functionName.map { " [\($0)]" } ?? ""
                writeStderr("check error\(scope): \(diag.message)\n")
            }
            exit(1)
        }
        if cmd == "check" {
            print("ok: \(mod.name.joined(separator: ".")) (\(mod.policy), \(checked.functionTypes.count) funs)")
            return
        }
        if cmd == "test" {
            try runTestCommand(checked: checked, filter: optionValue(args, flag: "--filter"))
            return
        }

        let report = Verifier.verify(checked)
        reportVerification(report, quietProven: cmd == "run")
        guard report.allProven else { exit(1) }
        if cmd == "verify" { return }
        if cmd == "run" {
            try runDirectArm64(checked: checked)
            return
        }
        guard cmd == "build" else {
            printUsage()
            exit(1)
        }
        try emitTarget(checked, filePath: filePath, args: args)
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

    private static func runTestCommand(checked: CheckedModule, filter: String? = nil) throws {
        guard Verifier.verify(checked).allProven else {
            writeStderr("test aborted: formal verification failed\n")
            exit(1)
        }
        let outcomes = try AlTestRunner.runTests(checked, filter: filter)
        var failed = 0
        for item in outcomes {
            print("[\(item.passed ? "PASS" : "FAIL")] \(item.traitSummary)\(item.name) (\(item.durationMicros) us)")
            if !item.passed { failed += 1 }
        }
        print("\(outcomes.count - failed)/\(outcomes.count) tests passed")
        if failed > 0 { exit(1) }
    }

    private static func reportVerification(_ report: ModuleVerificationReport, quietProven: Bool) {
        for rec in report.receipts {
            switch rec.status {
                case .proven:
                    if !quietProven {
                        let label: String =
                            switch rec.smtHash {
                                case "non-bv-deferred": "deferred (not modelled in bit-vectors, NOT formally proven)"
                                case "safe-runtime-bounds": "runtime-checked (safe policy, not formally proven)"
                                case "native-abi": "trusted (native FFI declaration)"
                                default: "proven"
                            }
                        print(
                            "\(label): \(rec.functionName) (\(rec.obligationsChecked) obligations, receipt: \(rec.smtHash))"
                        )
                    }
                case .counterexampleFound(let ob):
                    writeStderr("verify failed [\(rec.functionName)]: counterexample found for '\(ob)'\n")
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
              al <lex|check|lint|verify|test|run|build> <file.al> [--target arm64|x86_64|llvm|llvm-linux|macho|elf|wasm|c] [--debug] [--filter <pat>] [-o <output>]
              al dev <seam_file.al> [--once] [--freeze] [--symbol <fn>] [--args a,b,c]
              al coverage <file_or_dir> [--json] [--rtm]
              al audit <file_or_dir> [--export-smt <dir>] [--strict-ct] [--json]
              al selfhost <build|check|lint|emit-obj|regen-seed> [file.al] [-o out.o] [--elf64]
              al pkg <build|check|tree|init|sbom> <dir> [--target macho|elf|llvm|wasm|arm64|x86_64]
              al doc <dir_or_file> [-o <out_dir>] [--title <title>] [--home-url <url>] [--repo-url <url>]

            """
        )
    }
}
