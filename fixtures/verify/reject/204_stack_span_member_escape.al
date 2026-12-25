/// Reject fixture: returning a stack-backed `Span` extracted via struct field `w.sp` MUST fail closed.
proven mod reject_stack_span_member_escape

pub struct BufWrap {
    pub let sp: Span<u8>
}

pub fun escapeMember() -> Span<u8> {
    var local = Span<u8>(stack: 8)
    let w = BufWrap(sp: local)
    w.sp
}
