import AlCheck
import AlLink
import AlParse
import AlVerify
import Foundation
import Testing

/// Regressions for thread-6's fourth red-team round against thread-4's increments.
@Suite("Red team round 4: string escapes, block borrows, buffer methods, function arguments, inclusive loops")
struct RedTeamRound4Tests {
    private func checkErrors(_ src: String) throws -> [String] {
        Checker.check(try Parser.parse(src)).diagnostics.map { "\($0.functionName ?? ""): \($0.message)" }
    }

    @Test("String literal lengths count escapes as one byte in the verifier, the checker and the code generator")
    func escapedLiteralLengths() throws {
        let src = """
            proven mod probe.escapes
            pub fun read9(_ s: Span<u8>) -> u8
            spec { requires s.count >= 10 } { s[9] }
            pub fun short() -> u8 { read9("a\\nb\\nc\\nd\\ne") }
            pub fun long() -> u8 { read9("a\\nb\\nc\\nd\\nefgh") }
            """
        let statuses = Dictionary(
            uniqueKeysWithValues: Verifier.verify(Checker.check(try Parser.parse(src))).receipts
                .map {
                    ($0.functionName, $0.status)
                }
        )
        #expect(statuses["short"] == .counterexampleFound(obligation: "span_index_in_bounds"), "got \(statuses)")
        #expect(statuses["long"] == .proven, "got \(statuses)")
        #expect(StringLiteral.byteCount("\"a\\nb\"") == 3)
        #expect(StringLiteral.bytes("\"\\t\\0\\\\\\'\"") == [0x09, 0x00, 0x5C, 0x27])
        #expect(StringLiteral.byteCount("\"\\q\"") == 2)
    }

    @Test("A borrow returned out of a block or branch through a block-local name is still a borrow")
    func blockLocalBorrows() throws {
        let found = try checkErrors(
            """
            mod probe.block_borrows
            pub local struct View { pub let s: Span<u8> }
            pub fun viaBlock() -> u8 {
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                let v: View = { let tmp: View = View(s: buf[0..4])
                    tmp }
                buf.deallocate()
                v.s[0]
            }
            pub fun viaBranch() -> u8 {
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                var d: Span<u8> = Span<u8>(stack: 4)
                let v: View = if true { let tmp: View = View(s: buf[0..4])
                    tmp } else { View(s: d) }
                buf.deallocate()
                v.s[0]
            }
            pub fun readsBeforeFree() -> u64 {
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                let n: u64 = { let tmp: Span<u8> = buf[0..4]
                    tmp[0] as u64 }
                buf.deallocate()
                n
            }
            """
        )
        let flagged = Set(found.filter { $0.contains("is used after") }.map { String($0.prefix { $0 != ":" }) })
        #expect(flagged == ["viaBlock", "viaBranch"], "got \(found)")
    }

    @Test("The internal buffer namespaces are not source spellings, whatever the method")
    func bufferMethods() throws {
        let found = try checkErrors(
            """
            mod probe.buffer_methods
            pub fun grows() -> u8 {
                var buf: Span<u8> = Span<u8>.allocate(count: 16)
                var b2: Span<u8> = HeapBuf.realloc(buf, 64)
                b2.deallocate()
                0
            }
            pub fun typo() -> u8 {
                var m: Span<u64> = Span<u64>(mapped: 8)
                HeapBuf.munmapU64(m)
                0
            }
            """
        )
        #expect(found.contains { $0.contains("'HeapBuf.realloc' is not a source spelling") }, "got \(found)")
        #expect(found.contains { $0.contains("'HeapBuf.munmapU64' is not a source spelling") }, "got \(found)")
    }

    @Test("Named functions, structs and SIMD values must match the parameter's exact type")
    func argumentShapes() throws {
        let found = try checkErrors(
            """
            mod probe.shapes
            pub struct Small {
                let a: u64
            }
            pub struct Big {
                let a: u64
                let b: u64
            }
            pub fun derefSpan(_ s: Span<u8>) -> u64 { s[0] as u64 }
            pub fun inc(_ x: u64) -> u64 { x +% 1 }
            pub fun apply(_ f: (u64) -> u64, _ x: u64) -> u64 { f(x) }
            pub fun takeBig(_ b: Big) -> u64 { b.a }
            pub fun takeU64(_ x: u64) -> u64 { x }
            pub fun a() -> u64 { apply(derefSpan, 4096) }
            pub fun b() -> u64 { takeBig(inc) }
            pub fun c() -> u64 { takeBig(Small(a: 1)) }
            pub fun d() -> u64 { takeU64(Simd16<u8>.splat(7)) }
            pub fun fine() -> u64 { apply(inc, 4) +% takeBig(Big(a: 1, b: 2)) }
            """
        )
        let flagged = Set(found.map { String($0.prefix { $0 != ":" }) })
        #expect(flagged == ["a", "b", "c", "d"], "got \(found)")
    }

    @Test("An inclusive loop to u64.max terminates, and no fact is assumed after it")
    func inclusiveLoopToMax() throws {
        let proven = """
            proven mod probe.inclusive
            pub fun vacuous(_ a: u8, _ b: u8) -> u8
            spec { ensures result == 0 } {
                let hi: u64 = 0xFFFF_FFFF_FFFF_FFFF
                var dummy: u64 = 0
                for i in 10..=hi invariant i >= 10 { dummy = i }
                a + b
            }
            """
        let statuses = Verifier.verify(Checker.check(try Parser.parse(proven))).receipts.map(\.status)
        #expect(!statuses.contains(.proven), "got \(statuses)")
        let draft = """
            draft mod probe.inclusive_run
            pub fun last(_ lo: u64) -> u64 {
                var n: u64 = 0
                for i in lo..=0xFFFF_FFFF_FFFF_FFFF { n = n +% 1 }
                n
            }
            test "terminates" { last(0xFFFF_FFFF_FFFF_FFFD) == 3 }
            """
        #expect(try AlTestRunner.runTests(Checker.check(try Parser.parse(draft))).allSatisfy(\.passed))
    }
}
