import AlCheck
import AlLink
import AlParse
import AlVerify
import Testing

/// `init(…)` declarations: overloadable static constructors returning `Self`, reached through `Type(…)`,
/// `Self(…)` and contextual `.(…)`. Once a type declares one, code outside the type constructs it only through its
/// initializers, so their `requires` hold for every value.
@Suite("Initializers", .serialized)
struct InitializerTests {
    private static let port = """
        proven mod probe.port
        pub struct Port {
            let value: u16

            pub init(_ value: u16)
            spec {
                requires value != 0
            } {
                Self(value: value)
            }

            pub init(https: bool)
            spec {
                effects no_alloc
            } {
                Self(value: 443)
            }

            pub fun number(self) -> u16
            spec {
                ensures result == self.value
            } {
                self.value
            }
        }

        """

    @Test("Overloaded initializers through Type(…), Self(…) and contextual .(…)")
    func overloadedInitializers() throws {
        let src =
            Self.port + """
                pub fun make(_ n: u16) -> u16
                spec {
                    requires n >= 1
                } {
                    let p: Port = Port(n)
                    p.number()
                }
                pub fun secure() -> u16
                spec {
                    effects no_alloc
                } {
                    let p: Port = .(https: true)
                    p.number()
                }
                test "init" {
                    make(8080) == 8080 && secure() == 443
                }
                """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "\(checked.diagnostics)")
        let report = Verifier.verify(checked)
        #expect(report.allProven, "\(report.receipts.map { "\($0.functionName): \($0.status)" })")
        #expect(try AlTestRunner.runTests(checked).map(\.passed) == [true])
    }

    @Test("An initializer's precondition binds every construction")
    func preconditionBinds() throws {
        let src =
            Self.port + """
                pub fun zero() -> u16
                spec {
                    effects no_alloc
                } {
                    let p: Port = Port(0)
                    p.number()
                }
                """
        let failed = Verifier.verify(Checker.check(try Parser.parse(src))).receipts.filter { $0.status != .proven }
        #expect(failed.map(\.functionName) == ["zero"], "\(failed)")
    }

    @Test("Outside the type, memberwise construction goes through the initializers")
    func memberwiseIsClosedOutsideTheType() throws {
        let src =
            Self.port.replacing("proven mod", with: "mod") + """
                pub fun forged() -> Port {
                    Port(value: 0)
                }
                """
        #expect(!Checker.check(try Parser.parse(src)).isValid)
    }

    @Test("'fun init', a return type, or 'self' on an initializer are rejected")
    func malformedInitializers() {
        for body in [
            "pub fun init(_ v: u8) -> S { S(v: v) }",
            "pub init(_ v: u8) -> S { S(v: v) }",
            "pub init(self, _ v: u8) { S(v: v) }"
        ] {
            let src = "mod t\npub struct S {\n    let v: u8\n    \(body)\n}\n"
            #expect(throws: ParseError.self, "\(body)") { _ = try Parser.parse(src) }
        }
    }

    @Test("Initializers on a generic struct")
    func genericInitializers() throws {
        let src = """
            mod probe.box
            pub struct Box<T> {
                pub let inner: T
                pub init(wrapping value: T) {
                    Self(inner: value)
                }
            }
            test "generic init" {
                let b: Box<u64> = Box<u64>(wrapping: 7)
                b.inner == 7
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "\(checked.diagnostics)")
        #expect(try AlTestRunner.runTests(checked).map(\.passed) == [true])
    }
}
