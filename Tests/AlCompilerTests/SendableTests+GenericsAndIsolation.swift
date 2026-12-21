import AlCheck
import AlParse
import Testing

extension SendableTests {
    @Test("What crosses into another isolation, or comes back from it, is Sendable or linear")
    func valuesCrossingIsolation() throws {
        let found = try messages(
            """
            pub global actor Db { }
            isolated(Db) pub fun store(_ c: Cell) -> u64 { 1 }
            isolated(Db) pub fun storePoint(_ p: Point) -> u64 { p.x }
            isolated(Db) pub fun fetch() -> Cell { Cell(address: RawAddress(bits: 1)) }
            isolated(Db) pub fun take(b: consuming Buffer) -> u64 {
                b.free()
                1
            }
            isolated(Db) pub fun sameIsolation(_ c: Cell) -> u64 { store(c) }
            pub actor Keeper {
                var kept: u64
                pub mutating fun keep(_ c: Cell) -> u64 {
                    self.kept = c.address.bits
                    self.kept
                }
                pub mutating fun onItself(_ c: Cell) -> u64 { self.keep(c) }
                pub async fun toAnotherInstance(other: inout Keeper, _ c: Cell) -> u64 { await other.keep(c) }
            }
            pub async fun argumentCrosses(_ c: Cell) -> u64 { await store(c) }
            pub async fun resultCrosses() -> u64 {
                let c: Cell = await fetch()
                c.address.bits
            }
            pub async fun plainValueCrosses(_ p: Point) -> u64 { await storePoint(p) }
            pub async fun linearValueMoves() -> u64 {
                let b: Buffer = Buffer(id: 1)
                await take(consume b)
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
                pub consuming fun free() { }
            }
            pub global actor Db { }
            isolated(Db) pub fun storeBag(_ b: Bag) -> u64 { 1 }
            isolated(Db) pub fun storeCells(_ s: Span<Cell>) -> u64 { 1 }
            isolated(Db) pub fun storeBytes(_ s: Span<u8>) -> u64 { 1 }
            isolated(Db) pub fun storeSealed(l: consuming Sealed) -> u64 {
                l.free()
                1
            }
            isolated(Db) pub fun storeBuffer(b: consuming Buffer) -> u64 {
                b.free()
                1
            }
            isolated(Db) pub fun callIt(_ f: () -> u64) -> u64 { f() }
            pub actor Keeper {
                pub var raw: u64
                var cell: Cell { Cell(address: RawAddress(bits: self.raw)) }
                var doubled: u64 { self.raw *% 2 }
                pub fun onItself() -> u64 { self.cell.address.bits +% self.doubled }
                pub fun onAnother(other: Keeper) -> u64 { other.doubled }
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
                await storeSealed(consume l)
            }
            pub async fun linearAlone() -> u64 {
                let b: Buffer = Buffer(id: 1)
                await storeBuffer(consume b)
            }
            pub async fun closureArgument(_ c: Cell) -> u64 { await callIt({ c.address.bits }) }
            pub fun buildsAnActor(_ c: Cell) -> u64 {
                let h: Holder = Holder(cell: c)
                1
            }
            pub async fun movedIntoAChild(_ c: Cell) -> u64 {
                let l: Sealed = Sealed(c: c)
                async let r: u64 = storeSealed(consume l)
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
                pub fun put<T: Sendable>(_ value: T) -> u64 { self.n }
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
                pub static fun get<U: Sendable>(_ u: U) -> u64 { 1 }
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
                fun run(_ f: () -> void)
            }
            pub protocol SendableRunner {
                fun run(_ f: sendable () -> void)
            }
            pub struct Loose: Runner {
                pub let n: u64
                pub fun run(_ f: sendable () -> void) {
                    TaskGroup<u64>.run(workers: 2) { wid in f() }
                }
            }
            pub struct Strict: SendableRunner {
                pub let n: u64
                pub fun run(_ f: () -> void) { f() }
            }
            pub struct Match: SendableRunner {
                pub let n: u64
                pub fun run(_ f: sendable () -> void) { f() }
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
