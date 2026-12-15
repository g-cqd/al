internal import AlCheck
internal import AlEmitLLVM
internal import AlLink
internal import AlLint
internal import AlParse
internal import AlVerify
internal import Foundation
internal import Testing

@Suite("al Standard Library (testing, concurrency, crypto, io, net, gpu, simd)")
struct StdlibTests {
    private static let stdlibFiles = [
        "stdlib/core/error.al",
        "stdlib/core/ops.al",
        "stdlib/core/literals.al",
        "stdlib/core/units.al",
        "stdlib/core/wide_int.al",
        "stdlib/collections/sequence.al",
        "stdlib/collections/array.al",
        "stdlib/collections/swiss_layout.al",
        "stdlib/collections/dictionary.al",
        "stdlib/finance/decimal.al",
        "stdlib/testing/assert.al",
        "stdlib/testing/registry.al",
        "stdlib/testing/clock.al",
        "stdlib/testing/probe.al",
        "stdlib/testing/task_spy.al",
        "stdlib/testing/property.al",
        "stdlib/testing/simulator.al",
        "stdlib/concurrency/parallel.al",
        "stdlib/concurrency/atomic.al",
        "stdlib/concurrency/sync.al",
        "stdlib/concurrency/task.al",
        "stdlib/concurrency/thread.al",
        "stdlib/concurrency/session.al",
        "stdlib/crypto/constant_time.al",
        "stdlib/crypto/blake2b.al",
        "stdlib/crypto/argon2.al",
        "stdlib/crypto/sha256.al",
        "stdlib/crypto/hmac.al",
        "stdlib/crypto/chacha20.al",
        "stdlib/crypto/ml_kem.al",
        "stdlib/io/posix.al",
        "stdlib/io/file.al",
        "stdlib/net/addr.al",
        "stdlib/net/tcp.al",
        "stdlib/net/epoll.al",
        "stdlib/gpu/device.al",
        "stdlib/gpu/metal.al",
        "stdlib/gpu/kernels.al",
        "stdlib/simd/simd.al",
        "stdlib/memory/arena.al",
        "stdlib/collections/vec.al",
        "stdlib/collections/owned.al",
        "stdlib/text/utf8.al",
        "stdlib/text/string.al"
    ]

    private static let darwinOnlyRuntimeFiles: Set<String> = [
        "stdlib/concurrency/task.al",
        "stdlib/gpu/device.al",
        "stdlib/gpu/metal.al",
        "stdlib/io/file.al",
        "stdlib/net/tcp.al"
    ]

    @Test("Every stdlib .al file passes AlLinter, FormalSAT inter-procedural proofs, and parallel al test")
    func stdlibLintVerifyAndInlineTests() throws {
        var totalObligations = 0
        var totalInlineTests = 0

        for rel in Self.stdlibFiles {
            let fileURL = TestSupport.repoRoot.appendingPathComponent(rel)
            let src = try String(contentsOf: fileURL, encoding: .utf8)
            let parsed = try Parser.parse(src)

            let lintViolations = AlLinter.lint(source: src, module: parsed)
            #expect(lintViolations.isEmpty, "AlLinter violations in \(rel): \(lintViolations)")

            let mod = ModuleLoader.resolve(parsed, filePath: fileURL.path)
            let checked = Checker.check(mod)
            #expect(checked.isValid, "Checker errors in \(rel): \(checked.diagnostics)")

            let report = Verifier.verify(checked)
            #expect(report.allProven, "FormalSAT failed in \(rel): \(report.receipts)")
            totalObligations += report.totalObligations

            let receiptJSON = report.toReceiptJSON()
            let receiptObj = try JSONSerialization.jsonObject(with: Data(receiptJSON.utf8)) as? [String: Any]
            #expect(receiptObj?["all_proven"] as? Bool == true)

            #if os(Linux)
                if Self.darwinOnlyRuntimeFiles.contains(rel) { continue }
            #endif
            let outcomes = try AlTestRunner.runTests(checked)
            for item in outcomes {
                #expect(item.passed, "inline test '\(item.name)' failed in \(rel)")
            }
            totalInlineTests += outcomes.count
        }

        // Confirm substantial real FormalSAT proof obligations & inline tests ran across stdlib/!
        #expect(totalObligations >= 35, "expected >=35 FormalSAT obligations in stdlib/, got \(totalObligations)")
        #expect(totalInlineTests >= 8, "expected >=8 inline stdlib tests, got \(totalInlineTests)")
    }
}
