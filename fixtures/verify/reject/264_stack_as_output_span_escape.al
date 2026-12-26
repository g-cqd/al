/// Reject #264: `.asOutputSpan()` view projected from a stack-backed buffer wrapper MUST NOT escape its frame (`CH-10-1`).
proven mod fixtures.verify.reject.stack_as_output_span_escape

pub struct ScratchHolder {
    pub let backing: Span<u8>

    pub fun asOutputSpan() -> Span<u8> {
        self.backing
    }
}

pub fun bad() -> Span<u8> {
    var raw = Span<u8>(stack: 32)
    let h = ScratchHolder(backing: raw)
    h.asOutputSpan()
}
