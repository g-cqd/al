/// Reject #252: Linear value consumed inside an `if` branch AND consumed again on fallthrough (double consume!).
proven mod fixtures.verify.reject.linear_if_plus_fallthrough_double_consume

pub linear struct Fd {
    pub let raw: u32
    pub consuming fun close() {}
}

pub fun bad(consuming _ fd: Fd, _ flag: bool) {
    if flag {
        fd.close()
    }
    fd.close()
}
