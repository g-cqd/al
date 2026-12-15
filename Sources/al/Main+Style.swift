internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import Foundation

extension AlCLI {
    /// Unified `al style` / `al format` / `al fmt` command — backed directly by the 100% pure-`al`
    /// `al-style` binary (`bootstrap/lint/al_style.al`, FormalSAT-proven `AlFormatter` + `AlStyleLinter`
    /// + `AlStyleConfig`), compiled & cached lazily in `.al-cache/al-style`.
    static func runStyleCommand(subcommand: String, rest: [String]) {
        guard let repoRoot = findAlStyleSourceRoot() else {
            writeStderr("al style: could not locate bootstrap/lint/al_style.al\n")
            exit(2)
        }
        guard let binPath = ensureCompiledAlStyleBinary(repoRoot: repoRoot) else {
            writeStderr("al style: failed to compile pure-al al-style binary\n")
            exit(2)
        }

        let forwardedArgs: [String]
        if subcommand == "format" || subcommand == "fmt" {
            forwardedArgs = ["format"] + expandStylePaths(rest)
        } else {
            guard let first = rest.first else {
                forwardedArgs = []
                exit(execAlStyle(binPath: binPath, args: forwardedArgs))
            }
            forwardedArgs = [first] + expandStylePaths(Array(rest.dropFirst()))
        }
        exit(execAlStyle(binPath: binPath, args: forwardedArgs))
    }

    private static func findAlStyleSourceRoot() -> URL? {
        let fm = FileManager.default
        let candidates: [URL] = [
            URL(fileURLWithPath: fm.currentDirectoryPath),
            URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent(),
            URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
        ]
        for start in candidates {
            var cur = start.standardizedFileURL
            for _ in 0 ..< 8 {
                let probe = cur.appendingPathComponent("bootstrap/lint/al_style.al")
                if fm.fileExists(atPath: probe.path) { return cur }
                let parent = cur.deletingLastPathComponent()
                if parent.path == cur.path { break }
                cur = parent
            }
        }
        return nil
    }

    private static func ensureCompiledAlStyleBinary(repoRoot: URL) -> String? {
        let fm = FileManager.default
        let sourcePaths = [
            "bootstrap/lint/format_helpers.al",
            "bootstrap/lint/formatter.al",
            "bootstrap/lint/style_config.al",
            "bootstrap/lint/style_linter.al",
            "bootstrap/lint/al_style.al"
        ]
        .map { repoRoot.appendingPathComponent($0) }

        let cacheDir = repoRoot.appendingPathComponent(".al-cache")
        try? fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let binURL = cacheDir.appendingPathComponent("al-style")

        if let binAttr = try? fm.attributesOfItem(atPath: binURL.path),
            let binDate = binAttr[.modificationDate] as? Date
        {
            let newestSrc =
                sourcePaths.compactMap {
                    (try? fm.attributesOfItem(atPath: $0.path))?[.modificationDate] as? Date
                }
                .max()
            if let newestSrc, binDate >= newestSrc {
                return binURL.path
            }
        }

        let entryPath = repoRoot.appendingPathComponent("bootstrap/lint/al_style.al").path
        guard let src = try? String(contentsOfFile: entryPath, encoding: .utf8),
            let parsed = try? Parser.parse(src)
        else { return nil }
        let resolved = ModuleLoader.resolve(parsed, filePath: entryPath)
        let checked = Checker.check(resolved)
        guard checked.isValid else { return nil }
        let ir = LLVMEmitter.emit(checked)
        let objPath = cacheDir.appendingPathComponent("al-style.o").path
        do {
            if InProcessLLVM.isAvailable {
                try InProcessLLVM.compile(llvmIR: ir, outputPath: objPath, optimization: "-O3")
                try LinkerDriver.linkObjectsDirect(objectPaths: [objPath], outputPath: binURL.path)
            } else {
                let llPath = cacheDir.appendingPathComponent("al-style.ll").path
                try ir.write(toFile: llPath, atomically: true, encoding: .utf8)
                try LinkerDriver.linkExecutable(inputs: [llPath], outputPath: binURL.path, optimization: "-O3")
            }
        } catch {
            writeStderr("al style build error: \(error)\n")
            return nil
        }
        return binURL.path
    }

    /// Expands directory arguments into sorted `.al` files while preserving all flags (`-i`, `--check`, `--config <f>`).
    private static func expandStylePaths(_ args: [String]) -> [String] {
        let fm = FileManager.default
        var result: [String] = []
        var i = 0
        while i < args.count {
            let arg = args[i]
            if arg == "--config", i + 1 < args.count {
                result.append(arg)
                result.append(args[i + 1])
                i += 2
                continue
            }
            if arg.hasPrefix("-") {
                result.append(arg)
                i += 1
                continue
            }
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: arg, isDirectory: &isDir), isDir.boolValue {
                let dirURL = URL(fileURLWithPath: arg)
                if let en = fm.enumerator(at: dirURL, includingPropertiesForKeys: nil) {
                    var found: [String] = []
                    for case let url as URL in en where url.pathExtension == "al" {
                        found.append(url.path)
                    }
                    result.append(contentsOf: found.sorted())
                }
            } else {
                result.append(arg)
            }
            i += 1
        }
        return result
    }

    private static func execAlStyle(binPath: String, args: [String]) -> Int32 {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binPath)
        proc.arguments = args
        proc.standardInput = FileHandle.standardInput
        proc.standardOutput = FileHandle.standardOutput
        proc.standardError = FileHandle.standardError
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus
        } catch {
            writeStderr("al style: failed to launch '\(binPath)': \(error)\n")
            return 2
        }
    }
}
