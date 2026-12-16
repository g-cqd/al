internal import AemiFileSystem
internal import AlCheck
internal import AlLink
internal import AlLint
internal import AlParse
internal import AlVerify
internal import Foundation

extension AlCLI {
    static func parseTimeoutMs(_ args: [String]) -> Int? {
        guard let raw = optionValue(args, flag: "--timeout") else { return nil }
        guard let ms = Int(raw), ms > 0 else {
            writeStderr("al: invalid --timeout value '\(raw)' (expected positive milliseconds)\n")
            exit(1)
        }
        return ms
    }

    static func runTestCommand(
        checked: CheckedModule,
        source: String,
        filePath: String,
        filter: String? = nil,
        certifyRUP: Bool = false,
        sanitizeThread: Bool = false,
        timeoutMs: Int? = nil,
        checkLeaks: Bool = false
    ) throws {
        let report = Verifier.verify(checked, certifyRUP: certifyRUP)
        guard report.allProven && (!certifyRUP || report.allRUPCertified) else {
            writeStderr("test aborted: formal verification failed\n")
            exit(1)
        }
        let outcomes = try AlTestRunner.runTests(
            checked,
            filter: filter,
            sanitizeThread: sanitizeThread,
            timeoutMs: timeoutMs,
            checkLeaks: checkLeaks
        )
        let docOutcomes = runDocExamples(
            source: source,
            filePath: filePath,
            moduleName: checked.module.name.joined(separator: "."),
            filter: filter,
            sanitizeThread: sanitizeThread
        )
        var failed = 0
        for item in outcomes {
            let suffix = item.failureMessage.map { " — \($0)" } ?? ""
            print(
                "[\(item.passed ? "PASS" : "FAIL")] \(item.traitSummary)\(item.name) (\(item.durationMicros) us)\(suffix)"
            )
            if !item.passed { failed += 1 }
        }
        for (item, err) in docOutcomes {
            let suffix = err.map { " — \($0)" } ?? ""
            print("[\(item.passed ? "PASS" : "FAIL")] [doc] \(item.name) (\(item.durationMicros) us)\(suffix)")
            if !item.passed { failed += 1 }
        }
        let total = outcomes.count + docOutcomes.count
        if let filter, !filter.isEmpty, total == 0 {
            writeStderr("al test: no tests matched filter '\(filter)'\n")
            exit(1)
        }
        print("\(total - failed)/\(total) tests passed")
        if failed > 0 { exit(1) }
    }

    static func resolveProofCachePath() -> String {
        if let env = ProcessInfo.processInfo.environment["AL_PROOF_CACHE"], !env.isEmpty {
            return env
        }
        return "\(FileManager.default.homeDirectoryForCurrentUser.path)/.cache/al/proofs.json"
    }

    private struct DirectoryFileOutcome: Sendable {
        var stdoutLines: [String] = []
        var stderrLines: [String] = []
        var testsRun: Int = 0
        var testsPassed: Int = 0
        var obligations: Int = 0
        var failed: Bool = false
    }

    private final class ResultsBox: @unchecked Sendable {
        private let lock = NSLock()
        var items: [DirectoryFileOutcome]
        init(count: Int) { self.items = Array(repeating: DirectoryFileOutcome(), count: count) }
        func set(_ index: Int, _ value: DirectoryFileOutcome) {
            lock.lock()
            items[index] = value
            lock.unlock()
        }
    }

