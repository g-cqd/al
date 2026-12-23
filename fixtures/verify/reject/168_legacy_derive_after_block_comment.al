/// Negative Soundness Fixture 168: retired legacy `@derive(Equatable)` hidden after a leading
/// block comment (`/* c */ @derive(Equatable)`) MUST still be rejected (Audit P1-1 / 3C).
proven mod fixtures.verify.reject.legacy_derive_after_block_comment

/* c */ @derive(Equatable)
pub struct BadLegacy {
    pub let x: u64
}
