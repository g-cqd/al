/// Swift-inspired `ExpressibleBy*Literal` protocol suite enabling any user-defined or stdlib type
/// to be constructed directly from integer, float, boolean, string, array, or dictionary literals
/// with zero dynamic dispatch and full `FormalSAT` contract verification.
///
/// ```al
/// let lbl: LiteralLabel = "Content-Type"
/// expect(lbl.length == 12 && lbl.head == 'C')
/// ```
proven mod al.std.core.literals

/// A type that can be initialized directly from an integer literal (`let d: Meters = 250`).
pub protocol ExpressibleByIntegerLiteral {
    init(integerLiteral value: i64)
}

/// A type that can be initialized directly from a floating-point literal (`let t: Seconds = 1.5`).
pub protocol ExpressibleByFloatLiteral {
    init(floatLiteral value: f64)
}

/// A type that can be initialized directly from a boolean literal (`let f: Flag = true`).
pub protocol ExpressibleByBooleanLiteral {
    init(booleanLiteral value: bool)
}

/// A type that can be initialized directly from a string literal (`let h: Tag = "abc"`).
pub protocol ExpressibleByStringLiteral {
    init(stringLiteral value: Str)
}

/// A type that can be initialized directly from an array literal (`var xs: [u64] = [1, 2, 3]`).
pub protocol ExpressibleByArrayLiteral {
    associatedtype ArrayLiteralElement
    init()
    mutating fun append(_ element: ArrayLiteralElement)
}

/// A type that can be initialized directly from a dictionary literal (`var m: [u64: u64] = [1: 10]`).
pub protocol ExpressibleByDictionaryLiteral {
    associatedtype Key
    associatedtype Value
    init()
    mutating fun set(_ key: Key, _ value: Value)
}

/// A type that can be initialized directly from a `nil` literal (`let x: T? = nil`).
pub protocol ExpressibleByNilLiteral {
    init(nilLiteral: u8)
}

/// A type that can be initialized directly from an interpolated string literal (`"hello \(name)"`).
pub protocol ExpressibleByStringInterpolation: ExpressibleByStringLiteral {
    associatedtype StringInterpolation
    init(stringInterpolation: StringInterpolation)
}

/// Example custom type conforming to [[ExpressibleByStringLiteral]] with O(1) `Span<u8>` length.
private struct LiteralLabel: ExpressibleByStringLiteral {
    let length: usize
    let head: u8

    init(stringLiteral bytes: Span<u8>) {
        Self(length: bytes.count, head: bytes.count > 0 ? bytes[0] : 0)
    }
}

private struct LiteralPair {
    let key: LiteralLabel
    let value: LiteralLabel
}

suite "ExpressibleByStringLiteral Protocol Conformance" {
    test "constructs user types from string literals in bindings and struct initializer fields" {
        let lbl: LiteralLabel = "Content-Type"
        expect(lbl.length == 12 && lbl.head == 'C')
        let pair = LiteralPair(key: "Host", value: "example.com")
        expect(pair.key.length == 4 && pair.key.head == 'H')
        expect(pair.value.length == 11 && pair.value.head == 'e')
    }
}
