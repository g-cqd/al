import AlCheck
import AlLink
import AlParse
import AlVerify
import Foundation
import Testing

/// Regressions for thread-6's fifth red-team round against thread-4's increments.
@Suite("Red team round 5: structural borrows, call-returned views, string forms, types in bodies and protocols")
struct RedTeamRound5Tests {
    private func flagged(_ src: String, _ fragment: String) throws -> Set<String> {
        Set(
            Checker.check(try Parser.parse(src)).diagnostics.filter { $0.message.contains(fragment) }
                .compactMap(\.functionName)
        )
    }

    @Test("Borrows survive sibling bindings, follow calls returning views, and metadata reads are not borrows")
    func structuralBorrows() throws {
        let src = """
            mod probe.borrows5
            pub local struct View { pub let s: Span<u8> }
            pub local struct TwoViews {
                pub let a: Span<u8>
                pub let b: Span<u8>
            }
            pub fun id(_ s: Span<u8>) -> Span<u8> { s }
            pub fun sum(_ s: Span<u8>) -> u64 { s.count as u64 }
            pub fun elseClobber() -> u8 {
                var dummy: Span<u8> = Span<u8>(stack: 4)
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                let v: View = if true {
                    let t: View = View(s: buf[0..4])
                    t
                } else {
                    let clobber: u64 = 1
                    View(s: dummy)
                }
                buf.deallocate()
                v.s[0]
            }
            pub fun argClobber() -> u8 {
                var dummy: Span<u8> = Span<u8>(stack: 4)
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                let tv: TwoViews = TwoViews(a: { let t: Span<u8> = buf[0..4]
                    t }, b: { let c: u64 = 1
                    dummy })
                buf.deallocate()
                tv.a[0]
            }
            pub fun viaCall() -> u8 {
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                let win: Span<u8> = id(buf)
                buf.deallocate()
                win[0]
            }
            pub fun countOnly() -> u64 {
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                let n: usize = { let t: Span<u8> = buf[0..4]
                    t }.count
                let total: u64 = sum(buf)
                buf.deallocate()
                (n as u64) +% total
            }
            """
        #expect(try flagged(src, "is used after") == ["elseClobber", "argClobber", "viaCall"])
    }

    @Test("Raw and multiline string literals have the documented bytes in every stage")
    func stringForms() throws {
        #expect(StringLiteral.bytes(#""a\nb""#) == Array("a\nb".utf8))
        #expect(StringLiteral.bytes(##"#"a\nb"#"##) == Array(#"a\nb"#.utf8))
        #expect(StringLiteral.bytes(##"#"a\#nb"#"##) == Array("a\nb".utf8))
        #expect(StringLiteral.bytes("\"\"\"\n    hello\n      x\n    \"\"\"") == Array("hello\n  x".utf8))
        #expect(StringLiteral.bytes(#"b"xyz""#) == Array("xyz".utf8))
        let draft = """
            draft mod probe.strings5
            pub fun len(_ s: Span<u8>) -> usize { s.count }
            test "forms" { len(#"a\\nb"#) == 4 && len("a\\nb") == 3 && len(b"xyz") == 3 }
            """
        #expect(try AlTestRunner.runTests(Checker.check(try Parser.parse(draft))).allSatisfy(\.passed))
    }

    @Test("Unknown types in locals, casts and protocol requirements are rejected; associated types stay local")
    func typesInBodiesAndProtocols() throws {
        let src = """
            mod probe.types5
            pub protocol Base {
                associatedtype Element
                fun first() -> Element
            }
            pub protocol Derived: Base {
                mutating fun put(_ e: Element)
                fun bad(_ x: Zork) -> Self
            }
            pub fun leak(_ x: Element) -> u64 { 0 }
            pub fun body() -> u64 {
                let a: i8 = 5
                if true {
                    var b: Quux = 1
                }
                3 as Spam
            }
            """
        let messages = Checker.check(try Parser.parse(src)).diagnostics.filter { $0.code == "unknown-type" }
            .map(\.message)
        for name in ["'Zork'", "'Element' in parameter 'x' of 'leak'", "'i8'", "'Quux'", "'Spam'"] {
            #expect(messages.contains { $0.contains(name) }, "\(name) not flagged: \(messages)")
        }
        #expect(!messages.contains { $0.contains("Derived.put") }, "inherited associated type flagged: \(messages)")
    }

