// style:disable:file lint naming_convention -- SIMD intrinsic names (`all_zero`, `any_nonzero`, `reduce_add`, `rotate_lanes`, `pmull_hi`) match compiler intrinsics verbatim
/// Hardware 128-bit SIMD vector intrinsics (`Simd2`, `Simd4`, `Simd16`), bit-manipulation (`Bits`), and IEEE-754 math (`Math`).
proven mod al.std.intrinsics.simd

/// 128-bit hardware SIMD vector of two `u64` lanes (`<2 x i64>`).
///
/// Lowers directly to Apple Silicon NEON + ARMv8.2 SHA3 (`UMULL.2D`, `XAR`, `EOR3`, `PMULL`), x86-64 SSE/AVX2, and WASM `v128`.
///
/// ```al
/// let a: Simd2<u64> = Simd2<u64>.splat(0x0123_4567_89AB_CDEF)
/// let b: Simd2<u64> = Simd2<u64>.splat(0x0000_0000_0000_000F)
/// a.xar(b, 0).lane(0) == 0x0123_4567_89AB_CDE0
/// ```
pub struct Simd2<T> {
    /// Broadcasts scalar `value` across both 64-bit lanes.
    pub native "intrinsic" static fun splat(_ value: T) -> Simd2<T>

    /// Constructs a 2-lane vector from explicit lane values `(a, b)`.
    pub native "intrinsic" static fun make(_ a: T, _ b: T) -> Simd2<T>

    /// Loads 2 contiguous lanes (`128` bits) starting at `buf[offset]`.
    pub native "intrinsic" static fun load(_ buf: Span<T>, at offset: usize) -> Simd2<T>

    /// Stores 2 lanes into `buf[offset ..< offset + 2]`.
    pub native "intrinsic" fun store(buf: inout Span<T>, at offset: usize)

    /// Extracts the scalar element at constant lane `index` (`0` or `1`).
    pub native "intrinsic" fun lane(_ index: usize) -> T

    /// Lane-wise wrapping addition.
    pub native "intrinsic" fun add(_ other: Simd2<T>) -> Simd2<T>

    /// Lane-wise wrapping subtraction.
    pub native "intrinsic" fun sub(_ other: Simd2<T>) -> Simd2<T>

    /// Lane-wise multiplication (`Simd2<f64>`).
    pub native "intrinsic" fun mul(_ other: Simd2<T>) -> Simd2<T>

    /// Lane-wise IEEE-754 division (`Simd2<f64>`).
    pub native "intrinsic" fun div(_ other: Simd2<T>) -> Simd2<T>

    /// Lane-wise bitwise XOR.
    pub native "intrinsic" fun xor(_ other: Simd2<T>) -> Simd2<T>

    /// Lane-wise bitwise AND.
    pub native "intrinsic" fun and(_ other: Simd2<T>) -> Simd2<T>

    /// Lane-wise bitwise OR.
    pub native "intrinsic" fun or(_ other: Simd2<T>) -> Simd2<T>

    /// Lane-wise left shift by `bits & 63`.
    pub native "intrinsic" fun shl(_ bits: u64) -> Simd2<T>

    /// Lane-wise logical right shift by `bits & 63`.
    pub native "intrinsic" fun shr(_ bits: u64) -> Simd2<T>

    /// Interleaves low 64-bit lanes `(self[0], other[0])` (`ZIP1.2D`).
    pub native "intrinsic" fun zip_lo(_ other: Simd2<T>) -> Simd2<T>

    /// Interleaves high 64-bit lanes `(self[1], other[1])` (`ZIP2.2D`).
    pub native "intrinsic" fun zip_hi(_ other: Simd2<T>) -> Simd2<T>

    /// Zero-cost register bitcast `<2 x i64>` -> `<4 x i32>`.
    pub native "intrinsic" fun as_simd4() -> Simd4<u32>

    /// Widening unsigned multiply-accumulate of low `u32` lanes (`self + umull_lo(a, b)` -> NEON `UMLAL.2D`).
    pub native "intrinsic" fun umlal_lo(_ a: Simd4<u32>, _ b: Simd4<u32>) -> Simd2<u64>

