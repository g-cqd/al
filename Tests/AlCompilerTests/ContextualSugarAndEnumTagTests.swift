import AlCheck
import AlLink
import AlParse
import Testing

@Suite("Contextual Sugar Gaps (S1/S2) & Enum Raw-Tag Soundness (Phase 2C)")
struct ContextualSugarAndEnumTagTests {
    private func runTests(_ src: String) throws -> [AlTestOutcome] {
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        return try AlTestRunner.runTests(checked)
    }

    @Test("static var computed properties resolve via leading-dot .prop in bindings, returns, args, and ternaries")
    func staticComputedPropertyContextualResolution() throws {
        let outcomes = try runTests(
            """
            mod probe.static_var_dot

            pub struct Theme {
                pub let tone: u32
                pub static var dark: Theme { Theme(tone: 1) }
                pub static var light: Theme { Theme(tone: 2) }
                pub static fun custom(_ tone: u32) -> Theme { Theme(tone: tone) }
                pub var isDark: bool { self.tone == 1 }
            }

            pub fun pick(_ flag: bool) -> Theme {
                flag ? .dark : .light
            }

            pub fun readTone(_ t: Theme) -> u32 { t.tone }

            test "contextual static var and factory resolution" {
                let d: Theme = .dark
                let l: Theme = .light
                let c: Theme = .custom(9)
                expect(d.isDark)
                expect(!l.isDark)
                expect(c.tone == 9)
                expect(pick(true).tone == 1)
                expect(pick(false).tone == 2)
                expect(readTone(.dark) == 1)
                expect(readTone(.custom(7)) == 7)
            }
            """
        )
        #expect(outcomes.count == 1 && outcomes[0].passed, "outcomes: \(outcomes)")
    }

    @Test("contextual .(...) init and .member resolve inside ternaries and binary comparisons")
    func contextualInitAndMemberInTernaryAndComparison() throws {
        let outcomes = try runTests(
            """
            mod probe.contextual_cmp_ternary

            pub enum Mode {
                case idle
                case active
                case error

                pub static var fallback: Mode { Mode.idle }
                pub static fun fromCode(_ c: u32) -> Mode {
                    c == 1 ? .active : .idle
                }
            }

            pub struct Point {
                pub let x: i64
                pub let y: i64
                pub init(x: i64, y: i64) { Point(x: x, y: y) }
            }

            pub fun choosePoint(_ flag: bool) -> Point {
                flag ? .(x: 10, y: 20) : .(x: 30, y: 40)
            }

            test "ternary contextual init and binary comparisons resolve both directions" {
                let m: Mode = .active
                expect(m == .active)
                expect(.active == m)
                expect(m != .fallback)
                expect(.fallback != m)
                expect(m == .fromCode(1))
                let p1: Point = true ? .(x: 3, y: 4) : .(x: 5, y: 6)
                let p2: Point = choosePoint(false)
                expect(p1.x == 3 && p1.y == 4)
                expect(p2.x == 30 && p2.y == 40)
            }
            """
        )
        #expect(outcomes.count == 1 && outcomes[0].passed, "outcomes: \(outcomes)")
    }

    @Test("enum negative raw tags and duplicate tags are rejected cleanly at check time")
    func enumNegativeAndDuplicateTagsRejected() throws {
        let negChecked = Checker.check(
            try Parser.parse(
                """
                mod probe.neg_enum
                pub enum Verdict: i32 {
                    case faster = -1
                    case noChange = 0
                    case slower = 1
                }
                """
            )
        )
        #expect(!negChecked.isValid)
        #expect(
            negChecked.diagnostics.contains { $0.message.contains("tag -1 outside valid u8 range") },
            "diags: \(negChecked.diagnostics)"
        )

        let dupChecked = Checker.check(
            try Parser.parse(
                """
                mod probe.dup_enum
                pub enum Status: u32 {
                    case ok = 1
                    case retry = 0
                    case clash
                }
                """
            )
        )
        #expect(!dupChecked.isValid)
        #expect(
            dupChecked.diagnostics.contains { $0.message.contains("duplicate enum tag 1") },
            "diags: \(dupChecked.diagnostics)"
        )
    }
}
