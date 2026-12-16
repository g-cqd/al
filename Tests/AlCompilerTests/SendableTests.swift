import AlCheck
import AlParse
import Testing

/// `Sendable` is derived from what a type is made of, and checked where a value would be used by several
/// tasks at once.
@Suite("Sendable")
struct SendableTests {
    private static let prelude = """
        mod probe.sendable
        pub struct TaskGroup<T> { pub let dummy: u64 }
        pub struct RawAddress { pub let bits: u64 }
        pub linear struct Buffer {
            pub let id: u64
            pub consuming fun free() { }
            pub fun poke() -> u64 { self.id }
        }
        pub struct Cell {
            pub let address: RawAddress
            pub fun add(self, _ v: u64) { }
        }
        pub struct Wrapper { pub let cell: Cell }
        pub struct Guarded: unsafe Sendable {
            pub let address: RawAddress
            pub fun add(self, _ v: u64) { }
        }
        pub struct Point: Sendable {
            pub let x: u64
            pub let y: u64
        }
        pub async fun peek(_ b: Buffer) -> u64 { b.id }
        pub async fun work(b: consuming Buffer) -> u64 {
            b.free()
            1
        }

        """

    private func messages(_ body: String) throws -> [String: [String]] {
        let diagnostics = Checker.check(try Parser.parse(Self.prelude + body)).diagnostics
        return Dictionary(grouping: diagnostics, by: { $0.functionName ?? "" }).mapValues { $0.map(\.message) }
    }

    @Test("The tasks of a group cannot share a value whose type is not Sendable")
    func groupTasksShareOnlySendableValues() throws {
        let found = try messages(
            """
            pub fun sharesLinear() {
                let b: Buffer = Buffer(id: 1)
                TaskGroup<u64>.run(workers: 4) { wid in
                    let x: u64 = b.poke()
                }
                b.free()
            }
            pub fun sharesAddress() {
                let c: Cell = Cell(address: RawAddress(bits: 1))
                TaskGroup<u64>.run(workers: 4) { wid in
                    c.add(1)
                }
            }
            pub fun sharesThroughAField() {
                let w: Wrapper = Wrapper(cell: Cell(address: RawAddress(bits: 1)))
                TaskGroup<u64>.run(workers: 4) { wid in
                    w.cell.add(1)
                }
            }
            pub fun sharesAssertedAndPlain() {
                let g: Guarded = Guarded(address: RawAddress(bits: 1))
                let p: Point = Point(x: 1, y: 2)
                TaskGroup<u64>.run(workers: 4) { wid in
                    g.add(p.x)
                }
            }
            """
        )
        #expect(found["sharesLinear"]?.contains { $0.contains("'Buffer' is linear") } == true, "\(found)")
        #expect(found["sharesAddress"]?.contains { $0.contains("a 'RawAddress' reaches memory") } == true, "\(found)")
        #expect(found["sharesThroughAField"]?.contains { $0.contains("field 'Wrapper.cell' is not") } == true)
        #expect(found["sharesAssertedAndPlain"] == nil, "\(found)")
    }

    @Test("A promise of Sendable is checked against what the type holds")
    func declaredSendableIsChecked() throws {
        let found = try messages(
            """
            pub struct Broken: Sendable {
                pub let cell: Cell
            }
            pub struct Kept: Sendable {
                pub let point: Point
                pub let guarded: Guarded
            }
            """
        )
        #expect(found["Broken"]?.contains { $0.contains("is declared 'Sendable' but is not") } == true, "\(found)")
        #expect(found["Kept"] == nil, "\(found)")
    }

