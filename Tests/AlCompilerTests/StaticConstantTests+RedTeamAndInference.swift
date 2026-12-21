import AlCheck
import AlLink
import AlParse
import AlVerify
import Testing

extension StaticConstantTests {
    @Test("Red team round 27: shadowed type names, extension clashes, writes to constants, aliases, spec members")
    func redTeamRound27() throws {
        // A parameter named like its type hides the type in every stage: the proof and the program agree.
        let shadow = """
            mod probe.shadow
            pub struct Color {
                pub let red: u64
                pub static let red: u64 = 99
            }
            pub fun read(_ Color: Color) -> u64
            spec {
                requires Color.red == 7
                ensures result == 7
            } {
                Color.red
            }
            test "the field, not the constant" { read(Color(red: 7)) == 7 && Color.red == 99 }
            """
        let shadowed = Checker.check(try Parser.parse(shadow))
        #expect(shadowed.isValid, "\(shadowed.diagnostics)")
        #expect(Verifier.verify(shadowed).allProven)
        #expect(try AlTestRunner.runTests(shadowed).map(\.passed) == [true])

        // A type and its extensions share one set of names.
        let clashes = try messages(
            """
            mod probe.extensions
            pub struct S {
                pub let v: u64
                pub static let x: u64 = 1
                pub static let y: u64 = 1
            }
            extend S {
                pub static let x: u64 = 2
                pub static fun y() -> u64 { 2 }
            }
            """
        )
        #expect(clashes.contains { $0.contains("constant 'S.x' is declared more than once") }, "\(clashes)")
        #expect(
            clashes.contains { $0.contains("constant 'S.y' has the name of a static function of 'S'") },
            "\(clashes)"
        )

        // Nothing is written through a constant.
        let writes = try messages(
            """
            mod probe.writes
            pub struct Size {
                pub var w: u64
                pub static let unit: Size = Size(w: 1)
                pub mutating fun grow() -> u64 {
                    self.w = self.w +% 1
                    self.w
                }
            }
            let limit: u64 = 3
            pub fun bump(s: inout Size) { s.w = 9 }
            pub fun main() -> u64 {
                Size.unit.w = 5
                let a: u64 = Size.unit.grow()
                bump(&Size.unit)
                limit = 4
                var copy: Size = Size.unit
                copy.w = 7
                a +% copy.grow()
            }
            """
        )
        let expected = [
            "cannot assign to a field of 'Size.unit': a constant cannot be changed",
            "cannot call mutating method 'grow' on 'Size.unit': a constant cannot be changed",
            "cannot pass 'Size.unit' as a 'mut' argument: a constant cannot be changed",
            "cannot assign to 'limit': a constant cannot be changed"
        ]
        for fragment in expected {
            #expect(writes.contains { $0.contains(fragment) }, "missing '\(fragment)' in \(writes)")
        }
        #expect(writes.count == expected.count, "a copy in a 'var' is writable: \(writes)")

        // An alias is only "nothing to prove" when what it names is; `.name` in a spec clause is resolved.
        let aliasAndSpec = """
            mod probe.alias
            pub struct Mixed {
                pub let w: f32
                pub let v: u64
                pub init(_ v: u64)
                spec {
                    requires v > 0
                } {
                    Mixed(w: 1.0, v: v)
                }
                pub static let built: Mixed = Mixed(1)
            }
            let alias: Mixed = Mixed.built
            pub enum Mode {
                case on
                case off
                pub static let fallback: Mode = .off
            }
            pub fun isFallback(_ m: Mode) -> bool
            spec {
                ensures result == (m == .fallback)
            } {
                m == .fallback
            }
            pub fun wrong(_ m: Mode) -> bool
            spec {
                ensures result == (m == .on)
            } {
                m == .fallback
            }
            """
        let report = Verifier.verify(Checker.check(try Parser.parse(aliasAndSpec)))
        func status(_ name: String) -> VerificationStatus? { report.receipts.first { $0.functionName == name }?.status }
        #expect(report.receipts.first { $0.functionName == "__const_alias" }?.smtHash != "constant-value")
        #expect(status("isFallback") == .proven)
        #expect(status("wrong") != .proven)

