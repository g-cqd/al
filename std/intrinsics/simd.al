// style:disable:file lint naming_convention -- SIMD intrinsic names (`all_zero`, `any_nonzero`, `reduce_add`, `rotate_lanes`, `pmull_hi`) match compiler intrinsics verbatim
/// Hardware 128-bit SIMD vector intrinsics (`Simd2`, `Simd4`, `Simd16`), bit-manipulation (`Bits`), and IEEE-754 math (`Math`).
mod al.std.intrinsics.simd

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
    pub native "intrinsic" fun store(self, buf: inout Span<T>, at offset: usize)

    /// Extracts the scalar element at constant lane `index` (`0` or `1`).
    pub native "intrinsic" fun lane(self, _ index: usize) -> T

    /// Lane-wise wrapping addition.
    pub native "intrinsic" fun add(self, _ other: Simd2<T>) -> Simd2<T>

    /// Lane-wise wrapping subtraction.
    pub native "intrinsic" fun sub(self, _ other: Simd2<T>) -> Simd2<T>

    /// Lane-wise bitwise XOR.
    pub native "intrinsic" fun xor(self, _ other: Simd2<T>) -> Simd2<T>

    /// Lane-wise bitwise AND.
    pub native "intrinsic" fun and(self, _ other: Simd2<T>) -> Simd2<T>

    /// Lane-wise bitwise OR.
    pub native "intrinsic" fun or(self, _ other: Simd2<T>) -> Simd2<T>

    /// 2-lane RFC 9106 BlaMka multiply-add (`a + b + 2 * lo32(a) * lo32(b)`) emitting NEON `UMULL.2D`.
    pub native "intrinsic" fun blamka(self, _ b: Simd2<u64>) -> Simd2<u64>

    /// Fused XOR-and-rotate-right emitting ARMv8.2 SHA3 `@llvm.aarch64.crypto.xar` (`XAR`).
    pub native "intrinsic" fun xar(self, _ b: Simd2<u64>, _ rot: u64) -> Simd2<u64>

    /// 3-way fused XOR emitting ARMv8.2 SHA3 `@llvm.aarch64.crypto.eor3u.v2i64` (`EOR3`).
    pub native "intrinsic" fun eor3(self, _ b: Simd2<u64>, _ c: Simd2<u64>) -> Simd2<u64>

    /// Carryless 64×64 -> 128-bit polynomial multiplication of low lanes (`PMULL` / `PCLMULQDQ`).
    pub native "intrinsic" fun pmull(self, _ b: Simd2<u64>) -> Simd2<u64>

    /// Carryless 64×64 -> 128-bit polynomial multiplication of high lanes (`PMULL2` / `PCLMULQDQ`).
    pub native "intrinsic" fun pmull_hi(self, _ b: Simd2<u64>) -> Simd2<u64>

    /// Horizontal wrapping sum across both lanes.
    pub native "intrinsic" fun reduce_add(self) -> T

    /// Horizontal bitwise OR across both lanes.
    pub native "intrinsic" fun reduce_or(self) -> T

    /// Horizontal bitwise XOR across both lanes.
    pub native "intrinsic" fun reduce_xor(self) -> T

    /// Returns `true` when all lanes are zero.
    pub native "intrinsic" fun all_zero(self) -> bool

    /// Returns `true` when any lane is non-zero.
    pub native "intrinsic" fun any_nonzero(self) -> bool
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
    pub native "intrinsic" fun store(self, buf: inout Span<T>, at offset: usize)

    /// Extracts the scalar element at lane `index` (`0..3`).
    pub native "intrinsic" fun lane(self, _ index: usize) -> T

    /// Lane-wise addition.
    pub native "intrinsic" fun add(self, _ other: Simd4<T>) -> Simd4<T>

    /// Lane-wise subtraction.
    pub native "intrinsic" fun sub(self, _ other: Simd4<T>) -> Simd4<T>

    /// Lane-wise multiplication.
    pub native "intrinsic" fun mul(self, _ other: Simd4<T>) -> Simd4<T>

    /// Lane-wise bitwise XOR.
    pub native "intrinsic" fun xor(self, _ other: Simd4<T>) -> Simd4<T>

    /// Lane-wise left rotation by `bits`.
    pub native "intrinsic" fun rotl(self, _ bits: u32) -> Simd4<T>

    /// Rotates the 4 vector lanes by `shift` positions (`0..3`).
    pub native "intrinsic" fun rotate_lanes(self, _ shift: u32) -> Simd4<T>

    /// Fused multiply-add (`a * b + c`) lowering to `@llvm.fma.v4f32` -> Apple Silicon NEON `FMLA.4S` / AVX2 `VFMADD231PS`.
    pub native "intrinsic" fun fma(self, _ b: Simd4<f32>, _ c: Simd4<f32>) -> Simd4<f32>

    /// Byte-swaps every 32-bit lane (`REV32.16B`).
    pub native "intrinsic" fun bswap(self) -> Simd4<u32>

    /// ARMv8 SHA-256 message schedule update 0 (`SHA256SU0`).
    pub native "intrinsic" fun sha256su0(self, _ w1: Simd4<u32>) -> Simd4<u32>

    /// ARMv8 SHA-256 message schedule update 1 (`SHA256SU1`).
    pub native "intrinsic" fun sha256su1(self, _ w2: Simd4<u32>, _ w3: Simd4<u32>) -> Simd4<u32>

    /// ARMv8 SHA-256 hash update part 1 (`SHA256H`).
    pub native "intrinsic" fun sha256h(self, _ state2: Simd4<u32>, _ wk: Simd4<u32>) -> Simd4<u32>

    /// ARMv8 SHA-256 hash update part 2 (`SHA256H2`).
    pub native "intrinsic" fun sha256h2(self, _ state1: Simd4<u32>, _ wk: Simd4<u32>) -> Simd4<u32>

    /// Horizontal sum across all 4 lanes.
    pub native "intrinsic" fun reduce_add(self) -> T

    /// Returns `true` when all 4 lanes are zero.
    pub native "intrinsic" fun all_zero(self) -> bool

    /// Returns `true` when any lane is non-zero.
    pub native "intrinsic" fun any_nonzero(self) -> bool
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
    pub native "intrinsic" fun store(self, buf: inout Span<T>, at offset: usize)

    /// Extracts the byte at lane `index` (`0..15`).
    pub native "intrinsic" fun lane(self, _ index: usize) -> T

    /// Lane-wise bitwise AND.
    pub native "intrinsic" fun and(self, _ other: Simd16<T>) -> Simd16<T>

    /// Lane-wise bitwise OR.
    pub native "intrinsic" fun or(self, _ other: Simd16<T>) -> Simd16<T>

    /// Lane-wise bitwise XOR.
    pub native "intrinsic" fun xor(self, _ other: Simd16<T>) -> Simd16<T>

    /// Returns `true` when all 16 lanes are `0` (horizontal vector OR reduction).
    pub native "intrinsic" fun all_zero(self) -> bool

    /// Returns `true` when any of the 16 lanes is non-zero.
    pub native "intrinsic" fun any_nonzero(self) -> bool

    /// Packs the most-significant bit of each of the 16 byte lanes into a 16-bit bitmask (`PMOVMSKB` / NEON bitmask).
    pub native "intrinsic" fun movemask(self) -> u32

    /// 16-byte vector table lookup (`TBL.16B` / `PSHUFB`).
    pub native "intrinsic" fun tbl(self, _ indices: Simd16<u8>) -> Simd16<u8>

    /// ARMv8.2-A hardware AES single-round encryption (`AESE`: AddRoundKey + SubBytes + ShiftRows).
    pub native "intrinsic" fun aese(self, _ roundKey: Simd16<u8>) -> Simd16<u8>

    /// ARMv8.2-A hardware AES single-round decryption (`AESD`: AddRoundKey + InvSubBytes + InvShiftRows).
    pub native "intrinsic" fun aesd(self, _ roundKey: Simd16<u8>) -> Simd16<u8>

    /// ARMv8.2-A hardware AES MixColumns (`AESMC`).
    pub native "intrinsic" fun aesmc(self) -> Simd16<u8>

    /// ARMv8.2-A hardware AES InvMixColumns (`AESIMC`).
    pub native "intrinsic" fun aesimc(self) -> Simd16<u8>
}

/// Hardware bit-manipulation intrinsics lowering to `@llvm.cttz`, `@llvm.ctlz`, `@llvm.ctpop`, `@llvm.bswap`, `@llvm.fshl`, `@llvm.fshr`.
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
}

/// Hardware IEEE-754 floating-point intrinsics lowering to `@llvm.fma` and `@llvm.sqrt`.
pub struct Math {
    /// Single-precision fused multiply-add `a * b + c` with single IEEE-754 rounding (`FMADD`).
    pub native "intrinsic" static fun fma32(_ a: f32, _ b: f32, _ c: f32) -> f32
    /// Single-precision hardware square root (`FSQRT`).
    pub native "intrinsic" static fun sqrt32(_ x: f32) -> f32
    /// Double-precision fused multiply-add `a * b + c` with single IEEE-754 rounding (`FMADD`).
    pub native "intrinsic" static fun fma64(_ a: f64, _ b: f64, _ c: f64) -> f64
    /// Double-precision hardware square root (`FSQRT`).
    pub native "intrinsic" static fun sqrt64(_ x: f64) -> f64
}
