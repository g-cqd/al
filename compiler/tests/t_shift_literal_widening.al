/// Regression test for `t643`: bidirectional shift-literal widening (`1 << s` stays `u64`, never truncates to `i32`).
proven mod compiler.tests.t_shift_literal_widening

pub fun shiftByU64(_ s: u64) -> u64
spec { effects no_alloc, no_recursion; requires s < 64 } {
    1 << s
}

pub fun shiftByU32(_ s: u32) -> u64
spec { effects no_alloc, no_recursion; requires s < 64 } {
    1 << s
}

pub fun shiftByU8(_ s: u8) -> u64
spec { effects no_alloc, no_recursion; requires s < 64 } {
    1 << s
}

pub fun shiftMaskU32(_ s: u32) -> u32
spec { effects no_alloc, no_recursion; requires s < 32 } {
    (1 << s) as u32
}

pub fun shiftConst40() -> u64
spec { effects no_alloc, no_recursion } {
    1 << 40
}

test "bidirectional shift-literal widening preserves u64 across u64/u32/u8/const shift counts" {
    let i64v: u64 = 40
    let i32v: u32 = 40
    let i8v: u8 = 40
    let r64: u64 = 1 << i64v
    let r32: u64 = 1 << i32v
    let r8: u64 = 1 << i8v
    let rc: u64 = 1 << 40
    let expected: u64 = 0x100_0000_0000
    expect(r64 == expected && shiftByU64(40) == expected)
    expect(r32 == expected && shiftByU32(40) == expected)
    expect(r8 == expected && shiftByU8(40) == expected)
    expect(rc == expected && shiftConst40() == expected)
    // Narrow u32 destination still yields exact bit mask for 0..31 (incl. bit 31 = 0x8000_0000 without signed i32 UB!)
    let b31: u32 = shiftMaskU32(31)
    let b3: u32 = 1 << (3 as u32)
    expect(b31 == 0x8000_0000 && b3 == 8)
    // High bit 63 shift stays exact in u64
    let b63: u64 = 1 << (63 as u32)
    expect(b63 == 0x8000_0000_0000_0000)
}