    /// Widening unsigned multiply-accumulate of high `u32` lanes (`self + umull_hi(a, b)` -> NEON `UMLAL2.2D`).
    pub native "intrinsic" fun umlal_hi(_ a: Simd4<u32>, _ b: Simd4<u32>) -> Simd2<u64>

    /// 2-lane RFC 9106 BlaMka multiply-add (`a + b + 2 * lo32(a) * lo32(b)`) emitting NEON `UMULL.2D`.
    pub native "intrinsic" fun blamka(_ b: Simd2<u64>) -> Simd2<u64>

    /// Fused XOR-and-rotate-right emitting ARMv8.2 SHA3 `@llvm.aarch64.crypto.xar` (`XAR`).
    pub native "intrinsic" fun xar(_ b: Simd2<u64>, _ rot: u64) -> Simd2<u64>

    /// 3-way fused XOR emitting ARMv8.2 SHA3 `@llvm.aarch64.crypto.eor3u.v2i64` (`EOR3`).
    pub native "intrinsic" fun eor3(_ b: Simd2<u64>, _ c: Simd2<u64>) -> Simd2<u64>

    /// Carryless 64×64 -> 128-bit polynomial multiplication of low lanes (`PMULL` / `PCLMULQDQ`).
    pub native "intrinsic" fun pmull(_ b: Simd2<u64>) -> Simd2<u64>

    /// Carryless 64×64 -> 128-bit polynomial multiplication of high lanes (`PMULL2` / `PCLMULQDQ`).
    pub native "intrinsic" fun pmull_hi(_ b: Simd2<u64>) -> Simd2<u64>

    /// ARMv8.2 SHA-512 hash update part 1 (`SHA512H`: `w + Sigma1/Ch` for 2 rounds).
    pub native "intrinsic" fun sha512h(_ fg: Simd2<u64>, _ de: Simd2<u64>) -> Simd2<u64>

    /// ARMv8.2 SHA-512 hash update part 2 (`SHA512H2`: `t1 + Sigma0/Maj` for 2 rounds).
    pub native "intrinsic" fun sha512h2(_ cb: Simd2<u64>, _ ab: Simd2<u64>) -> Simd2<u64>

    /// ARMv8.2 SHA-512 message schedule update 0 (`SHA512SU0`).
    pub native "intrinsic" fun sha512su0(_ w1: Simd2<u64>) -> Simd2<u64>

    /// ARMv8.2 SHA-512 message schedule update 1 (`SHA512SU1`).
    pub native "intrinsic" fun sha512su1(_ w7: Simd2<u64>, _ w9_10: Simd2<u64>) -> Simd2<u64>

    /// Horizontal wrapping sum across both lanes.
    pub native "intrinsic" fun reduce_add() -> T

    /// Horizontal bitwise OR across both lanes.
    pub native "intrinsic" fun reduce_or() -> T

    /// Horizontal bitwise XOR across both lanes.
    pub native "intrinsic" fun reduce_xor() -> T

    /// Returns `true` when all lanes are zero.
    pub native "intrinsic" fun all_zero() -> bool

    /// Returns `true` when any lane is non-zero.
    pub native "intrinsic" fun any_nonzero() -> bool
}

/// 128-bit hardware SIMD vector of four `u32` or `f32` lanes (`<4 x i32>` / `<4 x float>`),
/// with hardware `fma(b, c)` lowering to NEON `FMLA.4S` and ARMv8 SHA-256 vector ops.
pub struct Simd4<T> {
    /// Broadcasts scalar `value` across all 4 lanes.
    pub native "intrinsic" static fun splat(_ value: T) -> Simd4<T>

    /// Constructs a 4-lane vector from `(a, b, c, d)`.
    pub native "intrinsic" static fun make(_ a: T, _ b: T, _ c: T, _ d: T) -> Simd4<T>

    /// Loads 4 contiguous lanes starting at `buf[offset]`.
    pub native "intrinsic" static fun load(_ buf: Span<T>, at offset: usize) -> Simd4<T>

    /// Stores 4 lanes into `buf[offset ..< offset + 4]`.
    pub native "intrinsic" fun store(buf: inout Span<T>, at offset: usize)

    /// Extracts the scalar element at lane `index` (`0..3`).
    pub native "intrinsic" fun lane(_ index: usize) -> T

