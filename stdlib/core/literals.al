/// Swift-inspired `ExpressibleBy*Literal` protocol suite enabling any user-defined or stdlib type
/// to be constructed directly from integer, float, boolean, string, array, or dictionary literals
/// with zero dynamic dispatch and full `FormalSAT` contract verification.
proven mod al.std.core.literals

/// A type that can be initialized directly from an integer literal (`let d: Meters = 250`).
pub protocol ExpressibleByIntegerLiteral {
    fun from_integer_literal(_ value: i64) -> Self
}

/// A type that can be initialized directly from a floating-point literal (`let t: Seconds = 1.5`).
pub protocol ExpressibleByFloatLiteral {
    fun from_float_literal(_ value: f64) -> Self
}

/// A type that can be initialized directly from a boolean literal (`let f: Flag = true`).
pub protocol ExpressibleByBooleanLiteral {
    fun from_boolean_literal(_ value: bool) -> Self
}

/// A type that can be initialized directly from a string literal (`let h: Tag = "abc"`).
pub protocol ExpressibleByStringLiteral {
    fun from_string_literal(_ value: Str) -> Self
}

/// A type that can be initialized directly from an array literal (`var xs: [u64] = [1, 2, 3]`).
pub protocol ExpressibleByArrayLiteral {
    associatedtype ArrayLiteralElement
    fun empty() -> Self
    fun append(mut self, _ element: ArrayLiteralElement)
}

/// A type that can be initialized directly from a dictionary literal (`var m: [u64: u64] = [1: 10]`).
pub protocol ExpressibleByDictionaryLiteral {
    associatedtype Key
    associatedtype Value
    fun empty() -> Self
    fun set(mut self, _ key: Key, _ value: Value)
}
