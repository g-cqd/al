/// Negative Soundness Fixture 172: capturing an unannotated `.rawPtr` local (`let p = s.rawPtr`)
/// across an `async let` boundary MUST be rejected by `al verify` (Audit P0-3 / 2G).
proven mod fixtures.verify.reject.sendable_inferred_rawptr_async

pub fun badRawPtrLocal(_ s: Span<u8>) -> u64 {
    let p = s.rawPtr
    async let r: u64 = {
        p as u64
    }
    await r
}
