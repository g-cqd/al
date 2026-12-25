/// Reject fixture: plain `: Sendable` on a struct with raw pointer `*u8` MUST fail closed (requires `@unchecked Sendable`).
proven mod reject_sendable_raw_ptr_without_unchecked

pub struct UnsafeSendableHandle: Sendable {
    pub let ptr: *u8
}
