/// Reject #248: 3-level nested struct (`OuterA -> MidB -> LeafC` with `Secret<u64>`) conforming to `: Codable`
/// MUST be blocked by the transitive CT-6 secret firewall!
proven mod fixtures.verify.reject.codable_three_level_nested_secret

pub struct LeafC {
    pub let key: Secret<u64>
}

pub struct MidB {
    pub let leaf: LeafC
}

pub struct OuterA: Codable {
    pub let mid: MidB
    pub let version: u32
}
