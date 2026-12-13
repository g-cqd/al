/// Core operator protocols (`Equatable`, `Comparable`, `Hashable`, `Additive`, `Multiplicative`).
///
/// Any struct or enum conforming to these protocols automatically unlocks idiomatic infix operator
/// syntax (`a == b`, `a != b`, `a < b`, `a <= b`, `a > b`, `a >= b`, `a + b`, `a - b`, `a * b`)
/// with zero dynamic dispatch overhead across LLVM, C11, ARM64, x86_64, and WASM.
proven mod al.std.core.ops

/// Value equality protocol (`==`, with automatic derived `!=`).
pub protocol Equatable {
    operator fun ==(self, _ other: Self) -> bool
}

/// Strict total ordering protocol (`<`, with automatic derived `<=`, `>`, `>=`).
pub protocol Comparable: Equatable {
    operator fun <(self, _ other: Self) -> bool
}

/// Deterministic 64-bit value hashing protocol.
pub protocol Hashable: Equatable {
    fun hashValue(self) -> u64
}

/// Additive algebraic group protocol (`+`, `-`).
pub protocol Additive {
    operator fun +(self, _ other: Self) -> Self
    operator fun -(self, _ other: Self) -> Self
}

/// Multiplicative monoid protocol (`*`).
pub protocol Multiplicative {
    operator fun *(self, _ other: Self) -> Self
}

/// Linear resource ownership protocol — automatically invoked at scope exit (`defer { r.release() }`)
/// unless ownership is explicitly returned, moved, or released earlier.
pub protocol Releasable {
    fun release(move self)
}

/// In-place state reset protocol (`arena.reset()`, `ring.reset()`, `vec.reset()`).
pub protocol Resettable {
    fun reset(mut self)
}

/// Zero-allocation empty construction protocol (`let x: T = .()`).
pub protocol EmptyInitializable {
    fun empty() -> Self
}

/// Capacity-reserving construction protocol (`let a = [u8](capacity: 64)`, `let s = String(capacity: 64)`).
pub protocol CapacityInitializable {
    fun create(capacity: usize) -> Self
}
