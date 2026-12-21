internal import AlCheck
internal import AlEmitC
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import Foundation

extension AlCLI {
    /// Active pure-`al` bootstrap front-end, formal & analyzer modules compiled into `Sources/CAlBootstrap/`.
    static let selfHostSeedFiles = [
        "bootstrap/lexer/token.al",
        "bootstrap/lexer/scanners.al",
        "bootstrap/lexer/lexer.al",
        "bootstrap/parser/cursor.al",
        "bootstrap/checker/check.al",
        "bootstrap/lint/format_helpers.al",
        "bootstrap/lint/style_directives.al",
        "bootstrap/lint/linter.al",
        "bootstrap/graph/scc.al",
        "bootstrap/verify/session_ic3.al",
        "std/formal/sat.al",
        "bootstrap/analyze/cfg.al",
        "bootstrap/analyze/deadcode.al",
        "bootstrap/analyze/clones.al",
        "bootstrap/crypto/sha256.al",
        "std/formal/cdcl_heap.al",
        "std/formal/cdcl_bcp.al",
        "std/formal/cdcl_analyze.al",
        "std/formal/cdcl.al",
        "std/formal/rup.al",
        "std/formal/smt_lexer.al",
        "std/formal/smt_dag.al",
        "std/formal/smt_parser.al",
        "std/formal/smt_blast_gates.al",
        "std/formal/smt_blast_div.al",
        "std/formal/smt_blast.al",
        "std/formal/smt_blast_ops.al",
        "std/formal/smt_blast_dag.al",
        "std/formal/smt_solver.al",
        "std/formal/weak_memory_axioms.al",
        "std/formal/weak_memory.al"
    ]

    static let selfHostSeedPublicSymbols = [
        "al_lex_tokenize",
        "al_style_parse_comment",
        "al_lint_module_with_limits",
        "al_graph_kahn_sort",
        "al_graph_tarjan_scc",
        "al_session_verify_safety",
        "al_sat_solve",
        "al_cfg_dominators",
        "al_cfg_liveness",
        "al_cfg_held_exits",
        "al_dead_leveled_reach",
        "al_dead_group_roots",
        "al_clone_normalize_tokens",
        "al_clone_find_pairs",
        "al_sha256_bytes",
        "al_sha256_hex",
        "al_smt_check_certified",
        "al_weak_memory_explore"
    ]

    static func runSelfHostCommand(_ args: [String]) {
        guard let sub = args.first else {
            writeStderr("usage: al selfhost <regen-seed|pure <check|verify|emit-llvm|build|test|jit> ...>\n")
            exit(1)
        }
        switch sub {
            case "regen-seed":
                regenerateBootstrapSeed()
                print("ok: regenerated Sources/CAlBootstrap/ from \(selfHostSeedFiles.count) pure-al bootstrap files")
            case "pure":
                runPureAlCompiler(Array(args.dropFirst()))
            default:
                writeStderr("unknown selfhost subcommand '\(sub)' (expected regen-seed | pure)\n")
                exit(1)
        }
    }

    /// Compiles (with SHA-256 cached reuse under `~/.cache/al/al-pure/`) and delegates directly to the
    /// 100% pure-`al` Stage-1 compiler (`bootstrap/driver/al_pure_cli.al`), zero Swift in execution!
    private static func runPureAlCompiler(_ args: [String]) {
        guard let rootURL = findAlStyleSourceRoot() else {
            writeStderr("al selfhost pure: cannot locate bootstrap/driver/al_pure_cli.al\n")
            exit(2)
        }
        guard let binPath = ensureCompiledAlPureBinary(repoRoot: rootURL) else {
            writeStderr("al selfhost pure: failed to compile bootstrap/driver/al_pure_cli.al\n")
            exit(2)
        }
        exit(execAlStyle(binPath: binPath, args: args))
    }

