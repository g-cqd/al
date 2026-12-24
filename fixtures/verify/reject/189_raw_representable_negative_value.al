/// Negative fixture #189: negative `RawRepresentable` discriminant values must be rejected fail-closed (not silently zeroed).
proven mod fixtures.verify.reject.raw_representable_negative_value

pub enum NegCode: RawRepresentable {
    case bad = -1
    case zero = 0
}

pub fun useNeg() -> u32 {
    NegCode.bad.rawValue
}
