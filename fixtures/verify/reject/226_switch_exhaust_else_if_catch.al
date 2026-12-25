// Reject (R6-P0-7): non-exhaustive `switch e` hidden inside an `else if` branch of a `catch e` block MUST be caught!
mod fixtures.verify.reject.switch_exhaust_else_if_catch

pub enum NetErr2 {
    case refused
    case timedOut
    case unreachable
}

fun failNet() throws(NetErr2) -> u32 {
    throw NetErr2.unreachable
}

pub fun bad(_ a: bool, _ b: bool) -> u32 {
    do {
        return try failNet()
    } catch e {
        if a {
            return 10
        } else if b {
            switch e {
                case .refused { return 1 }
                case .timedOut { return 2 }
            }
        }
        0
    }
}
