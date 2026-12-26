/// Reject #241: `catch e` switch with bogus non-existent enum case `.notARealCase` attempting to inflate arm count.
proven mod fixtures.verify.reject.switch_catch_bogus_case_inflate

pub enum AuthErr {
    case expired
    case revoked
    case badSig
}

fun checkToken() throws(AuthErr) -> u32 {
    throw AuthErr.badSig
}

pub fun bad() -> u32 {
    do {
        return try checkToken()
    } catch e {
        switch e {
            case .expired { return 1 }
            case .revoked { return 2 }
            case .notARealCase { return 3 }
        }
        0
    }
}
