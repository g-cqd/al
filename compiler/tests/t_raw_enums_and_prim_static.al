/// End-to-end test for primitive static properties (`t594`) and typed raw-value enums (`t601`, BSOTA-12 B2).
proven mod t_raw_enums_and_prim_static

pub enum ByteCode: u8 {
    case nop = 0
    case add = 1
    case sub = 2
    case halt = 255
}

pub enum PortKind: u16 {
    case http = 80, https = 443
    case altHttp = 8080
}

pub enum WireTag: u32 {
    case zeroTag = 0
    case none = 0x10
    case calleeTag = 0x8000_0000
    case nextTag
}

pub enum BigMask: u64 {
    case zeroMask = 0
    case empty = 1
    case highBit = 0x8000_0000_0000_0000
}

pub enum SmallSigned: i8 {
    case zero = 0
    case ok = 1
    case maxPos = 127
}

pub fun c11SmokeCheck() -> i32 {
    let b: ByteCode = ByteCode.halt
    let w: WireTag = WireTag.calleeTag
    let w2: WireTag = WireTag.nextTag
    let m: BigMask = BigMask.highBit
    if (b as u8) != 255 || (w as u32) != 0x8000_0000 || (w2 as u32) != 0x8000_0001 || (m as u64) != 0x8000_0000_0000_0000 {
        return 1
    }
    0
}

test "Zero-import unsigned and signed integer static properties (zero, minValue, maxValue, bitWidth, isSigned)" {
    expect(u8.zero == 0 && u8.minValue == 0 && u8.maxValue == 255 && u8.bitWidth == 8 && !u8.isSigned)
    expect(u16.zero == 0 && u16.minValue == 0 && u16.maxValue == 65_535 && u16.bitWidth == 16 && !u16.isSigned)
    expect(u32.zero == 0 && u32.minValue == 0 && u32.maxValue == 0xFFFF_FFFF && u32.bitWidth == 32 && !u32.isSigned)
    expect(u64.zero == 0 && u64.minValue == 0 && u64.maxValue == 0xFFFF_FFFF_FFFF_FFFF && u64.bitWidth == 64 && !u64.isSigned)
    expect(usize.zero == 0 && usize.minValue == 0 && usize.maxValue == 0xFFFF_FFFF_FFFF_FFFF && usize.bitWidth == 64 && !usize.isSigned)

    expect(i8.zero == 0 && i8.minValue == -128 && i8.maxValue == 127 && i8.bitWidth == 8 && i8.isSigned)
    expect(i16.zero == 0 && i16.minValue == -32_768 && i16.maxValue == 32_767 && i16.bitWidth == 16 && i16.isSigned)
    expect(i32.zero == 0 && i32.minValue == -2_147_483_648 && i32.maxValue == 2_147_483_647 && i32.bitWidth == 32 && i32.isSigned)
    expect(i64.zero == 0 && i64.maxValue == 0x7FFF_FFFF_FFFF_FFFF && i64.minValue < 0 && (i64.minValue as u64) == 0x8000_0000_0000_0000 && i64.bitWidth == 64 && i64.isSigned)
    expect(isize.zero == 0 && isize.maxValue == 0x7FFF_FFFF_FFFF_FFFF && (isize.minValue as u64) == 0x8000_0000_0000_0000 && isize.bitWidth == 64 && isize.isSigned)
}

test "Zero-import f32/f64 static properties (zero, infinity, nan, bitWidth) and lowercase fromBits" {
    let z32: f32 = f32.zero
    let inf32: f32 = f32.infinity
    let nan32: f32 = f32.nan
    expect(z32 == 0.0 && z32.bitPattern == 0 && f32.bitWidth == 32)
    expect(inf32.bitPattern == 0x7F80_0000 && inf32 > 1_000_000.0 && (-inf32) < -1_000_000.0)
    expect(nan32.bitPattern == 0x7FC0_0000 && !(nan32 == nan32))

    let z64: f64 = f64.zero
    let inf64: f64 = f64.infinity
    let nan64: f64 = f64.nan
    expect(z64 == 0.0 && z64.bitPattern == 0 && f64.bitWidth == 64)
    expect(inf64.bitPattern == 0x7FF0_0000_0000_0000 && inf64 > 1_000_000.0 && (-inf64) < -1_000_000.0)
    expect(nan64.bitPattern == 0x7FF8_0000_0000_0000 && !(nan64 == nan64))

    expect(f32.fromBits(0x3F80_0000) == 1.0 && f64.fromBits(0x3FF0_0000_0000_0000) == 1.0)
}

test "Typed raw-value enums (u8/u16/u32/i8) lower .rawValue with exact type and auto-increment" {
    let b: ByteCode = ByteCode.halt
    let rb: u8 = b.rawValue
    expect(rb == 255 && ByteCode.nop.rawValue == 0 && ByteCode.add.rawValue == 1 && ByteCode.sub.rawValue == 2)

    let p: PortKind = PortKind.https
    let rp: u16 = p.rawValue
    expect(rp == 443 && PortKind.http.rawValue == 80 && PortKind.altHttp.rawValue == 8080)

    let w: WireTag = WireTag.calleeTag
    let wz: WireTag = WireTag.zeroTag
    let rw: u32 = w.rawValue
    let wn: WireTag = WireTag.nextTag
    expect(rw == 0x8000_0000 && WireTag.calleeTag.rawValue == 0x8000_0000 && wn.rawValue == 0x8000_0001)
    // t670: full 32/64-bit raw enum runtime equality distinguishes mod-256 colliding cases (`0` vs `0x8000_0000`, `0` vs `0x8000_0000_0000_0000`)!
    expect(w != wz && w == WireTag.calleeTag && wn != w && wz == WireTag.zeroTag)
    let mz: BigMask = BigMask.zeroMask
    let mh: BigMask = BigMask.highBit
    expect(mh != mz && mh == BigMask.highBit && mz == BigMask.zeroMask && BigMask.highBit.rawValue == 0x8000_0000_0000_0000)

    let s: SmallSigned = SmallSigned.maxPos
    let rs: i8 = s.rawValue
    expect(rs == 127 && SmallSigned.ok.rawValue == 1)
}
