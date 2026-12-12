internal import AlCheck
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

        switch cmd {
            case "lex":
                let res = Lexer.lex(source)
                print(
                    "tokens: \(res.tokens.count), brace_pairs: \(res.braceJump.count), diagnostics: \(res.diagnostics.count)"
                )
                for d in res.diagnostics {
                    fputs("lex error @\(d.offset): \(d.message)\n", stderr)
                }

            case "check", "verify", "build":
                do {
                    let mod = try Parser.parse(source)
                    let checked = Checker.check(mod)
                    if !checked.isValid {
                        for d in checked.diagnostics {
                            let scope = d.functionName.map { " [\($0)]" } ?? ""
                            fputs("check error\(scope): \(d.message)\n", stderr)
                        }
                        exit(1)
                    }
                    if cmd == "check" {
                        print(
                            "ok: \(mod.name.joined(separator: ".")) (\(mod.policy), \(checked.functionTypes.count) funs)"
                        )
                        return
                    }

                    let report = Verifier.verify(checked)
                    for r in report.receipts {
                        switch r.status {
                            case .proven:
                                print(
                                    "proven: \(r.functionName) (\(r.obligationsChecked) obligations, receipt: \(r.smtHash))"
                                )
                            case .counterexampleFound(let ob):
                                fputs("verify failed [\(r.functionName)]: counterexample found for '\(ob)'\n", stderr)
                            case .solverError(let err):
                                fputs("verify error [\(r.functionName)]: \(err)\n", stderr)
                        }
                    }
                    guard report.allProven else { exit(1) }
                    if cmd == "verify" { return }

                    // `al build <file.al> --target c|wasm [-o <path>]`
                    let target = optionValue(args, flag: "--target") ?? "c"
                    let outPath = optionValue(args, flag: "-o")

                    if target == "c" {
                        let cSource = CEmitter.emit(checked)
                        if let outPath {
                            try cSource.write(toFile: outPath, atomically: true, encoding: .utf8)
                            print("emitted C11 -> \(outPath) (\(cSource.utf8.count) bytes)")
                        } else {
                            print(cSource)
                        }
                    } else if target == "wasm" {
                        let wasmBytes = try WasmEmitter.emit(checked)
                        let dest = outPath ?? "out.wasm"
                        try Data(wasmBytes).write(to: URL(fileURLWithPath: dest))
                        print("emitted WASM -> \(dest) (\(wasmBytes.count) bytes)")
                    } else {
                        fputs("al: unknown target '\(target)' (expected 'c' or 'wasm')\n", stderr)
                        exit(1)
                    }
                } catch {
                    fputs("al error: \(error)\n", stderr)
                    exit(1)
                }

            default:
                printUsage()
                exit(1)
        }
    }

    private static func optionValue(_ args: [String], flag: String) -> String? {
        guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
        return args[idx + 1]
    }

    private static func printUsage() {
        fputs(
            """
            usage: al <lex|check|verify|build> <file.al> [--target c|wasm] [-o <output>]
            """,
            stderr
        )
    }
}
