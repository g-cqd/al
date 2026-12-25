/// Reject fixture: `: Codable` MUST refuse structs containing `secret` fields (CT-6 firewall).
mod reject_codable_secret_field

pub struct SecretKeyBox: Codable {
    pub let key: secret u64
}
