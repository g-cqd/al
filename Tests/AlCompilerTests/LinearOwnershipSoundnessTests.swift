import AlCheck
import AlParse
import Testing

/// A linear value is consumed exactly once on every path. Each test is a way it used to be lost or doubled
/// (second-opinion audit, items 2 to 7).
@Suite("Linear ownership soundness")
struct LinearOwnershipSoundnessTests {
    private static let prelude = """
        pub linear struct Tracked {
            pub let id: u64
            pub fun release(move self) { }
        }
        pub fun peek(_ t: Tracked) -> u64 { t.id }
        pub fun take(move t: Tracked) { t.release() }

        """

    private func diagnostics(_ body: String) throws -> [CheckDiagnostic] {
        Checker.check(try Parser.parse("mod probe.linear\n" + Self.prelude + body)).diagnostics
    }

    private func messages(_ name: String, in found: [CheckDiagnostic]) -> [String] {
        found.filter { $0.functionName == name }.map(\.message)
    }

    @Test("Only a linear type may hold a linear value")
    func copyableTypesCannotHoldLinearValues() throws {
        let found = try diagnostics(
            """
            pub struct Wrapper { pub let inner: Tracked }
            pub linear struct Owner { pub let inner: Tracked }
            pub enum Slot {
                case empty
                case full(Tracked)
            }
            pub linear enum OwnedSlot {
                case empty
                case full(Tracked)
            }
            pub struct Box<T> { pub let value: T }
            pub fun boxed() -> u64 {
                let b: Box<Tracked> = Box<Tracked>(value: Tracked(id: 1))
                0
            }
            pub fun plainBox() -> u64 {
                let b: Box<u64> = Box<u64>(value: 1)
                b.value
            }
            """
        )
        #expect(messages("Wrapper", in: found).contains { $0.contains("field 'Wrapper.inner' holds the linear type") })
        #expect(messages("Slot", in: found).contains { $0.contains("case 'Slot.full' holds the linear type") })
        #expect(found.contains { $0.message.contains("holds the linear type 'Tracked'") && $0.message.contains("Box") })
        #expect(messages("Owner", in: found).isEmpty && messages("OwnedSlot", in: found).isEmpty, "\(found)")
        #expect(messages("plainBox", in: found).isEmpty, "\(found)")
    }

    @Test("A linear value cannot be overwritten, discarded, or lent while nobody owns it")
    func linearValuesAreNotDropped() throws {
        let found = try diagnostics(
            """
            pub fun overwritten() -> u64 {
                var t: Tracked = Tracked(id: 1)
                t = Tracked(id: 2)
                t.release()
                0
            }
            pub fun reusedAfterConsuming() -> u64 {
                var t: Tracked = Tracked(id: 1)
                t.release()
                t = Tracked(id: 2)
                t.release()
                0
            }
            pub fun reassignedThenLost() -> u64 {
                var t: Tracked = Tracked(id: 1)
                t.release()
                t = Tracked(id: 2)
                0
            }
            pub fun bareStatement() -> u64 {
                Tracked(id: 1)
                0
            }
            pub fun boundToUnderscore() -> u64 {
                let _: Tracked = Tracked(id: 3)
                0
            }
            pub fun lentTemporary() -> u64 { peek(Tracked(id: 2)) }
            pub fun givenTemporary() -> u64 {
                take(Tracked(id: 4))
                0
            }
            """
        )
        #expect(messages("overwritten", in: found).contains { $0.contains("overwritten before it is consumed") })
        #expect(messages("reassignedThenLost", in: found).contains { $0.contains("never consumed") }, "\(found)")
        #expect(messages("bareStatement", in: found).contains { $0.contains("linear value is discarded") })
        #expect(messages("boundToUnderscore", in: found).contains { $0.contains("linear value is discarded") })
        #expect(messages("lentTemporary", in: found).contains { $0.contains("a linear value that nobody owns") })
        #expect(messages("reusedAfterConsuming", in: found).isEmpty, "\(found)")
        #expect(messages("givenTemporary", in: found).isEmpty, "\(found)")
    }

    @Test("A name cannot hide an unconsumed linear value, and may be reused once it is consumed")
    func hidingAndReusingNames() throws {
        let found = try diagnostics(
            """
            pub fun hides() -> u64 {
                let t: Tracked = Tracked(id: 1)
                if true {
                    let t: Tracked = Tracked(id: 2)
                    t.release()
                }
                0
            }
            pub fun reusesInTwoLoops() -> u64 {
                for i in 0..3 {
                    let c: Tracked = Tracked(id: i as u64)
                    c.release()
                }
                for i in 0..3 {
                    let c: Tracked = Tracked(id: i as u64)
                    c.release()
                }
                0
            }
            pub fun usesTheFirstAgain() -> u64 {
                let t: Tracked = Tracked(id: 1)
                t.release()
                if true {
                    let t: Tracked = Tracked(id: 2)
                    t.release()
                }
                t.release()
                0
            }
            """
        )
        #expect(messages("hides", in: found).contains { $0.contains("would hide a linear value") })
        #expect(messages("reusesInTwoLoops", in: found).isEmpty, "\(found)")
        #expect(messages("usesTheFirstAgain", in: found).contains { $0.contains("moved") }, "\(found)")
    }

