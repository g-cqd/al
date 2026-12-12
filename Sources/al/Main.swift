internal import AlCheck
internal import AlEmitArm64
internal import AlEmitC
internal import AlEmitWasm
internal import AlLex
internal import AlParse
internal import AlVerify
internal import Foundation

@main
struct AlCLI {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard args.count >= 2 else {
            printUsage()
            exit(1)
        }
        let cmd = args[0]
        let filePath = args[1]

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
            try runPipeline(cmd: cmd, source: source, args: args)
        } catch {
            fputs("al error: \(error)\n", stderr)
            exit(1)
        }
    }

    private static func runPipeline(cmd: String, source: String, args: [String]) throws {
        let mod = try Parser.parse(source)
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

        let report = Verifier.verify(checked)
        for rec in report.receipts {
            switch rec.status {
                case .proven:
                    print(
                        "proven: \(rec.functionName) (\(rec.obligationsChecked) obligations, receipt: \(rec.smtHash))"
                    )
                case .counterexampleFound(let ob):
                    fputs("verify failed [\(rec.functionName)]: counterexample found for '\(ob)'\n", stderr)
                case .solverError(let err):
                    fputs("verify error [\(rec.functionName)]: \(err)\n", stderr)
            }
        }
        guard report.allProven else { exit(1) }
        if cmd == "verify" { return }
        guard cmd == "build" else {
            printUsage()
            exit(1)
        }

        try emitTarget(checked, args: args)
    }

    private static func emitTarget(_ checked: CheckedModule, args: [String]) throws {
        let target = optionValue(args, flag: "--target") ?? "arm64"
        let outPath = optionValue(args, flag: "-o")

        switch target {
            case "arm64":
                let armMod = try Arm64Emitter.emit(checked)
                if let outPath {
                    let allBytes = armMod.functions.flatMap(\.bytes)
                    try Data(allBytes).write(to: URL(fileURLWithPath: outPath))
                    print("emitted ARM64+NEON -> \(outPath) (\(allBytes.count) bytes)")
                } else {
                    print(armMod.formatDisassembly())
                }
            case "wasm":
                let wasmBytes = try WasmEmitter.emit(checked)
                let dest = outPath ?? "out.wasm"
                try Data(wasmBytes).write(to: URL(fileURLWithPath: dest))
                print("emitted WASM -> \(dest) (\(wasmBytes.count) bytes)")
            case "c":
                let cSource = CEmitter.emit(checked)
                if let outPath {
                    try cSource.write(toFile: outPath, atomically: true, encoding: .utf8)
                    print("emitted C11 -> \(outPath) (\(cSource.utf8.count) bytes)")
                } else {
                    print(cSource)
                }
            default:
                fputs("al: unknown target '\(target)' (expected 'arm64', 'wasm', or 'c')\n", stderr)
                exit(1)
        }
    }

    private static func optionValue(_ args: [String], flag: String) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }

    private static func printUsage() {
        fputs("usage: al <lex|check|verify|build> <file.al> [--target arm64|wasm|c] [-o <output>]\n", stderr)
    }
}
