internal import AlCheck
internal import AlDoc
internal import AlLink
internal import AlParse
internal import Foundation

extension AlCLI {
    static func runDocCommand(_ args: [String]) {
        guard let inputPath = args.first else {
            writeStderr("usage: al doc <dir_or_file> [-o <api-index.json>] [--title <title>] [--check]\n")
            exit(1)
        }
        let explicitOut = optionValue(args, flag: "-o")
        let title = optionValue(args, flag: "--title") ?? "al Standard Library API"
        let enforceCheck = args.contains("--check") || args.contains("--strict")
        do {
            let graph = AlDocIndexer.index(rootPath: inputPath, title: title)
            if let outPath = explicitOut ?? (enforceCheck ? nil : "api-index.json") {
                let json = try graph.encodeJSON(pretty: true)
                let outURL = URL(fileURLWithPath: outPath)
                try FileManager.default.createDirectory(
                    at: outURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try json.write(to: outURL, atomically: true, encoding: .utf8)
                print(
                    "doc ok: \(graph.modules.count) modules, \(graph.totalSymbols) symbols (\(graph.provenSymbols) proven) -> \(outURL.path)"
                )
            } else {
                print(
                    "doc ok: \(graph.modules.count) modules, \(graph.totalSymbols) symbols (\(graph.provenSymbols) proven)"
                )
            }
            if enforceCheck {
                let failed = verifyDocGraphAndExamples(graph: graph, rootPath: inputPath)
                if failed { exit(1) }
            }
        } catch {
            writeStderr("al doc error: \(error)\n")
            exit(1)
        }
    }

    /// Runs all fenced `al` doc-comment examples in a single source file (used by `al test` and `al doc --check`).
    static func runDocExamples(
        source: String,
        filePath: String,
        moduleName: String,
        filter: String? = nil,
        sanitizeThread: Bool = false
    ) -> [(outcome: AlTestOutcome, error: String?)] {
        let examples = AlDocExampleExtractor.extract(from: source)
        guard !examples.isEmpty else { return [] }
        var results: [(AlTestOutcome, String?)] = []
        let filterLower = filter?.lowercased()
        for ex in examples where !ex.ignore {
            let name = "doc:\(ex.ownerHint):line_\(ex.line)"
            if let f = filterLower, !f.isEmpty, !name.lowercased().contains(f) { continue }
            let t0 = DispatchTime.now().uptimeNanoseconds
            let prep = AlDocExampleExtractor.prepare(ex, moduleName: moduleName, filePath: filePath)
            if let err = prep.error {
                let micros = (DispatchTime.now().uptimeNanoseconds - t0) / 1_000
                results.append((AlTestOutcome(name: name, passed: false, durationMicros: micros), err))
                continue
            }
            if prep.shouldRun, let checked = prep.checked {
                do {
                    let outcomes = try AlTestRunner.runTests(checked, sanitizeThread: sanitizeThread)
                    let passed = !outcomes.isEmpty && outcomes.allSatisfy(\.passed)
                    let micros = (DispatchTime.now().uptimeNanoseconds - t0) / 1_000
                    results.append(
                        (
                            AlTestOutcome(name: name, passed: passed, durationMicros: micros),
                            passed ? nil : "doc example expression evaluated to false"
                        )
                    )
                } catch {
                    let micros = (DispatchTime.now().uptimeNanoseconds - t0) / 1_000
                    results.append((AlTestOutcome(name: name, passed: false, durationMicros: micros), "\(error)"))
                }
            } else {
                let micros = (DispatchTime.now().uptimeNanoseconds - t0) / 1_000
                let tag = ex.noRun ? "\(name) [no-run]" : "\(name) [check]"
                results.append((AlTestOutcome(name: tag, passed: true, durationMicros: micros), nil))
            }
        }
        return results
    }

    private static func verifyDocGraphAndExamples(graph: AlDocGraph, rootPath: String) -> Bool {
        var failed = false
        let missing = AlDocAuditor.findMissingDocs(in: graph, rootPath: rootPath)
        for v in missing {
            writeStderr("doc error [missing_summary] \(v.filePath):\(v.line): \(v.message)\n")
            failed = true
        }
        let brokenLinks = AlDocAuditor.findBrokenLinks(in: graph)
        for v in brokenLinks {
            writeStderr("doc error [broken_link] \(v.filePath):\(v.line): \(v.message)\n")
            failed = true
        }
        let rootURL = URL(fileURLWithPath: rootPath).standardizedFileURL
        var isDir: ObjCBool = false
        let rootIsDir = FileManager.default.fileExists(atPath: rootURL.path, isDirectory: &isDir) && isDir.boolValue
        var exTotal = 0
        var exFailed = 0
        for mod in graph.modules {
            let fileURL = rootIsDir ? rootURL.appendingPathComponent(mod.relativeFile) : rootURL
            let outcomes = runDocExamples(source: mod.source, filePath: fileURL.path, moduleName: mod.name)
            for (outcome, err) in outcomes {
                exTotal += 1
                if !outcome.passed {
                    exFailed += 1
                    failed = true
                    writeStderr("doc error [example] \(mod.relativeFile) :: \(outcome.name): \(err ?? "failed")\n")
                }
            }
        }
        if !failed {
            print(
                "doc check ok: 0 missing summaries in enforced dirs, 0 broken links, \(exTotal)/\(exTotal) doc examples passed"
            )
        } else {
            writeStderr(
                "doc check failed: \(missing.count) missing summary(ies), \(brokenLinks.count) broken link(s), \(exFailed)/\(exTotal) example(s) failed\n"
            )
        }
        return failed
    }
}
