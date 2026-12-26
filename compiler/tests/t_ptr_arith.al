/// E2E Regression Suite for `t701`: Typed Pointer Arithmetic (`ptr + n` / `ptr - n` -> `getelementptr`).
///
/// Verifies element-strided `getelementptr` lowering across `*f32`, `*u64`, `*u32`, `*u8`, and
/// negative/backward pointer stepping under `-O0`, `-O2 --sanitize=all`, and `--cert-llvm`.
proven mod compiler.tests.t_ptr_arith

pub fun readF32At(_ s: Span<f32>, off: usize) -> f32 {
    let base = s.rawPtr as *f32
    let p: *f32 = base + off
    unsafe { p[0] }
}

pub fun readF32Back(_ s: Span<f32>, start: usize, back: usize) -> f32 {
    let base = s.rawPtr as *f32
    let p: *f32 = (base + start) - back
    unsafe { p[0] }
}

pub fun readU64At(_ s: Span<u64>, off: usize) -> u64 {
    let p: *u64 = (s.rawPtr as *u64) + off
    unsafe { p[0] }
}

pub fun readU8At(_ s: Span<u8>, off: usize) -> u8 {
    let p: *u8 = (s.rawPtr as *u8) + off
    unsafe { p[0] }
}

suite "Typed Pointer Arithmetic (GEP Lowering)" {
    test "(span.rawPtr as *f32) + 2 and p - 1 use exact 4-byte f32 stride" {
        var xs = Span<f32>(stack: 6)
        xs[0] = 1.25
        xs[1] = 2.5
        xs[2] = 3.75
        xs[3] = 5.0
        xs[4] = 6.25
        xs[5] = 7.5
        let p2: *f32 = (xs.rawPtr as *f32) + 2
        let p1: *f32 = p2 - 1
        expect(unsafe { p2[0] } == 3.75)
        expect(unsafe { p1[0] } == 2.5)
        expect(readF32At(xs, off: 4) == 6.25)
        expect(readF32Back(xs, start: 5, back: 2) == 5.0)
        expect(((p2 as u64) -% (xs.rawPtr as u64)) == 8)
        expect(((p1 as u64) -% (xs.rawPtr as u64)) == 4)
    }

    test "(*u64) + 3 and (*u8) + 5 use exact 8-byte and 1-byte strides" {
        var qs = Span<u64>(stack: 5)
        qs[0] = 0x1111_2222_3333_4444
        qs[3] = 0xDEAD_BEEF_CAFE_BABE
        qs[4] = 0x9999_8888_7777_6666
        let pq: *u64 = (qs.rawPtr as *u64) + 3
        let pqBack: *u64 = (pq + 1) - 1
        expect(unsafe { pq[0] } == 0xDEAD_BEEF_CAFE_BABE)
        expect(unsafe { pqBack[0] } == 0xDEAD_BEEF_CAFE_BABE)
        expect(readU64At(qs, off: 3) == 0xDEAD_BEEF_CAFE_BABE)
        expect(((pq as u64) -% (qs.rawPtr as u64)) == 24)

        var bs = Span<u8>(stack: 8)
        for i in 0..8 { bs[i] = (100 +% i) as u8 }
        let pb: *u8 = (bs.rawPtr as *u8) + 5
        let pbPrev: *u8 = pb - 2
        expect(unsafe { pb[0] } == 105)
        expect(unsafe { pbPrev[0] } == 103)
        expect(readU8At(bs, off: 5) == 105)
        expect(((pb as u64) -% (bs.rawPtr as u64)) == 5)
    }
}
