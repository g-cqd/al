internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlPackage
internal import AlParse
internal import Foundation

#if canImport(Darwin)
    internal import Darwin
#elseif canImport(Glibc)
    internal import Glibc
#endif

extension AlCLI {
    /// Unified `al style` / `al format` / `al fmt` command — backed directly by the 100% pure-`al`
    /// `al-style` binary (`bootstrap/lint/al_style.al`, FormalSAT-proven `AlFormatter` + `AlStyleLinter`
    /// + `AlStyleConfig` + `AlStyleDirectives`), compiled & SHA-256 authenticated in user-private
    /// `0o700` `~/.cache/al/al-style/` (NEVER executing binaries from an untrusted repo `.al-cache/`!).
    /// Expands all macros in a `.al` file and prints the expanded declarations (`al expand <file.al>`).
    static func runExpandCommand(_ args: [String]) {
        guard !args.isEmpty else {
            writeStderr("usage: al expand <file.al>\n")
            exit(1)
        }
        let path = args[0]
        do {
            let src = try String(contentsOfFile: path, encoding: .utf8)
            let parsed = try Parser.parse(src)
            var diags: [CheckDiagnostic] = []
            let expanded = Checker.expandMacros(in: parsed, diagnostics: &diags)
            if !diags.isEmpty {
                for d in diags { writeStderr("error: \(d.message)\n") }
                exit(1)
            }
            print(MacroSandboxVM.renderExpandedSummary(expanded), terminator: "")
        } catch {
            writeStderr("al expand: \(error)\n")
            exit(1)
        }
    }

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
        var candidates: [URL] = []

        // 1. Explicit trusted toolchain root env vars (never untrusted CWD!)
        for envKey in ["AL_HOME", "AL_STDLIB_ROOT"] {
            if let v = ProcessInfo.processInfo.environment[envKey], !v.isEmpty {
                candidates.append(URL(fileURLWithPath: v))
            }
        }

        // 2. Ancestors of the `al` executable (both logical and symlink-resolved), plus `<prefix>/share/al`
        let exeURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        for base in [exeURL.deletingLastPathComponent(), exeURL.resolvingSymlinksInPath().deletingLastPathComponent()] {
            candidates.append(base)
            candidates.append(base.deletingLastPathComponent().appendingPathComponent("share/al"))
        }

        // 3. Compile-time source tree anchor for SwiftPM / dev builds (NEVER falls back to untrusted CWD!)
        let compileAnchor = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        candidates.append(compileAnchor)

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

    private static func styleCacheDir() -> String {
        if let env = ProcessInfo.processInfo.environment["AL_STYLE_BIN_CACHE"], !env.isEmpty {
            return env
        }
        return "\(FileManager.default.homeDirectoryForCurrentUser.path)/.cache/al/al-style"
    }

    private static func isStyleSymlink(_ path: String) -> Bool {
        var st = stat()
        guard lstat(path, &st) == 0 else { return false }
        return (st.st_mode & S_IFMT) == S_IFLNK
    }

    private static func isRegularOwnedStyleFile(_ path: String) -> Bool {
        var st = stat()
        guard lstat(path, &st) == 0 else { return false }
        return (st.st_mode & S_IFMT) == S_IFREG && st.st_uid == geteuid()
    }

    private static func sha256StyleHex(_ data: Data) -> String {
        BuildCache.sha256Hex([UInt8](data))
    }

