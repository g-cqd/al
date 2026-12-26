/// Reject #251: Struct containing `Secret<u64>` conforming to `: Equatable` / `: Hashable`
/// (CT-6 firewall: short-circuit field equality & public hash leak secret bytes!).
proven mod fixtures.verify.reject.ct_secret_equatable_hashable

pub struct KeyPair: Equatable, Hashable {
    pub let sk: Secret<u64>
    pub let id: u32
}
