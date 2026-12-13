internal import AlCheck
internal import AlDiagnostics
internal import AlMutate
internal import AlParse
internal import Foundation

/// Shared reporting options for analysis commands: `--format text|json|sarif`, `--baseline <file>`,
/// `--write-baseline <file>`, `--accepted <file>` (default `.al-accepted.json` when present),
/// `--only-changed <git-ref>`, `--no-inline-accept`.
struct FindingOptions {
    let format: FindingFormat
    let baselinePath: String?
    let writeBaselinePath: String?
    let acceptedPath: String?
    let onlyChangedRef: String?
    let honorInline: Bool

    static let valueFlags: Set<String> = ["--format", "--baseline", "--write-baseline", "--accepted", "--only-changed"]

    init(_ args: [String]) {
        format = AlCLI.optionValue(args, flag: "--format").flatMap(FindingFormat.init(rawValue:)) ?? .text
        baselinePath = AlCLI.optionValue(args, flag: "--baseline")
        writeBaselinePath = AlCLI.optionValue(args, flag: "--write-baseline")
        let defaultAccepted = FileManager.default.fileExists(atPath: ".al-accepted.json") ? ".al-accepted.json" : nil
        acceptedPath = AlCLI.optionValue(args, flag: "--accepted") ?? defaultAccepted
        onlyChangedRef = AlCLI.optionValue(args, flag: "--only-changed")
        honorInline = !args.contains("--no-inline-accept")
    }

    /// Positional arguments: everything that is neither a flag nor a flag's value.
    static func positionals(_ args: [String], extraValueFlags: Set<String> = []) -> [String] {
        var out: [String] = []
        var i = 0
        while i < args.count {
            if valueFlags.contains(args[i]) || extraValueFlags.contains(args[i]) {
                i += 2
            } else {
                if !args[i].hasPrefix("--") { out.append(args[i]) }
                i += 1
            }
        }
        return out
    }
}

extension AlCLI {
    /// `true` when any structured-reporting flag is present (otherwise commands keep their plain output).
    static func usesFindingOptions(_ args: [String]) -> Bool {
        args.contains { FindingOptions.valueFlags.contains($0) || $0 == "--no-inline-accept" }
    }

    /// Filters, prints and gates findings. Exits 1 when findings remain (or a reporting file is unusable).
    static func reportFindings(_ findings: [Finding], tool: String, files: [String], options: FindingOptions) {
        do {
            if let path = options.writeBaselinePath {
                try FindingBaseline(findings: findings).save(to: path)
                print("wrote baseline with \(findings.count) finding(s) to \(path)")
                return
            }
            var filter = FindingFilter(honorInlineDirectives: options.honorInline)
            if let path = options.baselinePath { filter.baseline = try FindingBaseline.load(from: path) }
            if let path = options.acceptedPath { filter.acceptances = try FindingAcceptances.load(from: path) }
            if let ref = options.onlyChangedRef {
                var changed: [String: Set<Int>] = [:]
                for file in files { changed[file] = ChangedLines.lines(in: file, since: ref) ?? [] }
                filter.changedLines = changed
            }
            let set = filter.apply(findings, tool: tool)
            print(FindingRenderer.render(set, format: options.format))
            for stale in filter.staleAcceptances(for: findings) where files.contains(stale.file) {
                writeStderr(
                    "stale acceptance \(stale.fingerprint) (\(stale.ruleID) in \(stale.file)) matches nothing\n"
                )
            }
            if !set.passes(minimum: .warning) { exit(1) }
        } catch {
            writeStderr("\(error.message)\n")
            exit(1)
        }
    }

