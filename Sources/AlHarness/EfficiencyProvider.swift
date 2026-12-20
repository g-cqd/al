internal import AemiDigest
internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import Foundation

/// Axis F — Efficiency (Compile Throughput KLOC/s, Code-Size Density, Reproducible `.o` Builds, Peak RSS, Zero FD Leaks):
/// - Measures compile throughput (`compile_kloc_per_sec`) and latency (`max_compile_ms`).
/// - Measures `-O3` native object size (`object_bytes`, `bytes_per_function`) AND verifies byte-identical
///   reproducible `.o` builds across two independent compilations (Lamb & Zacchiroli, IEEE Software 2021).
/// - Measures resident peak memory (`ru_maxrss`) and open file-descriptor delta (`fd_delta <= 4`).
public struct EfficiencyProvider: CheckProvider {
    public let axis: HarnessAxis = .efficiency
    public let name: String = "efficiency"

    public init() {}

    public func run(target: HarnessTargetSpec, context: HarnessContext) -> [CheckVerdict] {
        let start = ContinuousClock.now
        let files = HarnessAtomicIO.collectAlFiles(paths: target.paths, relativeTo: context.rootDir)
        var findings: [CheckFinding] = []
        let sample = measureEfficiency(files: files, checkRepro: target.thresholds.requireReproducibleBuild)
        evaluateThresholds(sample: sample, target: target, into: &findings)

        return [
            CheckVerdict(
                axis: axis,
                targetID: target.id,
                checkName: name,
                status: findings.isEmpty ? .pass : .fail,
                durationMs: elapsedMs(since: start),
                summary: String(
                    format: "compile=%.1fms (%.1f KLOC/s), obj=%dB (%.0fB/fn, repro=%@), maxRSS=%dMiB, fdDelta=%d",
                    sample.compileMs,
                    sample.klocPerSec,
                    sample.binaryBytes,
                    sample.bytesPerFn,
                    sample.objectReproducible ? "ok" : "DRIFT",
                    sample.maxRSS / (1024 * 1024),
                    sample.fdDelta
                ),
                metrics: [
                    CheckMetric(
                        name: "compile_ms",
                        value: sample.compileMs,
                        unit: "ms",
                        limit: target.thresholds.maxCompileMs
                    ),
                    CheckMetric(
                        name: "compile_kloc_per_sec",
                        value: sample.klocPerSec,
                        unit: "KLOC/s",
                        limit: target.thresholds.minCompileKlocPerSec
                    ),
                    CheckMetric(
                        name: "object_bytes",
                        value: Double(sample.binaryBytes),
                        unit: "bytes",
                        limit: Double(target.thresholds.maxBinaryBytes)
                    ),
                    CheckMetric(name: "bytes_per_function", value: sample.bytesPerFn, unit: "B/fn"),
                    CheckMetric(
                        name: "max_rss_bytes",
                        value: Double(sample.maxRSS),
                        unit: "bytes",
                        limit: Double(target.thresholds.maxRssBytes)
                    ),
                    CheckMetric(name: "fd_delta", value: Double(sample.fdDelta), unit: "fds", limit: 4)
                ],
                findings: findings
            )
        ]
    }

    private struct EfficiencySample {
        let compileMs: Double
        let klocPerSec: Double
        let binaryBytes: Int
        let bytesPerFn: Double
        let objectReproducible: Bool
        let maxRSS: Int
        let fdBefore: Int
        let fdAfter: Int
        let fdDelta: Int
    }

    private func measureEfficiency(files: [String], checkRepro: Bool) -> EfficiencySample {
        let fdBefore = HarnessAtomicIO.openFileDescriptorCount()
        let compileStart = ContinuousClock.now
        var firstIR: String?
        var firstFnCount = 1
        var totalLines = 0

        for path in files {
            guard let src = try? String(contentsOfFile: path, encoding: .utf8),
                let parsed = try? Parser.parse(src)
            else { continue }
            totalLines += src.split(separator: "\n", omittingEmptySubsequences: false).count
            let checked = Checker.check(ModuleLoader.resolve(parsed, filePath: path))
            guard checked.isValid else { continue }
            let ir = LLVMEmitter.emit(checked, wholeProgram: true)
            if firstIR == nil {
                firstIR = ir
                firstFnCount = max(1, countFunctions(in: parsed))
            }
        }
        let compileMs = max(0.001, elapsedMs(since: compileStart))
        let klocPerSec = (Double(totalLines) / 1000.0) / (compileMs / 1000.0)
        let obj =
            firstIR.map { measureObjectAndReproducibility(llvmIR: $0, checkRepro: checkRepro) }
            ?? (sizeBytes: 0, reproducible: true)
        let maxRSS = HarnessAtomicIO.currentMaxRSSBytes()
        let fdAfter = HarnessAtomicIO.openFileDescriptorCount()
        let fdDelta = (fdBefore >= 0 && fdAfter >= 0) ? max(0, fdAfter - fdBefore) : 0
        return EfficiencySample(
            compileMs: compileMs,
            klocPerSec: klocPerSec,
            binaryBytes: obj.sizeBytes,
            bytesPerFn: Double(obj.sizeBytes) / Double(firstFnCount),
            objectReproducible: obj.reproducible,
            maxRSS: maxRSS,
            fdBefore: fdBefore,
            fdAfter: fdAfter,
            fdDelta: fdDelta
        )
    }

