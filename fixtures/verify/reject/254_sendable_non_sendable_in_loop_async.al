/// Reject #254: Non-`Sendable` struct holding `*u8` captured by `async let` inside a `for` loop!
proven mod fixtures.verify.reject.sendable_non_sendable_in_loop_async

pub struct RawView {
    pub let base: *u8
}

pub fun bad(_ v: RawView) -> i64 {
    var total: i64 = 0
    for _i in 0..2 {
        async let job: i64 = {
            let _c: RawView = v
            1
        }
        total +%= await job
    }
    total
}
