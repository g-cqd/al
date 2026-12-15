import AemiLSP
import AlBindgenSwift
import AlCheck
import AlLSP
import AlParse
import Foundation
import Testing

@Suite("t216 Bindgen & LSP Polish: AlSecretBytes/Payloads/Span Typedefs (H-7) & UTF-16 LSP Positions (M-3)")
struct BindgenAndLspPolishTests {
    @Test(
        "H-7: AlBindgenSwift wires AlSecretBytes for secret Span<u8>, preserves enum payloads & emits all al_span_* typedefs"
    )
    func testSwiftBindgenHardening() throws {
        let src = """
            proven mod probe.bindgen_h7
            pub enum ParseEvent {
                case header(len: u32)
                case body(u64)
                case done
            }
            pub fun digestKey(_ key: secret Span<u8>, _ vals: Span<f32>, _ shorts: Span<u16>) -> u64
            spec { effects constant_time, no_alloc, no_recursion } {
                key.count as u64
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "unexpected errors: \(checked.diagnostics)")

        let hdr = SwiftBindgenHeader.generate(checked: checked, swiftModuleName: "CryptoKit", useCABIThunks: false)
        #expect(hdr.headerSource.contains("al_span_u16"))
        #expect(hdr.headerSource.contains("al_span_i32"))
        #expect(hdr.headerSource.contains("al_span_i64"))
        #expect(hdr.headerSource.contains("al_span_f32"))
        #expect(hdr.headerSource.contains("al_span_f64"))
        #expect(hdr.headerSource.contains("al_ParseEvent_tag_t"))
        #expect(hdr.headerSource.contains("uint64_t payload;"))

        let swift = SwiftBindgenWrapper.generate(
            checked: checked,
            swiftModuleName: "CryptoKit",
            cModuleName: hdr.cModuleName,
            useCABIThunks: true
        )
        #expect(swift.contains("key: borrowing AlSecretBytes"))
        #expect(swift.contains("key.withUnsafeBytes { __al_sec_key in"))
        #expect(!swift.contains("Array($0)"))
        #expect(swift.contains("case header(len: UInt32)"))
        #expect(swift.contains("case body(UInt64)"))
        #expect(swift.contains("case done"))
    }

    @Test(
        "M-3: AlSemanticTokens & AlDocumentSnapshot use LSP UTF-16 code units on emoji/non-ASCII & split multiline strings"
    )
    func testLspUtf16PositionsAndMultilineTokens() throws {
        // Line 0: `let msg: Str = "café 🚀"; let target: u64 = 42`
        // Verify `target` UTF-16 column matches exact Swift `.utf16` distance (NOT UTF-8 byte offset!).
        let line0 = "let msg: Str = \"café 🚀\"; let target: u64 = 42"
        let src = "mod probe.utf16\npub fun f() -> u64 {\n\(line0)\ntarget\n}\n"
        let encoded = AlSemanticTokens.encode(source: src)
        #expect(encoded.count % 5 == 0)

        // Decode tokens on line 2 (`line0`) and locate `target` (length 6, variable = type 3).
        var curLine = 0
        var curCol = 0
        var targetCol: Int?
        for i in stride(from: 0, to: encoded.count, by: 5) {
            let dLine = encoded[i]
            let dCol = encoded[i + 1]
            let len = encoded[i + 2]
            let kind = encoded[i + 3]
            curLine += dLine
            curCol = dLine == 0 ? curCol + dCol : dCol
            if curLine == 2 && len == 6 && kind == 3 {
                targetCol = curCol
            }
        }
        let targetRange = try #require(line0.range(of: "target"))
        let expectedUtf16Col = line0.utf16.distance(from: line0.utf16.startIndex, to: targetRange.lowerBound)
        #expect(targetCol == expectedUtf16Col)

        // AlDocumentSnapshot.word(at:) using UTF-16 column after emoji finds `"target"`!
        let snap = AlDocumentSnapshot(
            uri: DocumentURI("file:///probe.al"),
            lines: [line0],
            diagnostics: [],
            symbols: []
        )
        #expect(snap.word(at: Position(line: 0, character: expectedUtf16Col + 2)) == "target")

        // Multiline string literal produces one semantic token per non-empty line (never overflows line length!).
        let multiSrc = "mod p\npub fun s() -> Str {\n    \"\"\"\n    hello\n    world\n    \"\"\"\n}\n"
        let multiEnc = AlSemanticTokens.encode(source: multiSrc)
        var stringSegs = 0
        for i in stride(from: 0, to: multiEnc.count, by: 5) where multiEnc[i + 3] == 5 {
            stringSegs += 1
        }
        #expect(stringSegs >= 3)
    }
}
