/// Zero-import end-to-end test for primitive computed properties, methods, and bit constructors (BSOTA-11 P1 / t587).
proven mod t_primitive_props

test "Zero-import integer .popcount, .leadingZeros, .trailingZeros obey exact sub-32-bit widths" {
    // u8: exact 0..8 semantics (including 0 -> leadingZeros=8, trailingZeros=8!)
    let z8: u8 = 0
    let one8: u8 = 1
    let hi8: u8 = 0x80
    let mix8: u8 = 0xA8
    let all8: u8 = 0xFF
    expect(z8.popcount == 0 && z8.leadingZeros == 8 && z8.trailingZeros == 8)
    expect(one8.popcount == 1 && one8.leadingZeros == 7 && one8.trailingZeros == 0)
    expect(hi8.popcount == 1 && hi8.leadingZeros == 0 && hi8.trailingZeros == 7)
    expect(mix8.popcount == 3 && mix8.leadingZeros == 0 && mix8.trailingZeros == 3)
    expect(all8.popcount == 8 && all8.leadingZeros == 0 && all8.trailingZeros == 0)

    // u16: exact 0..16 semantics (including 0 -> leadingZeros=16, trailingZeros=16!)
    let z16: u16 = 0
    let one16: u16 = 1
    let hi16: u16 = 0x8000
    let mix16: u16 = 0x0540
    let all16: u16 = 0xFFFF
    expect(z16.popcount == 0 && z16.leadingZeros == 16 && z16.trailingZeros == 16)
    expect(one16.popcount == 1 && one16.leadingZeros == 15 && one16.trailingZeros == 0)
    expect(hi16.popcount == 1 && hi16.leadingZeros == 0 && hi16.trailingZeros == 15)
    expect(mix16.popcount == 3 && mix16.leadingZeros == 5 && mix16.trailingZeros == 6)
    expect(all16.popcount == 16 && all16.leadingZeros == 0 && all16.trailingZeros == 0)

    // u32: exact 0..32 semantics
    let z32: u32 = 0
    let v32: u32 = 0x0010_0080
    let all32: u32 = 0xFFFF_FFFF
    expect(z32.popcount == 0 && z32.leadingZeros == 32 && z32.trailingZeros == 32)
    expect(v32.popcount == 2 && v32.leadingZeros == 11 && v32.trailingZeros == 7)
    expect(all32.popcount == 32 && all32.leadingZeros == 0 && all32.trailingZeros == 0)

    // u64 & usize: exact 0..64 semantics
    let z64: u64 = 0
    let v64: u64 = 0x0000_0001_0000_0100
    let all64: u64 = 0xFFFF_FFFF_FFFF_FFFF
    let us: usize = 0x1000
    expect(z64.popcount == 0 && z64.leadingZeros == 64 && z64.trailingZeros == 64)
    expect(v64.popcount == 2 && v64.leadingZeros == 31 && v64.trailingZeros == 8)
    expect(all64.popcount == 64 && all64.leadingZeros == 0 && all64.trailingZeros == 0)
    expect(us.popcount == 1 && us.trailingZeros == 12 && us.leadingZeros == 51)
}

test "Zero-import integer .byteSwapped, .rotateLeft, and .rotateRight" {
    let x16: u16 = 0x1234
    expect(x16.byteSwapped == 0x3412)
    expect(x16.byteSwapped.byteSwapped == x16)

    let x32: u32 = 0x1234_5678
    expect(x32.byteSwapped == 0x7856_3412)
    expect(x32.byteSwapped.byteSwapped == x32)
    expect(x32.rotateLeft(0) == x32 && x32.rotateRight(0) == x32)
    expect(x32.rotateLeft(32) == x32 && x32.rotateRight(32) == x32)
    expect(x32.rotateLeft(8) == 0x3456_7812)
    expect(x32.rotateRight(8) == 0x7812_3456)
    expect(x32.rotateLeft(13).rotateRight(13) == x32)

    let x64: u64 = 0x0123_4567_89AB_CDEF
    expect(x64.byteSwapped == 0xEFCD_AB89_6745_2301)
    expect(x64.byteSwapped.byteSwapped == x64)
    expect(x64.rotateLeft(0) == x64 && x64.rotateRight(0) == x64)
    expect(x64.rotateLeft(64) == x64 && x64.rotateRight(64) == x64)
    expect(x64.rotateLeft(16) == 0x4567_89AB_CDEF_0123)
    expect(x64.rotateRight(16) == 0xCDEF_0123_4567_89AB)
    expect(x64.rotateLeft(29).rotateRight(29) == x64)
}

test "Zero-import f32/f64 .abs, .bitPattern, Float32/Float64.fromBits, .floor/.ceil/.trunc/.round/.sqrt" {
    let neg32: f32 = -3.75
    let pos32: f32 = 3.75
    expect(neg32.abs == 3.75 && pos32.abs == 3.75)
    let negZero32: f32 = Float32.fromBits(0x8000_0000)
    expect(negZero32.abs.bitPattern == 0)

    let one32: f32 = Float32.fromBits(0x3F80_0000)
    expect(one32 == 1.0 && one32.bitPattern == 0x3F80_0000 && f32.fromBits(0x3F80_0000) == 1.0)
    let one64: f64 = Float64.fromBits(0x3FF0_0000_0000_0000)
    expect(one64 == 1.0 && one64.bitPattern == 0x3FF0_0000_0000_0000 && f64.fromBits(0x3FF0_0000_0000_0000) == 1.0)

    let a32: f32 = 3.25
    let b32: f32 = -3.25
    expect(a32.trunc() == 3.0 && a32.floor() == 3.0 && a32.ceil() == 4.0)
    expect(b32.trunc() == -3.0 && b32.floor() == -4.0 && b32.ceil() == -3.0)

    let halfEven32: f32 = 2.5
    let halfOdd32: f32 = 3.5
    let negHalf32: f32 = -2.5
    expect(halfEven32.round() == 2.0 && halfOdd32.round() == 4.0 && negHalf32.round() == -2.0)

    let a64: f64 = 7.75
    let b64: f64 = -7.25
    expect(a64.trunc() == 7.0 && a64.floor() == 7.0 && a64.ceil() == 8.0 && a64.round() == 8.0)
    expect(b64.trunc() == -7.0 && b64.floor() == -8.0 && b64.ceil() == -7.0 && b64.round() == -7.0)
    expect((-b64).abs == 7.25 && b64.abs == 7.25)

    let four32: f32 = 4.0
    let nine64: f64 = 9.0
    let two64: f64 = 2.0
    let zf32: f32 = 0.0
    let s2: f64 = two64.sqrt()
    expect(four32.sqrt() == 2.0 && nine64.sqrt() == 3.0 && zf32.sqrt() == 0.0)
    expect(s2 > 1.41421356237 && s2 < 1.41421356238)
    let negSqrt: f32 = (-1.0 as f32).sqrt()
    expect((negSqrt.bitPattern & 0x7F80_0000) == 0x7F80_0000 && (negSqrt.bitPattern & 0x007F_FFFF) != 0)
}
