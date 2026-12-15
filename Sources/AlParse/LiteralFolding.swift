/// Exact evaluation of literal-only integer expressions (the Go/Zig model). Before type checking, every maximal
/// expression made only of integer literals and integer operators is replaced by its exact value (`256 >> 1` is
/// `128`, never a truncated `0 >> 1`), so every later stage (checker, verifier, code generators) sees one constant
/// and reads it at the width of its use. Range checks against that width happen where the type is known.
///
/// Wrapping (`+%`) and saturating (`+|`) operators are never folded: their result depends on the width of the use
/// site (`250 +| 20` is 255 as a `u8`), so they stay in the tree and are evaluated at that width.
public enum LiteralFolding {
    public struct Failure: Error, Sendable, Equatable {
        public let message: String
    }

    /// Whether `expr` is a literal-only integer expression (folded by `fold`).
    public static func isLiteralOnly(_ expr: Expr) -> Bool {
        switch expr {
            case .intLit, .bigIntLit: return true
            case .unary(.neg, let inner), .unary(.bitNot, let inner): return isLiteralOnly(inner)
            case .binary(let op, let lhs, let rhs): return isFoldable(op) && isLiteralOnly(lhs) && isLiteralOnly(rhs)
            default: return false
        }
    }

    /// The exact value of a literal-only integer expression (`isLiteralOnly(expr)` must hold).
    public static func fold(_ expr: Expr) throws(Failure) -> LiteralInt {
        switch expr {
            case .intLit(let v): return LiteralInt(v)
            case .bigIntLit(let v): return v
            case .unary(.neg, let inner): return try fold(inner).negated()
            case .unary(.bitNot, let inner): return try bounded(try fold(inner).bitNot(), "~")
            case .binary(let op, let lhs, let rhs): return try apply(op, try fold(lhs), try fold(rhs))
            default: throw Failure(message: "not a constant integer expression")
        }
    }

    /// The exact truth value of a comparison of two literal-only integer expressions (`(1 << 64) > 0` is `true`,
    /// never a comparison of truncated operands). `nil` when `expr` is not such a comparison.
    public static func foldComparison(_ expr: Expr) throws(Failure) -> Bool? {
        guard case .binary(let op, let lhs, let rhs) = expr, isLiteralOnly(lhs), isLiteralOnly(rhs) else { return nil }
        let order: (LiteralInt, LiteralInt) -> Bool
        switch op {
            case .eq: order = (==)
            case .ne: order = (!=)
            case .lt: order = (<)
            case .le: order = (<=)
            case .gt: order = (>)
            case .ge: order = (>=)
            default: return nil
        }
        return order(try fold(lhs), try fold(rhs))
    }

    /// A built-in integer type's width and signedness, by name (`u8` ... `u128`, `i8` ... `i128`, `usize`).
    public static func integerType(named name: String) -> (width: Int, signed: Bool)? {
        let widths: [String: (Int, Bool)] = [
            "u8": (8, false), "u16": (16, false), "u32": (32, false), "u64": (64, false), "usize": (64, false),
            "u128": (128, false), "i8": (8, true), "i16": (16, true), "i32": (32, true), "i64": (64, true),
            "i128": (128, true)
        ]
        return widths[name]
    }

    /// The value of an explicit conversion of a constant to an integer type: its two's complement truncated to the
    /// width, as for a typed value (`(0x7FFF_FFFF >> 7) as u8` is 255, `-1 as u64` is `u64.max`).
    public static func converted(_ value: LiteralInt, width: Int, signed: Bool) -> LiteralInt {
        let unsigned = LiteralInt(limbs: value.twosComplement(width: width), isNegative: false)
        guard signed, let half = LiteralInt(Int64(1)).shiftedLeft(width - 1), unsigned >= half,
            let modulus = half.shiftedLeft(1)
        else { return unsigned }
        return unsigned.subtracting(modulus) ?? unsigned  // top bit set: the negative value
    }

    /// The literal form of an exact value: `.intLit` when it fits `Int64`, `.bigIntLit` otherwise.
    public static func literal(_ value: LiteralInt) -> Expr {
        value.int64Value.map { .intLit($0) } ?? .bigIntLit(value)
    }

    private static func isFoldable(_ op: BinaryOp) -> Bool {
        switch op {
            case .add, .sub, .mul, .div, .mod, .bitAnd, .bitOr, .bitXor, .shl, .shr:
                return true
            default:
                return false  // width-dependent (wrapping, saturating) or not integer-valued (comparisons, logic)
        }
    }

    private static func apply(_ op: BinaryOp, _ a: LiteralInt, _ b: LiteralInt) throws(Failure) -> LiteralInt {
        switch op {
            case .add: return try bounded(a.adding(b), "+")
            case .sub: return try bounded(a.subtracting(b), "-")
            case .mul: return try bounded(a.multiplied(by: b), "*")
            case .div, .mod:
                guard let qr = a.quotientAndRemainder(dividingBy: b) else {
                    throw Failure(message: "division by zero in a constant expression")
                }
                return op == .div ? qr.quotient : qr.remainder
            case .bitAnd: return try bounded(a.bitwise(b, &), "&")
            case .bitOr: return try bounded(a.bitwise(b, |), "|")
            case .bitXor: return try bounded(a.bitwise(b, ^), "^")
            case .shl, .shr:
                guard let count = b.int64Value, count >= 0, count <= 256 else {
                    throw Failure(message: "shift amount \(b) is out of range in a constant expression")
                }
                return try bounded(op == .shl ? a.shiftedLeft(Int(count)) : a.shiftedRight(Int(count)), "shift")
            default:
                throw Failure(message: "not a constant integer expression")
        }
    }

    private static func bounded(_ value: LiteralInt?, _ op: String) throws(Failure) -> LiteralInt {
        guard let value else { throw Failure(message: "constant expression ('\(op)') exceeds 256 bits") }
        return value
    }
}
