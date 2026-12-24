/// Negative fixture #188: duplicate `RawRepresentable` discriminant values must be rejected fail-closed.
proven mod fixtures.verify.reject.raw_representable_duplicate_value

pub enum DupCode: RawRepresentable {
    case first = 10
    case second = 10
}

pub fun useDup() -> u32 {
    DupCode.second.rawValue
}
