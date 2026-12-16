import AlCheck
import AlLink
import AlParse
import AlVerify
import Testing

/// Generic functions are monomorphized to a fixpoint and only their instances are checked, verified and emitted;
/// polymorphic recursion is cut off with a diagnostic; `some P` parameters and implicit generic arguments work.
@Suite("Generic function instantiation", .serialized)
struct GenericInstantiationTests {
    private static let clamp = """
        proven mod probe.generic
        pub protocol Clamp {
            static fun clamp(_ x: u32) -> u32
            spec {
                ensures result <= 100
            }
        }
        pub struct Good: Clamp {
            pub let pad: u8
            pub fun clamp(_ x: u32) -> u32
            spec {
                ensures result <= LIMIT
            } {
                x > LIMIT ? LIMIT : x
            }
        }
        pub fun useIt<T: Clamp>(_ x: u32) -> u32
        spec {
            ensures result <= 100
        } {
            T.clamp(x)
        }
        pub fun caller(_ x: u32) -> u32
        spec {
            ensures result <= 100
        } {
            useIt<Good>(x)
        }
        """

    @Test("A generic function is verified per instance, with the conformer's contract")
    func templatesAreNotVerified() throws {
        let checked = Checker.check(try Parser.parse(Self.clamp.replacing("LIMIT", with: "100")))
        #expect(checked.isValid, "\(checked.diagnostics)")
        let report = Verifier.verify(checked)
        let names = report.receipts.map(\.functionName)
        #expect(!names.contains("useIt"), "the template itself must not be verified: \(names)")
        #expect(report.allProven, "\(report.receipts.map { "\($0.functionName): \($0.status)" })")
    }

    @Test("A conformer with a weaker contract than its protocol fails verification")
    func weakerConformerFails() throws {
        let checked = Checker.check(try Parser.parse(Self.clamp.replacing("LIMIT", with: "200")))
        let failed = Verifier.verify(checked).receipts.filter { $0.status != .proven }.map(\.functionName)
        #expect(failed.contains("Good.clamp"), "\(failed)")
    }

    @Test("Generic calls inside a specialization are specialized too, so no template symbol is emitted")
    func nestedInstantiation() throws {
        let src = """
            mod probe.nested
            pub struct Box<T> {
                pub let inner: T
            }
            fun unwrap<T>(_ b: Box<T>) -> T {
                b.inner
            }
            fun twice<T>(_ x: T) -> T {
                unwrap<T>(Box<T>(inner: x))
            }
            test "nested" {
                twice<u64>(7) == 7
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "\(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.map(\.passed) == [true])
    }

    @Test("Polymorphic recursion stops with a diagnostic instead of looping or emitting a template call")
    func polymorphicRecursionIsRejected() throws {
        let src = """
            mod probe.rec
            pub struct Wrap<T> {
                pub let inner: T
            }
            fun grow<T>(_ x: T, _ n: u32) -> u32 {
                if n == 0 {
                    return 0
                }
                grow<Wrap<T>>(Wrap<T>(inner: x), n - 1)
            }
            pub fun start() -> u32 {
                grow<u8>(1, 3)
            }
            """
        let diags = Checker.check(try Parser.parse(src)).diagnostics.map(\.message)
        #expect(diags.contains { $0.contains("generic instantiation limit exceeded") }, "\(diags)")
    }

    @Test("`some P` parameters and implicit generic arguments")
    func opaqueParametersAndInference() throws {
        let src = """
            mod probe.some
            pub protocol Shape {
                fun area(self) -> u64
            }
            pub struct Square: Shape {
                pub let side: u64
                pub fun area(self) -> u64 {
                    self.side *% self.side
                }
            }
            pub struct Rect: Shape {
                pub let w: u64
                pub let h: u64
                pub fun area(self) -> u64 {
                    self.w *% self.h
                }
            }
            fun total(_ a: some Shape, _ b: some Shape) -> u64 {
                a.area() +% b.area()
            }
            fun measure<T: Shape>(_ s: T) -> u64 {
                s.area()
            }
            test "inferred" {
                let r: Rect = Rect(w: 2, h: 5)
                total(Square(side: 3), r) == 19 && measure(r) == 10
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "\(checked.diagnostics)")
        #expect(try AlTestRunner.runTests(checked).map(\.passed) == [true])
    }