    private static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let ab = Array(a.utf8)
        let bb = Array(b.utf8)
        guard ab.count == bb.count else { return false }
        var diff: UInt8 = 0
        for i in 0 ..< ab.count { diff |= ab[i] ^ bb[i] }
        return diff == 0
    }

    private static func computeStyleSourcesDigest(sourceURLs: [URL]) -> String? {
        var payload = Data("al-style-src-v1\0".utf8)
        for url in sourceURLs {
            guard let bytes = try? Data(contentsOf: url) else { return nil }
            payload.append(contentsOf: "\(url.lastPathComponent):\(bytes.count):".utf8)
            payload.append(bytes)
            payload.append(0)
        }
        return sha256StyleHex(payload)
    }

    private static func verifyStyleCachedBinary(cacheDir: String, binPath: String, srcDigest: String) -> Bool {
        guard !isStyleSymlink(cacheDir),
            isRegularOwnedStyleFile(binPath),
            FileManager.default.isExecutableFile(atPath: binPath)
        else { return false }
        let sidecar = "\(binPath).sha256"
        guard isRegularOwnedStyleFile(sidecar),
            let expected = try? String(contentsOfFile: sidecar, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines),
            expected.utf8.count == 64,
            let binBytes = try? Data(contentsOf: URL(fileURLWithPath: binPath))
        else { return false }
        var auth = Data("al-style-bin-v1\0".utf8)
        auth.append(contentsOf: srcDigest.utf8)
        auth.append(0)
        auth.append(binBytes)
        return constantTimeEqual(expected, sha256StyleHex(auth))
    }

    private static func ensureCompiledAlStyleBinary(repoRoot: URL) -> String? {
        let fm = FileManager.default
        let sourceURLs = [
            "bootstrap/lint/format_helpers.al",
            "bootstrap/lint/format_semi.al",
            "bootstrap/lint/style_directives.al",
            "bootstrap/lint/formatter.al",
            "bootstrap/lint/style_config.al",
            "bootstrap/lint/style_linter.al",
            "bootstrap/lint/al_style.al"
        ]
        .map { repoRoot.appendingPathComponent($0) }
        guard let srcDigest = computeStyleSourcesDigest(sourceURLs: sourceURLs) else { return nil }

        let cacheDir = styleCacheDir()
        let binPath = "\(cacheDir)/al-style-\(srcDigest)"
        let sidecarPath = "\(binPath).sha256"

        if verifyStyleCachedBinary(cacheDir: cacheDir, binPath: binPath, srcDigest: srcDigest) {
            return binPath
        }

        let entryPath = repoRoot.appendingPathComponent("bootstrap/lint/al_style.al").path
        guard let src = try? String(contentsOfFile: entryPath, encoding: .utf8),
            let parsed = try? Parser.parse(src)
        else { return nil }
        let resolved = ModuleLoader.resolve(parsed, filePath: entryPath)
        let checked = Checker.check(resolved)
        guard checked.isValid else { return nil }
        let ir = LLVMEmitter.emit(checked)

        let tmpDir = fm.temporaryDirectory.appendingPathComponent("al-style-build-\(UUID().uuidString)")
        do {
            try fm.createDirectory(
                at: tmpDir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let builtBin = tmpDir.appendingPathComponent("al-style").path
            if InProcessLLVM.isAvailable {
                let objPath = tmpDir.appendingPathComponent("al-style.o").path
                try InProcessLLVM.compile(llvmIR: ir, outputPath: objPath, optimization: "-O3")
                try LinkerDriver.linkObjectsDirect(objectPaths: [objPath], outputPath: builtBin)
            } else {
                let llPath = tmpDir.appendingPathComponent("al-style.ll").path
                try ir.write(toFile: llPath, atomically: true, encoding: .utf8)
                try LinkerDriver.linkExecutable(inputs: [llPath], outputPath: builtBin, optimization: "-O3")
            }
            if persistAuthenticatedStyleBinary(
                srcBin: builtBin,
                cacheDir: cacheDir,
                dstBin: binPath,
                sidecarPath: sidecarPath,
                srcDigest: srcDigest
            ) {
                try? fm.removeItem(at: tmpDir)
                return binPath
            }
            return builtBin
        } catch {
            try? fm.removeItem(at: tmpDir)
            writeStderr("al style build error: \(error)\n")
            return nil
        }
    }

    private static func persistAuthenticatedStyleBinary(
        srcBin: String,
        cacheDir: String,
        dstBin: String,
        sidecarPath: String,
        srcDigest: String
    ) -> Bool {
        let fm = FileManager.default
        guard !isStyleSymlink(cacheDir), !isStyleSymlink(dstBin), !isStyleSymlink(sidecarPath) else { return false }
        do {
            try fm.createDirectory(
                atPath: cacheDir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cacheDir)
            guard !isStyleSymlink(cacheDir) else { return false }
            let binBytes = try Data(contentsOf: URL(fileURLWithPath: srcBin))
            var auth = Data("al-style-bin-v1\0".utf8)
            auth.append(contentsOf: srcDigest.utf8)
            auth.append(0)
            auth.append(binBytes)
            let hex = sha256StyleHex(auth)
            let stageBin = "\(dstBin).tmp.\(UUID().uuidString)"
            let stageSide = "\(sidecarPath).tmp.\(UUID().uuidString)"
            defer {
                try? fm.removeItem(atPath: stageBin)
                try? fm.removeItem(atPath: stageSide)
            }
            try fm.copyItem(atPath: srcBin, toPath: stageBin)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stageBin)
            try (hex + "\n").write(toFile: stageSide, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stageSide)
            if fm.fileExists(atPath: dstBin) { try fm.removeItem(atPath: dstBin) }
            if fm.fileExists(atPath: sidecarPath) { try fm.removeItem(atPath: sidecarPath) }
            try fm.moveItem(atPath: stageBin, toPath: dstBin)
            try fm.moveItem(atPath: stageSide, toPath: sidecarPath)
            return verifyStyleCachedBinary(cacheDir: cacheDir, binPath: dstBin, srcDigest: srcDigest)
        } catch {
            return false
        }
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
