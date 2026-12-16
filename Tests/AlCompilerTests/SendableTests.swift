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
            pub fun free(move self) { }
            pub fun poke(self) -> u64 { self.id }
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
        pub async fun work(move b: Buffer) -> u64 {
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
}