    @Test("A value that is not Sendable may be given to one child task, or lent to it until it is awaited")
    func oneChildMayTakeOrBorrow() throws {
        let found = try messages(
            """
            pub async fun given() -> u64 {
                let b: Buffer = Buffer(id: 1)
                async let r: u64 = work(move b)
                await r
            }
            pub async fun lentThenAwaited() -> u64 {
                let b: Buffer = Buffer(id: 1)
                async let r: u64 = peek(b)
                let v: u64 = await r
                b.free()
                v
            }
            pub async fun usedWhileLent() -> u64 {
                let b: Buffer = Buffer(id: 1)
                async let r: u64 = peek(b)
                let early: u64 = b.poke()
                let v: u64 = await r
                b.free()
                v +% early
            }
            pub async fun lentToTwo() -> u64 {
                let b: Buffer = Buffer(id: 1)
                async let r: u64 = peek(b)
                async let s: u64 = peek(b)
                let v: u64 = await r +% await s
                b.free()
                v
            }
            pub async fun awaitedOnOnePathOnly(_ flag: bool) -> u64 {
                let b: Buffer = Buffer(id: 1)
                async let r: u64 = peek(b)
                var v: u64 = 0
                if flag { v = await r }
                let w: u64 = b.poke()
                b.free()
                v +% w
            }
            """
        )
        #expect(found["given"] == nil && found["lentThenAwaited"] == nil, "\(found)")
        for name in ["usedWhileLent", "lentToTwo", "awaitedOnOnePathOnly"] {
            #expect(found[name]?.contains { $0.contains("is lent to the child task 'r'") } == true, "\(name): \(found)")
        }
    }

