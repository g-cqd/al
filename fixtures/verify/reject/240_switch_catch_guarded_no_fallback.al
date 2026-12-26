/// Reject #240: `catch e` switch with a guarded arm (`case .io if retry`) and no unguarded fallback for `.io`.
proven mod fixtures.verify.reject.switch_catch_guarded_no_fallback

pub enum IoErr {
    case io
    case perm
    case closed
}

fun readData() throws(IoErr) -> u32 {
    throw IoErr.io
}

pub fun bad(_ retry: bool) -> u32 {
    do {
        return try readData()
    } catch e {
        switch e {
            case .io if retry { return 1 }
            case .perm { return 2 }
            case .closed { return 3 }
        }
        0
    }
}
