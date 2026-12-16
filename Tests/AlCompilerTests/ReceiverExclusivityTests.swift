import AlCheck
import AlParse
import Testing

/// The receiver of a method call takes part in the exclusivity check like any argument.
@Suite("Receiver exclusivity")
struct ReceiverExclusivityTests {
    @Test("A 'mut' argument cannot reach the receiver, and a mutated receiver cannot lend what it holds")
    func receiverJoinsTheOverlapCheck() throws {
        let source = """
            mod probe.receiver_exclusivity
            pub struct Buffer {
                pub var n: u64
                pub var data: Span<u8>
                pub mutating fun absorb(x: inout u64) -> u64 {
                    self.n = self.n +% 100
                    x = x +% 1
                    self.n
                }
                pub mutating fun absorbAll(other: inout Buffer) -> u64 {
                    other.n = 5
                    self.n
                }
                pub mutating fun fill(from source: Span<u8>) -> u64 { self.n }
                pub mutating fun add(_ amount: u64) -> u64 {
                    self.n = self.n +% amount
                    self.n
                }
                pub fun peek(into: inout u64) -> u64 {
                    into = self.n
                    into
                }
            }
            pub fun mutFieldOfReceiver(c: inout Buffer) -> u64 { c.absorb(inout c.n) }
            pub fun mutReceiverItself(c: inout Buffer) -> u64 { c.absorbAll(inout c) }
            pub fun lendsItsOwnSpan(c: inout Buffer) -> u64 { c.fill(from: c.data) }
            pub fun writesWhileReading(c: inout Buffer) -> u64 { c.peek(into: inout c.n) }
            pub fun copiesAScalarFirst(c: inout Buffer) -> u64 { c.add(c.n) }
            pub fun anotherValue(c: inout Buffer, d: inout Buffer) -> u64 { c.absorbAll(inout d) }
            """
        let diagnostics = Checker.check(try Parser.parse(source)).diagnostics
        func messages(_ name: String) -> [String] { diagnostics.filter { $0.functionName == name }.map(\.message) }
        for name in ["mutFieldOfReceiver", "mutReceiverItself", "writesWhileReading"] {
            #expect(messages(name).contains { $0.contains("is 'mut' and reaches 'c'") }, "\(name): \(diagnostics)")
        }
        #expect(messages("lendsItsOwnSpan").contains { $0.contains("borrows from 'c' while 'fill' mutates it") })
        #expect(messages("copiesAScalarFirst").isEmpty && messages("anotherValue").isEmpty, "\(diagnostics)")
    }

    /// A closure passed to a call runs during the call.
    @Test("A closure argument cannot use what the same call holds as 'mut'")
    func closureArgumentsJoinTheOverlapCheck() throws {
        let source = """
            mod probe.closure_exclusivity
            pub struct Counter {
                pub var n: i32
                pub mutating fun run(_ f: () -> void) {
                    self.n = self.n +% 1
                    f()
                    self.n = self.n +% 1
                }
                pub fun read(_ f: () -> void) -> i32 {
                    f()
                    self.n
                }
            }
            pub fun bump(v: inout i32, _ f: () -> void) {
                v = v +% 1
                f()
            }
            pub fun receiverCaptured() -> i32 {
                var c: Counter = Counter(n: 1)
                c.run({ c.n = 100 })
                c.n
            }
            pub fun argumentCaptured() -> i32 {
                var v: i32 = 1
                bump(inout v, { v = 100 })
                v
            }
            pub fun readThroughTheClosure() -> i32 {
                var v: i32 = 1
                bump(inout v, { let w: i32 = v })
                v
            }
            pub fun closureMadeEarlier() -> i32 {
                var c: Counter = Counter(n: 1)
                var other: i32 = 0
                let f: () -> void = { other = c.n }
                c.run(f)
                c.n
            }
            pub fun anotherValue() -> i32 {
                var c: Counter = Counter(n: 1)
                var other: i32 = 0
                c.run({ other = other +% 1 })
                c.n +% other
            }
            pub fun borrowedReceiver() -> i32 {
                var c: Counter = Counter(n: 1)
                var seen: i32 = 0
                c.read({ seen = c.n })
            }
            """
        let diagnostics = Checker.check(try Parser.parse(source)).diagnostics
        func messages(_ name: String) -> [String] { diagnostics.filter { $0.functionName == name }.map(\.message) }
        for name in ["receiverCaptured", "argumentCaptured", "readThroughTheClosure", "closureMadeEarlier"] {
            #expect(
                messages(name).contains { $0.contains("which this call holds as 'mut'") },
                "\(name): \(diagnostics)"
            )
        }
        #expect(messages("anotherValue").isEmpty && messages("borrowedReceiver").isEmpty, "\(diagnostics)")
    }
}
