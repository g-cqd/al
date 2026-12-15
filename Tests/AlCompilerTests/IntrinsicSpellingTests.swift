import AlCheck
import AlLink
import AlParse
import AlVerify
import Testing

/// Swift-style intrinsic spellings (`ConstantTime.select`, `beginTimingSafe`, `UnsafeRawBuffer.stride<T>()`,
/// `load<u8>`) are accepted and mean exactly what the suffixed internal names mean; a static call to a member that
/// does not exist on a type or built-in namespace is a check error instead of an unchecked call.
@Suite("Intrinsic spellings and unknown static members", .serialized)
struct IntrinsicSpellingTests {
    @Test("ConstantTime.select infers its width from its operands and proves like select_u32")
    func selectInfersWidth() throws {
        let src = """
            proven mod probe.select
            pub fun addModuloQ(_ a: u32, _ b: u32) -> u32
            spec {
                effects constant_time, no_alloc, no_recursion
                requires a < 3329 && b < 3329
                ensures result < 3329
            } {
                let s: u32 = a + b
                ConstantTime.select(s >= 3329, s -% 3329, s)
            }
            fun wide(_ c: bool, _ x: u64) -> u64 {
                ConstantTime.select(c, x, 0)
            }
            fun explicit(_ c: bool) -> u32 {
                ConstantTime.select<u32>(c, 1, 0)
            }
            test "select" {
                addModuloQ(3000, 1000) == 671 && wide(true, 9) == 9 && explicit(false) == 0
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "\(checked.diagnostics)")
        #expect(Verifier.verify(checked).allProven)
        #expect(try AlTestRunner.runTests(checked).map(\.passed) == [true])
    }

    @Test("A select whose width cannot be told from its operands is rejected")
    func ambiguousSelectIsRejected() throws {
        let src = "mod probe.ambiguous\npub fun f(_ c: bool) -> u32 {\n    ConstantTime.select(c, 1, 0)\n}\n"
        let diags = Checker.check(try Parser.parse(src)).diagnostics.map(\.message)
        #expect(diags.contains { $0.contains("cannot tell whether 'ConstantTime.select'") }, "\(diags)")
    }

    @Test("Swift-style spellings of raw-buffer and timing intrinsics")
    func swiftSpellings() throws {
        let src = """
            mod probe.spellings
            pub fun roundTrip() -> u64
            spec {
                effects unsafe
            } {
                let t: u64 = ConstantTime.beginTimingSafe()
                let p: u64 = UnsafeRawBuffer.alloc(bytes: UnsafeRawBuffer.stride<u64>() *% 2)
                if p == 0 {
                    ConstantTime.endTimingSafe(t)
                    return 0
                }
                UnsafeRawBuffer.store<u8>(p, 3, 7)
                let r: u64 = UnsafeRawBuffer.load<u8>(p, 3) as u64
                UnsafeRawBuffer.free(p)
                ConstantTime.endTimingSafe(t)
                r
            }
            test "spellings" {
                roundTrip() == 7
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "\(checked.diagnostics)")
        #expect(try AlTestRunner.runTests(checked).map(\.passed) == [true])
    }

    @Test("A static call to a member that does not exist is rejected")
    func unknownStaticMemberIsRejected() throws {
        let src = """
            mod probe.unknown
            pub struct Wire {
                pub let v: u8
                pub fun needsKeyUpdate(packets: u64) -> bool { packets >= 8_388_608 }
            }
            pub fun f(_ n: u64) -> u64 {
                if Wire.needsKeyPhaseRotation(packets: n) { return 0 }
                ConstantTime.nonsense(n)
                UnsafeRawBuffer.nonsense(n)
                1
            }
            """
        let diags = Checker.check(try Parser.parse(src)).diagnostics.map(\.message)
        #expect(
            diags.contains { $0.contains("'Wire' has no static function or intrinsic named 'needsKeyPhaseRotation'") }
        )
        #expect(diags.contains { $0.contains("'ConstantTime' has no static function or intrinsic named 'nonsense'") })
        #expect(diags.contains { $0.contains("'UnsafeRawBuffer' has no intrinsic named 'nonsense'") }, "\(diags)")
    }
}
