internal import AemiJSONRPC
internal import AemiLSP
internal import AlLSP
internal import Foundation
internal import Synchronization
internal import Testing

@Suite("AlLSP Documentation Catalog, /// Extraction, Completion & Signature Help")
struct LspDocsAndCompletionTests {
    private final class CollectorSink: JSONRPCSink, Sendable {
        private let chunks = Mutex<[UInt8]>([])

        func write(_ bytes: [UInt8]) async throws {
            chunks.withLock { $0.append(contentsOf: bytes) }
        }

        var outputText: String {
            chunks.withLock { String(decoding: $0, as: UTF8.self) }
        }
    }

    private func frame(_ obj: [String: Any]) throws -> [UInt8] {
        let data = try JSONSerialization.data(withJSONObject: obj)
        let header = "Content-Length: \(data.count)\r\n\r\n"
        return Array(header.utf8) + Array(data)
    }

    @Test("AlDocCommentExtractor captures /// docs on structs and methods")
    func docCommentExtraction() {
        let lines = [
            "/// Fast vector helper.",
            "/// Supports SIMD lanes.",
            "pub struct VecHelper {",
            "    /// Computes doubled input.",
            "    pub fun twice(_ x: u32) -> u32 { x *% 2 }",
            "}"
        ]
        let extracted = AlDocCommentExtractor.extract(from: lines)
        #expect(extracted["VecHelper"] == "Fast vector helper.\nSupports SIMD lanes.")
        #expect(extracted["VecHelper.twice"] == "Computes doubled input.")
    }

    @Test("AlBuiltinDocs covers language keywords, SIMD, ConstantTime, span storage & MetalDevice wrappers")
    func builtinDocsCoverage() {
        #expect(AlBuiltinDocs.lookup("constant_time")?.summary.contains("PSTATE.DIT") == true)
        #expect(AlBuiltinDocs.lookup("defer")?.summary.contains("LIFO") == true)
        #expect(AlBuiltinDocs.lookup("throws")?.summary.contains("tagged register aggregate") == true)
        #expect(AlBuiltinDocs.lookup("MetalError")?.summary.contains("Metal GPU") == true)
        #expect(AlBuiltinDocs.lookup("fma", qualified: "Simd4.fma")?.summary.contains("FMLA.4S") == true)
        #expect(AlBuiltinDocs.lookup("MetalDevice")?.summary.contains("MTLDevice") == true)
        #expect(AlBuiltinDocs.lookup("compilePipeline", qualified: "MetalDevice.compilePipeline")?.params.count == 2)
        #expect(AlBuiltinDocs.lookup("xar", qualified: "Simd2.xar")?.summary.contains("XAR") == true)
        #expect(AlBuiltinDocs.members(of: "MetalDevice").count >= 4)
        #expect(AlBuiltinDocs.members(of: "Span").count >= 5)
    }

    @Test("AlLanguageService serves /// hover, built-in hover, dot completion & signatureHelp over JSON-RPC")
    func lspHoverCompletionAndSignatureHelp() async throws {
        let server = AlLanguageService.makeServer()
        let sink = CollectorSink()
        let uri = "file:///tmp/docs_demo.al"

        let source = """
            proven mod demo.docs
            /// Computes bounded addition.
            pub fun add_bounded(_ a: u32, _ b: u32) -> u32
            spec { requires a <= 100 && b <= 100; ensures result == a + b } {
                a + b
            }
            pub fun caller() -> u32 {
                let d: u32 = add_bounded(1, 2)
                MetalDevice.
                MetalDevice.compilePipeline(src, 
                d
            }
            """

        let messages: [[UInt8]] = try [
            frame(["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": [:]]),
            frame(["jsonrpc": "2.0", "method": "initialized", "params": [:]]),
            frame([
                "jsonrpc": "2.0", "method": "textDocument/didOpen",
                "params": ["textDocument": ["uri": uri, "languageId": "al", "version": 1, "text": source]]
            ]),
            // Hover on user `add_bounded` -> includes `/// Computes bounded addition.`
            frame([
                "jsonrpc": "2.0", "id": 2, "method": "textDocument/hover",
                "params": ["textDocument": ["uri": uri], "position": ["line": 2, "character": 10]]
            ]),
            // Hover on keyword `proven` -> includes built-in docs!
            frame([
                "jsonrpc": "2.0", "id": 3, "method": "textDocument/hover",
                "params": ["textDocument": ["uri": uri], "position": ["line": 0, "character": 2]]
            ]),
            // Dot completion after `MetalDevice.` -> returns `compilePipeline`, `newSharedBuffer`, ...
            frame([
                "jsonrpc": "2.0", "id": 4, "method": "textDocument/completion",
                "params": ["textDocument": ["uri": uri], "position": ["line": 8, "character": 16]]
            ]),
            // Signature help inside `MetalDevice.compilePipeline(src, ` -> activeParameter: 1!
            frame([
                "jsonrpc": "2.0", "id": 5, "method": "textDocument/signatureHelp",
                "params": ["textDocument": ["uri": uri], "position": ["line": 9, "character": 37]]
            ]),
            frame(["jsonrpc": "2.0", "id": 6, "method": "shutdown"]),
            frame(["jsonrpc": "2.0", "method": "exit"])
        ]

        let stream = AsyncThrowingStream<[UInt8], any Error> { cont in
            Task {
                for msg in messages {
                    cont.yield(msg)
                    try? await Task.sleep(for: .milliseconds(25))
                }
                cont.finish()
            }
        }

        let code = await server.run(reading: stream, writingTo: sink)
        #expect(code == 0)
        let out = sink.outputText
        #expect(out.contains("\"completionProvider\""))
        #expect(out.contains("\"signatureHelpProvider\""))
        #expect(out.contains("Computes bounded addition."))
        #expect(out.contains("Module safety policy requiring"))
        #expect(out.contains("\"label\":\"newSharedBuffer\""))
        #expect(out.contains("\"label\":\"compilePipeline\""))
        #expect(out.contains("\"activeParameter\":1"))
    }

