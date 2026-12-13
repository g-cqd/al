public import AlCheck
internal import AlEmitLLVM
internal import AlLink
public import AlParse
internal import AlProcess
internal import Foundation

/// Runtime outcome of one mutant executed inside a batched LLVM Mutant Schema binary.
public enum AlSchemaRuntimeVerdict: Sendable, Equatable {
    case passed
    case failed(detail: String)
    case crashed(signal: Int32)
    case timeout
    case uncovered
    /// The runner was stopped at its overall deadline before this mutant ran.
    case notRun
}

/// Summary of one batched LLVM schema compilation and execution run.
public struct AlSchemaBatchResult: Sendable {
    public let verdicts: [Int: AlSchemaRuntimeVerdict]
    public let elapsedMicros: [Int: UInt64]
    public let coverageMatrix: [Int: [Int]]
    public let peakDiskBytes: UInt64
    public let totalTests: Int
    public let baselinePassed: Bool
    /// Why the unmutated tests could not serve as a baseline (failing, hanging, or not runnable).
    public var baselineFailure: String? = nil
}

/// Single-compile batched LLVM Mutant Schema compiler & zero-pthread fork-worker runner.
public enum AlSchemaRunner {
    public static func runBatch(
        checked: CheckedModule,
        sites: [AlMutationSite],
        timeoutMs: Int = 3_000
    ) -> AlSchemaBatchResult {
        let testCount = countFlattenedTests(in: checked.module)
        guard testCount > 0, !sites.isEmpty else {
            return AlSchemaBatchResult(
                verdicts: [:],
                elapsedMicros: [:],
                coverageMatrix: [:],
                peakDiskBytes: 0,
                totalTests: testCount,
                baselinePassed: true
            )
        }
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("al-mutate-\(UUID().uuidString)")
        guard (try? FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)) != nil else {
            return emptyFailure(testCount: testCount, reason: "could not create a temporary build directory")
        }
        // `AL_MUTATE_KEEP_SCHEMA=1` keeps the schema IR and driver for inspection.
        let keep = ProcessInfo.processInfo.environment["AL_MUTATE_KEEP_SCHEMA"] == "1"
        defer { if !keep { try? FileManager.default.removeItem(at: tmpDir) } }
        if keep { FileHandle.standardError.write(Data("al mutate: schema kept in \(tmpDir.path)\n".utf8)) }

