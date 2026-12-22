/// Negative fixture: module-level constant calls non-const runtime function `runtimeVal()`.
proven mod fixtures.verify.reject.const_non_const_fn_and_dup

private fun runtimeVal() -> u64 {
    42
}

pub let badConst: u64 = runtimeVal()
