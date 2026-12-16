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
                pub fun absorb(mut self, mut x: u64) -> u64 {
                    self.n = self.n +% 100
                    x = x +% 1
                    self.n
                }
                pub fun absorbAll(mut self, mut other: Buffer) -> u64 {
                    other.n = 5
                    self.n
                }
                pub fun fill(mut self, from source: Span<u8>) -> u64 { self.n }
                pub fun add(mut self, _ amount: u64) -> u64 {
                    self.n = self.n +% amount
                    self.n
                }
                pub fun peek(self, mut into: u64) -> u64 {
                    into = self.n
                    into
                }
            }
            pub fun mutFieldOfReceiver(mut c: Buffer) -> u64 { c.absorb(mut c.n) }
            pub fun mutReceiverItself(mut c: Buffer) -> u64 { c.absorbAll(mut c) }
            pub fun lendsItsOwnSpan(mut c: Buffer) -> u64 { c.fill(from: c.data) }
            pub fun writesWhileReading(mut c: Buffer) -> u64 { c.peek(into: mut c.n) }
            pub fun copiesAScalarFirst(mut c: Buffer) -> u64 { c.add(c.n) }
            pub fun anotherValue(mut c: Buffer, mut d: Buffer) -> u64 { c.absorbAll(mut d) }
            """
        let diagnostics = Checker.check(try Parser.parse(source)).diagnostics
        func messages(_ name: String) -> [String] { diagnostics.filter { $0.functionName == name }.map(\.message) }
        for name in ["mutFieldOfReceiver", "mutReceiverItself", "writesWhileReading"] {
            #expect(messages(name).contains { $0.contains("is 'mut' and reaches 'c'") }, "\(name): \(diagnostics)")
        }
        #expect(messages("lendsItsOwnSpan").contains { $0.contains("borrows from 'c' while 'fill' mutates it") })
        #expect(messages("copiesAScalarFirst").isEmpty && messages("anotherValue").isEmpty, "\(diagnostics)")
    }
}
