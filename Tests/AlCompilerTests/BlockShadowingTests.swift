internal import AlCheck
internal import AlLink
internal import AlParse
internal import AlVerify
internal import Testing

/// A binding declared in a block ends with the block: an inner `var v` / `let v` that shadows an outer `v` must
/// not change what the outer `v` reads afterwards, and what the verifier proves must be what the program does.
@Suite("Block scoping: inner shadows leave the outer binding alone")
struct BlockShadowingTests {
    private static let cases: [(name: String, body: String)] = [
        ("if var", "var v: i32 = 1\nif k == 1 { var v: i32 = 5\nv = v +% 1 }\nv"),
        ("if let", "let v: i32 = 1\nif k == 1 { let v: i32 = 5\nlet z: i32 = v +% 0 }\nv"),
        ("else var", "var v: i32 = 1\nif k == 0 { v = v +% 0 } else { var v: i32 = 6\nv = v +% 1 }\nv"),
        ("for range", "var v: i32 = 1\nfor _i in 0..2 { var v: i32 = 7\nv = v +% 1 }\nv"),
        ("while", "var v: i32 = 1\nvar n: i32 = 0\nfor n < 3 limit 3 { var v: i32 = 9\nv = v +% 1\nn += 1 }\nv"),
        ("switch arm", "var v: i32 = 1\nswitch k { case 1 { var v: i32 = 8\nv = v +% 1 }\ndefault { } }\nv"),
        (
            "nested double shadow",
            "var v: i32 = 1\nif k == 1 { var v: i32 = 5\nif k == 1 { var v: i32 = 9\nv = v +% 1 }\nv = v +% 1 }\nv"
        ),
        ("plain block", "var v: i32 = 1\n{ var v: i32 = 4\nv = v +% 1 }\nv"),
        ("shadow after use", "var v: i32 = 1\nif k == 1 { v = v +% 1\nvar v: i32 = 50\nv = v +% 1 }\nv -% 1")
    ]

    @Test("Every construct reads the outer binding afterwards, and the verifier agrees with the run")
    func outerBindingSurvivesInnerShadow() throws {
        for (name, body) in Self.cases {
            let src = """
                mod probe.shadow
                pub fun f(_ k: i32) -> i32 {
                \(body)
                }
                pub fun main() -> i32 { f(1) == 1 ? 0 : 1 }
                """
            let checked = Checker.check(try Parser.parse(src))
            #expect(checked.isValid, "\(name): \(checked.diagnostics)")
            #expect(Verifier.verify(checked).allProven, "\(name): not proven")
            #expect(try LLVMOrcSession.runMain(checked: checked) == 0, "\(name): the run disagrees with the proof")
        }
    }
}
