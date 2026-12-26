/// Reject #242: `f32` scrutinee switch with guarded range arms and no `default` (`NaN` matches none!).
proven mod fixtures.verify.reject.switch_f32_nan_fence

pub fun signF32(_ x: f32) -> i32 {
    switch x {
        case v if v < 0.0 { return -1 }
        case v if v == 0.0 { return 0 }
        case v if v > 0.0 { return 1 }
    }
    2
}
