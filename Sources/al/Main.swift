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

        guard args.count >= 2 else {
            printUsage()
            exit(1)
        }
        if cmd == "test" || cmd == "lint", isDirectory(args[1]) {
            runDirectoryCommand(cmd: cmd, dirPath: args[1])
            return
        }
        runSingleFile(cmd: cmd, filePath: args[1], args: args)
    }

    private static func isDirectory(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    private static func runDirectoryCommand(cmd: String, dirPath: String) {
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
                        for v in violations { fputs("lint [\(v.rule)] \(file): \(v.message)\n", stderr) }
                    }
                    continue
                }
                let mod = ModuleLoader.resolve(parsed, filePath: file)
                let checked = Checker.check(mod)
                guard checked.isValid else {
                    anyFailure = true
                    fputs("check failed: \(file)\n", stderr)
                    continue
                }
                let report = Verifier.verify(checked)
                totalObligations += report.receipts.reduce(0) { $0 + $1.obligationsChecked }
                guard report.allProven else {
                    anyFailure = true
                    fputs("verify failed: \(file)\n", stderr)
                    continue
                }
                let outcomes = try AlTestRunner.runTests(checked)
                for item in outcomes {
                    totalTests += 1
                    if item.passed { totalPassed += 1 } else { anyFailure = true }
                    print(
                        "[\(item.passed ? "PASS" : "FAIL")] \(item.traitSummary)\(file) :: \(item.name) (\(item.durationMicros) us)"
                    )
                }
            } catch {
                anyFailure = true
                fputs("al error (\(file)): \(error)\n", stderr)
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
            fputs("al: cannot read '\(filePath)'\n", stderr)
            exit(1)
        }

        if cmd == "lex" {
            let res = Lexer.lex(source)
            print(
                "tokens: \(res.tokens.count), brace_pairs: \(res.braceJump.count), diagnostics: \(res.diagnostics.count)"
            )
            for diag in res.diagnostics { fputs("lex error @\(diag.offset): \(diag.message)\n", stderr) }
            return
        }

        do {
            try runPipeline(cmd: cmd, filePath: filePath, source: source, args: args)
        } catch {
            fputs("al error: \(error)\n", stderr)
            exit(1)
        }
    }

    private static func runPackageCommand(_ args: [String]) {
        guard args.count >= 2, args[0] == "build" else {
            fputs("usage: al pkg build <dir> [--target macho|elf|llvm|wasm|arm64|x86_64]\n", stderr)
            exit(1)
        }
        let target = optionValue(args, flag: "--target") ?? "macho"
        do {
            let res = try PackageBuilder.build(packageDir: args[1], target: target)
            for entry in res.entries {
                let state = entry.cacheHit ? "cached" : "built"
                print(
                    "[\(state)] \(entry.name)@\(entry.version) (\(entry.artifactBytes)B, hash: \(entry.contentHash.prefix(12)))"
                )
            }
            print("lockfile: \(res.lockfilePath)")
        } catch {
            fputs("al pkg error: \(error.message)\n", stderr)
            exit(1)
        }
    }

    private static func runPipeline(cmd: String, filePath: String, source: String, args: [String]) throws {
        let parsed = try Parser.parse(source)
        if cmd == "lint" {
            runLintCommand(source: source, mod: parsed)
            return
        }
        let mod = ModuleLoader.resolve(parsed, filePath: filePath)
        let checked = Checker.check(mod)
        if !checked.isValid {
            for diag in checked.diagnostics {
                let scope = diag.functionName.map { " [\($0)]" } ?? ""
                fputs("check error\(scope): \(diag.message)\n", stderr)
            }
            exit(1)
        }
        if cmd == "check" {
            print("ok: \(mod.name.joined(separator: ".")) (\(mod.policy), \(checked.functionTypes.count) funs)")
            return
        }
        if cmd == "test" {
            try runTestCommand(checked: checked)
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
        try emitTarget(checked, args: args)
    }

    private static func runLintCommand(source: String, mod: ModuleFile) {
        let violations = AlLinter.lint(source: source, module: mod)
        if violations.isEmpty {
            print("lint ok: \(mod.name.joined(separator: ".")) (0 violations)")
            return
        }
        for v in violations {
            let sym = v.symbol.map { " [\($0)]" } ?? ""
            fputs("lint [\(v.rule)]\(sym): \(v.message)\n", stderr)
        }
        exit(1)
    }

    private static func runTestCommand(checked: CheckedModule) throws {
        guard Verifier.verify(checked).allProven else {
            fputs("test aborted: formal verification failed\n", stderr)
            exit(1)
        }
        let outcomes = try AlTestRunner.runTests(checked)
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
                        print(
                            "proven: \(rec.functionName) (\(rec.obligationsChecked) obligations, receipt: \(rec.smtHash))"
                        )
                    }
                case .counterexampleFound(let ob):
                    fputs("verify failed [\(rec.functionName)]: counterexample found for '\(ob)'\n", stderr)
                case .solverError(let err):
                    fputs("verify error [\(rec.functionName)]: \(err)\n", stderr)
            }
        }
    }

    private static func runDirectArm64(checked: CheckedModule) throws {
        #if arch(arm64) && os(macOS)
            let code = try Arm64ModuleRunner.runMain(try Arm64Emitter.emit(checked))
            if code != 0 { exit(code) }
        #else
            fputs("al run: direct ARM64 JIT runner requires macOS arm64\n", stderr)
            exit(1)
        #endif
    }

    private static func emitTarget(_ checked: CheckedModule, args: [String]) throws {
        let target = optionValue(args, flag: "--target") ?? "arm64"
        let outPath = optionValue(args, flag: "-o")

        switch target {
            case "arm64":
                let armMod = try Arm64Emitter.emit(checked)
                try writeOrPrint(
                    bytes: armMod.functions.flatMap(\.bytes),
                    text: armMod.formatDisassembly(),
                    label: "ARM64+NEON",
                    outPath: outPath
                )
            case "x86_64":
                let x64Mod = try X64Emitter.emit(checked)
                try writeOrPrint(
                    bytes: x64Mod.functions.flatMap(\.bytes),
                    text: x64Mod.formatDisassembly(),
                    label: "x86-64+AVX2",
                    outPath: outPath
                )
            case "llvm":
                let ir = LLVMEmitter.emit(checked)
                try writeOrPrint(bytes: Array(ir.utf8), text: ir, label: "LLVM IR", outPath: outPath)
            case "macho":
                let obj = MachOObjectEmitter.emit(try Arm64Emitter.emit(checked))
                try writeBinary(obj, defaultPath: "out.o", label: "Mach-O arm64 .o", outPath: outPath)
            case "elf":
                let obj = Elf64ObjectEmitter.emit(try X64Emitter.emit(checked))
                try writeBinary(obj, defaultPath: "out.o", label: "ELF64 x86-64 .o", outPath: outPath)
            case "wasm":
                let wasmBytes = try WasmEmitter.emit(checked)
                try writeBinary(wasmBytes, defaultPath: "out.wasm", label: "WASM", outPath: outPath)
            case "c":
                let cSource = CEmitter.emit(checked)
                try writeOrPrint(bytes: Array(cSource.utf8), text: cSource, label: "C11", outPath: outPath)
            default:
                fputs("al: unknown target '\(target)' (expected arm64|x86_64|llvm|macho|elf|wasm|c)\n", stderr)
                exit(1)
        }
    }

    private static func writeOrPrint(bytes: [UInt8], text: String, label: String, outPath: String?) throws {
        if let outPath {
            try Data(bytes).write(to: URL(fileURLWithPath: outPath))
            print("emitted \(label) -> \(outPath) (\(bytes.count) bytes)")
        } else {
            print(text)
        }
    }

    private static func writeBinary(_ bytes: [UInt8], defaultPath: String, label: String, outPath: String?) throws {
        let dest = outPath ?? defaultPath
        try Data(bytes).write(to: URL(fileURLWithPath: dest))
        print("emitted \(label) -> \(dest) (\(bytes.count) bytes)")
    }

    private static func optionValue(_ args: [String], flag: String) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }

    private static func printUsage() {
        fputs(
            """
            usage:
              al <lex|check|lint|verify|test|run|build> <file.al> [--target arm64|x86_64|llvm|macho|elf|wasm|c] [-o <output>]
              al pkg build <dir> [--target macho|elf|llvm|wasm|arm64|x86_64]
            """,
            stderr
        )
    }
}
