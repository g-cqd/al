/// Swift-inspired `ExpressibleBy*Literal` protocol suite enabling any user-defined or stdlib type
/// to be constructed directly from integer, float, boolean, string, array, or dictionary literals
/// with zero dynamic dispatch and full `FormalSAT` contract verification.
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
