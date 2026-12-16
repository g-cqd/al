import AlCheck
import AlParse
import Testing

/// A type named with one capital letter used to be read as an unbound generic parameter wherever it was a type
/// argument: the generic function was never specialized, and the call was reported as undeclared.
@Suite("One-letter type names")
struct OneLetterTypeNameTests {
    @Test("A generic function can be instantiated with a one-letter type")
    func genericFunctionsAcceptOneLetterTypes() throws {
        let source = """
            mod probe.one_letter
            pub protocol HasValue {
                fun value(self) -> u64
            }
            pub struct S: HasValue {
                pub let x: u64
                pub fun value(self) -> u64 { 7 }
            }
            pub fun readIt<T: HasValue>(_ t: T) -> u64 { t.value() }
            pub fun inferred() -> u64 {
                let s: S = S(x: 1)
                readIt(s)
            }
            pub fun explicit() -> u64 {
                let s: S = S(x: 1)
                readIt<S>(s)
            }
            """
        let checked = Checker.check(try Parser.parse(source))
        #expect(checked.isValid, "\(checked.diagnostics)")
        #expect(checked.specializedFunctions.contains { $0.name == "readIt__S" })
    }

    @Test("What is still not possible with a one-letter type name is said plainly")
    func remainingLimitsAreReported() throws {
        let source = """
            mod probe.one_letter_limits
            pub struct S { pub let x: u64 }
            pub struct T { pub let x: u64 }
            pub struct Box<Element> { pub let value: Element }
            pub fun identity<T>(_ t: T) -> u64 { 1 }
            pub fun wraps() -> u64 {
                let b: Box<S> = Box<S>(value: S(x: 1))
                b.value.x
            }
            """
        let messages = Checker.check(try Parser.parse(source)).diagnostics.map(\.message)
        #expect(messages.contains { $0.contains("generic parameter 'T' has the name of the type 'T'") }, "\(messages)")
        #expect(messages.contains { $0.contains("'Box<S>' is not supported yet") }, "\(messages)")
    }
}
