/// Reject #247: `: Codable` struct containing a non-`u8` `Span<i32>` field MUST fail closed.
proven mod fixtures.verify.reject.codable_span_i32_field

pub struct BadWireMsg: Codable {
    pub let vals: Span<i32>
}
