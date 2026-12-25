// Reject (BSOTA P1-A / CH-11 / t535): IEEE-754 `f32`/`f64` `NaN` fence — guarded float arms
// (`v < 0.0`, `v == 0.0`, `v > 0.0`) are NOT exhaustive without an unguarded `default` arm because `NaN` matches none!
mod fixtures.verify.reject.switch_float_guard_nan

pub fun classify(_ x: f64) -> i64 {
    switch x {
        case v if v < 0.0 { return -1 }
        case v if v == 0.0 { return 0 }
        case v if v > 0.0 { return 1 }
    }
    2
}