    @Test("break and continue cannot leave a loop body with an unconsumed linear value")
    func loopExitsConsume() throws {
        let found = try diagnostics(
            """
            pub fun breaks(_ flag: bool) -> u64 {
                for i in 0..3 {
                    let c: Tracked = Tracked(id: i as u64)
                    if flag { break }
                    c.release()
                }
                0
            }
            pub fun continues(_ flag: bool) -> u64 {
                for i in 0..3 {
                    let c: Tracked = Tracked(id: i as u64)
                    if flag { continue }
                    c.release()
                }
                0
            }
            pub fun deferred(_ flag: bool) -> u64 {
                for i in 0..3 {
                    let c: Tracked = Tracked(id: i as u64)
                    defer { c.release() }
                    if flag { break }
                }
                0
            }
            pub fun consumedFirst(_ flag: bool) -> u64 {
                for i in 0..3 {
                    let c: Tracked = Tracked(id: i as u64)
                    c.release()
                    if flag { continue }
                }
                0
            }
            pub fun outerValue(_ flag: bool) -> u64 {
                let outer: Tracked = Tracked(id: 9)
                for i in 0..3 {
                    if flag { break }
                }
                outer.release()
                0
            }
            """
        )
        #expect(messages("breaks", in: found).contains { $0.contains("'c' is not consumed on 'break'") })
        #expect(messages("continues", in: found).contains { $0.contains("'c' is not consumed on 'continue'") })
        for name in ["deferred", "consumedFirst", "outerValue"] {
            #expect(messages(name, in: found).isEmpty, "\(name): \(found)")
        }
    }

    @Test("An actor's methods are desugared like any other method")
    func actorMethodsUseTheWholeLanguage() throws {
        let found = try diagnostics(
            """
            pub actor Store {
                var total: u64
                pub fun fill(mut self) -> u64 {
                    var s = Span<u8>(heap: 16)
                    s[0] = 7
                    var sum: u64 = 0
                    for b in s { sum = sum +% (b as u64) }
                    self.total = sum
                    self.total
                }
            }
            """
        )
        #expect(found.isEmpty, "\(found)")
    }

    /// Round 40: a closure may run never or several times, so it cannot be what consumes a value from outside.
    @Test("A closure cannot consume a linear value from outside it")
    func closuresDoNotConsumeOuterValues() throws {
        let found = try diagnostics(
            """
            pub fun make() -> Tracked { Tracked(id: 1) }
            pub fun callTwice(_ f: () -> void) {
                f()
                f()
            }
            pub fun apply(_ f: (u64) -> u64) -> u64 { f(1) }
            pub async fun work(move t: Tracked) -> u64 {
                t.release()
                1
            }
            pub fun releasedInBlock() {
                let t: Tracked = make()
                callTwice { t.release() }
            }
            pub fun movedInClosure() -> u64 {
                let t: Tracked = make()
                apply({ x in
                    take(move t)
                    x
                })
            }
            pub fun ownedByTheClosure() -> u64 {
                apply({ x in
                    let t: Tracked = make()
                    t.release()
                    x
                })
            }
            pub async fun handedToAChild() -> u64 {
                let t: Tracked = make()
                async let r: u64 = work(move t)
                await r
            }
            """
        )
        for name in ["releasedInBlock", "movedInClosure"] {
            #expect(messages(name, in: found).contains { $0.contains("cannot be consumed in a closure") }, "\(name)")
        }
        for name in ["ownedByTheClosure", "handedToAChild"] {
            #expect(messages(name, in: found).isEmpty, "\(name): \(found)")
        }
    }

    /// Round 40: a temporary used only to read a field or to call a borrowing method is never consumed.
    @Test("A linear temporary cannot be read from or borrowed by a method")
    func temporariesAreNotReadOrBorrowed() throws {
        let found = try diagnostics(
            """
            pub fun make() -> Tracked { Tracked(id: 1) }
            extend Tracked {
                pub fun peekSelf(self) -> u64 { self.id }
            }
            pub fun readsField() -> u64 { make().id }
            pub fun callsBorrowingMethod() -> u64 { make().peekSelf() }
            pub fun consumesDirectly() { make().release() }
            pub fun bindsFirst() -> u64 {
                let t: Tracked = make()
                let v: u64 = t.peekSelf() +% t.id
                t.release()
                v
            }
            """
        )
        #expect(
            messages("readsField", in: found)
                .contains { $0.contains("reading '.id' of a linear value that nobody owns") }
        )
        #expect(
            messages("callsBorrowingMethod", in: found)
                .contains {
                    $0.contains("calling 'peekSelf' on a linear value that nobody owns")
                }
        )
        #expect(
            messages("consumesDirectly", in: found).isEmpty && messages("bindsFirst", in: found).isEmpty,
            "\(found)"
        )
    }
}
