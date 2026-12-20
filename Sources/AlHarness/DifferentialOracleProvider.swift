internal import AlCheck
internal import AlEmitC
internal import AlEmitLLVM
internal import AlLink
internal import AlParse
internal import AlProcess
internal import Foundation

/// Result of executing one corpus program across `LLVM -O0`, `LLVM -O3`, and `C11`.
public struct DifferentialRunResult: Sendable, Equatable {
    public let programName: String
    public let llvmO0Result: Int64?
    public let llvmO3Result: Int64?
    public let c11Result: Int64?
    public let agreed: Bool
    public let detail: String

    public init(
        programName: String,
        llvmO0Result: Int64?,
        llvmO3Result: Int64?,
        c11Result: Int64?,
        agreed: Bool,
        detail: String
    ) {
        self.programName = programName
        self.llvmO0Result = llvmO0Result
        self.llvmO3Result = llvmO3Result
        self.c11Result = c11Result
        self.agreed = agreed
        self.detail = detail
    }
}

/// Axis B — Multi-Backend Differential Oracle (curated + YARPGen / Semantic-Reification seeded generator):
/// Executes curated and deterministically generated `al` programs across `LLVM -O0`, `LLVM -O3`, and `C11`
/// and asserts bit-identical outputs across every backend.
public struct DifferentialOracleProvider: CheckProvider {
    public let axis: HarnessAxis = .proof
    public let name: String = "differential_oracle"

    public init() {}

    public func run(target: HarnessTargetSpec, context: HarnessContext) -> [CheckVerdict] {
        let start = ContinuousClock.now
        let curated = context.profile == .full ? Self.fullCorpus : Self.fastCorpus
        let seedCount = context.profile == .full ? 8 : 3
        let generated = (0 ..< seedCount)
            .map { idx in
                Self.generateSeededProgram(seed: UInt64(0xA31_C0DE_0001) &+ UInt64(idx) &* 0x9E37_79B9)
            }
        let corpus = curated + generated

        var findings: [CheckFinding] = []
        var passed = 0
        for entry in corpus {
            let outcome = Self.runSingle(
                name: entry.name,
                source: entry.source,
                entrySymbol: "oracleEntry",
                timeoutSeconds: min(context.timeoutSeconds, 30)
            )
            if outcome.agreed {
                passed += 1
            } else {
                findings.append(
                    CheckFinding(
                        ruleID: "harness.axisB.differentialMismatch",
                        severity: .error,
                        file: "<differential:\(entry.name)>",
                        message: outcome.detail
                    )
                )
            }
        }

        return [
            CheckVerdict(
                axis: axis,
                targetID: target.id,
                checkName: name,
                status: findings.isEmpty ? .pass : .fail,
                durationMs: elapsedMs(since: start),
                summary:
                    "\(passed)/\(corpus.count) programs (\(curated.count) curated + \(generated.count) seeded) agreed across LLVM-O0/O3/C11",
                metrics: [
                    CheckMetric(name: "differential_programs_agreed", value: Double(passed), unit: "count"),
                    CheckMetric(
                        name: "differential_mismatches",
                        value: Double(corpus.count - passed),
                        unit: "count",
                        limit: 0
                    )
                ],
                findings: findings
            )
        ]
    }

    private static func failureResult(name: String, detail: String) -> DifferentialRunResult {
        DifferentialRunResult(
            programName: name,
            llvmO0Result: nil,
            llvmO3Result: nil,
            c11Result: nil,
            agreed: false,
            detail: detail
        )
    }

    public static func runSingle(
        name: String,
        source: String,
        entrySymbol: String,
        timeoutSeconds: Int = 30
    ) -> DifferentialRunResult {
        guard let parsed = try? Parser.parse(source) else {
            return failureResult(name: name, detail: "parse failed")
        }
        let checked = Checker.check(parsed)
        guard checked.isValid else {
            return failureResult(
                name: name,
                detail: "typecheck failed: \(checked.diagnostics.map(\.message).joined(separator: "; "))"
            )
        }

        let llvmIR = LLVMEmitter.emit(checked)
        let c11Header = CEmitter.emit(checked)
        let driverC = """
            #include <stdint.h>
            #include <stdio.h>
            extern int64_t \(entrySymbol)(void);
            int main(void) { printf("%lld\\n", (long long)\(entrySymbol)()); return 0; }
            """

        return HarnessAtomicIO.withIsolatedTempDir(prefix: "al-diff-\(name)") { dir in
            let llPath = "\(dir)/mod.ll"
            let drvPath = "\(dir)/driver.c"
            let c11MainPath = "\(dir)/c11_main.c"
            let c11Full =
                c11Header
                + "\n#include <stdio.h>\nint main(void) { printf(\"%lld\\n\", (long long)\(entrySymbol)()); return 0; }\n"
            guard (try? HarnessAtomicIO.writeAtomically(llvmIR, toPath: llPath)) != nil,
                (try? HarnessAtomicIO.writeAtomically(driverC, toPath: drvPath)) != nil,
                (try? HarnessAtomicIO.writeAtomically(c11Full, toPath: c11MainPath)) != nil
            else {
                return failureResult(name: name, detail: "failed writing temp driver files")
            }

            let o0 = buildAndRunLLVM(
                llPath: llPath,
                drvPath: drvPath,
                outBin: "\(dir)/bin_o0",
                opt: "-O0",
                timeout: timeoutSeconds
            )
            let o3 = buildAndRunLLVM(
                llPath: llPath,
                drvPath: drvPath,
                outBin: "\(dir)/bin_o3",
                opt: "-O3",
                timeout: timeoutSeconds
            )
            let c11 = buildAndRunC11(cPath: c11MainPath, outBin: "\(dir)/bin_c11", timeout: timeoutSeconds)

            let agreed = (o0 != nil && o0 == o3 && o0 == c11)
            let detail =
                agreed
                ? "agreed=\(o0 ?? 0)"
                : "mismatch: O0=\(o0.map(String.init) ?? "err") O3=\(o3.map(String.init) ?? "err") C11=\(c11.map(String.init) ?? "err")"
            return DifferentialRunResult(
                programName: name,
                llvmO0Result: o0,
                llvmO3Result: o3,
                c11Result: c11,
                agreed: agreed,
                detail: detail
            )
        }
    }

