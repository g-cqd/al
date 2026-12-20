import AlParse
import Testing

@Suite("Semicolons rejected by parser")
struct SemicolonRejectionTests {
    @Test("Semicolons between statements, after declarations, in specs and in types are parse errors")
    func rejectsSemicolonsEverywhere() {
        let samples: [String] = [
            "mod probe.semi_stmt\npub fun f() -> u64 {\n    let a: u64 = 1; let b: u64 = 2\n    a + b\n}\n",
            "mod probe.semi_trailing\npub fun f() -> u64 {\n    let a: u64 = 1;\n    a\n}\n",
            "mod probe.semi_mod;\npub fun f() -> u64 { 1 }\n",
            "mod probe.semi_struct\npub struct S { pub let x: u64; pub let y: u64 }\n",
            "mod probe.semi_spec\npub fun f(_ x: u64) -> u64 spec { effects total; requires x < 10 } { x }\n",
            "mod probe.semi_ret\npub fun f() { return; }\n"
        ]
        for sample in samples {
            do {
                _ = try Parser.parse(sample)
                Issue.record("expected semicolon parse error for:\n\(sample)")
            } catch {
                #expect(error.message.contains("semicolons are not allowed"))
            }
        }
    }
}
