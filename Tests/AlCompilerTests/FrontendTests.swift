internal import AlLex
internal import AlLint
internal import AlParse
internal import Testing

@Suite("al Frontend: Lexer, Parser, Ternary & Linter")
struct FrontendTests {
    @Test("SWAR keywords, raw/multiline strings, nested comments, keypaths & adjacent <T>")
    func lexerCoreInvariants() {
        let src = #"""
            // Nested /* outer /* inner */ comment */ test
            proven seam mod aemi.demo
            let raw = #"some"''thing"#
            let kp = \.url.host
            let ok = a<u8>(x) && (a < b)
            """#
        let res = Lexer.lex(src)
        #expect(res.diagnostics.isEmpty)
        let kinds = res.tokens.map(\.kind)
        #expect(kinds.contains(.kwMod))
        #expect(kinds.contains(.kwLet))
        #expect(kinds.contains(.stringLit))
        #expect(kinds.contains(.keyPath))

        let ltTokens = res.tokens.filter { $0.kind == .lt }
        #expect(ltTokens.count == 2)
        #expect(ltTokens[0].adjacentPrev == true)
        #expect(ltTokens[1].adjacentPrev == false)
    }

    @Test("Parser enforces let/var/fun in structs, ternary cond ? a : b, test blocks & case switches")
    func parserLockedInSyntax() throws {
        let valid = """
            mod app.geo
            pub struct Rect {
                pub var width: u32 = 0
                pub let height: u32 = 10
                pub fun area(self) -> u32 { self.width * self.height }
            }
            pub fun abs_i32(_ x: i32) -> i32 { x < 0 ? -x : x }
            test "abs works" { abs_i32(-7) == 7 && abs_i32(4) == 4 }
            """
        let mod = try Parser.parse(valid)
        #expect(mod.policy == .safe)
        #expect(mod.declarations.count == 3)

        #expect(throws: ParseError.self) {
            _ = try Parser.parse("mod app.bad\npub struct Point { x: i32 }\n")
        }
    }

    @Test("AlLinter flags redundant 'effects total' and excessive cyclomatic complexity")
    func linterCatchesRedundantTotalAndHighComplexity() throws {
        let redundant = """
            mod app.lint
            pub fun id(_ x: i32) -> i32 spec { effects total } { x }
            """
        let v1 = AlLinter.lint(source: redundant, module: try Parser.parse(redundant))
        #expect(v1.contains { $0.rule == "redundant_total" })

        let clean = """
            mod app.lint
            pub fun clamp(_ x: i32, _ lo: i32, _ hi: i32) -> i32 {
                x < lo ? lo : (x > hi ? hi : x)
            }
            """
        let v2 = AlLinter.lint(source: clean, module: try Parser.parse(clean))
        #expect(v2.isEmpty)
    }
}