    @Test("Implicit generic arguments in suites, enum and actor methods; `some P` on methods")
    func inferenceEverywhere() throws {
        let src = """
            mod probe.everywhere
            pub fun id<T>(_ x: T) -> T { x }
            pub protocol Measurable {
                fun measure(self) -> u64
            }
            pub struct Stick: Measurable {
                pub let n: u64
                pub fun measure(self) -> u64 { self.n }
            }
            pub struct Runner {
                pub let base: u64
                pub fun run(self, _ m: some Measurable) -> u64 { self.base +% m.measure() }
            }
            suite "s" {
                test "in a suite" {
                    let a: u64 = 42
                    id(a) == 42
                }
                test "some on a method" {
                    let r: Runner = Runner(base: 1)
                    r.run(Stick(n: 4)) == 5
                }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "\(checked.diagnostics)")
        #expect(try AlTestRunner.runTests(checked).map(\.passed) == [true, true])
    }

    @Test("Generic and `some P` methods are specialized wherever they are called, or rejected")
    func genericMethodsAreSpecializedOrRejected() throws {
        let base = """
            mod probe.methods
            pub protocol Measurable { fun measure(self) -> u64 }
            pub struct Rock { pub let w: u64 }
            pub struct Meter: Measurable {
                pub let n: u64
                pub fun measure(self) -> u64 { self.n }
            }
            pub struct Runner {
                pub let id: u64
                pub fun run(self, _ m: some Measurable) -> u64 { m.measure() }
            }
            """
        let rock =
            base
            + "pub fun f() -> i32 {\n    let r: Runner = Runner(id: 1)\n    let k: Rock = Rock(w: 5)\n    r.run(k) as i32\n}\n"
        let rockDiags = Checker.check(try Parser.parse(rock)).diagnostics.map(\.message)
        #expect(rockDiags.contains { $0.contains("does not conform to protocol 'Measurable'") }, "\(rockDiags)")

        let meter =
            base + """
                test "inside a cast" {
                    let r: Runner = Runner(id: 1)
                    let k: Meter = Meter(n: 5)
                    (r.run(k) as i32) == 5
                }
                """
        let checked = Checker.check(try Parser.parse(meter))
        #expect(checked.isValid, "\(checked.diagnostics)")
        #expect(try AlTestRunner.runTests(checked).map(\.passed) == [true])

        let unknown = base + "pub fun g(_ r: Runner) -> u64 {\n    r.run(r.id)\n}\n"
        #expect(!Checker.check(try Parser.parse(unknown)).isValid)

        let onEnum = """
            mod probe.enummethod
            pub protocol Measurable { fun measure(self) -> u64 }
            pub enum Mode {
                case a
                pub fun run(self, _ m: some Measurable) -> u64 { m.measure() }
            }
            """
        let enumDiags = Checker.check(try Parser.parse(onEnum)).diagnostics.map(\.message)
        #expect(enumDiags.contains { $0.contains("not supported on an enum") }, "\(enumDiags)")
    }

    @Test("Generic methods declared in an extension are specialized; on an enum extension they are rejected")
    func extensionGenericMethods() throws {
        let src = """
            mod probe.ext
            pub protocol Measurable { fun measure(self) -> u64 }
            pub struct Meter { pub let v: u64 }
            extend Meter: Measurable { pub fun measure(self) -> u64 { self.v } }
            pub struct Box { pub let base: u64 }
            extend Box {
                pub fun addExt(self, _ m: some Measurable) -> u64 { self.base +% m.measure() }
            }
            test "extension" {
                let b: Box = Box(base: 2)
                let m: Meter = Meter(v: 40)
                b.addExt(m) == 42
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "\(checked.diagnostics)")
        #expect(try AlTestRunner.runTests(checked).map(\.passed) == [true])

        let wrong = src.replacing("let m: Meter = Meter(v: 40)", with: "let m: Box = Box(base: 40)")
        #expect(!Checker.check(try Parser.parse(wrong)).isValid)

        let onEnum = """
            mod probe.extenum
            pub protocol Measurable { fun measure(self) -> u64 }
            pub enum Mode { case a }
            extend Mode {
                pub fun run(self, _ m: some Measurable) -> u64 { m.measure() }
            }
            """
        let diags = Checker.check(try Parser.parse(onEnum)).diagnostics.map(\.message)
        #expect(diags.contains { $0.contains("is not supported on an extension") }, "\(diags)")
    }
}