    /// Deterministically synthesizes a well-typed UB-free `al` program from `seed` (splitmix64)
    /// exercising wrapping/saturating arithmetic, bitops, bounded shifts, loops, and branches.
    public static func generateSeededProgram(seed: UInt64) -> (name: String, source: String) {
        var rng = seed
        func nextU64() -> UInt64 {
            rng &+= 0x9E37_79B9_7F4A_7C15
            var z = rng
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        let initA = (nextU64() & 0xFFFF) + 17
        let initB = (nextU64() & 0xFFFF) + 31
        let iters = Int(nextU64() % 12) + 6
        let ops = ["+%", "-%", "*%", "+|", "-|", "^", "&", "|"]
        var bodyLines: [String] = []
        bodyLines.append("    var a: u64 = \(initA)")
        bodyLines.append("    var b: u64 = \(initB)")
        bodyLines.append("    for i in 0..\(iters) {")
        for step in 0 ..< 4 {
            let op = ops[Int(nextU64() % UInt64(ops.count))]
            let shift = Int(nextU64() % 19) + 1
            let k = (nextU64() & 0x3FF) + 1
            if step % 2 == 0 {
                bodyLines.append("        let t\(step): u64 = (a \(op) (\(k) +% (i as u64))) ^ (b >> \(shift))")
                bodyLines.append("        if (t\(step) & 1) == 0 { a = a +% t\(step) } else { b = b ^ t\(step) }")
            } else {
                bodyLines.append("        let t\(step): u64 = (b \(op) \(k)) +% (a >> \(shift))")
                bodyLines.append("        a = (a ^ t\(step)) +% 1")
            }
        }
        bodyLines.append("    }")
        bodyLines.append("    ((a ^ b) & 0x7fffffffffffffff) as i64")
        let name = String(format: "gen_%08llx", seed & 0xFFFF_FFFF)
        let src = "safe mod diff.\(name)\npub fun oracleEntry() -> i64 {\n\(bodyLines.joined(separator: "\n"))\n}\n"
        return (name, src)
    }

    private static func buildAndRunLLVM(
        llPath: String,
        drvPath: String,
        outBin: String,
        opt: String,
        timeout: Int
    ) -> Int64? {
        do {
            try LinkerDriver.linkExecutable(inputs: [llPath, drvPath], outputPath: outBin, optimization: opt)
        } catch {
            return nil
        }
        let res = AlProcess.run(outBin, args: [], timeoutSeconds: timeout)
        guard !res.timedOut, res.status == 0 else { return nil }
        return Int64(res.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func buildAndRunC11(cPath: String, outBin: String, timeout: Int) -> Int64? {
        let clang = LinkerDriver.resolveDevClangPath()
        let build = AlProcess.run(clang, args: ["-std=c11", "-O2", cPath, "-o", outBin], timeoutSeconds: timeout)
        guard !build.timedOut, build.status == 0 else { return nil }
        let res = AlProcess.run(outBin, args: [], timeoutSeconds: timeout)
        guard !res.timedOut, res.status == 0 else { return nil }
        return Int64(res.stdout.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static let fastCorpus: [(name: String, source: String)] = [
        (
            "arith_sat_wrap",
            "safe mod diff.arith\npub fun oracleEntry() -> i64 {\n let a: u64 = 200 +% 100\n let b: u64 = 10 -| 40\n ((a ^ 0x55) + (b * 3)) as i64\n}\n"
        ),
        (
            "loop_and_branches",
            "safe mod diff.branches\npub fun oracleEntry() -> i64 {\n var acc: i64 = 0\n for i in 0..16 {\n  let x: i64 = (i as i64) * 3\n  if i % 2 == 0 { let y: i64 = x + 7\n acc = acc + y } else { acc = acc + x }\n }\n acc\n}\n"
        )
    ]

    private static let fullCorpus: [(name: String, source: String)] =
        fastCorpus + [
            (
                "switch_and_bitops",
                "safe mod diff.bitops\npub fun oracleEntry() -> i64 {\n var h: u64 = 0x9e3779b97f4a7c15\n for i in 0..32 {\n  let v: u64 = (i as u64) +% 1\n  h = (h ^ (v *% 0xbf58476d1ce4e5b9)) +% (h >> 17)\n }\n (h & 0x7fffffffffffffff) as i64\n}\n"
            )
        ]

    private func elapsedMs(since start: ContinuousClock.Instant) -> Double {
        let d = start.duration(to: ContinuousClock.now)
        return Double(d.components.seconds) * 1000.0 + Double(d.components.attoseconds) / 1e15
    }
}