    /// `al deadcode <file-or-dir>...`: cross-file unused functions, types, enum cases, test-only code & `--dead-stores`.
    static func runDeadCodeCommand(_ args: [String]) {
        let options = FindingOptions(args)
        let includeDeadStores = args.contains("--dead-stores")
        let appMode = args.contains("--app")
        let targets = FindingOptions.positionals(args)
        let files = targets.flatMap { isDirectory($0) ? collectAlFiles(in: $0) : [$0] }
        guard !files.isEmpty else {
            writeStderr(
                "usage: al deadcode <file-or-dir>... [--dead-stores] [--app] [--format text|json|sarif] [--baseline f] [--write-baseline f] [--accepted f] [--only-changed ref]\n"
            )
            exit(1)
        }
        var checkedFiles: [DeadCode.CheckedFile] = []
        var findings: [Finding] = []
        for file in files {
            do {
                let loaded = try AlMutationEngine.loadModule(path: file)
                checkedFiles.append(DeadCode.CheckedFile(file: file, checked: loaded.checked))
                // Statement-precise liveness on the parsed module (the checked module is desugared).
                if includeDeadStores { findings += DeadStores.analyze(loaded.resolved, file: file) }
            } catch {
                findings.append(Finding(ruleID: "not-analyzed", severity: .error, message: error.reason, file: file))
            }
        }
        findings += DeadCode.analyzeCorpus(
            checkedFiles,
            includeDeadStores: false,
            libraryPublicRoots: !appMode
        )
        reportFindings(findings, tool: "deadcode", files: files, options: options)
    }

    /// `al clones <file-or-dir>...`: pure-`al` `dolly` exact (Type-1) & near (Type-2) clone detector.
    static func runClonesCommand(_ args: [String]) {
        let options = FindingOptions(args)
        let minTokens = AlCLI.optionValue(args, flag: "--min-tokens").flatMap(Int.init) ?? 40
        let exactOnly = args.contains("--exact-only")
        let targets = FindingOptions.positionals(args, extraValueFlags: ["--min-tokens"])
        let files = targets.flatMap { isDirectory($0) ? collectAlFiles(in: $0) : [$0] }
        guard !files.isEmpty else {
            writeStderr(
                "usage: al clones <file-or-dir>... [--min-tokens N] [--exact-only] [--format text|json|sarif] [--baseline f] [--write-baseline f] [--accepted f] [--only-changed ref]\n"
            )
            exit(1)
        }
        var sources: [Clones.SourceFile] = []
        var findings: [Finding] = []
        for file in files {
            do {
                let text = try String(contentsOfFile: file, encoding: .utf8)
                sources.append(Clones.SourceFile(path: file, source: text))
            } catch {
                findings.append(
                    Finding(
                        ruleID: "not-analyzed",
                        severity: .error,
                        message: "cannot read '\(file)': \(error)",
                        file: file
                    )
                )
            }
        }
        findings += Clones.analyze(sources, minTokens: minTokens, exactOnly: exactOnly)
        reportFindings(findings, tool: "clones", files: files, options: options)
    }

    /// `al obligations <file-or-dir>...`: pure-`al` `arcleak` CFG `native-handle-leak`, `utf8-cut-then-decode` & `dead-store`.
    static func runObligationsCommand(_ args: [String]) {
        let options = FindingOptions(args)
        let includeDeadStores = !args.contains("--no-dead-stores")
        let targets = FindingOptions.positionals(args)
        let files = targets.flatMap { isDirectory($0) ? collectAlFiles(in: $0) : [$0] }
        guard !files.isEmpty else {
            writeStderr(
                "usage: al obligations <file-or-dir>... [--no-dead-stores] [--format text|json|sarif] [--baseline f] [--write-baseline f] [--accepted f] [--only-changed ref]\n"
            )
            exit(1)
        }
        var findings: [Finding] = []
        for file in files {
            do {
                let loaded = try AlMutationEngine.loadModule(path: file)
                findings += Obligations.analyze(loaded.checked, file: file, includeDeadStores: includeDeadStores)
            } catch {
                findings.append(Finding(ruleID: "not-analyzed", severity: .error, message: error.reason, file: file))
            }
        }
        reportFindings(findings, tool: "obligations", files: files, options: options)
    }
}