    static func runDirectoryCommand(
        cmd: String,
        dirPath: String,
        filter: String? = nil,
        proofCachePath: String? = nil,
        certifyRUP: Bool = false,
        allTargets: Bool = false,
        targetFacts: TargetFacts = .host,
        sanitizeThread: Bool = false,
        timeoutMs: Int? = nil,
        checkLeaks: Bool = false
    ) {
        let files = collectAlFiles(in: dirPath)
        guard !files.isEmpty else { return }

        // Evaluate all files in parallel across available CPU cores, then print in deterministic sorted order.
        let box = ResultsBox(count: files.count)
        DispatchQueue.concurrentPerform(iterations: files.count) { idx in
            let outcome = evaluateDirectoryFile(
                cmd: cmd,
                file: files[idx],
                filter: filter,
                certifyRUP: certifyRUP,
                allTargets: allTargets,
                targetFacts: targetFacts,
                sanitizeThread: sanitizeThread,
                timeoutMs: timeoutMs,
                checkLeaks: checkLeaks
            )
            box.set(idx, outcome)
        }

        var totalTests = 0
        var totalPassed = 0
        var totalObligations = 0
        var anyFailure = false
        for res in box.items {
            for line in res.stdoutLines { print(line) }
            for line in res.stderrLines { writeStderr("\(line)\n") }
            totalTests += res.testsRun
            totalPassed += res.testsPassed
            totalObligations += res.obligations
            if res.failed { anyFailure = true }
        }
        if let proofCachePath, ProofCache.shared.stats.misses > 0 {
            try? ProofCache.shared.save(toPath: proofCachePath)
        }
        if cmd == "test" {
            if let filter, !filter.isEmpty, totalTests == 0 {
                writeStderr("al test: no tests matched filter '\(filter)'\n")
                exit(1)
            }
            print(
                "summary: \(totalPassed)/\(totalTests) tests passed, \(totalObligations) FormalSAT obligations proven across \(files.count) files"
            )
        } else if cmd == "verify" {
            print("summary: \(totalObligations) FormalSAT obligations verified across \(files.count) files")
        }
        if anyFailure { exit(1) }
    }

    static func runCheckAllTargets(module mod: ModuleFile, filePath: String) {
        let (ok, outputLines, errLines) = checkAllTargets(module: mod, filePath: filePath)
        for line in errLines { writeStderr("\(line)\n") }
        if !ok { exit(1) }
        for line in outputLines { print(line) }
    }

    static func checkAllTargets(
        module mod: ModuleFile,
        filePath: String
    ) -> (ok: Bool, stdout: [String], stderr: [String]) {
        let targets = TargetFacts.allSupportedTargets
        var results: [(target: TargetFacts, checked: CheckedModule)] = []
        results.reserveCapacity(targets.count)
        for t in targets {
            results.append((t, Checker.check(mod, target: t)))
        }
        let allValid = results.allSatisfy { $0.checked.isValid }
        if allValid {
            let fnCount = results.first?.checked.functionTypes.count ?? 0
            let line =
                "ok: \(mod.name.joined(separator: ".")) (\(mod.policy), \(fnCount) funs, \(targets.count) targets)"
            return (true, [line], [])
        }

        // Deduplicate diagnostics identical across ALL targets so universal errors print once without noise,
        // while target-specific errors are clearly prefixed with `[<target>]`.
        var diagTargets: [String: (rendered: String, targets: [String])] = [:]
        var diagOrder: [String] = []
        for (target, checked) in results where !checked.isValid {
            for diag in checked.diagnostics {
                let scope = diag.functionName.map { " [\($0)]" } ?? ""
                let position = checked.location(of: diag).map { "\(filePath):\($0.line):\($0.column): " } ?? ""
                let rendered = "\(position)check error\(scope): \(diag.message)"
                if diagTargets[rendered] == nil {
                    diagTargets[rendered] = (rendered, [target.displayLabel])
                    diagOrder.append(rendered)
                } else {
                    diagTargets[rendered]?.targets.append(target.displayLabel)
                }
            }
        }
        var stderrLines: [String] = []
        for key in diagOrder {
            guard let entry = diagTargets[key] else { continue }
            if entry.targets.count == targets.count {
                stderrLines.append(entry.rendered)
            } else {
                for lbl in entry.targets {
                    stderrLines.append("[\(lbl)] \(entry.rendered)")
                }
            }
        }
        return (false, [], stderrLines)
    }

