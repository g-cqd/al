import AlCheck
import AlParse
import Testing

extension LinearOwnershipSoundnessTests {
    @Test("A linear value cannot be discarded or lent whatever expression produced it")
    func everyShapeOfTemporary() throws {
        let found = try diagnostics(
            """
            pub fun movedIntoNothing() {
                let c: Tracked = Tracked(id: 1)
                let _: Tracked = consume c
            }
            pub fun conditionalDiscarded(_ flag: bool) {
                let _: Tracked = if flag { Tracked(id: 7) } else { Tracked(id: 8) }
            }
            pub fun conditionalLent(_ flag: bool) -> u64 {
                peek(if flag { Tracked(id: 3) } else { Tracked(id: 4) })
            }
            pub fun movedThenLent() -> u64 {
                let c: Tracked = Tracked(id: 2)
                peek(consume c)
            }
            pub fun spanOfLinear() {
                var s = Span<Tracked>(stack: 2)
            }
            pub fun conditionalOwned(_ flag: bool) -> u64 {
                let c: Tracked = if flag { Tracked(id: 1) } else { Tracked(id: 2) }
                let v: u64 = peek(c)
                take(consume c)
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
                pub consuming fun close() {
                    switch self {
                        case .none { }
                        case .some(t) { t.release() }
                    }
                }
                pub fun isSome() -> bool {
                    switch self {
                        case .none { false }
                        case .some(t) { t.id > 0 }
                    }
                }
                pub fun stealsFromBorrowed() {
                    switch self {
                        case .none { }
                        case .some(t) { t.release() }
                    }
                }
                pub consuming fun forgets() { }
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
                pub fun cloneSelf() -> Tracked { self }
                pub consuming fun passOn() -> Tracked { self }
                pub consuming fun releaseTwice() {
                    self.release()
                    self.release()
                }
            }
            pub fun returnsBorrowed(_ c: Tracked) -> Tracked { c }
            pub fun returnsMut(c: inout Tracked) -> Tracked { c }
            pub fun returnsEarly(_ c: Tracked) -> Tracked {
                return c
            }
            pub fun returnsOwned(c: consuming Tracked) -> Tracked { c }
            pub linear struct Pair {
                pub let first: Tracked
                pub let second: Tracked
                pub consuming fun dropOnlyFirst() { self.first.release() }
                pub consuming fun dropBoth() {
                    self.first.release()
                    self.second.release()
                }
                pub consuming fun dropOnSomePaths(_ flag: bool) {
                    self.first.release()
                    if flag { self.second.release() }
                }
                pub consuming fun swapped() -> Pair { Pair(first: self.second, second: self.first) }
                pub consuming fun kept() -> Pair { self }
                pub consuming fun partThenWhole() -> Pair {
                    self.first.release()
                    self
                }
                pub consuming fun forgets() { }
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
                pub fun read() -> u64 { self.id }
            }
            pub fun peekPair(_ p: Pair) -> u64 { p.first.id }
            pub fun stealsFromParameter(_ p: Pair) -> Tracked { p.first }
            pub linear struct Pair {
                pub let first: Tracked
                pub let second: Tracked
                pub fun peekFirst() -> u64 { self.first.read() }
                pub fun stealsFromBorrowed() -> Tracked { self.first }
                pub consuming fun readsAfterMove() -> u64 {
                    self.first.release()
                    let v: u64 = self.first.read()
                    self.second.release()
                    v
                }
                pub consuming fun lendsPartialSelf() -> u64 {
                    self.first.release()
                    let v: u64 = self.peekFirst() +% peekPair(self)
                    self.second.release()
                    v
                }
                pub consuming fun intoFirst() -> Tracked {
                    self.second.release()
                    self.first
                }
                pub consuming fun intoFirstEarly() -> Tracked {
                    self.second.release()
                    return self.first
                }
                pub consuming fun readsThenDrops() -> u64 {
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
                pub consuming fun burn() { }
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

    /// A computed property reads its value like a field does.
    @Test("A computed property of a linear value is a read")
    func computedPropertiesAndReceivers() throws {
        let found = try diagnostics(
            """
            pub linear struct Tagged {
                pub let id: u64
                var label: u64 { self.id +% 1 }
                pub consuming fun end() { }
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
                pub consuming fun readsAfterMove() -> u64 {
                    self.first.end()
                    let v: u64 = self.total
                    self.second.end()
                    v
                }
                pub consuming fun readsThenMoves() -> u64 {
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
        for name in ["propertyOfABoundValue", "Two.readsThenMoves"] {
            #expect(messages(name, in: found).isEmpty, "\(name): \(found)")
        }
    }
}