    /// Lane-wise addition.
    pub native "intrinsic" fun add(_ other: Simd4<T>) -> Simd4<T>

    /// Lane-wise subtraction.
    pub native "intrinsic" fun sub(_ other: Simd4<T>) -> Simd4<T>

    /// Lane-wise multiplication.
    pub native "intrinsic" fun mul(_ other: Simd4<T>) -> Simd4<T>

    /// Lane-wise floating-point division (`FDIV.4S` / `VDIVPS` / `f32x4.div`).
    pub native "intrinsic" fun div(_ other: Simd4<T>) -> Simd4<T>

    /// Lane-wise floating-point square root (`FSQRT.4S` / `VSQRTPS` / `f32x4.sqrt`).
    pub native "intrinsic" fun sqrt() -> Simd4<T>

    /// Lane-wise minimum (`FMINNM.4S` / `UMIN.4S`).
    pub native "intrinsic" fun min(_ other: Simd4<T>) -> Simd4<T>

    /// Lane-wise maximum (`FMAXNM.4S` / `UMAX.4S`).
    pub native "intrinsic" fun max(_ other: Simd4<T>) -> Simd4<T>

    /// Lane-wise bitwise XOR.
    pub native "intrinsic" fun xor(_ other: Simd4<T>) -> Simd4<T>

    /// Lane-wise bitwise AND.
    pub native "intrinsic" fun and(_ other: Simd4<T>) -> Simd4<T>

    /// Lane-wise left shift by `bits & 31` (`SHL.4S`).
    pub native "intrinsic" fun shl(_ bits: u32) -> Simd4<T>

    /// Lane-wise logical right shift by `bits & 31` (`USHR.4S`).
    pub native "intrinsic" fun shr(_ bits: u32) -> Simd4<T>

    /// Interleaves low 32-bit lanes `(self[0], other[0], self[1], other[1])` (`ZIP1.4S`).
    pub native "intrinsic" fun zip_lo(_ other: Simd4<T>) -> Simd4<T>

    /// Interleaves high 32-bit lanes `(self[2], other[2], self[3], other[3])` (`ZIP2.4S`).
    pub native "intrinsic" fun zip_hi(_ other: Simd4<T>) -> Simd4<T>

    /// Widening unsigned multiply of low lanes `(0, 1)`: `u32 x u32 -> Simd2<u64>` (`UMULL.2D`).
    pub native "intrinsic" fun umull_lo(_ other: Simd4<u32>) -> Simd2<u64>

    /// Widening unsigned multiply of high lanes `(2, 3)`: `u32 x u32 -> Simd2<u64>` (`UMULL2.2D`).
    pub native "intrinsic" fun umull_hi(_ other: Simd4<u32>) -> Simd2<u64>

    /// Zero-cost register bitcast `<4 x i32>` -> `<2 x i64>`.
    pub native "intrinsic" fun as_simd2() -> Simd2<u64>

    /// Zero-cost register bitcast `<4 x i32>` -> `<16 x i8>`.
    pub native "intrinsic" fun as_simd16() -> Simd16<u8>

    /// Lane-wise left rotation by `bits`.
    pub native "intrinsic" fun rotl(_ bits: u32) -> Simd4<T>

    /// Rotates the 4 vector lanes by `shift` positions (`0..3`).
    pub native "intrinsic" fun rotate_lanes(_ shift: u32) -> Simd4<T>

    /// Fused multiply-add (`a * b + c`) lowering to `@llvm.fma.v4f32` -> Apple Silicon NEON `FMLA.4S` / AVX2 `VFMADD231PS`.
    pub native "intrinsic" fun fma(_ b: Simd4<f32>, _ c: Simd4<f32>) -> Simd4<f32>

    /// Byte-swaps every 32-bit lane (`REV32.16B`).
    pub native "intrinsic" fun bswap() -> Simd4<u32>

    /// ARMv8 SHA-256 message schedule update 0 (`SHA256SU0`).
    pub native "intrinsic" fun sha256su0(_ w1: Simd4<u32>) -> Simd4<u32>

