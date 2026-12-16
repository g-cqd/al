internal import AlCheck
internal import AlEmitLLVM
internal import AlParse
internal import Foundation
internal import Testing

/// The compiled-code contract: symbol names, struct and enum layouts, parameter and return types and attributes,
/// receiver passing. Each fixture's contract is stored in `ABISnapshots/<name>.txt`; an unintended change fails with a
/// diff. A deliberate change regenerates the files with `AL_UPDATE_ABI=1 swift test --filter ABISnapshot` and is reviewed
/// in the same commit. There is no versioning: the point is that nothing changes silently.
@Suite("ABI snapshots: emitted symbols, layouts and calling conventions are pinned")
struct ABISnapshotTests {
    private static let fixtures: [(name: String, source: String)] = [
        (
            "receivers",
            """
            mod abi.receivers
            pub struct Counter {
                pub var count: u64
                pub var step: u64
                pub fun peek() -> u64 { self.count }
                pub mutating fun bump() { self.count = self.count +% self.step }
                pub consuming fun finish() -> u64 { self.count }
                pub static fun make(start: u64) -> Counter { Counter(count: start, step: 1) }
            }
            pub fun drive(_ c: inout Counter, _ n: u64) -> u64 {
                c.bump()
                c.peek() +% n
            }
            pub fun take(_ c: consuming Counter) -> u64 { c.finish() }
            """
        ),
        (
            "parameter-modes",
            """
            mod abi.params
            pub fun addInto(_ target: inout u64, _ delta: u64) { target = target +% delta }
            pub fun swapPair(_ a: inout u32, _ b: inout u32) {
                let t: u32 = a
                a = b
                b = t
            }
            pub fun sumSpan(_ xs: Span<u32>) -> u64 {
                var total: u64 = 0
                for i in 0..xs.count limit 1_000_000 { total = total +% (xs[i] as u64) }
                total
            }
            pub fun fill(_ out: inout Span<u8>, _ v: u8) {
                for i in 0..out.count limit 1_000_000 { out[i] = v }
            }
            """
        ),
        (
            "computed-properties",
            """
            mod abi.computed
            pub struct Temp {
                pub var celsius: i64
                pub static var freezing: i64 { 32 }
                pub var fahrenheit: i64 {
                    get { self.celsius *% 9 / 5 +% 32 }
                    set { self.celsius = (newValue -% 32) *% 5 / 9 }
                }
                pub var kelvin: i64 { self.celsius +% 273 }
            }
            pub fun read(_ t: Temp) -> i64 { t.kelvin +% t.fahrenheit }
            pub fun write(_ t: inout Temp) { t.fahrenheit = 212 }
            """
        ),
        (
            "overloads-and-defaults",
            """
            mod abi.overloads
            pub struct Metrics {
                pub var h: f32
                pub var v: f32
                pub fun padding(_ all: f32) -> Metrics { Metrics(h: all, v: all) }
                pub fun padding(_ axis: u32, _ length: f32) -> Metrics {
                    axis == 0 ? Metrics(h: length, v: self.v) : Metrics(h: self.h, v: length)
                }
                pub fun padding(horizontal: f32 = 0.0, vertical: f32 = 0.0) -> Metrics {
                    Metrics(h: horizontal, v: vertical)
                }
            }
            pub fun scale(_ x: u32, by factor: u32 = 2) -> u32 { x *% factor }
            """
        ),
        (
            "enums",
            """
            mod abi.enums
            pub enum Phase {
                case idle
                case running
                case failed(code: u32)
                pub fun isActive() -> bool { self == Phase.running }
                pub mutating fun start() { self = Phase.running }
                pub static fun initial() -> Phase { Phase.idle }
                pub var isIdle: bool { self == Phase.idle }
            }
            pub fun advance(_ p: inout Phase) -> bool {
                p.start()
                p.isActive()
            }
            """
        ),
        (
            "structs-layout",
            """
            mod abi.layout
            pub struct Small { pub var a: u8
                pub var b: u16 }
            pub struct Wide { pub var x: u64
                pub var y: u64
                pub var small: Small }
            pub struct Nested { pub var w: Wide
                pub var flag: bool
                pub var tag: u32 }
            pub fun build(_ n: u64) -> Nested {
                Nested(w: Wide(x: n, y: n +% 1, small: Small(a: 1, b: 2)), flag: true, tag: 7)
            }
            pub fun inner(_ n: Nested) -> u64 { n.w.x +% n.w.small.b as u64 }
            """
        ),
        (
            "generics",
            """
            mod abi.generics
            pub struct Box<T> {
                pub var value: T
                pub fun get() -> T { self.value }
                pub mutating fun set(_ v: T) { self.value = v }
            }
            pub fun twice<T>(_ x: T) -> T { x }
            pub fun useBox() -> u64 {
                var b: Box<u64> = Box<u64>(value: 1)
                b.set(41)
                let v: u64 = b.get() +% 1
                twice(v)
            }
            """
        ),
        (
            "typed-throws",
            """
            mod abi.throws
            pub enum ParseError {
                case empty
                case tooLong(limit: u32)
            }
            pub fun parse(_ n: u32) throws(ParseError) -> u32 {
                if n == 0 { throw ParseError.empty }
                if n > 100 { throw ParseError.tooLong(limit: 100) }
                n
            }
            pub fun useParse(_ n: u32) -> u32 {
                do { try parse(n) } catch { 0 }
            }
            """
        ),
        (
            "protocol-conformance",
            """
            mod abi.protocols
            pub protocol Shape {
                fun area() -> u64
                static fun sides() -> u32
            }
            pub struct Square: Shape {
                pub var side: u64
                pub fun area() -> u64 { self.side *% self.side }
                pub static fun sides() -> u32 { 4 }
            }
            pub fun total<S: Shape>(_ s: S) -> u64 { s.area() }
            pub fun useIt() -> u64 { total(Square(side: 3)) }
            """
        ),
        (
            "actors",
            """
            mod abi.actors
            pub actor Ledger {
                var balance: u64
                pub mutating fun deposit(_ n: u64) { self.balance = self.balance +% n }
                pub fun read() -> u64 { self.balance }
            }
            pub fun open() -> Ledger { Ledger(balance: 0) }
            """
        ),
        (
            "linear",
            """
            mod abi.linear
            pub linear struct Handle {
                pub var id: u64
                pub consuming fun close() -> u64 { self.id }
            }
            pub fun release(_ h: consuming Handle) -> u64 { h.close() }
            pub fun make(_ id: u64) -> Handle { Handle(id: id) }
            """
        ),
        (
            "operators",
            """
            mod abi.operators
            pub struct V2 {
                pub var x: i32
                pub var y: i32
                pub operator fun +(self, _ o: V2) -> V2 { V2(x: self.x +% o.x, y: self.y +% o.y) }
                pub operator fun ==(self, _ o: V2) -> bool { self.x == o.x && self.y == o.y }
            }
            pub fun sum(_ a: V2, _ b: V2) -> V2 { a + b }
            """
        )
    ]

