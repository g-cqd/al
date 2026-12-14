internal import AlCheck
internal import AlEmitC
internal import AlParse
internal import Foundation

extension AlCLI {
    /// Active pure-`al` bootstrap front-end & analyzer modules compiled into `Sources/CAlBootstrap/`.
    static let selfHostSeedFiles = [
        "bootstrap/lexer/token.al",
        "bootstrap/lexer/scanners.al",
        "bootstrap/lexer/lexer.al",
        "bootstrap/parser/cursor.al",
        "bootstrap/checker/check.al",
        "bootstrap/lint/linter.al",
        "bootstrap/graph/scc.al",
        "bootstrap/analyze/cfg.al",
        "bootstrap/analyze/deadcode.al",
        "bootstrap/analyze/clones.al"
    ]

    static let selfHostSeedPublicSymbols = [
        "al_lex_tokenize",
        "al_lint_module_with_limits",
        "al_graph_kahn_sort",
        "al_cfg_dominators",
        "al_cfg_liveness",
        "al_cfg_held_exits",
        "al_dead_leveled_reach",
        "al_dead_group_roots",
        "al_clone_normalize_tokens",
        "al_clone_find_pairs"
    ]

    static func runSelfHostCommand(_ args: [String]) {
        guard let sub = args.first else {
            writeStderr("usage: al selfhost regen-seed\n")
            exit(1)
        }
        switch sub {
            case "regen-seed":
                regenerateBootstrapSeed()
                print("ok: regenerated Sources/CAlBootstrap/ from \(selfHostSeedFiles.count) pure-al bootstrap files")
            default:
                writeStderr("unknown selfhost subcommand '\(sub)' (expected regen-seed)\n")
                exit(1)
        }
    }

    private static func regenerateBootstrapSeed() {
        let root = locateBootstrapRoot()
        do {
            let modules = try selfHostSeedFiles.map { rel -> CheckedModule in
                let src = try String(contentsOfFile: "\(root)/\(rel)", encoding: .utf8)
                return Checker.check(try Parser.parse(src))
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