    /// ARMv8 SHA-256 message schedule update 1 (`SHA256SU1`).
    pub native "intrinsic" fun sha256su1(_ w2: Simd4<u32>, _ w3: Simd4<u32>) -> Simd4<u32>

    /// ARMv8 SHA-256 hash update part 1 (`SHA256H`).
    pub native "intrinsic" fun sha256h(_ state2: Simd4<u32>, _ wk: Simd4<u32>) -> Simd4<u32>

    /// ARMv8 SHA-256 hash update part 2 (`SHA256H2`).
    pub native "intrinsic" fun sha256h2(_ state1: Simd4<u32>, _ wk: Simd4<u32>) -> Simd4<u32>

    /// Horizontal sum across all 4 lanes.
    pub native "intrinsic" fun reduce_add() -> T

    /// Returns `true` when all 4 lanes are zero.
    pub native "intrinsic" fun all_zero() -> bool

    /// Returns `true` when any lane is non-zero.
    pub native "intrinsic" fun any_nonzero() -> bool
}

/// 128-bit hardware SIMD vector of sixteen `u8` lanes (`<16 x i8>`), ideal for byte scanning, UTF-8 fast paths, and AES.
///
/// ```al
/// let bytes: Span<u8> = [0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4A, 0x4B, 0x4C, 0x4D, 0x4E, 0x4F, 0x50]
/// Simd16<u8>.load(bytes, at: 0).and(Simd16<u8>.splat(0x80)).all_zero()
/// ```
pub struct Simd16<T> {
    /// Broadcasts `byte` across all 16 lanes of a 128-bit vector.
    pub native "intrinsic" static fun splat(_ byte: T) -> Simd16<T>

    /// Loads 16 contiguous bytes starting at `buf[offset]`.
    pub native "intrinsic" static fun load(_ buf: Span<T>, at offset: usize) -> Simd16<T>

    /// Stores 16 bytes into `buf[offset ..< offset + 16]`.
    pub native "intrinsic" fun store(buf: inout Span<T>, at offset: usize)

    /// Extracts the byte at lane `index` (`0..15`).
    pub native "intrinsic" fun lane(_ index: usize) -> T

    /// Lane-wise bitwise AND.
    pub native "intrinsic" fun and(_ other: Simd16<T>) -> Simd16<T>

    /// Lane-wise bitwise OR.
    pub native "intrinsic" fun or(_ other: Simd16<T>) -> Simd16<T>

    /// Lane-wise bitwise XOR.
    pub native "intrinsic" fun xor(_ other: Simd16<T>) -> Simd16<T>

    /// Returns `true` when all 16 lanes are `0` (horizontal vector OR reduction).
    pub native "intrinsic" fun all_zero() -> bool

    /// Returns `true` when any of the 16 lanes is non-zero.
    pub native "intrinsic" fun any_nonzero() -> bool

    /// Packs the most-significant bit of each of the 16 byte lanes into a 16-bit bitmask (`PMOVMSKB` / NEON bitmask).
    pub native "intrinsic" fun movemask() -> u32

    /// 16-byte vector table lookup (`TBL.16B` / `PSHUFB`).
    pub native "intrinsic" fun tbl(_ indices: Simd16<u8>) -> Simd16<u8>

    /// Zero-cost register bitcast `<16 x i8>` -> `<4 x i32>`.
    pub native "intrinsic" fun as_simd4() -> Simd4<u32>

    /// ARMv8.2-A hardware AES single-round encryption (`AESE`: AddRoundKey + SubBytes + ShiftRows).
    pub native "intrinsic" fun aese(_ roundKey: Simd16<u8>) -> Simd16<u8>

    /// ARMv8.2-A hardware AES single-round decryption (`AESD`: AddRoundKey + InvSubBytes + InvShiftRows).
    pub native "intrinsic" fun aesd(_ roundKey: Simd16<u8>) -> Simd16<u8>

    /// ARMv8.2-A hardware AES MixColumns (`AESMC`).
    pub native "intrinsic" fun aesmc() -> Simd16<u8>

    /// ARMv8.2-A hardware AES InvMixColumns (`AESIMC`).
    pub native "intrinsic" fun aesimc() -> Simd16<u8>

