/// Claim fixture (`@derive(Codable)`): duplicate `@field(1)` tags MUST fail closed in both `al expand` and `al build-obj`.
proven mod fixtures.verify.claims.derive_codable_dup_field

@derive(Codable)
pub struct BadTags {
    @field(1) pub let a: u64
    @field(1) pub let b: u64
}