    private static func ensureCompiledAlPureBinary(repoRoot: URL) -> String? {
        let fm = FileManager.default
        let bootDir = repoRoot.appendingPathComponent("bootstrap")
        guard let enumerator = fm.enumerator(at: bootDir, includingPropertiesForKeys: nil) else { return nil }
        var sourceURLs: [URL] = []
        for case let url as URL in enumerator where url.pathExtension == "al" {
            sourceURLs.append(url)
        }
        sourceURLs.sort { $0.path < $1.path }
        guard let srcDigest = computeStyleSourcesDigest(sourceURLs: sourceURLs) else { return nil }
        let cacheDir = "\(FileManager.default.homeDirectoryForCurrentUser.path)/.cache/al/al-pure"
        let binPath = "\(cacheDir)/al_pure_\(srcDigest.prefix(16))"
        if verifyStyleCachedBinary(cacheDir: cacheDir, binPath: binPath, srcDigest: srcDigest) {
            return binPath
        }
        let entryPath = repoRoot.appendingPathComponent("bootstrap/driver/al_pure_cli.al").path
        guard let src = try? String(contentsOfFile: entryPath, encoding: .utf8),
            let parsed = try? Parser.parse(src)
        else { return nil }
        let resolved = ModuleLoader.resolve(parsed, filePath: entryPath, searchRoots: [repoRoot.path])
        let checked = Checker.check(resolved)
        guard checked.isValid else { return nil }
        let ir = LLVMEmitter.emit(checked)
        let tmpDir = fm.temporaryDirectory.appendingPathComponent("al-pure-build-\(UUID().uuidString)")
        do {
            try fm.createDirectory(
                at: tmpDir,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
            let builtBin = tmpDir.appendingPathComponent("al-pure").path
            let llPath = tmpDir.appendingPathComponent("al-pure.ll").path
            try ir.write(toFile: llPath, atomically: true, encoding: .utf8)
            try LinkerDriver.linkExecutable(inputs: [llPath], outputPath: builtBin, optimization: "-O2")
            if persistAuthenticatedStyleBinary(
                srcBin: builtBin,
                cacheDir: cacheDir,
                dstBin: binPath,
                sidecarPath: "\(binPath).sha256",
                srcDigest: srcDigest
            ) {
                try? fm.removeItem(at: tmpDir)
                return binPath
            }
            return builtBin
        } catch {
            try? fm.removeItem(at: tmpDir)
            return nil
        }
    }

    private static func regenerateBootstrapSeed() {
        let root = locateBootstrapRoot()
        do {
            let modules = try selfHostSeedFiles.map { rel -> CheckedModule in
                let fullPath = "\(root)/\(rel)"
                let src = try String(contentsOfFile: fullPath, encoding: .utf8)
                let parsed = try Parser.parse(src)
                let resolved =
                    parsed.imports.isEmpty
                    ? parsed
                    : ModuleLoader.resolve(parsed, filePath: fullPath, searchRoots: [root])
                return Checker.check(resolved)
            }
            let bundle = CEmitter.emitBundle(
                modules,
                headerName: "al_bootstrap_lexer.h",
                publicSymbols: Set(selfHostSeedPublicSymbols)
            )
            let baseDir = "\(root)/Sources/CAlBootstrap"
            let incDir = "\(baseDir)/include"
            try FileManager.default.createDirectory(atPath: incDir, withIntermediateDirectories: true)
            try bundle.header.write(toFile: "\(incDir)/al_bootstrap_lexer.h", atomically: true, encoding: .utf8)
            try bundle.source.write(toFile: "\(baseDir)/al_bootstrap_lexer.c", atomically: true, encoding: .utf8)
        } catch {
            writeStderr("al selfhost regen-seed error: \(error)\n")
            exit(1)
        }
    }

    private static func locateBootstrapRoot() -> String {
        let cwd = FileManager.default.currentDirectoryPath
        if FileManager.default.fileExists(atPath: "\(cwd)/bootstrap/driver/al_pure_cli.al") {
            return cwd
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let devRoot = "\(home)/Developer/al"
        if FileManager.default.fileExists(atPath: "\(devRoot)/bootstrap/driver/al_pure_cli.al") {
            return devRoot
        }
        writeStderr("al selfhost: cannot locate bootstrap/ directory\n")
        exit(1)
    }
}
