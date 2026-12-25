// Reject (R6-P0-7): a bogus pattern (`case .nonexistent`) MUST NOT inflate the covered case count!
mod fixtures.verify.reject.switch_exhaust_bogus_case_name

pub enum TwoErr {
    case alpha
    case beta
}

fun failTwo() throws(TwoErr) -> u32 {
    throw TwoErr.beta
}

pub fun bad() -> u32 {
    do {
        return try failTwo()
    } catch e {
        switch e {
            case .alpha { return 1 }
            case .nonexistent { return 2 }
        }
        0
    }
}