    /// Packs MSB masks of 4 × 16-byte vectors (`self`, `b`, `c`, `d`) into a 64-bit bitmask (`u64`).
    pub native "intrinsic" fun movemask64(_ b: Simd16<u8>, _ c: Simd16<u8>, _ d: Simd16<u8>) -> u64
}

/// 128-bit hardware SIMD vector of eight `u16` lanes (`<8 x i16>`, BSOTA-11 `IDX-C4` / `t611`).
/// Compiler lowers `Simd8<u16>` via `Simd8__{splat,make,lane,add,sub,mul,and,or,xor}` & `LlvmTy.simd8U16()` (`id=51`).
pub struct Simd8<T> {
    pub let lo: u64
    pub let hi: u64
}

/// Hardware bit-manipulation intrinsics lowering to `@llvm.cttz`, `@llvm.ctlz`, `@llvm.ctpop`, `@llvm.bswap`, `@llvm.fshl`, `@llvm.fshr`, and ARM64 `PMULL`.
pub struct Bits {
    /// Counts trailing zero bits in a 32-bit unsigned integer (`CTZ` / `TZCNT` / `i32.ctz`).
    pub native "intrinsic" static fun trailingZeros32(_ x: u32) -> u32
    /// Counts leading zero bits in a 32-bit unsigned integer (`CLZ` / `LZCNT` / `i32.clz`).
    pub native "intrinsic" static fun leadingZeros32(_ x: u32) -> u32
    /// Counts set `1` bits in a 32-bit unsigned integer (`CNT` / `POPCNT` / `i32.popcnt`).
    pub native "intrinsic" static fun popcount32(_ x: u32) -> u32
    /// Reverses the byte order of a 32-bit unsigned integer (`REV` / `BSWAP`).
    pub native "intrinsic" static fun byteSwap32(_ x: u32) -> u32
    /// Rotates a 32-bit unsigned integer left by `bits` (`0..31`).
    pub native "intrinsic" static fun rotateLeft32(_ x: u32, _ bits: u32) -> u32
    /// Rotates a 32-bit unsigned integer right by `bits` (`0..31`).
    pub native "intrinsic" static fun rotateRight32(_ x: u32, _ bits: u32) -> u32
    /// Counts trailing zero bits in a 64-bit unsigned integer (`CTZ` / `TZCNT`).
    pub native "intrinsic" static fun trailingZeros64(_ x: u64) -> u64
    /// Counts leading zero bits in a 64-bit unsigned integer (`CLZ` / `LZCNT`).
    pub native "intrinsic" static fun leadingZeros64(_ x: u64) -> u64
    /// Counts set `1` bits in a 64-bit unsigned integer (`CNT` / `POPCNT`).
    pub native "intrinsic" static fun popcount64(_ x: u64) -> u64
    /// Reverses the byte order of a 64-bit unsigned integer (`REV` / `BSWAP`).
    pub native "intrinsic" static fun byteSwap64(_ x: u64) -> u64
    /// Rotates a 64-bit unsigned integer left by `bits` (`0..63`).
    pub native "intrinsic" static fun rotateLeft64(_ x: u64, _ bits: u64) -> u64
    /// Rotates a 64-bit unsigned integer right by `bits` (`0..63`).
    pub native "intrinsic" static fun rotateRight64(_ x: u64, _ bits: u64) -> u64
    /// Low 64 bits of carry-less polynomial multiplication `a ⊗ b` over `GF(2)[x]` (`PMULL` / `PCLMULQDQ`).
    pub native "intrinsic" static fun clmul64(_ a: u64, _ b: u64) -> u64
}

