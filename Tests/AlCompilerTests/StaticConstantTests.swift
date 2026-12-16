import AlCheck
import AlLink
import AlParse
import AlVerify
import Testing

/// `static let name: T = value` in a type and `let name: T = value` in a module are compile-time constants: no
/// storage, no initialization at run time, and each use reads the value.
@Suite("Static and module constants", .serialized)
struct StaticConstantTests {
    private func messages(_ source: String) throws -> [String] {
        Checker.check(try Parser.parse(source)).diagnostics.map(\.message)
    }

    private func parseError(_ source: String) -> String {
        do {
            _ = try Parser.parse(source)
            return ""
        } catch {
            return error.message
        }
    }

    private static let values = """
        proven mod probe.constants
        let limit: u32 = 64
        let mask: u8 = 0xFF
        let ratio: f32 = 0.5
        let greeting: Str = "hello"
        pub struct Point {
            pub let x: u32
            pub let y: u32
        }
        let origin: Point = Point(x: 0, y: limit)
        pub struct Color {
            pub let r: u8
            pub let g: u8
            pub let b: u8
            pub static let maxChannel: u8 = 255
            pub static let red: Color = Color(r: maxChannel, g: 0, b: 0)
            pub static let half: u8 = maxChannel / 2
            pub fun isRed() -> bool
            spec {
                ensures result == (self.r == 255 && self.g == 0)
            } {
                self.r == maxChannel && self.g == 0
            }
        }
        pub struct Theme {
            pub let accent: Point
            pub let scale: u32
            pub static let limit: u32 = 100
            pub static let base: Theme = Theme(accent: Point(x: 3, y: 4), scale: limit)
            pub static fun ownLimit() -> u32
            spec {
                ensures result == 100
            } {
                limit
            }
        }
        pub enum Mode: u8 {
            case off = 0
            case on = 1
            pub static let initial: Mode = .on
        }
        pub fun sum(_ x: u32) -> u32
        spec {
            requires x < limit
            ensures result == x + 64 + 255
        } {
            x + limit + (Color.maxChannel as u32)
        }
        pub fun wrapsAtItsOwnWidth() -> u8
        spec {
            ensures result == 0
        } {
            mask +% 1
        }
        pub fun fieldOfConstant() -> u8
        spec {
            ensures result == 255
        } {
            Color.red.r
        }
        pub fun nestedField() -> u32
        spec {
            ensures result == 4 + 64
        } {
            Theme.base.accent.y + origin.y
        }
        pub fun boundToLocal() -> u32
        spec {
            ensures result == 100
        } {
            let theme: Theme = Theme.base
            theme.scale
        }
        pub fun second(_ p: Point) -> u32
        spec {
            requires p.y == 64
            ensures result == 64
        } {
            p.y
        }
        pub fun passedAsArgument() -> u32
        spec {
            ensures result == 64
        } {
            second(origin)
        }
        pub fun methodOnConstant() -> bool
        spec {
            ensures result
        } {
            Color.red.isRed()
        }
        pub fun localHidesConstant() -> u32
        spec {
            ensures result == 1
        } {
            let limit: u32 = 1
            let o: Point = origin
            o.y -% 63 +% (limit -% 1)
        }
        fun channel(_ c: Color) -> u8 { c.r }
        fun isOn(_ m: Mode) -> bool { m == .on }
        fun withDefault(_ x: u32, cap: u32 = limit) -> u32 { x < cap ? x : cap }
        test "constants" {
            sum(1) == 320 && wrapsAtItsOwnWidth() == 0 && fieldOfConstant() == 255 && nestedField() == 68
                && boundToLocal() == 100 && passedAsArgument() == 64 && methodOnConstant() && localHidesConstant() == 1
                && channel(.red) == 255 && isOn(.initial) && isOn(Mode.initial) && withDefault(99) == 64
                && Color.half == 127 && Theme.ownLimit() == 100
        }
        """

    @Test("Scalar, struct and enum constants are proven at their uses and run")
    func constantsAreValues() throws {
        let checked = Checker.check(try Parser.parse(Self.values))
        #expect(checked.isValid, "\(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.allProven, "\(report.receipts.filter { $0.status != .proven })")
        #expect(try AlTestRunner.runTests(checked).map(\.passed) == [true])
    }

    @Test("A false claim about a constant is refuted, and an overflowing initializer is not proven")
    func constantsAreNotVacuous() throws {
        let falseClaim = """
            mod probe.false_claim
            pub struct Point {
                pub let x: u32
                pub let y: u32
                pub static let unit: Point = Point(x: 1, y: 1)
            }
            pub fun wrong() -> u32
            spec {
                ensures result == 3
            } {
                Point.unit.x +% Point.unit.y
            }
            """
        let wrong = Verifier.verify(Checker.check(try Parser.parse(falseClaim)))
        #expect(wrong.receipts.contains { $0.functionName == "wrong" && $0.status != .proven })

        let overflow = """
            mod probe.overflow
            let small: u8 = 200
            let bad: u8 = small + 100
            pub fun read() -> u8 { bad }
            """
        let report = Verifier.verify(Checker.check(try Parser.parse(overflow)))
        #expect(report.receipts.contains { $0.functionName == "__const_bad" && $0.status != .proven })
    }

