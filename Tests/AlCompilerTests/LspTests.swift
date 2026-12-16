internal import AemiJSON
internal import AemiJSONRPC
internal import AemiLSP
internal import AlLSP
internal import Foundation
internal import Synchronization
internal import Testing

@Suite("al-lsp via AemiLSP.LanguageServer (Diagnostics, Hover FormalSAT Badges, Definition, Symbols)")
struct LspTests {
    private final class MemorySink: JSONRPCSink, Sendable {
        private let chunks = Mutex<[UInt8]>([])

        func write(_ bytes: [UInt8]) async throws {
            chunks.withLock { $0.append(contentsOf: bytes) }
        }

        var outputText: String {
            chunks.withLock { String(decoding: $0, as: UTF8.self) }
        }
    }

    @Test(
        "AlLanguageService on AemiLSP.LanguageServer serves initialize, FormalSAT hover badges, definition, symbols & diagnostics"
    )
    func aemiLspIntegrationEndToEnd() async throws {
        let server = AlLanguageService.makeServer()
        let sink = MemorySink()
        let uri = "file:///tmp/demo.al"

        let goodSource = """
            proven mod demo.math

            pub struct Math {
                pub static fun clamp(_ v: i32, from lo: i32, to hi: i32) -> i32
                spec {
                    requires lo <= hi
                    ensures  result >= lo && result <= hi
                } {
                    v < lo ? lo : (v > hi ? hi : v)
                }
            }
            """
        let buggySource = """
            proven mod demo.math
            pub fun boom(_ x: u32) -> u32
            spec { ensures true } {
                x * x
            }
            pub fun redundant(_ x: u32) -> u32
            spec { effects total } {
                x
            }
            """

        let messages: [[UInt8]] = try [
            frame(["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": [:]]),
            frame(["jsonrpc": "2.0", "method": "initialized", "params": [:]]),
            frame([
                "jsonrpc": "2.0", "method": "textDocument/didOpen",
                "params": ["textDocument": ["uri": uri, "languageId": "al", "version": 1, "text": goodSource]]
            ]),
            frame([
                "jsonrpc": "2.0", "id": 2, "method": "textDocument/hover",
                "params": ["textDocument": ["uri": uri], "position": ["line": 3, "character": 14]]
            ]),
            frame([
                "jsonrpc": "2.0", "id": 3, "method": "textDocument/definition",
                "params": ["textDocument": ["uri": uri], "position": ["line": 3, "character": 14]]
            ]),
            frame([
                "jsonrpc": "2.0", "id": 4, "method": "textDocument/documentSymbol",
                "params": ["textDocument": ["uri": uri]]
            ]),
            frame([
                "jsonrpc": "2.0", "id": 5, "method": "textDocument/codeLens",
                "params": ["textDocument": ["uri": uri]]
            ]),
            frame([
                "jsonrpc": "2.0", "method": "textDocument/didChange",
                "params": ["textDocument": ["uri": uri, "version": 2], "contentChanges": [["text": buggySource]]]
            ]),
            frame([
                "jsonrpc": "2.0", "id": 6, "method": "textDocument/codeAction",
                "params": [
                    "textDocument": ["uri": uri],
                    "range": ["start": ["line": 0, "character": 0], "end": ["line": 8, "character": 0]]
                ]
            ]),
            frame(["jsonrpc": "2.0", "id": 7, "method": "shutdown"]),
            frame(["jsonrpc": "2.0", "method": "exit"])
        ]

        let stream = AsyncThrowingStream<[UInt8], any Error> { cont in
            Task {
                for msg in messages {
                    cont.yield(msg)
                    try? await Task.sleep(for: .milliseconds(30))
                }
                cont.finish()
            }
        }

        let code = await server.run(reading: stream, writingTo: sink)
        #expect(code == 0)

        let out = sink.outputText
        #expect(out.contains("\"hoverProvider\":true"))
        #expect(out.contains("\"codeLensProvider\""))
        #expect(out.contains("\"codeActionProvider\":true"))
        #expect(out.contains("Math.clamp"))
        #expect(out.contains("FormalSAT PROVEN"))
        #expect(out.contains("\"line\":3"))
        #expect(out.contains("unsigned_mul_no_overflow"))
        #expect(out.contains("Remove redundant 'effects total'"))
    }

    private func frame(_ obj: [String: Any]) throws -> [UInt8] {
        let body = try JSONSerialization.data(withJSONObject: obj)
        let header = Array("Content-Length: \(body.count)\r\n\r\n".utf8)
        return header + Array(body)
    }
}
