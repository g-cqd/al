// Reject: impure call hidden inside a tuple-literal constant initializer MUST be rejected
// by `ConstCheck` via unified `AstExprWalk.directChildren`.
mod fixtures.verify.reject.const_tuple_cycle

fun runtimeVal() -> u32 { 7 }

pub let badConst: (u32, u32) = (runtimeVal(), 1)
