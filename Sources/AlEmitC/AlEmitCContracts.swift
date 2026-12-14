internal import Contracts

/// Formally verified saturating arithmetic models matching `CEmitter`'s freestanding C11 runtime helpers
/// (`al_u8_add_sat`, `al_u32_add_sat`, `al_u32_sub_sat`).
public enum AlEmitCContracts {
    /// Exact specification of freestanding C11 `al_u8_add_sat(a, b)`.
    @Pure
    @Proof(.realizes, .smt2("c11U8AddSat"))
    @Spec(
        ensures: [
            "result >= a",
            "result >= b",
            "implies(UInt16(a) + UInt16(b) > 255, result == 255)",
            "implies(UInt16(a) + UInt16(b) <= 255, UInt16(result) == UInt16(a) + UInt16(b))"
        ]
    )
    public static func c11U8AddSat(_ a: UInt8, _ b: UInt8) -> UInt8 {
        let sum = UInt16(a) + UInt16(b)
        return sum > 255 ? 255 : UInt8(sum)
    }

    /// Exact specification of freestanding C11 `al_u32_add_sat(a, b)`.
    @Pure
    @Proof(.realizes, .smt2("c11U32AddSat"))
    @Spec(
        ensures: [
            "result >= a",
            "result >= b",
            "implies(UInt64(a) + UInt64(b) > 4294967295, result == 4294967295)",
            "implies(UInt64(a) + UInt64(b) <= 4294967295, UInt64(result) == UInt64(a) + UInt64(b))"
        ]
    )
    public static func c11U32AddSat(_ a: UInt32, _ b: UInt32) -> UInt32 {
        let sum = UInt64(a) + UInt64(b)
        return sum > UInt64(UInt32.max) ? UInt32.max : UInt32(sum)
    }

    /// Exact specification of freestanding C11 `al_u32_sub_sat(a, b)`.
    @Pure
    @Proof(.realizes, .smt2("c11U32SubSat"))
    @Spec(
        ensures: [
            "result <= a",
            "implies(a < b, result == 0)",
            "implies(a >= b, result == a - b)"
        ]
    )
    public static func c11U32SubSat(_ a: UInt32, _ b: UInt32) -> UInt32 {
        a < b ? 0 : (a - b)
    }
}
