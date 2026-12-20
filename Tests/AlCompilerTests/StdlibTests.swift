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
        "std/core/error.al",
        "std/core/ops.al",
        "std/core/literals.al",
        "std/core/protocols.al",
        "std/core/numeric.al",
        "std/core/floating_point.al",
        "std/core/units.al",
        "std/core/region_slab.al",
        "std/math/wide_int.al",
        "std/collections/sequence.al",
        "std/collections/array.al",
        "std/collections/swiss_layout.al",
        "std/collections/dictionary.al",
        "std/math/decimal.al",
        "std/testing/expect.al",
        "std/testing/registry.al",
        "std/testing/clock.al",
        "std/testing/probe.al",
        "std/testing/task_spy.al",
        "std/testing/property.al",
        "std/testing/simulator.al",
        "std/concurrency/parallel.al",
        "std/concurrency/atomic.al",
        "std/concurrency/sync.al",
        "std/concurrency/task.al",
        "std/concurrency/thread.al",
        "std/concurrency/session.al",
        "std/crypto/constant_time.al",
        "std/crypto/csprng.al",
        "std/crypto/blake2b.al",
        "std/crypto/argon2.al",
        "std/crypto/sha256.al",
        "std/crypto/hmac.al",
        "std/crypto/chacha20.al",
        "std/crypto/ml_kem.al",
        "std/io/posix.al",
        "std/io/file.al",
        "std/net/addr.al",
        "std/net/tcp.al",
        "std/net/epoll.al",
        "std/platform/gpu/device.al",
        "std/platform/gpu/metal.al",
        "std/platform/gpu/kernels.al",
        "std/math/simd.al",
        "std/core/arena.al",
        "std/time/date.al",
        "std/time/iso8601.al",
        "std/time/clock.al",
        "std/text/utf8.al",
        "std/text/string.al"
    ]

    private static let darwinOnlyRuntimeFiles: Set<String> = [
        "std/concurrency/task.al",
        "std/platform/gpu/device.al",
        "std/platform/gpu/metal.al",
        "std/io/file.al",
        "std/net/tcp.al"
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

        // Confirm substantial real FormalSAT proof obligations & inline tests ran across std/!
        #expect(totalObligations >= 35, "expected >=35 FormalSAT obligations in std/, got \(totalObligations)")
        #expect(totalInlineTests >= 8, "expected >=8 inline stdlib tests, got \(totalInlineTests)")
    }
}
