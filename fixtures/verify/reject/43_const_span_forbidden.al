/// Negative fixture: `static let` of reference/slice type `Span<u8>` is rejected by `ConstCheck`.
proven mod fixtures.verify.reject.const_span_forbidden

pub struct BadConst {
    pub static let raw: Span<u8> = "hi"
}