    @Test("Every typed heap span has a matching release, and functions only fit function parameters")
    func buffersAndFunctionArguments() throws {
        let draft = """
            draft mod probe.release5
            pub fun roundTrip() -> i64 {
                var b: Span<i64> = Span<i64>.allocate(count: 4)
                var f: Span<f64> = Span<f64>.allocate(count: 4)
                b[0] = 7
                let x: i64 = b[0]
                b.deallocate()
                f.deallocate()
                x
            }
            test "released" { roundTrip() == 7 }
            """
        #expect(try AlTestRunner.runTests(Checker.check(try Parser.parse(draft))).allSatisfy(\.passed))
        let src = """
            mod probe.fnargs5
            pub fun helper(_ x: u64) -> u64 { x }
            pub fun takeSimd(_ v: Simd16<u8>) -> u32 { 1 }
            pub fun main() -> u32 { takeSimd(helper) }
            """
        #expect(try flagged(src, "is a function but the parameter expects") == ["main"])
    }

    @Test("Round 6: block borrows through field writes, branches and loops; multiline edges; types in calls and tests")
    func roundSix() throws {
        let borrowSrc = """
            mod probe.round6
            pub local struct View { pub var s: Span<u8> }
            pub fun viaField() -> u8 {
                var dummy: Span<u8> = Span<u8>(stack: 4)
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                let v: View = {
                    var tmp: View = View(s: dummy)
                    tmp.s = buf[0..4]
                    tmp
                }
                buf.deallocate()
                v.s[0]
            }
            pub fun viaBranch() -> u8 {
                var dummy: Span<u8> = Span<u8>(stack: 4)
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                let v: View = {
                    var tmp: View = View(s: dummy)
                    if true { tmp = View(s: buf[0..4]) }
                    tmp
                }
                buf.deallocate()
                v.s[0]
            }
            pub fun viaLoop() -> u8 {
                var dummy: Span<u8> = Span<u8>(stack: 4)
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                let v: View = {
                    var tmp: View = View(s: dummy)
                    for i in 0..1 { tmp.s = buf[0..4] }
                    tmp
                }
                buf.deallocate()
                v.s[0]
            }
            pub fun innerOnly() -> u8 {
                var dummy: Span<u8> = Span<u8>(stack: 4)
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                let v: View = {
                    var tmp: View = View(s: dummy)
                    if true {
                        let inner: View = View(s: buf[0..4])
                        let _x: u8 = inner.s[0]
                    }
                    tmp
                }
                buf.deallocate()
                v.s[0]
            }
            """
        #expect(try flagged(borrowSrc, "is used after") == ["viaField", "viaBranch", "viaLoop"])
        #expect(StringLiteral.bytes("\"\"\"\nhello\"\"\"") == Array("hello".utf8))
        #expect(StringLiteral.bytes("\"\"\"\r\n  hi\r\n  \"\"\"") == Array("hi".utf8))
        let typeSrc = """
            mod probe.round6_types
            pub fun id<T>(_ x: T) -> T { x }
            pub fun main() -> u64 { id<Zork>(1) }
            test "body" {
                let bad: Quux = 1
                true
            }
            """
        let messages = Checker.check(try Parser.parse(typeSrc)).diagnostics.filter { $0.code == "unknown-type" }
            .map(\.message)
        #expect(
            messages.contains { $0.contains("'Zork'") } && messages.contains { $0.contains("'Quux'") },
            "got \(messages)"
        )
    }

    @Test("Round 7: assignments in nested trailing expressions and inside operands; aliases and extend targets")
    func roundSeven() throws {
        let src = """
            mod probe.round7
            pub local struct View { pub var s: Span<u8> }
            pub fun nestedIf() -> u8 {
                var dummy: Span<u8> = Span<u8>(stack: 4)
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                let v: View = {
                    var tmp: View = View(s: dummy)
                    if true {
                        if true { tmp = View(s: buf[0..4]) }
                    }
                    tmp
                }
                buf.deallocate()
                v.s[0]
            }
            pub fun inOperand() -> u8 {
                var dummy: Span<u8> = Span<u8>(stack: 4)
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                let v: View = {
                    var tmp: View = View(s: dummy)
                    let _x: u64 = 1 +% { tmp = View(s: buf[0..4])
                        0 }
                    tmp
                }
                buf.deallocate()
                v.s[0]
            }
            """
        #expect(try flagged(src, "is used after") == ["nestedIf", "inOperand"])
        let typeSrc = """
            mod probe.round7_types
            pub struct P {
                let x: u64
            }
            pub type Good = P
            pub type Bad = Zork
            extend GhostType {
                pub fun ping() -> u64 { 1 }
            }
            extend P {
                pub fun get() -> u64 { self.x }
            }
            """
        let messages = Checker.check(try Parser.parse(typeSrc)).diagnostics.filter { $0.code == "unknown-type" }
            .map(\.message)
        #expect(
            Set(messages) == [
                "unknown type 'Zork' in type alias 'Bad'", "unknown type 'GhostType' in 'extend GhostType'"
            ],
            "got \(messages)"
        )
    }
}