    @Test("Cross-file use-import definition jumps into stdlib file, plus references & semanticTokens")
    func crossFileDefinitionReferencesAndSemanticTokens() async throws {
        let server = AlLanguageService.makeServer()
        let sink = CollectorSink()
        let consumerPath = TestSupport.repoRoot.appendingPathComponent("std/platform/gpu/metal.al").path
        let uri = "file://\(consumerPath)"
        let source = """
            mod demo.gpu_consumer
            use al.std.platform.gpu.device
            pub fun checkGPU() -> bool {
                let device: MetalDevice = MetalDevice.systemDefault()
                device.isValid()
            }
            """

        let messages: [[UInt8]] = try [
            frame(["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": [:]]),
            frame(["jsonrpc": "2.0", "method": "initialized", "params": [:]]),
            frame([
                "jsonrpc": "2.0", "method": "textDocument/didOpen",
                "params": ["textDocument": ["uri": uri, "languageId": "al", "version": 1, "text": source]]
            ]),
            // Cross-file go-to-definition on `MetalDevice` -> resolves to `std/platform/gpu/device.al`!
            frame([
                "jsonrpc": "2.0", "id": 2, "method": "textDocument/definition",
                "params": ["textDocument": ["uri": uri], "position": ["line": 3, "character": 16]]
            ]),
            // References on `dev` -> finds both declaration and `dev.is_valid()`!
            frame([
                "jsonrpc": "2.0", "id": 3, "method": "textDocument/references",
                "params": ["textDocument": ["uri": uri], "position": ["line": 3, "character": 9]]
            ]),
            // Semantic tokens full -> non-empty 5-tuple delta stream!
            frame([
                "jsonrpc": "2.0", "id": 4, "method": "textDocument/semanticTokens/full",
                "params": ["textDocument": ["uri": uri]]
            ]),
            // Rename `dev` -> `gpu` across all occurrences!
            frame([
                "jsonrpc": "2.0", "id": 5, "method": "textDocument/rename",
                "params": ["textDocument": ["uri": uri], "position": ["line": 3, "character": 9], "newName": "gpu"]
            ]),
            frame(["jsonrpc": "2.0", "id": 6, "method": "shutdown"]),
            frame(["jsonrpc": "2.0", "method": "exit"])
        ]

        let stream = AsyncThrowingStream<[UInt8], any Error> { cont in
            Task {
                for msg in messages {
                    cont.yield(msg)
                    try? await Task.sleep(for: .milliseconds(25))
                }
                cont.finish()
            }
        }
        let code = await server.run(reading: stream, writingTo: sink)
        #expect(code == 0)
        let out = sink.outputText
        #expect(out.contains("std/platform/gpu/device.al"))
        #expect(out.contains("\"referencesProvider\":true"))
        #expect(out.contains("\"renameProvider\":true"))
        #expect(out.contains("\"newText\":\"gpu\""))
        #expect(out.contains("\"semanticTokensProvider\""))
        #expect(out.contains("\"line\":4,\"character\":4"))
        let encoded = AlSemanticTokens.encode(source: source)
        #expect(!encoded.isEmpty && encoded.count.isMultiple(of: 5))
    }
}
