/// Soundness / Silent-Corruption Challenge (for `al expand` / `@derive(Codable)`):
/// `@field(0)` and `@field(256)` are outside valid Protobuf tag range `1..=255` (`(tag & 0xFF) << 8` wraps `256 -> 0`!).
/// In `al expand`, BOTH silently fall back to field tag `1` instead of failing closed (`rc != 0`).
proven mod fixtures.verify.xfail_gaps.gap_derive_codable_tag_0_and_256

@derive(Codable)
pub struct SilentTagWrap {
    @field(256) pub let a: u64
}
