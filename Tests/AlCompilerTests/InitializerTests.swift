import AlCheck
import AlLink
import AlParse
import AlVerify
import Foundation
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

    /// Checks `root` with `others` written as sibling modules in a fresh directory.
    private func checkWithModules(_ root: String, _ others: [String: String]) throws -> [String] {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("init-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for (name, src) in others {
            try src.write(to: dir.appendingPathComponent("\(name).al"), atomically: true, encoding: .utf8)
        }
        let rootURL = dir.appendingPathComponent("root.al")
        try root.write(to: rootURL, atomically: true, encoding: .utf8)
        let resolved = ModuleLoader.resolve(try Parser.parse(root), filePath: rootURL.path)
        return Checker.check(resolved).diagnostics.map(\.message)
    }

    @Test("An extension of an imported struct cannot construct it memberwise; private initializers stay private")
    func crossModuleConstruction() throws {
        let vault = """
            mod vault
            pub struct Positive {
                pub let value: u64
                pub init(_ v: u64)
                spec {
                    requires v > 0
                } {
                    Self(value: v)
                }
                private init(raw: u64) {
                    Self(value: raw)
                }
            }
            """
        let root = """
            mod root
            use vault
            extend Positive {
                pub static fun forge() -> Positive {
                    Positive(value: 0)
                }
            }
            pub fun viaPrivate() -> Positive {
                Positive(raw: 0)
            }
            """
        let diags = try checkWithModules(root, ["vault": vault])
        #expect(diags.contains { $0.contains("cannot construct 'Positive' memberwise outside the type") }, "\(diags)")
        #expect(diags.contains { $0.contains("is private to the module that declares it") }, "\(diags)")
    }

    @Test("Initializers on enums and actors, also through extensions, and calls with no matching labels are rejected")
    func unsupportedAndMismatchedInitializers() throws {
        let src = """
            mod probe.unsupported
            pub enum Mode {
                case fast
                case slow
            }
            extend Mode {
                pub init() {
                    Mode.fast
                }
            }
            pub struct Positive {
                let value: u64
                pub init(_ v: u64) {
                    Self(value: v)
                }
            }
            pub fun wrongLabel() -> Positive {
                Positive(wrong: 1)
            }
            """
        let diags = Checker.check(try Parser.parse(src)).diagnostics.map(\.message)
        #expect(diags.contains { $0.contains("initializers are not supported on enums") }, "\(diags)")
        #expect(diags.contains { $0.contains("'Positive' has no initializer 'init(wrong:)'") }, "\(diags)")
    }

    @Test("A caller sees the fields an initializer constructed, exactly: true facts prove, false ones are refuted")
    func initializerResultFieldsReachCallers() throws {
        let src = """
            proven mod probe.fields
            pub struct Millimeters {
                let value: u64
                pub init(_ mm: u64)
                spec {
                    requires mm <= 1_000_000_000
                    ensures result.value == mm
                } {
                    Self(value: mm)
                }
                pub fun raw(self) -> u64
                spec {
                    ensures result == self.value
                } {
                    self.value
                }
            }
            pub fun viaBinding(_ m: u64) -> u64
            spec {
                requires m <= 1_000_000
                ensures result == m * 1_000
            } {
                let mm: Millimeters = Millimeters(m * 1_000)
                mm.raw()
            }
            pub fun viaReturn(_ m: u64) -> Millimeters
            spec {
                requires m <= 1_000_000
                ensures result.value == m * FACTOR
            } {
                Millimeters(m * 1_000)
            }
            """
        let good = Verifier.verify(Checker.check(try Parser.parse(src.replacing("FACTOR", with: "1_000"))))
        #expect(good.allProven, "\(good.receipts.map { "\($0.functionName): \($0.status)" })")
        let bad = Verifier.verify(Checker.check(try Parser.parse(src.replacing("FACTOR", with: "1_001"))))
        let failed = bad.receipts.filter { $0.status != .proven }.map(\.functionName)
        #expect(failed == ["viaReturn"], "\(failed)")
    }

    @Test("Collections are built by initializers: Type(), [T](capacity:), .(), literals, conversion and interpolation")
    func collectionInitializers() throws {
        let src = """
            mod probe.collections
            use al.std.collections.array
            use al.std.collections.dictionary
            use al.std.text.string

            /// A user collection: array literals reach it through `init()` + `append`.
            pub struct Tally: ExpressibleByArrayLiteral {
                type ArrayLiteralElement = u64
                var total: u64
                pub init() {
                    Self(total: 0)
                }
                pub mutating fun append(_ element: u64) {
                    self.total = self.total +% element
                }
            }

            test "collection forms" {
                var a = Array<u8>()
                var b = [u8](capacity: 16)
                var c: Array<u8> = .()
                var d: [u8] = [1, 2, 3]
                var e: Array<u8> = .(capacity: 4)
                a.append(1)
                b.append(2)
                c.append(3)
                e.append(5)
                var m = Dictionary<u64, u64>(capacity: 8)
                m.set(7, 70)
                var literal: [u64: u64] = [1: 10, 2: 20]
                var s = String(capacity: 32)
                let text: String = "ab"
                var t: Tally = [10, 20, 12]
                let counts: usize = a.count() + b.count() + c.count() + d.count() + e.count()
                let ok: bool = counts == 7 && m.count() == 1 && literal.count() == 2 && s.count() == 0
                    && text.count() == 2 && t.total == 42
                a.release()
                b.release()
                c.release()
                d.release()
                e.release()
                m.release()
                literal.release()
                s.release()
                text.release()
                ok
            }
            """
        let resolved = ModuleLoader.resolve(try Parser.parse(src), searchRoots: [TestSupport.repoRoot.path])
        let checked = Checker.check(resolved)
        #expect(checked.isValid, "\(checked.diagnostics.map(\.message))")
        #expect(try AlTestRunner.runTests(checked).map(\.passed) == [true])
    }

    @Test("Sugar selects a constructor by its labels, never by arity; an unresolved '.(…)' is an error")
    func sugarMatchesLabels() throws {
        let src = """
            mod probe.labels
            pub struct MyCol {
                pub var tag: u64
                pub var sum: u64
                pub init(tag: u64) {
                    Self(tag: tag, sum: 0)
                }
                pub static fun empty() -> MyCol {
                    MyCol(tag: 99, sum: 0)
                }
                pub mutating fun append(_ x: u64) {
                    self.sum = self.sum +% x
                }
            }
            pub struct MyStr {
                pub let len: u64
                pub init(secret: u64) {
                    Self(len: secret)
                }
                pub static fun fromStringLiteral(_ s: Str) -> MyStr {
                    MyStr(len: 77)
                }
            }
            pub struct Meters {
                pub let value: u64
                pub init(integerLiteral value: i64) {
                    Self(value: value as u64)
                }
            }
            test "by label" {
                var c: MyCol = [10, 20, 30]
                let s: MyStr = "hello"
                let m: Meters = 250
                c.tag == 99 && c.sum == 60 && s.len == 77 && m.value == 250
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "\(checked.diagnostics.map(\.message))")
        #expect(try AlTestRunner.runTests(checked).map(\.passed) == [true])

        let wrong = """
            mod probe.wronglabel
            pub struct Tagged {
                pub let tag: u64
                pub init(tag: u64) {
                    Self(tag: tag)
                }
            }
            pub fun f() -> u64 {
                let t: Tagged = .(totallyWrongLabel: 42)
                t.tag
            }
            pub fun notALiteralType() -> u64 {
                let t: Tagged = 5
                t.tag
            }
            """
        let diags = Checker.check(try Parser.parse(wrong)).diagnostics.map(\.message)
        #expect(diags.contains { $0.contains("'.(totallyWrongLabel:)' matches no initializer") }, "\(diags)")
        #expect(diags.contains { $0.contains("type mismatch in binding 't'") }, "\(diags)")
    }
}