    private static func evaluateDirectoryFile(
        cmd: String,
        file: String,
        filter: String?,
        certifyRUP: Bool,
        allTargets: Bool,
        targetFacts: TargetFacts,
        sanitizeThread: Bool = false,
        timeoutMs: Int? = nil,
        checkLeaks: Bool = false
    ) -> DirectoryFileOutcome {
        var out = DirectoryFileOutcome()
        guard let source = try? String(contentsOfFile: file, encoding: .utf8) else { return out }
        do {
            let parsed = try Parser.parse(source)
            if cmd == "lint" {
                let violations = AlLinter.lint(source: source, module: parsed)
                if violations.isEmpty {
                    out.stdoutLines.append("[LINT OK] \(file)")
                } else {
                    out.failed = true
                    for v in violations { out.stderrLines.append("lint [\(v.rule)] \(file): \(v.message)") }
                }
                return out
            }
            let (mod, importDiags) = ModuleLoader.resolveWithDiagnostics(parsed, filePath: file)
            guard importDiags.isEmpty else {
                out.failed = true
                for d in importDiags { out.stderrLines.append("import error (\(file)): \(d.message)") }
                return out
            }
            if cmd == "check", allTargets {
                let (ok, stdoutLines, stderrLines) = checkAllTargets(module: mod, filePath: file)
                if ok {
                    out.stdoutLines.append(
                        "[CHECK OK] \(file) (\(mod.policy), \(TargetFacts.allSupportedTargets.count) targets)"
                    )
                } else {
                    out.failed = true
                    out.stderrLines.append(contentsOf: stderrLines)
                }
                _ = stdoutLines
                return out
            }
            let checked = Checker.check(mod, target: targetFacts)
            guard checked.isValid else {
                out.failed = true
                out.stderrLines.append("check failed: \(file)")
                return out
            }
            if cmd == "check" {
                out.stdoutLines.append("[CHECK OK] \(file) (\(mod.policy), \(checked.functionTypes.count) funs)")
                return out
            }
            let report = Verifier.verify(checked, certifyRUP: certifyRUP)
            out.obligations = report.receipts.reduce(0) { $0 + $1.obligationsChecked }
            guard report.allProven && (!certifyRUP || report.allRUPCertified) else {
                out.failed = true
                out.stderrLines.append("verify failed: \(file)")
                return out
            }
            if cmd == "verify" {
                out.stdoutLines.append("[PROVEN] \(file) (\(out.obligations) obligations)")
                return out
            }
            let outcomes = try AlTestRunner.runTests(
                checked,
                filter: filter,
                sanitizeThread: sanitizeThread,
                timeoutMs: timeoutMs,
                checkLeaks: checkLeaks
            )
            appendTestOutcomes(outcomes, file: file, into: &out)
            let docOutcomes = runDocExamples(
                source: source,
                filePath: file,
                moduleName: mod.name.joined(separator: "."),
                filter: filter,
                sanitizeThread: sanitizeThread
            )
            appendDocOutcomes(docOutcomes, file: file, into: &out)
        } catch {
            out.failed = true
            out.stderrLines.append("al error (\(file)): \(error)")
        }
        return out
    }

    private static func appendTestOutcomes(
        _ outcomes: [AlTestOutcome],
        file: String,
        into out: inout DirectoryFileOutcome
    ) {
        for item in outcomes {
            out.testsRun += 1
            if item.passed { out.testsPassed += 1 } else { out.failed = true }
            let suffix = item.failureMessage.map { " — \($0)" } ?? ""
            out.stdoutLines.append(
                "[\(item.passed ? "PASS" : "FAIL")] \(item.traitSummary)\(file) :: \(item.name) (\(item.durationMicros) us)\(suffix)"
            )
        }
    }

    private static func appendDocOutcomes(
        _ outcomes: [(outcome: AlTestOutcome, error: String?)],
        file: String,
        into out: inout DirectoryFileOutcome
    ) {
        for (item, err) in outcomes {
            out.testsRun += 1
            if item.passed {
                out.testsPassed += 1
            } else {
                out.failed = true
                if let err { out.stderrLines.append("doc example error (\(file) :: \(item.name)): \(err)") }
            }
            out.stdoutLines.append(
                "[\(item.passed ? "PASS" : "FAIL")] [doc] \(file) :: \(item.name) (\(item.durationMicros) us)"
            )
        }
    }

    static func collectAlFiles(in dirPath: String) -> [String] {
        let policy = DirectoryWalk.Policy(
            skippedNames: [".git", ".build", ".al-cache"],
            includesHidden: false,
            accepts: { candidate in
                candidate.kind == .directory || candidate.name.hasSuffix(".al")
            }
        )
        guard let result = try? DirectoryWalk.walk(dirPath, policy: policy) else { return [] }
        return result.entries
            .filter { $0.kind == .file && $0.relativePath.hasSuffix(".al") }
            .map { (dirPath as NSString).appendingPathComponent($0.relativePath) }
            .sorted()
    }
}
