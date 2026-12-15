internal import AlCheck
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Foundation

extension AlCLI {
    static func runDevCommand(_ args: [String]) {
        guard let filePath = args.first else {
            writeStderr("usage: al dev <seam_file.al> [--once] [--freeze] [--symbol <fn>] [--args a,b,c]\n")
            exit(1)
        }
        #if arch(arm64) && os(macOS)
            let runOnce = args.contains("--once")
            let freeze = args.contains("--freeze")
            let symbol = optionValue(args, flag: "--symbol")
            let callArgs = parseI32Triple(optionValue(args, flag: "--args"))
            let table = SeamDispatchTable()

            var lastMod: Date?
            func compileAndPatch() -> Bool {
                guard let source = try? String(contentsOfFile: filePath, encoding: .utf8) else {
                    writeStderr("al dev: cannot read '\(filePath)'\n")
                    return false
                }
                do {
                    let parsed = try Parser.parse(source)
                    let (mod, importDiags) = ModuleLoader.resolveWithDiagnostics(parsed, filePath: filePath)
                    guard importDiags.isEmpty else {
                        for d in importDiags { writeStderr("al dev import error: \(d.message)\n") }
                        return false
                    }
                    let checked = Checker.check(mod)
                    guard checked.isValid else {
                        for d in checked.diagnostics { writeStderr("al dev check error: \(d.message)\n") }
                        return false
                    }
                    let report = Verifier.verify(checked)
                    guard report.allProven else {
                        writeStderr("al dev: FormalSAT verification failed; keeping previous generation active\n")
                        return false
                    }
                    let receipt = try table.patch(checked: checked)
                    print(
                        "[al dev] gen \(receipt.generation) patched in \(receipt.patchMicros) us (\(receipt.compatibility))"
                    )
                    if let symbol {
                        let out = try table.callI32x3(symbol, callArgs.0, callArgs.1, callArgs.2)
                        print("[al dev] \(symbol)(\(callArgs.0), \(callArgs.1), \(callArgs.2)) = \(out)")
                    }
                    return true
                } catch {
                    writeStderr("al dev error: \(error)\n")
                    return false
                }
            }

            lastMod = fileModDate(filePath)
            guard compileAndPatch() else { exit(1) }
            if freeze {
                table.freeze()
                print("[al dev] seam table frozen (--freeze active; further hot patches blocked)")
            }
            if runOnce || freeze { return }

            print("[al dev] watching '\(filePath)' via kqueue EVFILT_VNODE (0% idle CPU, Ctrl-C to stop)...")
            KernelFileWatcher.watchBlocking(path: filePath) {
                let cur = fileModDate(filePath)
                if cur != lastMod {
                    lastMod = cur
                    _ = compileAndPatch()
                }
            }
        #else
            writeStderr("al dev: MAP_JIT hot reload requires macOS arm64\n")
            exit(1)
        #endif
    }

    private static func fileModDate(_ path: String) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
    }

    private static func parseI32Triple(_ raw: String?) -> (Int32, Int32, Int32) {
        guard let raw else { return (0, 0, 0) }
        let parts = raw.split(separator: ",").compactMap { Int32($0.trimmingCharacters(in: .whitespaces)) }
        return (
            parts.count > 0 ? parts[0] : 0,
            parts.count > 1 ? parts[1] : 0,
            parts.count > 2 ? parts[2] : 0
        )
    }
}
