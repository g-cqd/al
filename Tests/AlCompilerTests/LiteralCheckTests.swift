import AlCheck
import AlParse
import Testing

/// Integer constants follow the Go/Zig model: literal-only expressions fold exactly (up to 256 bits) before type
/// checking, comparisons of them fold to `bool`, and a constant must fit the integer type of its use site.
@Suite("Exact integer constants: folding, use-site range checks, u128/i128")
struct LiteralCheckTests {
    private func diagnostics(_ body: String, params: String = "", ret: String = "u64") throws -> [String] {
        let src = "mod t\n\nfun f(\(params)) -> \(ret) {\n\(body)\n}\n"
        return Checker.check(try Parser.parse(src)).diagnostics.map(\.message)
    }

    private func foldedTrailing(_ expr: String, ret: String = "u64") throws -> Expr? {
        let src = "mod t\n\nfun f() -> \(ret) {\n    \(expr)\n}\n"
        let checked = Checker.check(try Parser.parse(src))
        for case .function(let fn) in checked.module.declarations where fn.name == "f" {
            return fn.body.trailingExpr
        }
        return nil
    }

    @Test("Literal-only expressions fold exactly, beyond 64 bits")
    func foldsExactly() throws {
        #expect(
            try foldedTrailing("(1 << 64) - 1") == .bigIntLit(try #require(LiteralInt.parse("18446744073709551615")))
        )
        #expect(try foldedTrailing("256 >> 1") == .intLit(128))
        #expect(try foldedTrailing("(1 << 100) >> 99") == .intLit(2))
        #expect(try foldedTrailing("-7 / 2", ret: "i64") == .intLit(-3))
        #expect(try foldedTrailing("~0 & 0xFF") == .intLit(255))
        #expect(try foldedTrailing("(1 << 64) > 0", ret: "bool") == .boolLit(true))
        #expect(try foldedTrailing("(1 << 64) == 0", ret: "bool") == .boolLit(false))
    }

    @Test("Constant expressions that cannot be evaluated are errors")
    func rejectsInvalidConstantExpressions() throws {
        #expect(try diagnostics("    1 / 0").contains { $0.contains("division by zero") })
        #expect(try diagnostics("    1 % 0").contains { $0.contains("division by zero") })
        #expect(try diagnostics("    1 << 300").contains { $0.contains("shift amount 300") })
        #expect(try diagnostics("    (1 << 255) * 4").contains { $0.contains("exceeds 256 bits") })
        #expect(throws: ParseError.self) {
            try Parser.parse("mod t\n\nfun f() -> u64 {\n    0x1\(String(repeating: "0", count: 64))\n}\n")
        }
    }

    @Test(
        "A constant that does not fit its use site's type is rejected",
        arguments: [
            "    let x: u8 = 256\n    0",
            "    let x: u32 = -1\n    0",
            "    let x: i32 = -2147483649\n    0",
            "    let x: u64 = 1 << 64\n    0",
            "    let x: u128 = 1 << 128\n    0",
            "    var x: u8 = 0\n    x = 300\n    0",
            "    let k: Span<u8> = [1, 256]\n    0",
            "    1 << 64",
            "    -1",
            "    let c: bool = true\n    c ? 0 : -1",
            "    let x: u8 = 300 +% 1\n    0",
            "    var s: Span<u8> = [0]\n    s[0] = 300\n    0",
            "    let x = 1 << 100\n    0"
        ]
    )
    func rejectsOutOfRange(body: String) throws {
        #expect(try diagnostics(body).contains { $0.contains("does not fit") })
    }

    @Test(
        "A constant operand must fit the other operand's integer type",
        arguments: ["x + 300", "300 - x", "x == 256", "x & 256", "(x as u64) == 1 << 64", "x + (x > 1 ? 300 : x)"]
    )
    func rejectsOutOfRangeOperands(expr: String) throws {
        let diags = try diagnostics("    let _v = \(expr)\n    0", params: "_ x: u8")
        #expect(diags.contains { $0.contains("does not fit") }, "\(diags)")
    }

    @Test(
        "Constants at the edge of their type are accepted",
        arguments: [
            "    let x: u8 = 255\n    0",
            "    let x: i64 = -9223372036854775808\n    0",
            "    let x: u64 = 0xFFFF_FFFF_FFFF_FFFF\n    x",
            "    let x: u128 = (1 << 128) - 1\n    0",
            "    let x: i128 = -(1 << 127)\n    0",
            "    let k: Span<u64> = [0xFFFF_FFFF_FFFF_FFFF, 0]\n    k[0]",
            "    (1 << 64) - 1"
        ]
    )
    func acceptsInRange(body: String) throws {
        #expect(try diagnostics(body).isEmpty)
    }

    @Test("Operand checks leave shift amounts and in-range operands alone")
    func acceptsInRangeOperands() throws {
        // A bitwise operand is a bit pattern: `x & ~1` (`~1` is -2) is a mask.
        let body = "    let _v = x + 255\n    let _w = x << 7\n    let _m = x & ~1\n    0"
        #expect(try diagnostics(body, params: "_ x: u8").isEmpty)
    }

    @Test("Spec clauses reject out-of-range constants that would wrap in SMT")
    func rejectsOutOfRangeSpecConstants() throws {
        let badSpec = """
            proven mod t
            pub fun f(_ x: u8) -> u8
            spec {
                ensures result == 256
            } {
                0
            }
            """
        #expect(Checker.check(try Parser.parse(badSpec)).diagnostics.contains { $0.message.contains("does not fit") })

        let badUntypedCmp = """
            mod t
            fun f(_ c: bool) -> bool {
                (c ? (1 << 100) : 0) == 0
            }
            """
        #expect(
            Checker.check(try Parser.parse(badUntypedCmp)).diagnostics.contains { $0.message.contains("does not fit") }
        )

        let badBranchCast = """
            mod t
            fun f(_ a: u8) -> u16 {
                (a > 0 ? 400 : a) as u16
            }
            """
        #expect(
            Checker.check(try Parser.parse(badBranchCast)).diagnostics.contains { $0.message.contains("does not fit") }
        )

        let badLiteralCast = """
            mod t
            fun f(_ c: bool) -> u8 {
                (c ? (1 << 100) : 0) as u8
            }
            """
        #expect(
            Checker.check(try Parser.parse(badLiteralCast)).diagnostics.contains { $0.message.contains("does not fit") }
        )
    }

    @Test("An enum tag beyond Int64 is an error, not a trap")
    func rejectsHugeEnumTag() throws {
        for tag in ["18446744073709551615", "9223372036854775807"] {
            let src = "mod t\n\nenum E: u8 {\n    case a = \(tag)\n    case b\n}\n"
            let diags = Checker.check(try Parser.parse(src)).diagnostics.map(\.message)
            #expect(diags.contains { $0.contains("outside valid u8 range") })
        }
    }
}
