internal import AlLSP
internal import Foundation
internal import Testing

@Suite("al-lsp Language Server (Diagnostics, Hover FormalSAT Badges, Definition, Symbols)")
struct LspTests {
    @Test(
        "LspServer serves initialize, live FormalSAT hover badges, go-to-definition, symbols & counterexample diagnostics"
    )
    func lspProtocolEndToEnd() throws {
        let server = LspServer()
        let uri = "file:///tmp/demo.al"

        // 1. initialize
        let initResp = server.handleMessage(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}"#)
        #expect(initResp.count == 1)
        #expect(initResp[0].contains("\"hoverProvider\":true"))
        #expect(initResp[0].contains("\"definitionProvider\":true"))
        #expect(initResp[0].contains("\"documentSymbolProvider\":true"))

        // 2. didOpen with valid proven module
        let goodSource = """
            proven mod demo.math

            pub struct Math {
                pub fun clamp(_ v: i32, from lo: i32, to hi: i32) -> i32
                spec {
                    requires lo <= hi
                    ensures  result >= lo && result <= hi
                } {
                    v < lo ? lo : (v > hi ? hi : v)
                }
            }
            """
        let openMsg = try jsonRPC(
            method: "textDocument/didOpen",
            params: ["textDocument": ["uri": uri, "languageId": "al", "version": 1, "text": goodSource]]
        )
        let openOut = server.handleMessage(openMsg)
        #expect(openOut.count == 1)
        #expect(openOut[0].contains("\"diagnostics\":[]"))

        // 3. hover on `clamp` returns FormalSAT PROVEN badge!
        let hoverMsg = try jsonRPC(
            id: 2,
            method: "textDocument/hover",
            params: ["textDocument": ["uri": uri], "position": ["line": 3, "character": 14]]
        )
        let hoverOut = server.handleMessage(hoverMsg)
        #expect(hoverOut.count == 1)
        #expect(hoverOut[0].contains("Math.clamp"))
        #expect(hoverOut[0].contains("FormalSAT PROVEN"))

        // 4. definition on `clamp` resolves to line 3
        let defMsg = try jsonRPC(
            id: 3,
            method: "textDocument/definition",
            params: ["textDocument": ["uri": uri], "position": ["line": 3, "character": 14]]
        )
        let defOut = server.handleMessage(defMsg)
        #expect(defOut.count == 1)
        #expect(defOut[0].contains("\"line\":3"))

        // 5. documentSymbol lists Math and Math.clamp
        let symMsg = try jsonRPC(
            id: 4,
            method: "textDocument/documentSymbol",
            params: ["textDocument": ["uri": uri]]
        )
        let symOut = server.handleMessage(symMsg)
        #expect(symOut.count == 1)
        #expect(symOut[0].contains("\"Math\"") && symOut[0].contains("\"Math.clamp\""))

        // 6. didChange introducing an overflow bug triggers a FormalSAT diagnostic!
        let buggySource = """
            proven mod demo.math
            pub fun boom(_ x: u32) -> u32
            spec { ensures true } {
                x * x
            }
            """
        let changeMsg = try jsonRPC(
            method: "textDocument/didChange",
            params: ["textDocument": ["uri": uri, "version": 2], "contentChanges": [["text": buggySource]]]
        )
        let changeOut = server.handleMessage(changeMsg)
        #expect(changeOut.count == 1)
        #expect(changeOut[0].contains("FormalSAT"))
        #expect(changeOut[0].contains("unsigned_mul_no_overflow"))
    }

    private func jsonRPC(id: Int? = nil, method: String, params: [String: Any]) throws -> String {
        var obj: [String: Any] = ["jsonrpc": "2.0", "method": method, "params": params]
        if let id { obj["id"] = id }
        let data = try JSONSerialization.data(withJSONObject: obj)
        return String(decoding: data, as: UTF8.self)
    }
}
