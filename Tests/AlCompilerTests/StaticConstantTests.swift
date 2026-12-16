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
            pub fun isRed(self) -> bool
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
            pub fun ownLimit() -> u32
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
                pub fun make() -> u32 { 2 }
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

    @Test("A chain of constants that doubles at each step is rejected instead of being expanded")
    func expansionIsBounded() throws {
        var lines = ["mod probe.doubling", "let c0: u64 = 1"]
        for step in 1 ..< 40 { lines.append("let c\(step): u64 = c\(step - 1) +% c\(step - 1)") }
        lines.append("pub fun last() -> u64 { c39 }")
        let found = try messages(lines.joined(separator: "\n"))
        #expect(found.count == 1, "\(found)")
        #expect(found.first?.contains("expands to more than 10000 terms") == true, "\(found)")
    }

    @Test("'const', 'static var', a module 'var' and a constant without type or value are refused with the fix")
    func spellings() {
        #expect(parseError("mod p\nconst x: u8 = 1\n").contains("write 'static let name: T = value' in a type"))
        #expect(
            parseError("mod p\npub struct S {\n    const x: u8 = 1\n}\n").contains("'const' is not a source spelling")
        )
        #expect(
            parseError("mod p\npub struct S {\n    static var x: u8 = 1\n}\n").contains("'static var' is not supported")
        )
        #expect(parseError("mod p\nstatic let x: u8 = 1\n").contains("'static' belongs inside a type"))
        #expect(parseError("mod p\nvar x: u8 = 1\n").contains("a module cannot hold mutable state"))
        #expect(parseError("mod p\nlet x = 1\n").contains("a constant needs its type"))
        #expect(parseError("mod p\nlet x: u8\n").contains("a constant needs a value"))
    }
}
