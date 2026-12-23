/// Negative Soundness Fixture 170: payload enum conforming to `RawRepresentable` MUST be rejected
/// (auto-synthesis only applies to unit enums) (Audit P1-4 / 3F2).
proven mod fixtures.verify.reject.payload_enum_raw_representable

pub enum BadMsg: RawRepresentable {
    case ping(u64)
    case pong
}
