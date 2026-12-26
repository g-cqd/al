/// E2E Regression Suite — First-Class `Simd4<u32>`, `Simd4<f32>`, `Simd2<u64>`, and `Simd16<u8>`
/// Vector Operators (`+`/`+%`, `-`/`-%`, `*`/`*%`, `/`, `&`, `|`, `^`, `~`, `-v`, `<<`, `>>`) & Subscript `v[i]`.
proven mod al.compiler.tests.t_simd_operators

pub fun simd4U32Ops(_ a: Simd4<u32>, _ b: Simd4<u32>) -> Simd4<u32> {
    let s: Simd4<u32> = (a +% b) *% (b -% a)
    let bits: Simd4<u32> = (s ^ a) | (b & (~a))
    (bits << 2) >> 1
}

pub fun simd4F32Ops(_ a: Simd4<f32>, _ b: Simd4<f32>) -> Simd4<f32> {
    let sum: Simd4<f32> = a + b
    let diff: Simd4<f32> = b - a
    let prod: Simd4<f32> = sum * diff
    let quot: Simd4<f32> = prod / b
    return -quot
}

pub fun simd2U64Ops(_ a: Simd2<u64>, _ b: Simd2<u64>) -> Simd2<u64> {
    let s: Simd2<u64> = (a +% b) -% (a & b)
    let x: Simd2<u64> = (s ^ (~b)) | (a << 3)
    x >> 1
}

pub fun simd16U8Ops(_ a: Simd16<u8>, _ b: Simd16<u8>) -> Simd16<u8> {
    let s: Simd16<u8> = (a +% b) -% a
    let m: Simd16<u8> = (s ^ (~b)) & (a | b)
    (m << 1) >> 1
}

test "Simd4<u32> arithmetic, bitwise, shift, unary ~, and lane subscript v[i]" {
    let a: Simd4<u32> = Simd4.make(10, 20, 30, 40)
    let b: Simd4<u32> = Simd4.make(3, 5, 7, 9)
    let addV: Simd4<u32> = a +% b
    let subV: Simd4<u32> = a -% b
    let mulV: Simd4<u32> = a *% b
    let andV: Simd4<u32> = a & b
    let orV: Simd4<u32> = a | b
    let xorV: Simd4<u32> = a ^ b
    let notV: Simd4<u32> = ~a
    let shlV: Simd4<u32> = a << 2
    let shrV: Simd4<u32> = a >> 1

    expect(addV[0] == 13 && addV[1] == 25 && addV[2] == 37 && addV[3] == 49)
    expect(subV[0] == 7 && subV[1] == 15 && subV[2] == 23 && subV[3] == 31)
    expect(mulV[0] == 30 && mulV[1] == 100 && mulV[2] == 210 && mulV[3] == 360)
    expect(andV[0] == 2 && andV[1] == 4 && andV[2] == 6 && andV[3] == 8)
    expect(orV[0] == 11 && orV[1] == 21 && orV[2] == 31 && orV[3] == 41)
    expect(xorV[0] == 9 && xorV[1] == 17 && xorV[2] == 25 && xorV[3] == 33)
    expect(notV[0] == (0xFFFF_FFFF -% 10) && notV[3] == (0xFFFF_FFFF -% 40))
    expect(shlV[0] == 40 && shlV[1] == 80 && shlV[2] == 120 && shlV[3] == 160)
    expect(shrV[0] == 5 && shrV[1] == 10 && shrV[2] == 15 && shrV[3] == 20)

    let combo: Simd4<u32> = simd4U32Ops(b, a)
    expect(combo[0] != 0 && combo[1] != 0)
}

test "Simd4<f32> +, -, *, /, unary -, and lane subscript v[i]" {
    let a: Simd4<f32> = Simd4<f32>.make(2.0, 4.0, 6.0, 8.0)
    let b: Simd4<f32> = Simd4<f32>.make(1.0, 2.0, 3.0, 4.0)
    let addV: Simd4<f32> = a + b
    let subV: Simd4<f32> = a - b
    let mulV: Simd4<f32> = a * b
    let divV: Simd4<f32> = a / b
    let negV: Simd4<f32> = -a

    expect(addV[0] == 3.0 && addV[1] == 6.0 && addV[2] == 9.0 && addV[3] == 12.0)
    expect(subV[0] == 1.0 && subV[1] == 2.0 && subV[2] == 3.0 && subV[3] == 4.0)
    expect(mulV[0] == 2.0 && mulV[1] == 8.0 && mulV[2] == 18.0 && mulV[3] == 32.0)
    expect(divV[0] == 2.0 && divV[1] == 2.0 && divV[2] == 2.0 && divV[3] == 2.0)
    expect(negV[0] == -2.0 && negV[1] == -4.0 && negV[2] == -6.0 && negV[3] == -8.0)

    let r: Simd4<f32> = simd4F32Ops(b, a)
    expect(r[0] == -1.5 && r[1] == -3.0 && r[2] == -4.5 && r[3] == -6.0)
}

test "Simd2<u64> and Simd16<u8> operators and lane subscript v[i]" {
    let a2: Simd2<u64> = Simd2.make(100, 200)
    let b2: Simd2<u64> = Simd2.make(30, 50)
    let add2: Simd2<u64> = a2 +% b2
    let sub2: Simd2<u64> = a2 -% b2
    let and2: Simd2<u64> = a2 & b2
    let or2: Simd2<u64> = a2 | b2
    let xor2: Simd2<u64> = a2 ^ b2
    let not2: Simd2<u64> = ~a2
    let shl2: Simd2<u64> = a2 << 4
    let shr2: Simd2<u64> = a2 >> 2
    expect(add2[0] == 130 && add2[1] == 250)
    expect(sub2[0] == 70 && sub2[1] == 150)
    expect(and2[0] == (100 & 30) && and2[1] == (200 & 50))
    expect(or2[0] == (100 | 30) && or2[1] == (200 | 50))
    expect(xor2[0] == (100 ^ 30) && xor2[1] == (200 ^ 50))
    expect(not2[0] == (0xFFFF_FFFF_FFFF_FFFF -% 100) && not2[1] == (0xFFFF_FFFF_FFFF_FFFF -% 200))
    expect(shl2[0] == 1600 && shl2[1] == 3200)
    expect(shr2[0] == 25 && shr2[1] == 50)
    let c2: Simd2<u64> = simd2U64Ops(a2, b2)
    expect(c2[0] != 0 && c2[1] != 0)

    let a16: Simd16<u8> = Simd16.splat(0x55)
    let b16: Simd16<u8> = Simd16.splat(0x0F)
    let add16: Simd16<u8> = a16 +% b16
    let sub16: Simd16<u8> = a16 -% b16
    let and16: Simd16<u8> = a16 & b16
    let or16: Simd16<u8> = a16 | b16
    let xor16: Simd16<u8> = a16 ^ b16
    let not16: Simd16<u8> = ~a16
    let shl16: Simd16<u8> = b16 << 2
    let shr16: Simd16<u8> = a16 >> 1
    expect(add16[0] == 0x64 && add16[15] == 0x64)
    expect(sub16[0] == 0x46 && sub16[15] == 0x46)
    expect(and16[0] == 0x05 && or16[0] == 0x5F && xor16[0] == 0x5A)
    expect(not16[0] == 0xAA && not16[15] == 0xAA)
    expect(shl16[0] == 0x3C && shr16[0] == 0x2A)
    let c16: Simd16<u8> = simd16U8Ops(a16, b16)
    expect(c16[0] == 0x5F)
}
