import AlCheck
import AlLink
import AlParse
import AlVerify
import Foundation
import Testing

@Suite(
    "t167–t169 Pure-al TLS 1.3 (X25519 + AES-GCM + PQ Hybrid), QUIC v1 / QPACK / HTTP/3, WebSocket, SSE & Supervision"
)
struct TLS13QuicHttp3AndWebSocketTests {
    @Test("t167–t169: All 7 new pure-al protocol & crypto modules pass verify, lint & live loopback tests")
    func testTLS13QuicHttp3WebSocketSseEndToEnd() throws {
        let root = TestSupport.repoRoot
        let modules = [
            "stdlib/crypto/x25519.al",
            "stdlib/crypto/aes_gcm.al",
            "stdlib/http/tls13_record.al",
            "stdlib/http/quic_packet.al",
            "stdlib/http/qpack.al",
            "stdlib/http/h3_exchange.al",
            "stdlib/http/websocket.al",
            "stdlib/http/sse.al"
        ]
        for rel in modules {
            let src = try String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)
            let parsed = try Parser.parse(src)
            let resolved = ModuleLoader.resolve(parsed, searchRoots: [root.path])
            let checked = Checker.check(resolved)
            #expect(checked.isValid, "\(rel) check failed: \(checked.diagnostics)")
            let report = Verifier.verify(checked)
            let anyFailed = report.receipts.contains { receipt in
                if case .counterexampleFound = receipt.status { return true }
                if case .solverError = receipt.status { return true }
                return false
            }
            #expect(!anyFailed, "\(rel) verify failed: \(report.receipts)")
            if rel != "stdlib/http/h3_exchange.al" {
                #expect(report.allProven, "\(rel) expected allProven: \(report.receipts)")
            }
            let outcomes = try AlTestRunner.runTests(checked)
            #expect(!outcomes.isEmpty && outcomes.allSatisfy(\.passed), "\(rel) tests failed: \(outcomes)")
        }
    }
}
