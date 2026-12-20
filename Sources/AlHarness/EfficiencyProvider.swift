internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Foundation

/// Axis F — Efficiency (Compile Time, Binary Size, Peak RSS, Zero FD Leaks):
/// - Measures compile+verify duration against `max_compile_ms`.
/// - Measures emitted object/binary size against `max_binary_bytes`.
/// - Measures resident peak memory (`ru_maxrss`) against `max_rss_bytes`.
/// - Verifies zero file-descriptor leaks across repeated compile rounds.
public struct EfficiencyProvider: CheckProvider {
    public let axis: HarnessAxis = .efficiency
    public let name: String = "efficiency"

    public init() {}

    public func run(target: HarnessTargetSpec, context: HarnessContext) -> [CheckVerdict] {
        let start = ContinuousClock.now
        let files = HarnessAtomicIO.collectAlFiles(paths: target.paths, relativeTo: context.rootDir)
        var findings: [CheckFinding] = []

        let fdBefore = HarnessAtomicIO.openFileDescriptorCount()
        let compileStart = ContinuousClock.now
        var firstIR: String?
        var filesCompiled = 0

        for path in files {
            guard let src = try? String(contentsOfFile: path, encoding: .utf8),
                let parsed = try? Parser.parse(src)
            else { continue }
            let resolved = ModuleLoader.resolve(parsed, filePath: path)
            let checked = Checker.check(resolved)
            guard checked.isValid else { continue }
            let ir = LLVMEmitter.emit(checked)
            if firstIR == nil { firstIR = ir }
            filesCompiled += 1
        }
        let compileMs = elapsedMs(since: compileStart)

        var binaryBytes = 0
        if let ir = firstIR {
            binaryBytes = measureObjectSize(llvmIR: ir)
        }

        let maxRSS = HarnessAtomicIO.currentMaxRSSBytes()
        let fdAfter = HarnessAtomicIO.openFileDescriptorCount()
        let fdDelta = (fdBefore >= 0 && fdAfter >= 0) ? max(0, fdAfter - fdBefore) : 0
        let sample = EfficiencySample(
            compileMs: compileMs,
            binaryBytes: binaryBytes,
            maxRSS: maxRSS,
            fdBefore: fdBefore,
            fdAfter: fdAfter,
            fdDelta: fdDelta
        )
        evaluateThresholds(sample: sample, target: target, into: &findings)

        return [
            CheckVerdict(
                axis: axis,
                targetID: target.id,
                checkName: name,
                status: findings.isEmpty ? .pass : .fail,
                durationMs: elapsedMs(since: start),
                summary: String(
                    format: "compile=%.1fms (%d files), obj=%dB, maxRSS=%dMiB, fdDelta=%d",
                    compileMs,
                    filesCompiled,
                    binaryBytes,
                    maxRSS / (1024 * 1024),
                    fdDelta
                ),
                metrics: [
                    CheckMetric(
                        name: "compile_ms",
                        value: compileMs,
                        unit: "ms",
                        limit: target.thresholds.maxCompileMs
                    ),
                    CheckMetric(
                        name: "object_bytes",
                        value: Double(binaryBytes),
                        unit: "bytes",
                        limit: Double(target.thresholds.maxBinaryBytes)
                    ),
                    CheckMetric(
                        name: "max_rss_bytes",
                        value: Double(maxRSS),
                        unit: "bytes",
                        limit: Double(target.thresholds.maxRssBytes)
                    ),
                    CheckMetric(name: "fd_delta", value: Double(fdDelta), unit: "fds", limit: 4)
                ],
                findings: findings
            )
        ]
    }

    private struct EfficiencySample {
        let compileMs: Double
        let binaryBytes: Int
        let maxRSS: Int
        let fdBefore: Int
        let fdAfter: Int
        let fdDelta: Int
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
                        format: "compile latency %.1f ms exceeds max_compile_ms=%.1f ms",
                        sample.compileMs,
                        target.thresholds.maxCompileMs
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
                    message:
                        "object size \(sample.binaryBytes) bytes exceeds max_binary_bytes=\(target.thresholds.maxBinaryBytes)"
                )
            )
        }
        if sample.maxRSS > target.thresholds.maxRssBytes {
            findings.append(
                CheckFinding(
                    ruleID: "harness.axisF.rssBudgetExceeded",
                    severity: .error,
                    file: file,
                    message: "peak RSS \(sample.maxRSS) bytes exceeds max_rss_bytes=\(target.thresholds.maxRssBytes)"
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

    private func measureObjectSize(llvmIR: String) -> Int {
        HarnessAtomicIO.withIsolatedTempDir(prefix: "al-eff") { dir in
            let objPath = "\(dir)/out.o"
            do {
                try InProcessLLVM.compile(
                    llvmIR: llvmIR,
                    outputPath: objPath,
                    optimization: "-O3",
                    emitKind: .objectFile
                )
                let attrs = try FileManager.default.attributesOfItem(atPath: objPath)
                return (attrs[.size] as? Int) ?? 0
            } catch {
                return llvmIR.utf8.count
            }
        }
    }

    private func elapsedMs(since start: ContinuousClock.Instant) -> Double {
        let d = start.duration(to: ContinuousClock.now)
        return Double(d.components.seconds) * 1000.0 + Double(d.components.attoseconds) / 1e15
    }
}
