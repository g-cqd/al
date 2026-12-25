/// Reject fixture: `: Codable` MUST refuse structs with duplicate `@field(N)` wire tags.
mod reject_codable_dup_field_tag

pub struct DupWireStruct: Codable {
    @field(2) pub let a: u64
    @field(2) pub let b: u64
}
