internal import AlCheck
internal import AlParse
internal import Testing

@Suite("Generic enums are rejected at their declaration")
struct GenericEnumRejectionTests {
    @Test("A generic enum is a check error, not IR that fails to parse")
    func genericEnumIsRejected() throws {
        let src = """
            mod probe.generic_enum
            pub enum Opt<T> {
                case some(T)
                case none
            }
            pub fun main() -> i32 { 0 }
            """
        let messages = Checker.check(try Parser.parse(src)).diagnostics.map(\.message)
        #expect(messages.contains("generic enums are not supported yet: 'Opt<T>'"), "\(messages)")
    }

    @Test("A plain enum is accepted")
    func plainEnumIsAccepted() throws {
        let src = """
            mod probe.plain_enum
            pub enum Choice {
                case a(u64)
                case b
            }
            pub fun main() -> i32 { 0 }
            """
        #expect(Checker.check(try Parser.parse(src)).diagnostics.isEmpty)
    }

    /// When generic enums return, `pub enum Opt<T>: Sendable { case some(T) }` must require `T: Sendable`, as a
    /// generic struct does (thread-4's rule); this test fails then, as a reminder to write that check.
    @Test("Reminder: generic enums are still unsupported, so the Sendable-bound rule for them is moot")
    func sendableBoundForGenericEnumsIsStillMoot() throws {
        let src = "mod probe.moot\npub enum Opt<T>: Sendable { case some(T)\n case none }\n"
        let messages = Checker.check(try Parser.parse(src)).diagnostics.map(\.message)
        #expect(messages.contains { $0.hasPrefix("generic enums are not supported yet") }, "\(messages)")
    }
}