    @Test("A constant built by an init is known through the init's contract, and must satisfy its requires")
    func constantsBuiltByInitializers() throws {
        func source(_ extra: String, claim: Int) -> String {
            """
            mod probe.by_init
            pub struct Celsius {
                pub let tenths: i32
                pub init(degrees: i32)
                spec {
                    requires degrees > -274 && degrees < 10000
                    ensures result.tenths == degrees * 10
                } {
                    Celsius(tenths: degrees * 10)
                }
                pub static let boiling: Celsius = Celsius(degrees: 100)
                \(extra)
            }
            pub fun direct() -> i32
            spec {
                ensures result == \(claim)
            } {
                Celsius.boiling.tenths
            }
            pub fun viaLocal() -> i32
            spec {
                ensures result == 1000
            } {
                let c: Celsius = Celsius.boiling
                c.tenths
            }
            test "runs" { direct() == 1000 && viaLocal() == 1000 }
            """
        }
        let checked = Checker.check(try Parser.parse(source("", claim: 1000)))
        #expect(checked.isValid, "\(checked.diagnostics)")
        #expect(Verifier.verify(checked).allProven)
        #expect(try AlTestRunner.runTests(checked).map(\.passed) == [true])

        let wrong = Verifier.verify(Checker.check(try Parser.parse(source("", claim: 999))))
        #expect(wrong.receipts.contains { $0.functionName == "direct" && $0.status != .proven })

        let impossible = "pub static let impossible: Celsius = Celsius(degrees: -500)"
        let refused = Verifier.verify(Checker.check(try Parser.parse(source(impossible, claim: 1000))))
        #expect(refused.receipts.contains { $0.functionName == "Celsius.__const_impossible" && $0.status != .proven })

        // An initializer that allocates or needs `unsafe` cannot build a constant.
        let effects = try messages(
            """
            mod probe.init_effects
            pub struct Buf {
                pub let n: usize
                pub init(count: usize) {
                    var h = Span<u8>.allocate(count: count)
                    h.deallocate()
                    Buf(n: count)
                }
                pub static let big: Buf = Buf(count: 16)
            }
            pub struct Raw {
                pub let v: u8
                pub init(at p: u64) spec { effects unsafe } {
                    Raw(v: UnsafeRawBuffer.load<u8>(p, 0))
                }
                pub static let first: Raw = Raw(at: 4096)
            }
            """
        )
        #expect(effects.contains { $0.contains("'Buf.big' declares 'effects no_alloc' but allocates") }, "\(effects)")
        #expect(effects.contains { $0.contains("requires 'effects unsafe'") && $0.contains("Raw.init") }, "\(effects)")
    }

    @Test("Only a constant expression is a constant; cycles, clashes and unshareable types are rejected")
    func rejections() throws {
        let found = try messages(
            """
            mod probe.rejected
            let a: u32 = b + 1
            let b: u32 = a + 1
            let twice: u32 = 1
            let twice: u32 = 2
            pub fun helper() -> u32 { 3 }
            let viaCall: u32 = helper()
            pub linear struct Handle { let fd: i32 }
            pub struct Box {
                pub let v: u32
                pub static let unknown: Box = Box(v: other)
                pub static let make: u32 = 1
                pub static fun make() -> u32 { 2 }
                pub static let key: secret u32 = 1
                pub static let view: Span<u8> = [1, 2]
                pub static let handle: Handle = Handle(fd: 0)
            }
            pub enum E {
                case one
                pub static let one: u32 = 1
            }
            pub struct Generic<T> {
                pub let value: T
                pub static let slots: u32 = 4
            }
            """
        )
        let expected = [
            "constant 'a' depends on itself: 'a' -> 'b' -> 'a'",
            "constant 'twice' has the name of another constant or function of this module",
            "the value of constant 'viaCall' is not a constant expression: it calls 'helper', which runs code at each use",
            "the value of constant 'Box.unknown' is not a constant expression: 'other' is not a constant",
            "constant 'Box.make' has the name of a static function of 'Box'",
            "constant 'Box.key' cannot have a 'Secret' type",
            "constant 'Box.view' cannot have a 'Span' type",
            "constant 'Box.handle' cannot have the linear type 'Handle'",
            "constant 'E.one' has the name of a case of 'E'",
            "constant 'Generic.slots' cannot be declared in a generic type"
        ]
        for fragment in expected {
            #expect(found.contains { $0.contains(fragment) }, "missing '\(fragment)' in \(found)")
        }
        // What follows from a rejected constant is not reported a second time under an internal name.
        #expect(!found.contains { $0.contains("__const_") }, "\(found)")
        #expect(found.filter { $0.contains("'twice'") }.count == 1, "\(found)")
    }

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
                bump(inout Size.unit)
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
