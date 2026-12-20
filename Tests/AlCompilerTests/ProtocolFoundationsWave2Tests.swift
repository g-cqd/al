import Testing

@testable import AlCheck
@testable import AlEmitLLVM
@testable import AlLink
@testable import AlParse

@Suite(
    "Wave 2: Compiler Protocol Foundations (Primitive extend, Protocol Extensions, Primary Assoc Types, Span Iteration)"
)
struct ProtocolFoundationsWave2Tests {
    @Test("1. Primitive extend methods, computed properties & transitive protocol inheritance bounds")
    func primitiveExtendAndTransitiveInheritance() throws {
        let src = """
            safe mod test.w2_prim

            pub protocol BaseOrder {
                fun isPositive() -> bool
            }

            pub protocol SignedOrder: BaseOrder {
                fun doubled() -> Self
            }

            extend i64: SignedOrder {
                pub fun isPositive() -> bool { self > 0 }
                pub fun doubled() -> i64 { self *% 2 }
                pub var magnitudeSquared: i64 {
                    get { self *% self }
                }
            }

            pub fun checkPos<T: BaseOrder>(_ value: T) -> bool {
                value.isPositive()
            }

            pub fun main() -> i32 {
                let x: i64 = 7
                let d: i64 = x.doubled()
                let sq: i64 = x.magnitudeSquared
                let pos: bool = checkPos(x)
                let neg: bool = checkPos(-3 as i64)
                let chained: i64 = (5 as i64).doubled()
                if d == 14 && sq == 49 && pos && !neg && chained == 10 { 0 } else { 1 }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("2. Protocol extension default methods (`extend Proto { ... }`) propagate to conforming structs & primitives")
    func protocolExtensionDefaults() throws {
        let src = """
            safe mod test.w2_proto_ext

            pub protocol Measurable {
                fun count() -> usize
            }

            extend Measurable {
                pub fun isEmpty() -> bool { self.count() == 0 }
                pub fun doubledCount() -> usize { self.count() *% 2 }
            }

            pub struct Bag: Measurable {
                pub var items: usize
                pub fun count() -> usize { self.items }
            }

            extend u64: Measurable {
                pub fun count() -> usize { self as usize }
            }

            pub fun main() -> i32 {
                let emptyBag = Bag(items: 0)
                let fullBag = Bag(items: 4)
                let n: u64 = 5
                let z: u64 = 0
                if emptyBag.isEmpty() && !fullBag.isEmpty() && fullBag.doubledCount() == 8
                    && !n.isEmpty() && z.isEmpty() && n.doubledCount() == 10
                { 0 } else { 1 }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test(
        "3. Conditional extensions (`extend Box<T>: P where T: Q`) respect transitive inheritance & protocol defaults"
    )
    func conditionalExtensionWithInheritedConstraint() throws {
        let src = """
            safe mod test.w2_cond_ext

            pub protocol BaseTag {
                fun tag() -> u64
            }

            pub protocol RichTag: BaseTag {
                fun bonus() -> u64
            }

            extend BaseTag {
                pub fun tagPlusOne() -> u64 { self.tag() +% 1 }
            }

            pub struct Box<T> {
                pub var value: T
            }

            extend Box<T>: BaseTag where T: BaseTag {
                pub fun tag() -> u64 { self.value.tag() }
            }

            pub struct Item: RichTag {
                pub var id: u64
                pub fun tag() -> u64 { self.id }
                pub fun bonus() -> u64 { self.id *% 10 }
            }

            pub fun readTag<X: BaseTag>(_ x: X) -> u64 { x.tagPlusOne() }

            pub fun main() -> i32 {
                let b = Box<Item>(value: Item(id: 41))
                let t: u64 = readTag(b)
                if t == 42 { 0 } else { 1 }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }

    @Test("4. Primary associated types (`protocol Seq<Element>`, `some Seq<i64>`) enforce element type matching")
    func primaryAssociatedTypesEnforced() throws {
        let validSrc = """
            safe mod test.w2_primary_ok

            pub protocol Seq<Element> {
                associatedtype Element
                fun head() -> Element
            }

            pub struct IntPair: Seq {
                type Element = i64
                pub var first: i64
                pub fun head() -> i64 { self.first }
            }

            pub fun takeFirst(_ s: some Seq<i64>) -> i64 {
                s.head()
            }

            pub fun main() -> i32 {
                let p = IntPair(first: 42)
                if takeFirst(p) == 42 { 0 } else { 1 }
            }
            """
        let okChecked = Checker.check(try Parser.parse(validSrc))
        #expect(okChecked.isValid, "diagnostics: \(okChecked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: okChecked) == 0)

        let badSrc = """
            safe mod test.w2_primary_bad

            pub protocol Seq<Element> {
                associatedtype Element
                fun head() -> Element
            }

            pub struct U8Pair: Seq {
                type Element = u8
                pub var first: u8
                pub fun head() -> u8 { self.first }
            }

            pub fun takeFirst(_ s: some Seq<i64>) -> i64 {
                s.head()
            }

            pub fun main() -> i32 {
                let p = U8Pair(first: 7)
                takeFirst(p) as i32
            }
            """
        let badChecked = Checker.check(try Parser.parse(badSrc))
        #expect(!badChecked.isValid, "expected primary associated type mismatch to fail checking")
    }

    @Test("5. Borrowing Span-backed `for x in linearColl` iterates linear collections via `asSpan()` without consuming")
    func borrowingSpanIterationOnLinearStruct() throws {
        let src = """
            safe mod test.w2_borrow_span

            pub linear struct HeapArray {
                pub var dataPtr: u64
                pub var len: usize

                pub fun asSpan() -> Span<u64>
                spec { effects unsafe } {
                    unsafe { UnsafeRawBuffer.makeSpan<u64>(self.dataPtr, count: self.len) }
                }

                pub consuming fun release()
                spec { effects unsafe } {
                    if self.dataPtr != 0 {
                        unsafe { UnsafeRawBuffer.free(self.dataPtr) }
                    }
                }
            }

            pub fun main() -> i32
            spec { effects unsafe } {
                let raw: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 24) }
                unsafe {
                    UnsafeRawBuffer.store<u64>(raw, at: 0, 10)
                    UnsafeRawBuffer.store<u64>(raw, at: 1, 20)
                    UnsafeRawBuffer.store<u64>(raw, at: 2, 12)
                }
                let coll: HeapArray = HeapArray(dataPtr: raw, len: 3)
                var sum: u64 = 0
                for item in coll {
                    sum = sum +% item
                }
                // `coll` was borrowed (NOT consumed), so a second iteration and explicit release must succeed!
                var sum2: u64 = 0
                for item in coll {
                    sum2 = sum2 +% item
                }
                coll.release()
                if sum == 42 && sum2 == 42 { 0 } else { 1 }
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diagnostics: \(checked.diagnostics)")
        #expect(try LLVMOrcSession.runMain(checked: checked) == 0)
    }
}
