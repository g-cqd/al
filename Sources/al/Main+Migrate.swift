internal import AlParse
internal import Foundation

/// `al migrate family1`: rewrites legacy Family 1 spellings (`mut`/`move` parameters and arguments, explicit `self`
/// receivers, receiver-less members) into the new syntax from exact parser-recorded byte offsets. Idempotent.
extension AlCLI {
    static func runMigrateCommand(_ args: [String]) {
        guard args.first == "family1", !args.contains("--help"), !args.contains("-h") else {
            print(
                """
                Usage: al migrate family1 [--write] [--check] [--quiet] <file.al | file.swift | directory>...

                Rewrites legacy spellings to the Family 1 syntax: 'mut x: T' -> 'x: inout T', 'move x: T' -> 'x: consuming T',
                call-site 'mut x' / 'move x' -> 'inout x' / 'consume x', '(mut self' / '(move self' -> 'mutating' / 'consuming fun',
                a plain 'self' receiver -> implicit, and a member that never names 'self' -> 'static fun'.
                '.swift' files: string literals that start with 'mod ' are migrated in place.
                  --write   apply the edits (default: report only)
                  --check   exit 1 when any edit remains (idempotence check)
                  --final   also finish deferred methods ('fun f(self)' that never names self -> 'fun f()'); use only at the cutover
                  --quiet   print only the summary
                """
            )
            exit(args.first == "family1" ? 0 : 1)
        }
        let write = args.contains("--write")
        let check = args.contains("--check")
        let quiet = args.contains("--quiet")
        let final = args.contains("--final")
        let paths = args.dropFirst().filter { !$0.hasPrefix("--") }
        var totals = MigrateTotals()
        for path in paths { migrateAll(under: path, write: write, quiet: quiet, final: final, totals: &totals) }
        print(
            "al migrate family1: \(totals.files) files, \(totals.edits) edits, "
                + "\(totals.deferred) deferred unused-self, \(totals.unsupported) unsupported, \(totals.failed) unparsable"
                + (write ? " (written)" : " (dry run)")
        )
        if totals.failed > 0 || (check && totals.edits > 0) { exit(1) }
    }

    private struct MigrateTotals {
        var files = 0
        var edits = 0
        var deferred = 0
        var unsupported = 0
        var failed = 0
    }

    private static func migrateAll(
        under path: String,
        write: Bool,
        quiet: Bool,
        final: Bool,
        totals: inout MigrateTotals
    ) {
        var files: [String] = []
        if isDirectory(path) {
            let enumerator = FileManager.default.enumerator(atPath: path)
            while let entry = enumerator?.nextObject() as? String {
                guard entry.hasSuffix(".al") || entry.hasSuffix(".swift"), !entry.contains(".build/") else { continue }
                files.append((path as NSString).appendingPathComponent(entry))
            }
            files.sort()
        } else {
            files = [path]
        }
        for file in files {
            guard let source = try? String(contentsOfFile: file, encoding: .utf8) else { continue }
            let migrated: MigratedSource
            if file.hasSuffix(".swift") {
                migrated = migrateSwiftLiterals(source, file: file, final: final)
            } else {
                migrated = migrateOne(source, label: file, final: final)
            }
            totals.files += 1
            totals.edits += migrated.edits
            totals.deferred += migrated.deferred
            totals.unsupported += migrated.unsupported
            totals.failed += migrated.failed
            if !quiet, migrated.edits + migrated.deferred + migrated.unsupported + migrated.failed > 0 {
                print(
                    "  \(file): \(migrated.edits) edits, \(migrated.deferred) deferred, "
                        + "\(migrated.unsupported) unsupported, \(migrated.failed) unparsable"
                )
            }
            if write, migrated.edits > 0 { try? migrated.text.write(toFile: file, atomically: true, encoding: .utf8) }
        }
    }

    /// With AL_MIGRATE_SITES=1, lists every deferred or unsupported site as `file:line` on stderr.
    private static func reportSites(_ plan: MigrationPlan, in source: String, label: String) {
        guard ProcessInfo.processInfo.environment["AL_MIGRATE_SITES"] != nil else { return }
        let bytes = Array(source.utf8)
        func line(_ offset: Int) -> Int { bytes[..<min(offset, bytes.count)].reduce(1) { $0 + ($1 == 10 ? 1 : 0) } }
        for offset in plan.deferredUnusedSelf { writeStderr("deferred \(label):\(line(offset))\n") }
        for offset in plan.unsupported { writeStderr("unsupported \(label):\(line(offset))\n") }
    }