    /// Round 44: a promise on an enum or a generic type was not checked, and an assertion made no sense on a
    /// value with one owner or one that borrows a stack frame.
    @Test("The promise is checked on enums and generic types; the assertion is refused where it cannot hold")
    func promisesAndAssertionsOnEveryKindOfType() throws {
        let found = try messages(
            """
            pub enum BadEnum: Sendable {
                case empty
                case pointer(RawAddress)
            }
            pub enum GoodEnum: Sendable {
                case a
                case b(u64)
            }
            pub struct BadGeneric<T>: Sendable {
                pub let address: RawAddress
                pub let value: T
            }
            pub struct GoodGeneric<T: Sendable>: Sendable {
                pub let value: T
            }
            pub local struct StackBorrow: unsafe Sendable { pub let s: Span<u8> }
            pub linear struct Owned: unsafe Sendable {
                pub let id: u64
                pub fun end(move self) { }
            }
            pub fun instantiates() -> u64 {
                let fine: GoodGeneric<u64> = GoodGeneric<u64>(value: 1)
                let broken: GoodGeneric<Cell> = GoodGeneric<Cell>(value: Cell(address: RawAddress(bits: 1)))
                fine.value
            }
            """
        )
        #expect(found["BadEnum"]?.contains { $0.contains("is declared 'Sendable' but is not") } == true, "\(found)")
        #expect(found["BadGeneric"]?.contains { $0.contains("field 'address' is not") } == true, "\(found)")
        #expect(found["StackBorrow"]?.contains { $0.contains("cannot be 'unsafe Sendable'") } == true, "\(found)")
        #expect(found["Owned"]?.contains { $0.contains("cannot be 'unsafe Sendable'") } == true, "\(found)")
        #expect(
            found["GoodGeneric__Cell"]?.contains { $0.contains("a type for 'T' that is not Sendable") } == true,
            "\(found)"
        )
        let promiseErrors = found.filter { $0.value.contains { $0.contains("is declared 'Sendable'") } }.keys
        #expect(!promiseErrors.contains("GoodEnum") && !promiseErrors.contains("GoodGeneric__u64"), "\(found)")
        #expect(!promiseErrors.contains("GoodGeneric"), "\(found)")
    }

    /// Round 44: a closure carries what it captured wherever the function value goes.
    @Test("A function value that reaches other tasks may only have captured what tasks can share")
    func functionValuesCarryTheirCaptures() throws {
        let found = try messages(
            """
            pub fun runs(_ f: sendable () -> void) {
                TaskGroup<u64>.run(workers: 4) { wid in f() }
            }
            pub fun forwards(_ g: sendable () -> void) { runs(g) }
            pub fun apply(_ f: () -> void) { f() }
            pub fun localClosureInGroup(_ c: Cell) {
                let f: () -> void = { c.add(1) }
                TaskGroup<u64>.run(workers: 4) { wid in f() }
            }
            pub fun throughAHelper(_ c: Cell) {
                runs({ c.add(1) })
            }
            pub fun throughTwoHelpers(_ c: Cell) {
                let f: () -> void = { c.add(1) }
                forwards(f)
            }
            pub fun mutableThroughAHelper() -> u64 {
                var total: u64 = 0
                runs({ total = total +% 1 })
                total
            }
            pub fun sequentialIsFine(_ c: Cell) -> u64 {
                var total: u64 = 0
                apply({ total = total +% 1 })
                apply({ c.add(1) })
                total
            }
            pub fun shareableIsFine(_ g: Guarded) {
                let p: Point = Point(x: 1, y: 2)
                runs({ g.add(p.x) })
            }
            """
        )
        #expect(
            found["localClosureInGroup"]?.contains { $0.contains("'f' is used by concurrent tasks and captured 'c'") }
                == true
        )
        #expect(
            found["throughAHelper"]?
                .contains { $0.contains("argument 1 of 'runs' runs on other tasks and captured 'c'") } == true
        )
        #expect(
            found["throughTwoHelpers"]?.contains { $0.contains("argument 1 of 'forwards' runs on other tasks") } == true
        )
        #expect(
            found["mutableThroughAHelper"]?.contains { $0.contains("captured mutable 'total'") } == true,
            "\(found)"
        )
        #expect(found["sequentialIsFine"] == nil && found["shareableIsFine"] == nil, "\(found)")
        #expect(found["runs"] == nil && found["forwards"] == nil, "\(found)")
    }

    /// Round 44: a value that can be copied may have been copied, or captured, before the child started.
    @Test("Only a linear value can be lent to a child task, and a closure that captured it is lent with it")
    func onlyLinearValuesAreLent() throws {
        let found = try messages(
            """
            pub async fun worker(_ c: Cell) -> u64 { 0 }
            pub async fun copiedBeforeLending(_ c: Cell) -> u64 {
                let copy: Cell = c
                async let w: u64 = worker(c)
                copy.add(1)
                await w
            }
            pub async fun capturedBeforeLending() -> u64 {
                let b: Buffer = Buffer(id: 1)
                let f: () -> u64 = { b.poke() }
                async let r: u64 = peek(b)
                let early: u64 = f()
                let v: u64 = await r
                b.free()
                v +% early
            }
            pub async fun capturedThenAwaited() -> u64 {
                let b: Buffer = Buffer(id: 1)
                let f: () -> u64 = { b.poke() }
                async let r: u64 = peek(b)
                let v: u64 = await r
                let late: u64 = f()
                b.free()
                v +% late
            }
            """
        )
        #expect(found["copiedBeforeLending"]?.contains { $0.contains("its type is not Sendable") } == true, "\(found)")
        #expect(
            found["capturedBeforeLending"]?
                .contains { $0.contains("'f' captured 'b', which is lent to the child task 'r'") } == true
        )
        #expect(found["capturedThenAwaited"] == nil, "\(found)")
    }

    /// Round 45: a closure is judged by the bindings it captured, not by whatever has that name later.
    @Test("What a closure captured is decided when it is made")
    func capturesAreDecidedAtCreation() throws {
        let found = try messages(
            """
            pub fun runs(_ f: sendable () -> void) {
                TaskGroup<u64>.run(workers: 4) { wid in f() }
            }
            pub fun shadowedByASendableValue(_ c: Cell) {
                let f: () -> void = { c.add(1) }
                if true {
                    let c: u64 = 0
                    TaskGroup<u64>.run(workers: 4) { wid in f() }
                }
            }
            pub fun shadowedByAnImmutableValue() -> u64 {
                var total: u64 = 0
                let f: () -> void = { total = total +% 1 }
                if true {
                    let total: u64 = 0
                    runs(f)
                }
                total
            }
            pub fun throughAClosureOfTheTask(_ c: Cell) {
                let f: () -> void = { c.add(1) }
                TaskGroup<u64>.run(workers: 4) { wid in
                    let g: () -> void = { f() }
                    g()
                }
            }
            pub fun aTaskOwnsItsLocals() {
                TaskGroup<u64>.run(workers: 4) { wid in
                    var count: u64 = 0
                    let g: () -> void = { count = count +% 1 }
                    g()
                }
            }
            """
        )
        #expect(
            found["shadowedByASendableValue"]?
                .contains { $0.contains("'f' is used by concurrent tasks and captured 'c'") } == true
        )
        #expect(
            found["shadowedByAnImmutableValue"]?.contains { $0.contains("captured mutable 'total'") } == true,
            "\(found)"
        )
        #expect(found["throughAClosureOfTheTask"]?.contains { $0.contains("captured 'c'") } == true, "\(found)")
        #expect(found["aTaskOwnsItsLocals"] == nil, "\(found)")
    }

    /// Round 46: a function value chosen among several may be any of them.
    @Test("A function value chosen by a conditional carries what every candidate captured")
    func chosenFunctionValues() throws {
        let found = try messages(
            """
            pub fun runs(_ f: sendable () -> void) {
                TaskGroup<u64>.run(workers: 4) { wid in f() }
            }
            pub fun nothing() { }
            pub fun chosenThenBound(_ c: Cell, _ flag: bool) {
                let a: () -> void = { c.add(1) }
                let b: () -> void = { nothing() }
                let f: () -> void = flag ? a : b
                TaskGroup<u64>.run(workers: 4) { wid in f() }
            }
            pub fun chosenByIf(_ c: Cell, _ flag: bool) {
                let a: () -> void = { c.add(1) }
                let f: () -> void = if flag { a } else { { nothing() } }
                runs(f)
            }
            pub fun chosenAsArgument(_ c: Cell, _ flag: bool) {
                let a: () -> void = { c.add(1) }
                let b: () -> void = { nothing() }
                runs(flag ? a : b)
            }
            pub fun harmlessChoice(_ flag: bool) {
                let a: () -> void = { nothing() }
                let b: () -> void = { nothing() }
                let f: () -> void = flag ? a : b
                runs(f)
            }
            """
        )
        for name in ["chosenThenBound", "chosenByIf", "chosenAsArgument"] {
            #expect(
                found[name]?.contains { $0.contains("captured 'c', whose type is not Sendable") } == true,
                "\(name): \(found)"
            )
        }
        #expect(found["harmlessChoice"] == nil, "\(found)")
    }

    @Test("What crosses into another isolation, or comes back from it, is Sendable or linear")
    func valuesCrossingIsolation() throws {
        let found = try messages(
            """
            pub global actor Db { }
            isolated(Db) pub fun store(_ c: Cell) -> u64 { 1 }
            isolated(Db) pub fun storePoint(_ p: Point) -> u64 { p.x }
            isolated(Db) pub fun fetch() -> Cell { Cell(address: RawAddress(bits: 1)) }
            isolated(Db) pub fun take(move b: Buffer) -> u64 {
                b.free()
                1
            }
            isolated(Db) pub fun sameIsolation(_ c: Cell) -> u64 { store(c) }
            pub actor Keeper {
                var kept: u64
                pub fun keep(mut self, _ c: Cell) -> u64 {
                    self.kept = c.address.bits
                    self.kept
                }
                pub fun onItself(mut self, _ c: Cell) -> u64 { self.keep(c) }
                pub async fun toAnotherInstance(self, mut other: Keeper, _ c: Cell) -> u64 { await other.keep(c) }
            }
            pub async fun argumentCrosses(_ c: Cell) -> u64 { await store(c) }
            pub async fun resultCrosses() -> u64 {
                let c: Cell = await fetch()
                c.address.bits
            }
            pub async fun plainValueCrosses(_ p: Point) -> u64 { await storePoint(p) }
            pub async fun linearValueMoves() -> u64 {
                let b: Buffer = Buffer(id: 1)
                await take(move b)
            }
            """
        )
        #expect(found["argumentCrosses"]?.contains { $0.contains("crosses into 'isolated(Db)'") } == true, "\(found)")
        #expect(found["resultCrosses"]?.contains { $0.contains("leaves 'isolated(Db)'") } == true, "\(found)")
        #expect(found["Keeper.toAnotherInstance"]?.contains { $0.contains("crosses into 'isolated(Keeper)'") } == true)
        for name in ["sameIsolation", "Keeper.onItself", "plainValueCrosses", "linearValueMoves"] {
            #expect(found[name] == nil, "\(name): \(found)")
        }
    }

    /// Second opinion on isolation crossing: a wrapper with one owner is only as good as what it holds.
    @Test("A value crosses only as far as what it holds allows")
    func wrappersDoNotLaunderWhatTheyHold() throws {
        let found = try messages(
            """
            pub local struct Bag { pub let c: Cell }
            pub linear struct Sealed {
                pub let c: Cell
                pub fun free(move self) { }
            }
            pub global actor Db { }
            isolated(Db) pub fun storeBag(_ b: Bag) -> u64 { 1 }
            isolated(Db) pub fun storeCells(_ s: Span<Cell>) -> u64 { 1 }
            isolated(Db) pub fun storeBytes(_ s: Span<u8>) -> u64 { 1 }
            isolated(Db) pub fun storeSealed(move l: Sealed) -> u64 {
                l.free()
                1
            }
            isolated(Db) pub fun storeBuffer(move b: Buffer) -> u64 {
                b.free()
                1
            }
            isolated(Db) pub fun callIt(_ f: () -> u64) -> u64 { f() }
            pub actor Keeper {
                pub var raw: u64
                var cell: Cell { Cell(address: RawAddress(bits: self.raw)) }
                var doubled: u64 { self.raw *% 2 }
                pub fun onItself(self) -> u64 { self.cell.address.bits +% self.doubled }
                pub fun onAnother(self, other: Keeper) -> u64 { other.doubled }
            }
            pub actor Holder {
                pub var cell: Cell
            }
            pub async fun propertyResult(_ k: Keeper) -> u64 {
                let c: Cell = await k.cell
                c.address.bits
            }
            pub async fun plainProperty(_ k: Keeper) -> u64 { await k.doubled }
            pub async fun localWrapper(_ c: Cell) -> u64 { await storeBag(Bag(c: c)) }
            pub async fun spanOfCells(_ s: Span<Cell>) -> u64 { await storeCells(s) }
            pub async fun spanOfBytes(_ s: Span<u8>) -> u64 { await storeBytes(s) }
            pub async fun linearWrapper(_ c: Cell) -> u64 {
                let l: Sealed = Sealed(c: c)
                await storeSealed(move l)
            }
            pub async fun linearAlone() -> u64 {
                let b: Buffer = Buffer(id: 1)
                await storeBuffer(move b)
            }
            pub async fun closureArgument(_ c: Cell) -> u64 { await callIt({ c.address.bits }) }
            pub fun buildsAnActor(_ c: Cell) -> u64 {
                let h: Holder = Holder(cell: c)
                1
            }
            pub async fun movedIntoAChild(_ c: Cell) -> u64 {
                let l: Sealed = Sealed(c: c)
                async let r: u64 = storeSealed(move l)
                await r
            }
            """
        )
        #expect(
            found["propertyResult"]?.contains { $0.contains("the result of 'Keeper.cell' leaves 'isolated(Keeper)'") }
                == true
        )
        #expect(
            found["Keeper.onAnother"]?
                .contains { $0.contains("on another instance of actor 'Keeper' requires 'await'") } == true
        )
        for name in ["localWrapper", "spanOfCells", "linearWrapper", "closureArgument"] {
            #expect(found[name]?.contains { $0.contains("crosses into 'isolated(Db)'") } == true, "\(name): \(found)")
        }
        #expect(found["buildsAnActor"]?.contains { $0.contains("becomes state of the new actor") } == true, "\(found)")
        #expect(found["movedIntoAChild"]?.contains { $0.contains("its type is not Sendable") } == true, "\(found)")
        for name in ["plainProperty", "spanOfBytes", "linearAlone", "Keeper.onItself"] {
            #expect(found[name] == nil, "\(name): \(found)")
        }
    }

    /// A function type says nothing about what the closure behind it captured: the parameter does.
    @Test("Only a 'sendable' function parameter may reach other tasks")
    func sendableParameters() throws {
        let found = try messages(
            """
            pub fun nothing() { }
            pub fun runsPlain(_ f: () -> void) {
                TaskGroup<u64>.run(workers: 4) { wid in f() }
            }
            pub fun runsSendable(_ f: sendable () -> void) {
                TaskGroup<u64>.run(workers: 4) { wid in f() }
            }
            pub fun forwardsPlain(_ g: () -> void) { runsSendable(g) }
            pub fun forwardsSendable(_ g: sendable () -> void) { runsSendable(g) }
            pub fun apply(_ f: () -> void) { f() }
            pub fun handsOn(_ f: () -> void) {
                apply(f)
                f()
            }
            pub async fun childUsesPlain(_ f: () -> u64) -> u64 {
                async let r: u64 = f()
                await r
            }
            pub fun givesACell(_ c: Cell) { runsSendable({ c.add(1) }) }
            pub fun givesNothingShared() { runsSendable({ nothing() }) }
            """
        )
        let unknown = "is not declared 'sendable', so what it captured is unknown"
        #expect(found["runsPlain"]?.contains { $0.contains("the parameter 'f' \(unknown)") } == true, "\(found)")
        #expect(found["forwardsPlain"]?.contains { $0.contains("the parameter 'g' \(unknown)") } == true, "\(found)")
        #expect(found["childUsesPlain"]?.contains { $0.contains("the parameter 'f' \(unknown)") } == true, "\(found)")
        #expect(found["givesACell"]?.contains { $0.contains("captured 'c', whose type is not Sendable") } == true)
        for name in ["runsSendable", "forwardsSendable", "apply", "handsOn", "givesNothingShared"] {
            #expect(found[name] == nil, "\(name): \(found)")
        }
    }

    @Test("'sendable' applies to a function-typed parameter only")
    func sendableNeedsAFunctionType() {
        #expect(throws: ParseError.self) {
            try Parser.parse("mod probe.bad\npub fun f(_ x: sendable u64) -> u64 { x }\n")
        }
    }

    /// A public type is Sendable only if it says so, so that adding a field never silently changes what its
    /// users may do with it.
    @Test("A public type is Sendable only when it states it; a private one is judged by what it holds")
    func publicTypesStateSendable() throws {
        let found = try messages(
            """
            pub struct Silent {
                pub let x: u64
            }
            pub struct Stated: Sendable {
                pub let x: u64
            }
            struct Internal {
                let x: u64
            }
            pub enum SilentChoice {
                case none
                case some(u64)
            }
            pub enum Plain {
                case a
                case b
            }
            pub struct HoldsSilent: Sendable {
                pub let inner: Silent
            }
            pub fun shares(_ b: Stated, _ c: Internal, _ e: Plain) {
                TaskGroup<u64>.run(workers: 2) { wid in
                    let x: u64 = b.x +% c.x
                    let p: Plain = e
                }
            }
            pub fun sharesSilent(_ a: Silent) {
                TaskGroup<u64>.run(workers: 2) { wid in
                    let x: u64 = a.x
                }
            }
            pub fun sharesSilentChoice(_ d: SilentChoice) {
                TaskGroup<u64>.run(workers: 2) { wid in
                    let y: SilentChoice = d
                }
            }
            """
        )
        let unstated = "is public and does not state 'Sendable'"
        #expect(found["sharesSilent"]?.contains { $0.contains("'Silent' \(unstated)") } == true, "\(found)")
        #expect(found["sharesSilentChoice"]?.contains { $0.contains("'SilentChoice' \(unstated)") } == true, "\(found)")
        #expect(found["HoldsSilent"]?.contains { $0.contains("'Silent' \(unstated)") } == true, "\(found)")
        #expect(found["shares"] == nil, "\(found)")
    }

    @Test("A generic parameter that has to be shareable says so with 'T: Sendable'")
    func sendableBounds() throws {
        let found = try messages(
            """
            pub fun share<T: Sendable>(_ value: T) -> u64 { 1 }
            pub fun keep<T>(_ value: T) -> u64 { 1 }
            pub struct Shared<T: Sendable>: Sendable { pub let value: T }
            pub struct Unbounded<T>: Sendable { pub let value: T }
            pub struct Toolbox {
                pub let n: u64
                pub fun put<T: Sendable>(self, _ value: T) -> u64 { self.n }
            }
            pub fun withAPoint(_ p: Point) -> u64 { share(p) +% share(7 as u64) +% keep(p) }
            pub fun withACell(_ c: Cell) -> u64 { share(c) }
            pub fun unboundedTakesAnything(_ c: Cell) -> u64 { keep(c) }
            pub fun boxesAPoint(_ p: Point) -> u64 {
                let s: Shared<Point> = Shared<Point>(value: p)
                s.value.x
            }
            pub fun boxesACell(_ c: Cell) -> u64 {
                let s: Shared<Cell> = Shared<Cell>(value: c)
                1
            }
            pub fun methodBound(_ t: Toolbox, _ c: Cell, _ p: Point) -> u64 { t.put<Point>(p) +% t.put<Cell>(c) }
            """
        )
        #expect(
            found["share"]?.contains { $0.contains("'Cell' is not Sendable, which 'share' requires of 'T'") } == true
        )
        #expect(
            found["Toolbox.put"]?.contains { $0.contains("which 'Toolbox.put' requires of 'T'") } == true,
            "\(found)"
        )
        #expect(
            found["Shared__Cell"]?.contains { $0.contains("a type for 'T' that is not Sendable") } == true,
            "\(found)"
        )
        #expect(found["Unbounded"]?.contains { $0.contains("declare 'T: Sendable'") } == true, "\(found)")
        for name in ["withAPoint", "unboundedTakesAnything", "boxesAPoint", "keep", "Toolbox"] {
            #expect(found[name] == nil, "\(name): \(found)")
        }
        // 'Shared' itself is fine; what is reported under its name is the instantiation with a Cell.
        #expect(found["Shared"]?.allSatisfy { $0.contains("requires of 'T'") } ?? true, "\(found)")
    }

    @Test("A bound on a generic type, enum or method is enforced where it is instantiated")
    func boundsOnGenericTypes() throws {
        let found = try messages(
            """
            pub struct Silent { pub let a: u64 }
            pub struct Holder<T: Sendable> { pub let v: T }
            pub struct Free<T> { pub let v: T }
            pub enum Wrapped<T: Sendable>: Sendable {
                case some(T)
                case none
            }
            pub enum Loose<T>: Sendable {
                case some(T)
                case none
            }
            pub struct Container<T> {
                pub let v: T
                pub fun get<U: Sendable>(self, _ u: U) -> u64 { 1 }
            }
            pub fun inHolder(_ c: Cell) -> u64 {
                let h: Holder<Cell> = Holder<Cell>(v: c)
                1
            }
            pub fun silentInHolder(_ s: Silent) -> u64 {
                let h: Holder<Silent> = Holder<Silent>(v: s)
                1
            }
            pub fun pointInHolder(_ p: Point) -> u64 {
                let h: Holder<Point> = Holder<Point>(v: p)
                h.v.x
            }
            pub fun cellInFree(_ c: Cell) -> u64 {
                let f: Free<Cell> = Free<Cell>(v: c)
                1
            }
            pub fun cellInWrapped(_ c: Cell) -> u64 {
                let w: Wrapped<Cell> = Wrapped<Cell>.some(c)
                1
            }
            """
        )
        #expect(
            found["Holder"]?.contains { $0.contains("'Cell' is not Sendable, which 'Holder' requires of 'T'") } == true,
            "\(found)"
        )
        #expect(found["Holder"]?.contains { $0.contains("'Silent' is not Sendable") } == true, "\(found)")
        #expect(found["Wrapped"]?.contains { $0.contains("which 'Wrapped' requires of 'T'") } == true, "\(found)")
        #expect(
            found["Loose"]?.contains { $0.contains("case 'some' holds 'T', which may be anything") } == true,
            "\(found)"
        )
        #expect(
            found["Container.get"]?.contains { $0.contains("not supported on a generic struct") } == true,
            "\(found)"
        )
        for name in ["Free", "pointInHolder", "cellInFree"] {
            #expect(found[name] == nil, "\(name): \(found)")
        }
    }

    @Test("An implementation cannot ask for a 'sendable' parameter the requirement does not promise")
    func conformanceChecksSendableParameters() throws {
        let found = try messages(
            """
            pub protocol Runner {
                fun run(self, _ f: () -> void)
            }
            pub protocol SendableRunner {
                fun run(self, _ f: sendable () -> void)
            }
            pub struct Loose: Runner {
                pub let n: u64
                pub fun run(self, _ f: sendable () -> void) {
                    TaskGroup<u64>.run(workers: 2) { wid in f() }
                }
            }
            pub struct Strict: SendableRunner {
                pub let n: u64
                pub fun run(self, _ f: () -> void) { f() }
            }
            pub struct Match: SendableRunner {
                pub let n: u64
                pub fun run(self, _ f: sendable () -> void) { f() }
            }
            """
        )
        #expect(
            found["Loose"]?.contains { $0.contains("is 'sendable' but the requirement's is not") } == true,
            "\(found)"
        )
        #expect(found["Strict"] == nil && found["Match"] == nil, "\(found)")
    }

    @Test("Sendable checking stays on in an 'effects unsafe' function outside its 'unsafe' blocks")
    func unsafeEffectDoesNotSwitchTheCheckOff() throws {
        let found = try messages(
            """
            pub fun wholeFunction(_ c: Cell) spec { effects unsafe } {
                TaskGroup<u64>.run(workers: 2) { wid in
                    let x: u64 = c.address.bits
                }
            }
            pub fun insideTheBlock(_ c: Cell) spec { effects unsafe } {
                unsafe {
                    TaskGroup<u64>.run(workers: 2) { wid in
                        let x: u64 = c.address.bits
                    }
                }
            }
            """
        )
        #expect(found["wholeFunction"]?.contains { $0.contains("its type is not Sendable") } == true, "\(found)")
        #expect(found["insideTheBlock"] == nil, "\(found)")
    }
}