        // The carrier prefix is not a user name, and a field of a constant is a constant.
        #expect(parseError("mod p\npub fun __const_evil() -> u64 { 1 }\n").contains("are reserved"))
        let projection = """
            mod probe.projection
            pub struct Color {
                pub let r: u8
                pub static let red: Color = Color(r: 255)
                pub static let redChannel: u8 = Color.red.r
            }
            let origin: Color = Color(r: 3)
            let originChannel: u8 = origin.r
            pub fun difference() -> u8
            spec {
                ensures result == 252
            } {
                Color.redChannel - originChannel
            }
            """
        let projected = Checker.check(try Parser.parse(projection))
        #expect(projected.isValid, "\(projected.diagnostics)")
        #expect(Verifier.verify(projected).allProven)
    }

    @Test("A chain of constants that doubles at each step is rejected instead of being expanded")
    func expansionIsBounded() throws {
        var lines = ["mod probe.doubling", "let c0: u64 = 1"]
        for step in 1 ..< 40 { lines.append("let c\(step): u64 = c\(step - 1) +% c\(step - 1)") }
        lines.append("pub fun last() -> u64 { c39 }")
        let found = try messages(lines.joined(separator: "\n"))
        #expect(found.count == 1, "\(found)")
        #expect(found.first?.contains("expands to more than 10000 terms") == true, "\(found)")
    }

    @Test("'const', 'static var', a module 'var' and a constant without a value are refused with the fix")
    func spellings() {
        #expect(parseError("mod p\nconst x: u8 = 1\n").contains("write 'static let name: T = value' in a type"))
        #expect(
            parseError("mod p\npub struct S {\n    const x: u8 = 1\n}\n").contains("'const' is not a source spelling")
        )
        #expect(
            parseError("mod p\npub struct S {\n    static var x: u8 = 1\n}\n")
                .contains("'static var' is not supported")
        )
        #expect(parseError("mod p\nstatic let x: u8 = 1\n").contains("'static' belongs inside a type"))
        #expect(parseError("mod p\nvar x: u8 = 1\n").contains("a module cannot hold mutable state"))
        #expect(parseError("mod p\nlet x: u8\n").contains("a constant needs a value"))
    }

    @Test("The type of a constant may be left out when its value makes it evident")
    func inferredTypes() throws {
        let source = """
            mod probe.inferred
            pub struct Point {
                pub let x: u32
                pub let y: u32
                pub static let origin = Point(x: 0, y: 0)
                pub static let unit = Point(x: 1, y: 1)
                pub static let same = unit
                pub static let unitX = unit.x
            }
            pub enum Mode {
                case on
                case off
                pub static let fallback = Mode.off
            }
            let enabled = true
            let title = "hello"
            let limit: u32 = 64
            let double = limit * 2
            let small = limit < 100
            let wide = limit as u64
            let far = Point(x: limit, y: double)
            pub fun sum() -> u32
            spec {
                ensures result == 64 + 128 + 1 + 1
            } {
                far.x + far.y + Point.same.y + Point.unitX
            }
            test "inferred" {
                sum() == 194 && enabled && small && wide == 64 && Point.origin.x == 0 && Mode.fallback == .off
            }
            """
        let parsed = try Parser.parse(source)
        let checked = Checker.check(parsed)
        #expect(checked.isValid, "\(checked.diagnostics)")
        #expect(Verifier.verify(checked).allProven)
        #expect(try AlTestRunner.runTests(checked).map(\.passed) == [true])

        let types = Checker.constantTypes(parsed).mapValues { "\($0)" }
        #expect(types["Point.origin"] == "Point" && types["Point.unitX"] == "u32" && types["Mode.fallback"] == "Mode")
        #expect(types["enabled"] == "bool" && types["title"] == "Str" && types["double"] == "u32")
        #expect(types["small"] == "bool" && types["wide"] == "u64" && types["far"] == "Point")

        // A literal number, an array literal and a bare `.case` show no type.
        let unclear = try messages(
            "mod probe.unclear\nlet count = 4\nlet ratio = 0.5\nlet items = [1, 2]\nlet which = .on\n"
        )
        for name in ["count", "ratio", "items", "which"] {
            let fragment = "the type of constant '\(name)' is not evident from its value"
            #expect(unclear.contains { $0.contains(fragment) }, "\(unclear)")
        }
        #expect(unclear.count == 4, "\(unclear)")
    }
}