/// Hardware IEEE-754 floating-point intrinsics lowering to `@llvm.fma`, `@llvm.sqrt`, and ARM64 `FCVT`.
pub struct Math {
    /// Single-precision fused multiply-add `a * b + c` with single IEEE-754 rounding (`FMADD`).
    pub native "intrinsic" static fun fma32(_ a: f32, _ b: f32, _ c: f32) -> f32
    /// Single-precision hardware square root (`FSQRT`).
    pub native "intrinsic" static fun sqrt32(_ x: f32) -> f32
    /// Double-precision fused multiply-add `a * b + c` with single IEEE-754 rounding (`FMADD`).
    pub native "intrinsic" static fun fma64(_ a: f64, _ b: f64, _ c: f64) -> f64
    /// Double-precision hardware square root (`FSQRT`).
    pub native "intrinsic" static fun sqrt64(_ x: f64) -> f64
    /// Hardware floor (`f32`/`f64`, `FRINTM`/`VROUNDSS`/`f32.floor`).
    pub native "intrinsic" static fun floor32(_ x: f32) -> f32
    pub native "intrinsic" static fun floor64(_ x: f64) -> f64
    /// Hardware ceiling (`f32`/`f64`, `FRINTP`/`VROUNDSS`/`f32.ceil`).
    pub native "intrinsic" static fun ceil32(_ x: f32) -> f32
    pub native "intrinsic" static fun ceil64(_ x: f64) -> f64
    /// Hardware truncate toward zero (`f32`/`f64`, `FRINTZ`/`VROUNDSS`/`f32.trunc`).
    pub native "intrinsic" static fun trunc32(_ x: f32) -> f32
    pub native "intrinsic" static fun trunc64(_ x: f64) -> f64
    /// Hardware round-to-nearest-even (`f32`/`f64`, `FRINTN`/`VROUNDSS`/`f32.nearest`).
    pub native "intrinsic" static fun round32(_ x: f32) -> f32
    pub native "intrinsic" static fun round64(_ x: f64) -> f64
    /// Hardware IEEE-754 absolute value (`f32`/`f64`, `FABS`/`f32.abs`).
    pub native "intrinsic" static fun abs32(_ x: f32) -> f32
    pub native "intrinsic" static fun abs64(_ x: f64) -> f64
    /// Hardware IEEE-754 binary16 bit pattern -> `f32` (`FCVT s, h`).
    pub native "intrinsic" static fun f16BitsToF32(_ bits: u16) -> f32
    /// Hardware `f32` -> IEEE-754 binary16 bit pattern (`FCVT h, s`).
    pub native "intrinsic" static fun f32ToF16Bits(_ v: f32) -> u16
    /// Hardware 1-cycle IEEE-754 `f32` -> raw `u32` bit pattern (`FMOV w, s`).
    pub native "intrinsic" static fun f32ToBits(_ v: f32) -> u32
    /// Hardware 1-cycle raw `u32` bit pattern -> IEEE-754 `f32` (`FMOV s, w`).
    pub native "intrinsic" static fun bitsToF32(_ bits: u32) -> f32
    /// Hardware 1-cycle IEEE-754 `f64` -> raw `u64` bit pattern (`FMOV x, d`).
    pub native "intrinsic" static fun f64ToBits(_ v: f64) -> u64
    /// Hardware 1-cycle raw `u64` bit pattern -> IEEE-754 `f64` (`FMOV d, x`).
    pub native "intrinsic" static fun bitsToF64(_ bits: u64) -> f64
}

/// Convenience namespace exposing `Simd.clmul64` for branchless SIMD prefix-XOR JSON/CRC scanning.
pub struct Simd {
    /// Low 64 bits of carry-less polynomial multiplication `a ⊗ b` over `GF(2)[x]` (`PMULL` / `PCLMULQDQ`).
    pub static fun clmul64(_ a: u64, _ b: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        Bits.clmul64(a, b)
    }
}

