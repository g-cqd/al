// Reject (R6-P0-7): a guarded arm (`case .closed if flag`) does NOT unconditionally cover `.closed`!
mod fixtures.verify.reject.switch_exhaust_guarded_arm

pub enum SmallErr {
    case open
    case closed
}

fun failErr() throws(SmallErr) -> u32 {
    throw SmallErr.closed
}

pub fun bad(_ flag: bool) -> u32 {
    do {
        return try failErr()
    } catch e {
        switch e {
            case .open { return 1 }
            case .closed if flag { return 2 }
        }
        0
    }
}