    /// The externally visible contract of `ir`: named types and every `define` / `declare` signature (no bodies).
    static func contract(of ir: String) -> String {
        var lines: [String] = []
        for raw in ir.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = String(raw)
            if line.hasPrefix("%") && line.contains(" = type ") {
                lines.append(line)
            } else if line.hasPrefix("define ") {
                let header = line.split(separator: "{", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
                lines.append(header.trimmingCharacters(in: .whitespaces))
            } else if line.hasPrefix("declare ") {
                lines.append(line.trimmingCharacters(in: .whitespaces))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static var snapshotDirectory: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("ABISnapshots")
    }

    private static func emitted(_ source: String) throws -> String {
        let checked = Checker.check(try Parser.parse(source))
        #expect(checked.isValid, "fixture does not check: \(checked.diagnostics)")
        return contract(of: LLVMEmitter.emit(checked, platform: .linuxX86_64))
    }

    @Test("every fixture's emitted contract matches its snapshot", arguments: fixtures.map(\.name))
    func contractMatchesSnapshot(name: String) throws {
        let source = try #require(Self.fixtures.first { $0.name == name }?.source)
        let actual = try Self.emitted(source)
        let file = Self.snapshotDirectory.appendingPathComponent("\(name).txt")
        if ProcessInfo.processInfo.environment["AL_UPDATE_ABI"] == "1" {
            try FileManager.default.createDirectory(at: Self.snapshotDirectory, withIntermediateDirectories: true)
            try actual.write(to: file, atomically: true, encoding: .utf8)
            return
        }
        let expected = try String(contentsOf: file, encoding: .utf8)
        if expected != actual {
            let removed = Set(expected.split(separator: "\n")).subtracting(actual.split(separator: "\n"))
            let added = Set(actual.split(separator: "\n")).subtracting(expected.split(separator: "\n"))
            Issue.record(
                """
                ABI changed for '\(name)'. Review, then regenerate with AL_UPDATE_ABI=1.
                removed: \(removed.sorted().joined(separator: "\n         "))
                added:   \(added.sorted().joined(separator: "\n         "))
                """
            )
        }
    }

    @Test("emitting the same program twice gives the same contract (no ordering or address leaks)")
    func contractIsDeterministic() throws {
        for fixture in Self.fixtures {
            #expect(try Self.emitted(fixture.source) == (try Self.emitted(fixture.source)), "\(fixture.name)")
        }
    }
}
