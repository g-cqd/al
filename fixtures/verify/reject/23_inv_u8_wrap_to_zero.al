/// Negative fixture: `u8` at `255` wraps to `0` under `+%= 1`, breaking `invariant { self.b >= 1 }`.
proven mod fixtures.verify.reject.inv_u8_wrap_to_zero

pub struct NonZeroByte {
    private var b: u8
    invariant { self.b >= 1 }

    pub init() {
        NonZeroByte(b: 255)
    }

    pub mutating fun bump() {
        self.b +%= 1
    }
}
