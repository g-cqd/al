import AlCheck
import AlLink
import AlParse
import Testing

@Suite(
    "Track 1 (A1-A4): Protocol Defaults, Conditional extend...where, Self/associatedtype & Generic Methods/Nested Generics"
)
struct ProtocolOrientedUITests {
    @Test("A1+A3: Protocol default method bodies, Self substitution, associatedtype bindings & constraint checks")
    func verifiesProtocolDefaultsSelfAndAssociatedTypes() throws {
        let okSrc = """
            safe mod test.proto_ui_ok

            pub protocol ShapeStyle {
                fun paint_tag(self) -> u32
            }

            pub struct SolidColor: ShapeStyle {
                pub let rgba: u32
                pub fun paint_tag(self) -> u32 { self.rgba }
            }

            pub protocol InsettableShape {
                associatedtype Paint: ShapeStyle
                fun inset(self, _ amount: u32) -> Self
                fun double_inset(self, _ amount: u32) -> Self {
                    let once: Self = self.inset(amount)
                    once.inset(amount)
                }
            }

            pub struct RoundedBox: InsettableShape {
                type Paint = SolidColor
                pub let radius: u32
                pub fun inset(self, _ amount: u32) -> RoundedBox {
                    RoundedBox(radius: self.radius > amount ? self.radius - amount : 0)
                }
            }

            suite "Protocol defaults & Self substitution" {
                test "synthesized default double_inset executes natively" {
                    let b: RoundedBox = RoundedBox(radius: 20)
                    let r: RoundedBox = b.double_inset(6)
                    r.radius == 8
                }
            }
            """
        let checked = Checker.check(try Parser.parse(okSrc))
        #expect(checked.isValid, "diags: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes.allSatisfy(\.passed))

        // Unsatisfied associatedtype constraint MUST be rejected!
        let badAssocSrc = """
            safe mod test.proto_bad_assoc
            pub protocol ShapeStyle {
                fun paint_tag(self) -> u32
            }
            pub struct NotAStyle { pub let x: u32 }
            pub protocol Styled {
                associatedtype Paint: ShapeStyle
                fun id(self) -> u32
            }
            pub struct BadView: Styled {
                type Paint = NotAStyle
                pub fun id(self) -> u32 { 1 }
            }
            """
        let badAssoc = Checker.check(try Parser.parse(badAssocSrc))
        #expect(
            !badAssoc.isValid
                && badAssoc.diagnostics.contains { $0.message.contains("does not conform to protocol 'ShapeStyle'") }
        )
    }

    @Test("A2: Conditional extend Box<T>: Renderable where T: Renderable only conforms when T conforms")
    func verifiesConditionalExtendWhereConformance() throws {
        let src = """
            safe mod test.cond_ext

            pub protocol Renderable {
                fun cost(self) -> u32
            }

            pub struct Leaf: Renderable {
                pub let weight: u32
                pub fun cost(self) -> u32 { self.weight }
            }

            pub struct Plain {
                pub let v: u32
            }

            pub struct Wrapper<T> {
                pub let inner: T
            }

            extend Wrapper<T>: Renderable where T: Renderable {
                pub fun cost(self) -> u32 { 10 }
            }

            pub fun measure<R: Renderable>(_ x: R) -> u32 { 1 }

            pub fun valid_call(_ w: Wrapper<Leaf>) -> u32 {
                measure<Wrapper<Leaf>>(w)
            }
            """
        let okChecked = Checker.check(try Parser.parse(src))
        #expect(okChecked.isValid, "diags: \(okChecked.diagnostics)")

        let badSrc = """
            safe mod test.cond_ext_bad

            pub protocol Renderable {
                fun cost(self) -> u32
            }

            pub struct Plain { pub let v: u32 }
            pub struct Wrapper<T> { pub let inner: T }

            extend Wrapper<T>: Renderable where T: Renderable {
                pub fun cost(self) -> u32 { 10 }
            }

            pub fun measure<R: Renderable>(_ x: R) -> u32 { 1 }

            pub fun invalid_call(_ w: Wrapper<Plain>) -> u32 {
                measure<Wrapper<Plain>>(w)
            }
            """
        let badChecked = Checker.check(try Parser.parse(badSrc))
        #expect(
            !badChecked.isValid
                && badChecked.diagnostics.contains { $0.message.contains("does not conform to protocol 'Renderable'") }
        )
    }

    @Test(
        "A4: Generic struct methods (shape.fill(style) with inference + constraint check) & nested generics Padding<Background<Leaf>>"
    )
    func verifiesGenericStructMethodsAndNestedGenerics() throws {
        let src = """
            safe mod test.generic_methods_and_nested

            pub protocol ShapeStyle {
                fun color_id(self) -> u32
            }

            pub struct Solid: ShapeStyle {
                pub let rgb: u32
                pub fun color_id(self) -> u32 { self.rgb }
            }

            pub struct Gradient: ShapeStyle {
                pub let stop: u32
                pub fun color_id(self) -> u32 { self.stop +% 100 }
            }

            pub struct Circle {
                pub let radius: u32
                pub fun fill<S: ShapeStyle>(self, _ style: S) -> u32 {
                    self.radius +% style.color_id()
                }
            }

            pub struct Leaf { pub let v: u32 }
            pub struct Background<Inner> { pub let child: Inner }
            pub struct Padding<Inner> { pub let child: Inner }

            suite "Generic methods & nested generic types" {
                test "inferred shape.fill(Solid/Gradient) and nested Padding<Background<Leaf>> compile & run" {
                    let c: Circle = Circle(radius: 10)
                    let a: u32 = c.fill(Solid(rgb: 32))
                    let b: u32 = c.fill(Gradient(stop: 5))
                    let nested: Padding<Background<Leaf>> = Padding<Background<Leaf>>(
                        child: Background<Leaf>(child: Leaf(v: 7))
                    )
                    a == 42 && b == 115 && nested.child.child.v == 7
                }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diags: \(checked.diagnostics)")
        let outcomes = try AlTestRunner.runTests(checked)
        #expect(outcomes.count == 1 && outcomes.allSatisfy(\.passed))
    }
}
