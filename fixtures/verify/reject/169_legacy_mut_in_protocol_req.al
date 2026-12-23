/// Negative Soundness Fixture 169: retired legacy `: mut T` parameter syntax inside a `protocol`
/// requirement signature MUST be rejected by the parser (Audit P1-2 / 3E4).
proven mod fixtures.verify.reject.legacy_mut_in_protocol_req

pub protocol BadMutProto {
    fun step(_ x: mut u64) -> u64
}