suite "al.std.intrinsics.simd — Hardware Bit, Float, FP16, Carry-Less Mul & Vector Intrinsics" {
    test "Bits ctz/clz/popcnt/clmul64, Math fma/sqrt/f16/bitcasts, and Simd4/Simd2/Simd4F32 obey algebraic laws" {
        expect(Bits.trailingZeros32(0x0010_0000) == 20 && Bits.leadingZeros32(0x0010_0000) == 11 && Bits.popcount32(0xA5A5_5A5A) == 16)
        expect(Bits.trailingZeros64(0x0000_0100_0000_0000) == 40 && Bits.leadingZeros64(0x0000_0100_0000_0000) == 23 && Bits.popcount64(0xFFFF_0000_AAAA_5555) == 32)
        expect(Bits.byteSwap32(0x1234_5678) == 0x7856_3412 && Bits.byteSwap64(0x0102_0304_0506_0708) == 0x0807_0605_0403_0201)
        expect(Bits.rotateLeft32(0x1234_5678, 8) == 0x3456_7812 && Bits.rotateRight32(0x1234_5678, 8) == 0x7812_3456)
        expect(Bits.rotateLeft64(0x0123_4567_89AB_CDEF, 8) == 0x2345_6789_ABCD_EF01 && Bits.rotateRight64(0x0123_4567_89AB_CDEF, 8) == 0xEF01_2345_6789_ABCD)

        // GF(2)[x] distributivity: clmul(a, b ^ c) == clmul(a, b) ^ clmul(a, c) & prefix-XOR identity with ~0
        let a: u64 = 0x1357_9BDF_2468_ACE0
        let b: u64 = 0x0F0F_3333_5555_1111
        let c: u64 = 0xDEAD_BEEF_CAFE_BABE
        expect(Simd.clmul64(a, b ^ c) == (Simd.clmul64(a, b) ^ Simd.clmul64(a, c)))
        expect(Simd.clmul64(0x0000_0000_0000_0005, 0xFFFF_FFFF_FFFF_FFFF) == 0x0000_0000_0000_0003)

        // IEEE-754 FMA, sqrt, FP16 round-trip, and exact bit-pattern casts
        let fv = Simd4<f32>.make(4.0, 9.0, 16.0, 25.0)
        let fv2 = Simd4<f32>.make(10.0, 2.0, 20.0, 1.0)
        let fsq: Simd4<f32> = fv.sqrt()
        let fdv: Simd4<f32> = fv.div(fsq)
        let fmn: Simd4<f32> = fv.min(fv2)
        let fmx: Simd4<f32> = fv.max(fv2)
        expect(fsq.lane(0) == 2.0 && fsq.lane(3) == 5.0 && fdv.lane(1) == 3.0 && fdv.lane(2) == 4.0)
        expect(fmn.lane(0) == 4.0 && fmn.lane(1) == 2.0 && fmx.lane(0) == 10.0 && fmx.lane(3) == 25.0)
        expect(Math.fma32(2.0, 3.0, 4.0) == 10.0 && Math.sqrt32(9.0) == 3.0)
        expect(Math.fma64(2.5, 4.0, 1.5) == 11.5 && Math.sqrt64(16.0) == 4.0)
        expect(Math.floor32(-1.25) == -2.0 && Math.ceil32(1.25) == 2.0 && Math.trunc32(-1.75) == -1.0)
        expect(Math.round32(2.5) == 2.0 && Math.abs32(-3.5) == 3.5)
        expect(Math.floor64(-1.25) == -2.0 && Math.ceil64(1.25) == 2.0 && Math.trunc64(-1.75) == -1.0)
        expect(Math.round64(2.5) == 2.0 && Math.abs64(-3.5) == 3.5)
        let hBits: u16 = Math.f32ToF16Bits(1.5)
        expect(hBits == 0x3E00 && Math.f16BitsToF32(hBits) == 1.5)
        expect(Math.f32ToBits(1.0) == 0x3F80_0000 && Math.bitsToF32(0x3F80_0000) == 1.0)
        expect(Math.f64ToBits(1.0) == 0x3FF0_0000_0000_0000 && Math.bitsToF64(0x3FF0_0000_0000_0000) == 1.0)
        expect(Math.bitsToF32(Math.f32ToBits(3.25)) == 3.25 && Math.bitsToF64(Math.f64ToBits(6.5)) == 6.5)

        // Hardware vector lanes: Simd4<u32> bswap involution + reduce_add, Simd2<u64> bswap involution + swap
        let v4: Simd4<u32> = Simd4<u32>.make(0x1234_5678, 2, 3, 4)
        let v4b: Simd4<u32> = v4.bswap().bswap()
        expect(v4b.lane(0) == 0x1234_5678 && Simd4<u32>.make(1, 2, 3, 4).reduce_add() == 10)
        let v2: Simd2<u64> = Simd2<u64>.make(0x0123_4567_89AB_CDEF, 0xFEDC_BA98_7654_3210)
        expect(v2.bswap().bswap().lane(0) == 0x0123_4567_89AB_CDEF && v2.swap().lane(0) == 0xFEDC_BA98_7654_3210)
    }
}