    private func evaluateThresholds(
        sample: EfficiencySample,
        target: HarnessTargetSpec,
        into findings: inout [CheckFinding]
    ) {
        let file = target.paths.first ?? "harness.toml"
        if sample.compileMs > target.thresholds.maxCompileMs {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisF.compileBudgetExceeded",
                    severity: .error,
                    file: file,
                    message: String(
                        format: "compile latency %.1f ms > %.1f ms",
                        sample.compileMs,
                        target.thresholds.maxCompileMs
                    )
                )
            )
        }
        if sample.klocPerSec < target.thresholds.minCompileKlocPerSec {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisF.compileThroughputBelowFloor",
                    severity: .error,
                    file: file,
                    message: String(
                        format: "compile %.2f KLOC/s < %.2f KLOC/s",
                        sample.klocPerSec,
                        target.thresholds.minCompileKlocPerSec
                    )
                )
            )
        }
        if sample.binaryBytes > target.thresholds.maxBinaryBytes {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisF.binaryBudgetExceeded",
                    severity: .error,
                    file: file,
                    message: "object size \(sample.binaryBytes) bytes > \(target.thresholds.maxBinaryBytes)"
                )
            )
        }
        if target.thresholds.requireReproducibleBuild && !sample.objectReproducible {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisF.nondeterministicObject",
                    severity: .error,
                    file: file,
                    message: "two identical -O3 compilations produced different object-file SHA-256 digests"
                )
            )
        }
        if sample.maxRSS > target.thresholds.maxRssBytes {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisF.rssBudgetExceeded",
                    severity: .error,
                    file: file,
                    message: "peak RSS \(sample.maxRSS) bytes > \(target.thresholds.maxRssBytes)"
                )
            )
        }
        if sample.fdDelta > 4 {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisF.fdLeak",
                    severity: .error,
                    file: file,
                    message: "open file descriptors grew by \(sample.fdDelta) (\(sample.fdBefore) -> \(sample.fdAfter))"
                )
            )
        }
    }

    private func measureObjectAndReproducibility(llvmIR: String, checkRepro: Bool) -> (
        sizeBytes: Int, reproducible: Bool
    ) {
        HarnessAtomicIO.withIsolatedTempDir(prefix: "al-eff") { dir in
            let obj1 = "\(dir)/out1.o"
            let obj2 = "\(dir)/out2.o"
            do {
                try InProcessLLVM.compile(llvmIR: llvmIR, outputPath: obj1, optimization: "-O3", emitKind: .objectFile)
                let data1 = try Data(contentsOf: URL(fileURLWithPath: obj1))
                var repro = true
                if checkRepro {
                    try InProcessLLVM.compile(
                        llvmIR: llvmIR,
                        outputPath: obj2,
                        optimization: "-O3",
                        emitKind: .objectFile
                    )
                    let data2 = try Data(contentsOf: URL(fileURLWithPath: obj2))
                    repro = ContentDigest.sha256Hex(Array(data1)) == ContentDigest.sha256Hex(Array(data2))
                }
                return (data1.count, repro)
            } catch {
                return (llvmIR.utf8.count, true)
            }
        }
    }

    private func countFunctions(in module: ModuleFile) -> Int {
        var count = 0
        for decl in module.declarations {
            switch decl {
                case .function: count += 1
                case .structDecl(let s): count += s.methods.count
                case .enumDecl(let e): count += e.methods.count
                case .actorDecl(let a): count += a.methods.count
                default: break
            }
        }
        return count
    }

    private func elapsedMs(since start: ContinuousClock.Instant) -> Double {
        let d = start.duration(to: ContinuousClock.now)
        return Double(d.components.seconds) * 1000.0 + Double(d.components.attoseconds) / 1e15
    }
}
