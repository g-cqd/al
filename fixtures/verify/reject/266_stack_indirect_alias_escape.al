/// Reject #266: Indirect local alias + subslice chain derived from `Span<u8>(stack: 64)` MUST NOT escape its frame (`CH-10-1`).
proven mod fixtures.verify.reject.stack_indirect_alias_escape

pub fun bad() -> Span<u8> {
    var raw = Span<u8>(stack: 64)
    let sub: Span<u8> = raw[4..32]
    let alias: Span<u8> = sub
    alias
}
