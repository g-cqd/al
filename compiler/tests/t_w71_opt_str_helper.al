/// Cross-module helper for `t1005` (`String?` & `Struct?` static-method return owner resolution across module boundaries).
proven mod compiler.tests.t_w71_opt_str_helper

use al.std.text.string

/// Sample cross-module value struct returned as `CrossOptPoint?`.
pub struct CrossOptPoint {
    pub let x: i64
    pub let y: i64

    /// Returns `x +% y` (tests cross-module method call on unwrapped `guard let pt = ...`).
    pub fun sum() -> i64 spec { effects no_alloc, no_recursion } {
        self.x +% self.y
    }
}

/// Cross-module factory returning `String?` (SSO, heap, empty, `nil`) and `CrossOptPoint?`.
pub struct CrossOptFactory {
    /// Returns an `11`-byte inline SSO `String?`.
    pub static fun makeOpt() -> String? {
        return "hello_world"
    }

    /// Returns a `36`-byte heap-backed `String?`.
    pub static fun makeHeapOpt() -> String? {
        return "hello_cross_module_heap_string_12345"
    }

    /// Returns an empty `0`-byte SSO `String?`.
    pub static fun makeEmptyOpt() -> String? {
        return ""
    }

    /// Returns `nil` (`String?`).
    pub static fun makeNilOpt() -> String? {
        return nil
    }

    /// Returns a cross-module `CrossOptPoint?` (`some` when `ok`, `nil` otherwise).
    pub static fun makePointOpt(_ ok: bool) -> CrossOptPoint? spec { effects no_alloc, no_recursion } {
        if !ok { return nil }
        CrossOptPoint(x: 7, y: 35)
    }
}
