/// Reject #239: `catch e` switch on a 4-case error enum missing 1 arm (`.timeout`) without `default`.
proven mod fixtures.verify.reject.switch_catch_missing_one_of_four

pub enum NetErr {
    case refused
    case reset
    case eof
    case timeout
}

fun connect() throws(NetErr) -> u32 {
    throw NetErr.timeout
}

pub fun bad() -> u32 {
    do {
        return try connect()
    } catch e {
        switch e {
            case .refused { return 1 }
            case .reset { return 2 }
            case .eof { return 3 }
        }
        0
    }
}