        let compiled = compileSchemaBinary(checked: checked, sites: sites, testCount: testCount, in: tmpDir)
        guard case .success(let binPath) = compiled else {
            let detail = if case .failure(let error) = compiled { firstLine(of: error.message) } else { "" }
            return emptyFailure(testCount: testCount, reason: "the mutant schema did not compile or link: \(detail)")
        }
        return executeSchemaBinary(
            binPath: binPath,
            sites: sites,
            testCount: testCount,
            timeoutMs: timeoutMs,
            in: tmpDir
        )
    }

    private static func compileSchemaBinary(
        checked: CheckedModule,
        sites: [AlMutationSite],
        testCount: Int,
        in tmpDir: URL
    ) -> Result<String, SchemaBuildError> {
        let maxSiteIdx = sites.map(\.siteIndex).max() ?? 1
        let variants = sites.map {
            MutationSchemaVariant(
                siteIndex: $0.siteIndex,
                qualifiedFunctionName: $0.functionName,
                mutatedFunction: $0.mutatedFunction
            )
        }
        let llPath = tmpDir.appendingPathComponent("schema.ll").path
        let driverPath = tmpDir.appendingPathComponent("schema_driver.c").path
        let binPath = tmpDir.appendingPathComponent("schema_runner").path
        let schemaIR = LLVMEmitter.emitMutationSchema(checked, variants: variants, totalSites: maxSiteIdx)
        let driverC = buildSchemaDriverC(testCount: testCount, hitSlots: maxSiteIdx + 1)
        do {
            try schemaIR.write(toFile: llPath, atomically: true, encoding: .utf8)
            try driverC.write(toFile: driverPath, atomically: true, encoding: .utf8)
            try LinkerDriver.linkExecutable(inputs: [driverPath, llPath], outputPath: binPath, optimization: "-O0")
            return .success(binPath)
        } catch {
            return .failure(SchemaBuildError(message: "\(error)"))
        }
    }

    struct SchemaBuildError: Error {
        let message: String
    }

    /// The first diagnostic line of a toolchain error, trimmed to fit a one-line report.
    static func firstLine(of message: String) -> String {
        let unescaped = message.replacingOccurrences(of: "\\n", with: "\n")
        let lines = unescaped.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let line = lines.first { $0.contains("error:") } ?? lines.first ?? ""
        return String(line.prefix(300))
    }

    private static func executeSchemaBinary(
        binPath: String,
        sites: [AlMutationSite],
        testCount: Int,
        timeoutMs: Int,
        in tmpDir: URL
    ) -> AlSchemaBatchResult {
        let maxMutantUs = UInt64(timeoutMs) * 1_000
        // The unmutated tests get the full per-mutant budget each; a hang here means no usable baseline.
        let covRun = runBounded(
            binPath,
            args: ["--coverage-matrix"],
            deadlineSeconds: Double(testCount) * Double(timeoutMs) / 1_000 + 10
        )
        let (baselineOK, covMatrix) = parseCoverageMatrix(stdout: covRun.stdout)
        guard !covRun.timedOut, covRun.status == 0, baselineOK else {
            let reason =
                covRun.timedOut
                ? "the unmutated tests did not finish within the time limit"
                : "the unmutated tests fail, so mutants cannot be judged against them"
            return failedBaseline(reason, matrix: covMatrix, testCount: testCount, tmpDir: tmpDir)
        }
        let baseline = parseBaselineTimes(stdout: covRun.stdout)
        var verdicts: [Int: AlSchemaRuntimeVerdict] = [:]
        var elapsed: [Int: UInt64] = [:]
        var planLines: [String] = []
        var budgetUs: UInt64 = 0
        for site in sites {
            let tests = covMatrix[site.siteIndex] ?? []
            if tests.isEmpty {
                verdicts[site.siteIndex] = .uncovered
                elapsed[site.siteIndex] = 0
                continue
            }
            // Litmus-style deadline: 10x the narrowed tests' baseline time plus 2 s, capped by --timeout-ms.
            let baseUs = tests.reduce(UInt64(0)) { $0 + (baseline[$1] ?? 0) }
            let mutantUs = min(maxMutantUs, baseUs * 10 + 2_000_000)
            budgetUs += mutantUs + 50_000
            planLines.append("\(site.siteIndex) \(mutantUs) \(tests.map(String.init).joined(separator: ","))")
        }
        if !planLines.isEmpty {
            let planPath = tmpDir.appendingPathComponent("batch_plan.txt").path
            if (try? (planLines.joined(separator: "\n") + "\n")
                .write(toFile: planPath, atomically: true, encoding: .utf8))
                != nil
            {
                let batchRun = runBounded(
                    binPath,
                    args: ["--batch", planPath, "--timeout-ms", "\(timeoutMs)"],
                    deadlineSeconds: Double(budgetUs) / 1_000_000 + 10
                )
                parseBatchResults(stdout: batchRun.stdout, verdicts: &verdicts, elapsed: &elapsed)
            }
            for site in sites where verdicts[site.siteIndex] == nil { verdicts[site.siteIndex] = .notRun }
        }
        return AlSchemaBatchResult(
            verdicts: verdicts,
            elapsedMicros: elapsed,
            coverageMatrix: covMatrix,
            peakDiskBytes: directoryBytes(tmpDir),
            totalTests: testCount,
            baselinePassed: true
        )
    }

    private static func failedBaseline(
        _ reason: String,
        matrix: [Int: [Int]],
        testCount: Int,
        tmpDir: URL
    ) -> AlSchemaBatchResult {
        var result = AlSchemaBatchResult(
            verdicts: [:],
            elapsedMicros: [:],
            coverageMatrix: matrix,
            peakDiskBytes: directoryBytes(tmpDir),
            totalTests: testCount,
            baselinePassed: false
        )
        result.baselineFailure = reason
        return result
    }

    public static func countFlattenedTests(in module: ModuleFile) -> Int {
        var count = 0
        for decl in module.declarations {
            switch decl {
                case .testDecl(let td): count += max(1, td.paramCases.count)
                case .suiteDecl(let suite):
                    for td in suite.tests { count += max(1, td.paramCases.count) }
                default: break
            }
        }
        return count
    }

    private static func emptyFailure(testCount: Int, reason: String) -> AlSchemaBatchResult {
        var result = AlSchemaBatchResult(
            verdicts: [:],
            elapsedMicros: [:],
            coverageMatrix: [:],
            peakDiskBytes: 0,
            totalTests: testCount,
            baselinePassed: false
        )
        result.baselineFailure = reason
        return result
    }

    /// Runs the schema driver through `AlProcess` (own process group, killed as a group at the deadline).
    private static func runBounded(
        _ executable: String,
        args: [String],
        deadlineSeconds: Double
    ) -> (status: Int32, stdout: String, timedOut: Bool) {
        let out = AlProcess.run(
            executable,
            args: args,
            timeoutSeconds: max(1, Int(deadlineSeconds.rounded(.up))),
            captureStdout: true,
            captureStderr: false,
            limitBytes: 64 << 20
        )
        return (out.status, out.stdout, out.timedOut)
    }

    private static func directoryBytes(_ url: URL) -> UInt64 {
        guard
            let items = try? FileManager.default.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [.fileSizeKey]
            )
        else { return 0 }
        return items.reduce(into: UInt64(0)) { acc, item in
            if let sz = try? item.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                acc += UInt64(max(0, sz))
            }
        }
    }
}
