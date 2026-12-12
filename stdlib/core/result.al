mod al.std.core.result

/// Standard tagged `Result` enum carrying either a `u64` value (`ok`) or an `i32` POSIX/error code (`err`).
pub enum ResultU64 {
    case ok(u64)
    case err(i32)

    /// Returns `true` when this result holds an `.ok` value.
    pub fun is_ok(self) -> bool {
        switch self {
            case .ok(_) { true }
            case .err(_) { false }
        }
    }

    /// Extracts the `.ok` value or returns `fallback` on `.err`.
    pub fun unwrap_or(self, _ fallback: u64) -> u64 {
        switch self {
            case .ok(v) { v }
            case .err(_) { fallback }
        }
    }

    /// Extracts the `.err` code or returns `0` on `.ok`.
    pub fun error_code(self) -> i32 {
        switch self {
            case .ok(_) { 0 }
            case .err(code) { code }
        }
    }
}

/// Standard tagged `Option` enum carrying either `.some(u64)` or `.none`.
pub enum OptionU64 {
    case some(u64)
    case none

    /// Returns `true` when this option holds `.some`.
    pub fun is_some(self) -> bool {
        switch self {
            case .some(_) { true }
            case .none { false }
        }
    }

    /// Extracts `.some` or returns `fallback` on `.none`.
    pub fun unwrap_or(self, _ fallback: u64) -> u64 {
        switch self {
            case .some(v) { v }
            case .none { fallback }
        }
    }
}

/// Pure-`al` safe checked arithmetic helpers demonstrating postfix `?` propagation.
pub struct CheckedOps {
    /// Checked division returning `.err(-22)` (`EINVAL`) on divide-by-zero.
    pub fun safe_div(_ a: u64, by b: u64) -> ResultU64 {
        if b == 0 { return ResultU64.err(-22) }
        ResultU64.ok(a / b)
    }

    /// Chains two `safe_div` calls using postfix `?` propagation with `defer` cleanup.
    pub fun div_twice(_ a: u64, by b: u64, then c: u64, mut cleaned: Span<u64>) -> ResultU64 {
        defer { cleaned[0] = cleaned[0] +% 1 }
        let q1: u64 = CheckedOps.safe_div(a, by: b)?
        let q2: u64 = CheckedOps.safe_div(q1, by: c)?
        ResultU64.ok(q2)
    }

    /// Option lookup returning `.none` when `idx >= span.len`.
    pub fun safe_get(_ xs: Span<u64>, at idx: usize) -> OptionU64 {
        if idx >= xs.len { return OptionU64.none }
        OptionU64.some(xs[idx])
    }

    /// Sums two optional indices using postfix `?` on `OptionU64`.
    pub fun sum_two(_ xs: Span<u64>, _ i: usize, _ j: usize) -> OptionU64 {
        let a: u64 = CheckedOps.safe_get(xs, at: i)?
        let b: u64 = CheckedOps.safe_get(xs, at: j)?
        OptionU64.some(a +% b)
    }
}

suite "ResultU64, OptionU64 & Postfix ? Error Propagation" {
    test "ResultU64 '?' propagates .ok values, short-circuits .err & executes defer cleanup" {
        var cleaned: Span<u64> = StackBuf.alloc_u64(1); cleaned[0] = 0
        let ok_res: ResultU64 = CheckedOps.div_twice(100, by: 5, then: 2, mut cleaned)
        let err_res: ResultU64 = CheckedOps.div_twice(100, by: 0, then: 2, mut cleaned)
        let err_res2: ResultU64 = CheckedOps.div_twice(100, by: 5, then: 0, mut cleaned)
        ok_res.is_ok()
            && ok_res.unwrap_or(0) == 10
            && !err_res.is_ok()
            && err_res.error_code() == -22
            && !err_res2.is_ok()
            && err_res2.error_code() == -22
            && cleaned[0] == 3
    }

    test "OptionU64 '?' unwraps .some and short-circuits .none cleanly" {
        var xs: Span<u64> = StackBuf.alloc_u64(3)
        xs[0] = 10; xs[1] = 20; xs[2] = 30
        let hit: OptionU64 = CheckedOps.sum_two(xs, 0, 2)
        let miss: OptionU64 = CheckedOps.sum_two(xs, 0, 99)
        hit.is_some() && hit.unwrap_or(0) == 40 && !miss.is_some() && miss.unwrap_or(777) == 777
    }
}
