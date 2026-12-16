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

    /// Second audit, round 40: what a function only borrows it cannot consume.
    @Test("Only the owner of a linear value consumes it")
    func borrowedValuesAreNotConsumed() throws {
        let found = try diagnostics(
            """
            extend Tracked {
                pub fun releaseBorrowed(self) { self.release() }
                pub fun forward(move self) { self.release() }
            }
            pub fun throughMut(mut c: Tracked) { c.release() }
            pub fun throughBorrow(_ c: Tracked) { c.release() }
            pub fun owned(move c: Tracked) { c.release() }
            pub fun caller() {
                var c: Tracked = Tracked(id: 8)
                throughMut(mut c)
                c.release()
            }
            """
        )
        for name in ["Tracked.releaseBorrowed", "throughMut", "throughBorrow"] {
            #expect(messages(name, in: found).contains { $0.contains("is only borrowed here") }, "\(name): \(found)")
        }
        for name in ["Tracked.forward", "owned", "caller"] {
            #expect(messages(name, in: found).isEmpty, "\(name): \(found)")
        }
    }

    @Test("A linear field is set once and consumed once, by a 'move self' method of its owner")
    func linearFieldsBelongToTheirOwner() throws {
        let found = try diagnostics(
            """
            pub linear struct Outer {
                pub var inner: Tracked
                pub fun drop(move self) { self.inner.release() }
                pub fun passOn(move self) { take(move self.inner) }
                pub fun dropTwice(move self) {
                    self.inner.release()
                    self.inner.release()
                }
            }
            pub fun overwrites() {
                var o: Outer = Outer(inner: Tracked(id: 1))
                o.inner = Tracked(id: 2)
                o.drop()
            }
            pub fun consumesFromOutside() {
                var o: Outer = Outer(inner: Tracked(id: 1))
                o.inner.release()
                o.drop()
            }
            pub fun wellBehaved() {
                var o: Outer = Outer(inner: Tracked(id: 1))
                o.drop()
            }
            """
        )
        #expect(
            messages("Outer.dropTwice", in: found)
                .contains { $0.contains("'self.inner' cannot be moved more than once") }
        )
        #expect(messages("overwrites", in: found).contains { $0.contains("'o.inner' cannot be assigned") })
        #expect(messages("consumesFromOutside", in: found).contains { $0.contains("'.inner' cannot be consumed here") })
        for name in ["Outer.drop", "Outer.passOn", "wellBehaved"] {
            #expect(messages(name, in: found).isEmpty, "\(name): \(found)")
        }
    }

    @Test("A linear value cannot be discarded or lent whatever expression produced it")
    func everyShapeOfTemporary() throws {
        let found = try diagnostics(
            """
            pub fun movedIntoNothing() {
                let c: Tracked = Tracked(id: 1)
                let _: Tracked = move c
            }
            pub fun conditionalDiscarded(_ flag: bool) {
                let _: Tracked = if flag { Tracked(id: 7) } else { Tracked(id: 8) }
            }
            pub fun conditionalLent(_ flag: bool) -> u64 {
                peek(if flag { Tracked(id: 3) } else { Tracked(id: 4) })
            }
            pub fun movedThenLent() -> u64 {
                let c: Tracked = Tracked(id: 2)
                peek(move c)
            }
            pub fun spanOfLinear() {
                var s = Span<Tracked>(stack: 2)
            }
            pub fun conditionalOwned(_ flag: bool) -> u64 {
                let c: Tracked = if flag { Tracked(id: 1) } else { Tracked(id: 2) }
                let v: u64 = peek(c)
                take(move c)
                take(if flag { Tracked(id: 5) } else { Tracked(id: 6) })
                v
            }
            """
        )
        #expect(messages("movedIntoNothing", in: found).contains { $0.contains("linear value is discarded") })
        #expect(messages("conditionalDiscarded", in: found).contains { $0.contains("linear value is discarded") })
        #expect(messages("conditionalLent", in: found).contains { $0.contains("a linear value that nobody owns") })
        #expect(messages("movedThenLent", in: found).contains { $0.contains("a linear value that nobody owns") })
        #expect(
            messages("spanOfLinear", in: found).contains { $0.contains("a span cannot hold the linear type 'Tracked'") }
        )
        #expect(messages("conditionalOwned", in: found).isEmpty, "\(found)")
    }

    /// Round 41: an enum declared linear has an enum type; its values were not tracked at all.
    @Test("A linear enum is linear, and a switch that takes it apart hands each payload to its arm")
    func linearEnums() throws {
        let found = try diagnostics(
            """
            pub linear enum Maybe {
                case none
                case some(Tracked)
                pub fun close(move self) {
                    switch self {
                        case .none { }
                        case .some(t) { t.release() }
                    }
                }
                pub fun isSome(self) -> bool {
                    switch self {
                        case .none { false }
                        case .some(t) { t.id > 0 }
                    }
                }
                pub fun stealsFromBorrowed(self) {
                    switch self {
                        case .none { }
                        case .some(t) { t.release() }
                    }
                }
                pub fun forgets(move self) { }
            }
            pub fun neverConsumed() {
                let m: Maybe = .some(Tracked(id: 1))
            }
            pub fun payloadLeft() {
                let m: Maybe = .some(Tracked(id: 1))
                switch m {
                    case .none { }
                    case .some(t) { let p: u64 = t.id }
                }
            }
            pub fun payloadTwice() {
                let m: Maybe = .some(Tracked(id: 1))
                switch m {
                    case .none { }
                    case .some(t) {
                        t.release()
                        t.release()
                    }
                }
            }
            pub fun defaultLoses() {
                let m: Maybe = .some(Tracked(id: 1))
                switch m {
                    case .none { }
                    default { }
                }
            }
            pub fun wellBehaved() -> bool {
                let m: Maybe = .some(Tracked(id: 1))
                let s: bool = m.isSome()
                m.close()
                s
            }
            pub fun takenApart() {
                let m: Maybe = .some(Tracked(id: 1))
                switch m {
                    case .none { }
                    case .some(t) { t.release() }
                }
            }
            pub fun makeSome() -> Maybe { .some(Tracked(id: 1)) }
            pub fun borrowsTemporary() -> bool { makeSome().isSome() }
            pub fun closesTemporary() { makeSome().close() }
            """
        )
        // Round 42: a method of an enum called on a temporary resolved to nothing, so nothing was checked.
        #expect(
            messages("borrowsTemporary", in: found)
                .contains { $0.contains("calling 'isSome' on a linear value that nobody owns") }
        )
        #expect(messages("closesTemporary", in: found).isEmpty, "\(found)")
        #expect(messages("neverConsumed", in: found).contains { $0.contains("'m' is never consumed") })
        #expect(messages("payloadLeft", in: found).contains { $0.contains("'t' bound by this case is never consumed") })
        #expect(messages("payloadTwice", in: found).contains { $0.contains("moved more than once") })
        #expect(
            messages("defaultLoses", in: found).contains { $0.contains("a default case would lose the linear value") }
        )
        #expect(messages("Maybe.stealsFromBorrowed", in: found).contains { $0.contains("'t' is only borrowed here") })
        #expect(messages("Maybe.forgets", in: found).contains { $0.contains("'self' is never consumed") })
        for name in ["Maybe.close", "Maybe.isSome", "wellBehaved", "takenApart"] {
            #expect(messages(name, in: found).isEmpty, "\(name): \(found)")
        }
    }

    /// Second audit, round 41: a function returns only what it owns, and a 'move self' method ends everything
    /// its value holds.
    @Test("A borrowed linear value is not returned, and a 'move self' method consumes every linear field")
    func returnsAndDestructors() throws {
        let found = try diagnostics(
            """
            extend Tracked {
                pub fun cloneSelf(self) -> Tracked { self }
                pub fun passOn(move self) -> Tracked { self }
                pub fun releaseTwice(move self) {
                    self.release()
                    self.release()
                }
            }
            pub fun returnsBorrowed(_ c: Tracked) -> Tracked { c }
            pub fun returnsMut(mut c: Tracked) -> Tracked { c }
            pub fun returnsEarly(_ c: Tracked) -> Tracked {
                return c
            }
            pub fun returnsOwned(move c: Tracked) -> Tracked { c }
            pub linear struct Pair {
                pub let first: Tracked
                pub let second: Tracked
                pub fun dropOnlyFirst(move self) { self.first.release() }
                pub fun dropBoth(move self) {
                    self.first.release()
                    self.second.release()
                }
                pub fun dropOnSomePaths(move self, _ flag: bool) {
                    self.first.release()
                    if flag { self.second.release() }
                }
                pub fun swapped(move self) -> Pair { Pair(first: self.second, second: self.first) }
                pub fun kept(move self) -> Pair { self }
                pub fun partThenWhole(move self) -> Pair {
                    self.first.release()
                    self
                }
                pub fun forgets(move self) { }
            }
            """
        )
        for name in ["Tracked.cloneSelf", "returnsBorrowed", "returnsMut", "returnsEarly"] {
            #expect(messages(name, in: found).contains { $0.contains("cannot be returned") }, "\(name): \(found)")
        }
        #expect(
            messages("Tracked.releaseTwice", in: found)
                .contains { $0.contains("'self' cannot be moved more than once") }
        )
        #expect(messages("Pair.dropOnlyFirst", in: found).contains { $0.contains("'self.second' is never consumed") })
        #expect(messages("Pair.dropOnSomePaths", in: found).contains { $0.contains("'self.second' consumed on some") })
        #expect(messages("Pair.partThenWhole", in: found).contains { $0.contains("cannot be consumed as a whole") })
        #expect(messages("Pair.forgets", in: found).count == 2, "\(found)")
        for name in ["Tracked.passOn", "returnsOwned", "Pair.dropBoth", "Pair.swapped", "Pair.kept"] {
            #expect(messages(name, in: found).isEmpty, "\(name): \(found)")
        }
    }

    /// Round 42: a linear field is not given away by code that does not own its holder, and a field that
    /// moved out is gone, as is the wholeness of 'self'.
    @Test("A linear field is returned only by a 'move self' method, and not used once it moved out")
    func fieldsMoveOutOnce() throws {
        let found = try diagnostics(
            """
            extend Tracked {
                pub fun read(self) -> u64 { self.id }
            }
            pub fun peekPair(_ p: Pair) -> u64 { p.first.id }
            pub fun stealsFromParameter(_ p: Pair) -> Tracked { p.first }
            pub linear struct Pair {
                pub let first: Tracked
                pub let second: Tracked
                pub fun peekFirst(self) -> u64 { self.first.read() }
                pub fun stealsFromBorrowed(self) -> Tracked { self.first }
                pub fun readsAfterMove(move self) -> u64 {
                    self.first.release()
                    let v: u64 = self.first.read()
                    self.second.release()
                    v
                }
                pub fun lendsPartialSelf(move self) -> u64 {
                    self.first.release()
                    let v: u64 = self.peekFirst() +% peekPair(self)
                    self.second.release()
                    v
                }
                pub fun intoFirst(move self) -> Tracked {
                    self.second.release()
                    self.first
                }
                pub fun intoFirstEarly(move self) -> Tracked {
                    self.second.release()
                    return self.first
                }
                pub fun readsThenDrops(move self) -> u64 {
                    let v: u64 = self.first.read() +% self.peekFirst()
                    self.first.release()
                    self.second.release()
                    v
                }
            }
            """
        )
        for name in ["stealsFromParameter", "Pair.stealsFromBorrowed"] {
            #expect(messages(name, in: found).contains { $0.contains("'.first' cannot be consumed here") }, "\(name)")
        }
        #expect(messages("Pair.readsAfterMove", in: found).contains { $0.contains("after it was moved out of 'self'") })
        let lent = messages("Pair.lendsPartialSelf", in: found)
        #expect(lent.contains { $0.contains("cannot be used to call 'peekFirst'") }, "\(lent)")
        #expect(lent.contains { $0.contains("cannot be passed to 'peekPair'") }, "\(lent)")
        for name in ["Pair.intoFirst", "Pair.intoFirstEarly", "Pair.readsThenDrops", "Pair.peekFirst"] {
            #expect(messages(name, in: found).isEmpty, "\(name): \(found)")
        }
    }

    /// Round 42: a test body was never checked for what it leaves behind.
    @Test("A test consumes the linear values it creates")
    func testsOwnWhatTheyCreate() throws {
        let found = try diagnostics(
            """
            pub linear struct Token {
                pub let id: u64
                pub fun burn(move self) { }
            }
            test "leaves one behind" {
                let c: Token = Token(id: 1)
                c.id == 1
            }
            test "consumes it" {
                let c: Token = Token(id: 1)
                let v: u64 = c.id
                c.burn()
                v == 1
            }
            test "a type with 'release' is released when its scope ends" {
                let c: Tracked = Tracked(id: 1)
                c.id == 1
            }
            """
        )
        let leaks = found.filter { $0.message.contains("is never consumed before the test ends") }
        #expect(leaks.count == 1 && leaks.first?.functionName?.contains("leaves one behind") == true, "\(found)")
    }

    /// A computed property reads its value like a field does, and `self` exists only where there is a receiver.
    @Test("A computed property is a read; 'self' needs a receiver")
    func computedPropertiesAndReceivers() throws {
        let found = try diagnostics(
            """
            pub linear struct Tagged {
                pub let id: u64
                var label: u64 { self.id +% 1 }
                pub fun end(move self) { }
                pub fun noReceiver() -> u64 { self.id }
            }
            pub fun makeTagged() -> Tagged { Tagged(id: 1) }
            pub fun propertyOfATemporary() -> u64 { makeTagged().label }
            pub fun propertyOfABoundValue() -> u64 {
                let t: Tagged = makeTagged()
                let v: u64 = t.label
                t.end()
                v
            }
            pub linear struct Two {
                pub let first: Tagged
                pub let second: Tagged
                var total: u64 { self.first.id +% self.second.id }
                pub fun readsAfterMove(move self) -> u64 {
                    self.first.end()
                    let v: u64 = self.total
                    self.second.end()
                    v
                }
                pub fun readsThenMoves(move self) -> u64 {
                    let v: u64 = self.total
                    self.first.end()
                    self.second.end()
                    v
                }
            }
            """
        )
        #expect(
            messages("propertyOfATemporary", in: found)
                .contains { $0.contains("reading '.label' of a linear value that nobody owns") }
        )
        #expect(messages("Two.readsAfterMove", in: found).contains { $0.contains("cannot be used to read '.total'") })
        #expect(messages("Tagged.noReceiver", in: found).contains { $0.contains("'self' is not available") })
        for name in ["propertyOfABoundValue", "Two.readsThenMoves"] {
            #expect(messages(name, in: found).isEmpty, "\(name): \(found)")
        }
    }
}
