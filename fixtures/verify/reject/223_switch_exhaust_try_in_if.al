// Reject (R6-P0-7): `try` nested inside `if` in a `do` block MUST still infer the error enum for
// `catch e { switch e { ... } }` exhaustiveness checking!
mod fixtures.verify.reject.switch_exhaust_try_in_if

pub enum IoErr {
    case timeout
    case closed
    case reset
}

fun failNow() throws(IoErr) -> u32 {
    throw IoErr.timeout
}

pub fun bad(_ flag: bool) -> u32 {
    do {
        if flag {
            let _v: u32 = try failNow()
        }
        return 0
    } catch e {
        switch e {
            case .timeout { return 1 }
            case .closed { return 2 }
        }
        0
    }
}
