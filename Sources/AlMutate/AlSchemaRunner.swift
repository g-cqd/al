public import AlCheck
internal import AlEmitLLVM
internal import AlLink
public import AlParse
internal import Foundation

/// Runtime outcome of one mutant executed inside a batched LLVM Mutant Schema binary.
public enum AlSchemaRuntimeVerdict: Sendable, Equatable {
    case passed
    case failed(detail: String)
    case crashed(signal: Int32)
    case timeout
    case uncovered
}

/// Summary of one batched LLVM schema compilation and execution run.
public struct AlSchemaBatchResult: Sendable {
    public let verdicts: [Int: AlSchemaRuntimeVerdict]
    public let elapsedMicros: [Int: UInt64]
    public let coverageMatrix: [Int: [Int]]
    public let peakDiskBytes: UInt64
    public let totalTests: Int
    public let baselinePassed: Bool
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
            return emptyFailure(testCount: testCount)
        }
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        guard let binPath = compileSchemaBinary(checked: checked, sites: sites, testCount: testCount, in: tmpDir) else {
            return emptyFailure(testCount: testCount)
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
    ) -> String? {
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
            return binPath
        } catch {
            return nil
        }
    }

    private static func executeSchemaBinary(
        binPath: String,
        sites: [AlMutationSite],
        testCount: Int,
        timeoutMs: Int,
        in tmpDir: URL
    ) -> AlSchemaBatchResult {
        let covRun = runProcess(binPath, args: ["--coverage-matrix", "--timeout-ms", "\(timeoutMs)"])
        let (baselineOK, covMatrix) = parseCoverageMatrix(stdout: covRun.stdout)
        guard covRun.status == 0 && baselineOK else {
            return AlSchemaBatchResult(
                verdicts: [:],
                elapsedMicros: [:],
                coverageMatrix: covMatrix,
                peakDiskBytes: directoryBytes(tmpDir),
                totalTests: testCount,
                baselinePassed: false
            )
        }
        var verdicts: [Int: AlSchemaRuntimeVerdict] = [:]
        var elapsed: [Int: UInt64] = [:]
        var planLines: [String] = []
        for site in sites {
            let tests = covMatrix[site.siteIndex] ?? []
            if tests.isEmpty {
                verdicts[site.siteIndex] = .uncovered
                elapsed[site.siteIndex] = 0
            } else {
                planLines.append("\(site.siteIndex) \(tests.map(String.init).joined(separator: ","))")
            }
        }
        if !planLines.isEmpty {
            let planPath = tmpDir.appendingPathComponent("batch_plan.txt").path
            if (try? (planLines.joined(separator: "\n") + "\n")
                .write(toFile: planPath, atomically: true, encoding: .utf8))
                != nil
            {
                let batchRun = runProcess(binPath, args: ["--batch", planPath, "--timeout-ms", "\(timeoutMs)"])
                parseBatchResults(stdout: batchRun.stdout, verdicts: &verdicts, elapsed: &elapsed)
            }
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

    private static func emptyFailure(testCount: Int) -> AlSchemaBatchResult {
        AlSchemaBatchResult(
            verdicts: [:],
            elapsedMicros: [:],
            coverageMatrix: [:],
            peakDiskBytes: 0,
            totalTests: testCount,
            baselinePassed: false
        )
    }

    private static func runProcess(_ executable: String, args: [String]) -> (status: Int32, stdout: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return (proc.terminationStatus, String(decoding: data, as: UTF8.self))
        } catch {
            return (-1, "")
        }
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