    private struct MigratedSource {
        var text: String
        var edits = 0
        var deferred = 0
        var unsupported = 0
        var failed = 0
    }

    private static func migrateOne(_ source: String, label: String, final: Bool) -> MigratedSource {
        do {
            var plan = try Migration.plan(for: source)
            if final {
                plan.edits += plan.cutoverEdits
                plan.deferredUnusedSelf = []
            }
            reportSites(plan, in: source, label: label)
            guard !plan.edits.isEmpty else {
                return MigratedSource(
                    text: source,
                    deferred: plan.deferredUnusedSelf.count,
                    unsupported: plan.unsupported.count
                )
            }
            guard let text = Migration.apply(plan.edits, to: source) else {
                writeStderr("al migrate: overlapping edits in \(label); file left unchanged\n")
                return MigratedSource(text: source, failed: 1)
            }
            if let difference = Migration.firstDifference(source, text) {
                writeStderr(
                    "al migrate: \(label): migrated text parses to a different program (\(difference)); file left unchanged\n"
                )
                if let dump = ProcessInfo.processInfo.environment["AL_MIGRATE_DUMP"] {
                    try? FileManager.default.createDirectory(atPath: dump, withIntermediateDirectories: true)
                    let name = label.replacingOccurrences(of: "/", with: "__")
                    try? text.write(
                        toFile: (dump as NSString).appendingPathComponent(name),
                        atomically: true,
                        encoding: .utf8
                    )
                }
                return MigratedSource(text: source, failed: 1)
            }
            return MigratedSource(
                text: text,
                edits: plan.edits.count,
                deferred: plan.deferredUnusedSelf.count,
                unsupported: plan.unsupported.count
            )
        } catch {
            writeStderr("al migrate: \(label): \(error.message) at offset \(error.offset)\n")
            return MigratedSource(text: source, failed: 1)
        }
    }

    /// Migrates each multi-line literal whose first line starts with `mod ` (after removing the closing delimiter's indent).
    /// A standard literal containing `\` (escape or interpolation) and a raw literal containing `\#(` are left alone and
    /// counted as unsupported; a raw literal's other backslashes are plain text.
    private static func migrateSwiftLiterals(_ source: String, file: String, final: Bool) -> MigratedSource {
        var lines = source.components(separatedBy: "\n")
        var result = MigratedSource(text: source)
        var index = 0
        while index < lines.count {
            guard let hashes = literalOpening(lines[index]),
                let close = literalClosing(lines, after: index, hashes: hashes)
            else {
                index += 1
                continue
            }
            let indent = lines[close].prefix { $0 == " " }.count
            let body = Array(lines[(index + 1) ..< close])
            let stripped = body.map { String($0.dropFirst(min(indent, $0.prefix { $0 == " " }.count))) }
            let first = stripped.first(where: { !$0.isEmpty }) ?? ""
            guard first.hasPrefix("mod ") else {
                index = close + 1
                continue
            }
            let escape = hashes == 0 ? "\\" : "\\" + String(repeating: "#", count: hashes) + "("
            if stripped.contains(where: { $0.contains(escape) }) {
                result.unsupported += 1
                index = close + 1
                continue
            }
            let piece = migrateOne(stripped.joined(separator: "\n"), label: "\(file):\(index + 1)", final: final)
            result.edits += piece.edits
            result.deferred += piece.deferred
            result.unsupported += piece.unsupported
            result.failed += piece.failed
            var closeLine = close
            if piece.edits > 0 {
                let pad = String(repeating: " ", count: indent)
                let rebuilt = piece.text.components(separatedBy: "\n").map { $0.isEmpty ? $0 : pad + $0 }
                lines.replaceSubrange((index + 1) ..< close, with: rebuilt)
                closeLine = index + 1 + rebuilt.count
            }
            index = closeLine + 1
        }
        result.text = lines.joined(separator: "\n")
        return result
    }

    /// The raw-string hash count when `line` ends by opening a multi-line literal (`... = """`, `... = #"""`), else nil.
    private static func literalOpening(_ line: String) -> Int? {
        guard line.hasSuffix("\"\"\""), line.components(separatedBy: "\"\"\"").count == 2 else { return nil }
        let before = line.dropLast(3)
        return before.reversed().prefix { $0 == "#" }.count
    }

    /// The first line after `open` that starts (after spaces) with the closing delimiter for `hashes`.
    private static func literalClosing(_ lines: [String], after open: Int, hashes: Int) -> Int? {
        let delimiter = "\"\"\"" + String(repeating: "#", count: hashes)
        return (open + 1 ..< lines.count).first { lines[$0].drop { $0 == " " }.hasPrefix(delimiter) }
    }
}
