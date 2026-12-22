/// Positive Contrast #07: linear resource consumed cleanly across every arm of an exhaustive `switch`.
proven mod fixtures.verify.accept.valid_linear_switch_all_arms

pub linear struct Ticket {
    pub let id: u32
    pub consuming fun close() {}
}

pub fun handleTicket(_ code: u32, consuming _ t: Ticket) -> u32 {
    switch code {
        case 0 {
            t.close()
            1
        }
        case 1 {
            t.close()
            2
        }
        default {
            t.close()
            3
        }
    }
}
