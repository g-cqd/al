import AlMutate
import Foundation
import Testing

/// `al mutate` must never report a clean result for a file it could not analyze, and must never hang.
@Suite("AlMutate fails closed and is time-bounded")
struct AlMutateFailClosedTests {
    private func runOn(
        _ source: String,
        timeoutMs: Int = 30_000,
        tier: AlMutateTier = .standard
    ) throws -> AlMutationRunReport {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("al-mut-fc-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("target.al").path
        try source.write(toFile: path, atomically: true, encoding: .utf8)
        let config = AlMutationRunConfig(planOptions: AlPlanOptions(tier: tier), timeoutMs: timeoutMs)
        return AlMutationEngine.run(filePaths: [path], config: config)
    }

    @Test("A file that does not parse is reported and fails the gate")
    func unparseableFileFailsTheGate() throws {
        let report = try runOn("mod p\npub fun f( -> u32 { 1 }\n")
        #expect(report.unanalyzed?.first?.reason.hasPrefix("does not parse") == true)
        #expect(!AlMutationQualityGate().evaluate(current: report).passed)
    }

    @Test("A file whose own tests fail is reported instead of producing verdicts")
    func failingBaselineFailsTheGate() throws {
        let report = try runOn(
            "mod p\npub fun add1(_ x: u32) -> u32 { x +% 1 }\nsuite \"s\" { test \"wrong\" { add1(1) == 3 } }\n"
        )
        #expect(report.unanalyzed?.first?.reason.contains("unmutated tests fail") == true)
        #expect(!report.outcomes.contains { $0.verdict.isKilled || $0.verdict == .survived })
        #expect(!AlMutationQualityGate().evaluate(current: report).passed)
    }

    @Test("A hanging test is stopped at the deadline and the file is reported")
    func hangingBaselineIsBounded() throws {
        let src = """
            mod p
            pub fun add1(_ x: u32) -> u32 { x +% 1 }
            fun spin() -> bool {
                var i: u32 = 0
                for i < 10 limit 10 - i { i = i *% 1 }
                true
            }
            suite "s" {
                test "hangs" { add1(1) == 2 && spin() }
            }
            """
        let start = Date()
        let report = try runOn(src, timeoutMs: 300)
        #expect(Date().timeIntervalSince(start) < 30)  // lint:allow
        #expect(report.unanalyzed?.first?.reason.contains("did not finish") == true)
    }

    @Test("Removing a defer that frees a heap buffer is killed by the ownership check, not counted as unviable")
    func safetyRejectionIsACheckKill() throws {
        let src = """
            safe mod p
            pub fun sum4() -> u32 {
                var h: Span<u8> = Span<u8>.allocate(count: 4)
                defer { h.deallocate() }
                h[0] = 1
                h[0] as u32
            }
            suite "s" { test "t" { sum4() == 1 } }
            """
        let report = try runOn(src, tier: .experimental)
        let removed = report.outcomes.first { $0.rule == .removeDefer }
        #expect(removed?.verdict == .killedByCheck, "got \(String(describing: removed))")
        #expect(removed?.detail?.contains("not freed") == true)
    }
}
