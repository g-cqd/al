/// Reject fixture: non-exhaustive `switch e` on a `catch e` typed error enum MUST fail closed.
proven mod reject_catch_switch_non_exhaustive

pub enum NetErr: u32 {
    case timeout
    case refused
    case reset
}

pub fun connect(_ ok: bool) throws(NetErr) -> u32 {
    if !ok { throw NetErr.timeout }
    1
}

pub fun handle(_ ok: bool) -> u32 {
    do {
        try connect(ok)
    } catch e {
        switch e {
            case .timeout { 10 }
            case .refused { 20 }
        }
    }
}
