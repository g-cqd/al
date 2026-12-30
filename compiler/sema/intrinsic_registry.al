/// Single Source of Truth (SSoT) Compiler Intrinsic Registry (`proven mod`).
///
/// Replaces scattered ad-hoc intrinsic tables with one collision-free, `no_alloc`,
/// `no_recursion`, C11-seed-safe registry covering every built-in intrinsic namespace
/// (`Math`, `Bits`, `ConstantTime`, `UnsafeRawBuffer`, `Simd2`, `Simd4`, `Simd16`,
/// `Atomic`, `Span`, `Mutex`, `Semaphore`, `TaskGroup`, `ObjC`).
///
/// Packed 64-bit `IntrinsicDesc` layout (`0` = not found):
/// - `bits  0..11`: dense unique `id` (`1..511`)
/// - `bits 12..19`: `minArity` (explicit call-site argument count, `0..16`)
/// - `bits 20..27`: `maxArity` (explicit call-site argument count, `0..16`)
/// - `bits 28..35`: `flags` (`bit 0 = static`, `bit 1 = instance`, `bit 2 = unsafe`)
/// - `bits 36..43`: `requiredFeatureMask` (`1 = ARM64 AES`, `2 = ARM64 SHA2`, `4 = CLMUL`)
/// - `bits 44..51`: `proofRule` (`0..5` FormalSAT/Tnum transfer rule tag)
/// - `bits 52..59`: `ownerKind` (`1..13`)
proven mod compiler.sema.intrinsic_registry

use compiler.ast.tok_hash
use compiler.parser.cursor

/// Pure, allocation-free intrinsic descriptor catalog and lookup engine.
pub struct IntrinsicRegistry {
    /// Diagnostic subKind code for `E0412` (unknown intrinsic or arity mismatch).
    pub static var diagUnknownOrArity: u32 spec { effects no_alloc, no_recursion } { 412 }
    /// Diagnostic subKind code for `E0413` (intrinsic requires unavailable target feature).
    pub static var diagMissingFeature: u32 spec { effects no_alloc, no_recursion } { 413 }

    /// Owner kind constants (`1..13`).
    pub static fun ownerMath() -> u8 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun ownerBits() -> u8 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun ownerConstantTime() -> u8 spec { effects no_alloc, no_recursion } { 3 }
    pub static fun ownerUnsafeRawBuffer() -> u8 spec { effects no_alloc, no_recursion } { 4 }
    pub static fun ownerSimd2() -> u8 spec { effects no_alloc, no_recursion } { 5 }
    pub static fun ownerSimd4() -> u8 spec { effects no_alloc, no_recursion } { 6 }
    pub static fun ownerSimd16() -> u8 spec { effects no_alloc, no_recursion } { 7 }
    pub static fun ownerAtomic() -> u8 spec { effects no_alloc, no_recursion } { 8 }
    pub static fun ownerSpan() -> u8 spec { effects no_alloc, no_recursion } { 9 }
    pub static fun ownerMutex() -> u8 spec { effects no_alloc, no_recursion } { 10 }
    pub static fun ownerSimd8() -> u8 spec { effects no_alloc, no_recursion } { 11 }
    pub static fun ownerTaskGroup() -> u8 spec { effects no_alloc, no_recursion } { 12 }
    pub static fun ownerObjC() -> u8 spec { effects no_alloc, no_recursion } { 13 }

    /// Target architecture feature bits (`requiredFeatureMask`).
    /// `featArm64Sha512` (`8`) is distinct from `featArm64Sha2` (`2`, also covered by x86_64 SHA-NI).
    pub static var featArm64Aes: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var featArm64Sha2: u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static var featClmul: u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static var featArm64Sha512: u32 spec { effects no_alloc, no_recursion } { 8 }

    /// Default feature masks per architecture (`arm64 = AES|SHA2|CLMUL|SHA512`, `x86_64 = AES-NI|SHA-NI|PCLMULQDQ`, `wasm32 = 0`).
    pub static var arm64Features: u32 spec { effects no_alloc, no_recursion } { 15 }
    pub static var x64Features: u32 spec { effects no_alloc, no_recursion } { 7 }
    pub static var wasm32Features: u32 spec { effects no_alloc, no_recursion } { 0 }

    /// Encodes an explicit feature mask for `rep[10]` (bit `12` marks explicit override so `0` means default host).
    pub static fun encodeTargetMask(_ featMask: u32) -> u32 spec { effects no_alloc, no_recursion } { 0x1000 | (featMask & 0xFF) }

    /// Returns the compile-time host target feature mask.
    pub static var hostFeatureMask: u32 spec { effects no_alloc, no_recursion } {
        if Target.arch == .arm64 { return 15 }
        Target.arch == .x86_64 ? 7 : 0
    }

    /// Resolves the active feature mask from `rep[10]` (or `hostFeatureMask` when `encoded == 0`).
    pub static fun resolveFeatureMask(_ encoded: u32) -> u32 spec { effects no_alloc, no_recursion } {
        (encoded & 0x1000) != 0 ? (encoded & 0xFF) : IntrinsicRegistry.hostFeatureMask
    }

    /// FormalSAT/Tnum proof rule tags (`0..5`).
    pub static var proofNone: u8 spec { effects no_alloc, no_recursion } { 0 }
    pub static var proofRange0W: u8 spec { effects no_alloc, no_recursion } { 1 }
    pub static var proofRange0WNzLt: u8 spec { effects no_alloc, no_recursion } { 2 }
    pub static var proofFNonNegFinite: u8 spec { effects no_alloc, no_recursion } { 3 }
    pub static var proofBitcastBijection: u8 spec { effects no_alloc, no_recursion } { 4 }
    pub static var proofWidthMask: u8 spec { effects no_alloc, no_recursion } { 5 }

    /// Packs descriptor fields into a non-zero `u64` (`id` must be in `1..511`).
    pub static fun packDesc(
        id: u32, minArity: u32, maxArity: u32, flags: u32, reqFeat: u32, proofRule: u32, ownerKind: u8
    ) -> u64 spec { effects no_alloc, no_recursion } {
        ((id & 0xFFF) as u64)
            | (((minArity & 0xFF) as u64) << 12)
            | (((maxArity & 0xFF) as u64) << 20)
            | (((flags & 0xFF) as u64) << 28)
            | (((reqFeat & 0xFF) as u64) << 36)
            | (((proofRule & 0xFF) as u64) << 44)
            | ((ownerKind as u64) << 52)
    }

    /// Field extractors for a packed `u64` descriptor.
    pub static fun descId(_ d: u64) -> u32 spec { effects no_alloc, no_recursion } { (d & 0xFFF) as u32 }
    pub static fun descMinArity(_ d: u64) -> u32 spec { effects no_alloc, no_recursion } { ((d >> 12) & 0xFF) as u32 }
    pub static fun descMaxArity(_ d: u64) -> u32 spec { effects no_alloc, no_recursion } { ((d >> 20) & 0xFF) as u32 }
    pub static fun descFlags(_ d: u64) -> u32 spec { effects no_alloc, no_recursion } { ((d >> 28) & 0xFF) as u32 }
    pub static fun descRequiredFeatures(_ d: u64) -> u32 spec { effects no_alloc, no_recursion } { ((d >> 36) & 0xFF) as u32 }
    pub static fun descProofRule(_ d: u64) -> u8 spec { effects no_alloc, no_recursion } { ((d >> 44) & 0xFF) as u8 }
    pub static fun descOwnerKind(_ d: u64) -> u8 spec { effects no_alloc, no_recursion } { ((d >> 52) & 0xFF) as u8 }

    /// Computes a deterministic 32-bit FNV-1a hash of `bytes[off ..< off + len]`.
    pub static fun hashBytes(_ bytes: Span<u8>, off: usize, len: usize) -> u32
    spec { effects no_alloc, no_recursion } { TokHash.fnv32Slice(bytes, off: off, len: len) }

    /// Returns `true` iff `ownerKind` is one of the 9 closed builtin intrinsic namespaces checked for `E0412`.
    pub static fun isClosedIntrinsicOwner(_ ownerKind: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (ownerKind >= 1 && ownerKind <= 8) || ownerKind == 11
    }

    private static fun bytesEqual(_ a: Span<u8>, aOff: usize, aLen: usize, _ b: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if aLen != b.count { return false }
        for i in 0..aLen {
            if aOff +% i >= a.count || a[aOff +% i] != b[i] { return false }
        }
        true
    }

    /// Maps an owner identifier slice (`Math`, `Bits`, `ConstantTime`, ...) to its `ownerKind` (`1..13`, or `0`).
    pub static fun ownerKindFromBytes(_ src: Span<u8>, off: usize, len: usize) -> u8
    spec { effects no_alloc, no_recursion } {
        if IntrinsicRegistry.bytesEqual(src, aOff: off, aLen: len, b"Math") { return 1 }
        if IntrinsicRegistry.bytesEqual(src, aOff: off, aLen: len, b"Bits") { return 2 }
        if IntrinsicRegistry.bytesEqual(src, aOff: off, aLen: len, b"ConstantTime") { return 3 }
        if IntrinsicRegistry.bytesEqual(src, aOff: off, aLen: len, b"UnsafeRawBuffer") { return 4 }
        if IntrinsicRegistry.bytesEqual(src, aOff: off, aLen: len, b"Simd2") { return 5 }
        if IntrinsicRegistry.bytesEqual(src, aOff: off, aLen: len, b"Simd4") { return 6 }
        if IntrinsicRegistry.bytesEqual(src, aOff: off, aLen: len, b"Simd16") { return 7 }
        if IntrinsicRegistry.bytesEqual(src, aOff: off, aLen: len, b"Atomic") { return 8 }
        IntrinsicRegistry.ownerKindRuntimeFromBytes(src, off: off, len: len)
    }

    private static fun ownerKindRuntimeFromBytes(_ src: Span<u8>, off: usize, len: usize) -> u8
    spec { effects no_alloc, no_recursion } {
        if IntrinsicRegistry.bytesEqual(src, aOff: off, aLen: len, b"Span") { return 9 }
        if IntrinsicRegistry.bytesEqual(src, aOff: off, aLen: len, b"Mutex") { return 10 }
        if IntrinsicRegistry.bytesEqual(src, aOff: off, aLen: len, b"Simd8") { return 11 }
        if IntrinsicRegistry.bytesEqual(src, aOff: off, aLen: len, b"TaskGroup") { return 12 }
        IntrinsicRegistry.bytesEqual(src, aOff: off, aLen: len, b"ObjC") ? 13 : 0
    }

    /// Resolves `ownerKind` directly from a token index (`0` if not an intrinsic owner).
    pub static fun ownerKindFromToken(_ src: Span<u8>, _ tokens: Span<u64>, ownerTok: u32) -> u8
    spec { effects no_alloc, no_recursion } {
        if (ownerTok as usize) >= tokens.count { return 0 }
        let t: u64 = tokens[ownerTok as usize]
        IntrinsicRegistry.ownerKindFromBytes(src, off: tokenOffset(t), len: tokenLength(t))
    }

    /// Maps an FNV-1a `ownerHash` to `ownerKind` (`1..13`, or `0`).
    pub static fun ownerKindFromHash(_ ownerHash: u32) -> u8
    spec { effects no_alloc, no_recursion } {
        if ownerHash == IntrinsicRegistry.hashBytes(b"Math", off: 0, len: 4) { return 1 }
        if ownerHash == IntrinsicRegistry.hashBytes(b"Bits", off: 0, len: 4) { return 2 }
        if ownerHash == IntrinsicRegistry.hashBytes(b"ConstantTime", off: 0, len: 12) { return 3 }
        if ownerHash == IntrinsicRegistry.hashBytes(b"UnsafeRawBuffer", off: 0, len: 15) { return 4 }
        if ownerHash == IntrinsicRegistry.hashBytes(b"Simd2", off: 0, len: 5) { return 5 }
        if ownerHash == IntrinsicRegistry.hashBytes(b"Simd4", off: 0, len: 5) { return 6 }
        if ownerHash == IntrinsicRegistry.hashBytes(b"Simd16", off: 0, len: 6) { return 7 }
        if ownerHash == IntrinsicRegistry.hashBytes(b"Atomic", off: 0, len: 6) { return 8 }
        IntrinsicRegistry.ownerKindRuntimeFromHash(ownerHash)
    }

    private static fun ownerKindRuntimeFromHash(_ ownerHash: u32) -> u8
    spec { effects no_alloc, no_recursion } {
        if ownerHash == IntrinsicRegistry.hashBytes(b"Span", off: 0, len: 4) { return 9 }
        if ownerHash == IntrinsicRegistry.hashBytes(b"Mutex", off: 0, len: 5) { return 10 }
        if ownerHash == IntrinsicRegistry.hashBytes(b"Simd8", off: 0, len: 5) { return 11 }
        if ownerHash == IntrinsicRegistry.hashBytes(b"TaskGroup", off: 0, len: 9) { return 12 }
        ownerHash == IntrinsicRegistry.hashBytes(b"ObjC", off: 0, len: 4) ? 13 : 0
    }

    // =========================================================================
    // Canonical Flat ASCII Intrinsic Catalogs (C11-seed-safe, 0 hash collisions)
    // Entry format: `<name>:<flags>:<minArity>:<maxArity>:<featMask>:<proofRule>\n`
    // =========================================================================

    private static fun mathCatalog() -> Span<u8> spec { effects no_alloc, no_recursion } {
        b"fma32:1:3:3:0:0\nsqrt32:1:1:1:0:3\nfma64:1:3:3:0:0\nsqrt64:1:1:1:0:3\nfloor32:1:1:1:0:0\nfloor64:1:1:1:0:0\nceil32:1:1:1:0:0\nceil64:1:1:1:0:0\ntrunc32:1:1:1:0:0\ntrunc64:1:1:1:0:0\nround32:1:1:1:0:0\nround64:1:1:1:0:0\nabs32:1:1:1:0:3\nabs64:1:1:1:0:3\nf16BitsToF32:1:1:1:0:0\nf32ToF16Bits:1:1:1:0:0\nf32ToBits:1:1:1:0:4\nbitsToF32:1:1:1:0:4\nf64ToBits:1:1:1:0:4\nbitsToF64:1:1:1:0:4\n"
    }

    private static fun bitsCatalog() -> Span<u8> spec { effects no_alloc, no_recursion } {
        b"trailingZeros32:1:1:1:0:2\nleadingZeros32:1:1:1:0:2\npopcount32:1:1:1:0:1\nbyteSwap32:1:1:1:0:5\nrotateLeft32:1:2:2:0:5\nrotateRight32:1:2:2:0:5\ntrailingZeros64:1:1:1:0:2\nleadingZeros64:1:1:1:0:2\npopcount64:1:1:1:0:1\nbyteSwap64:1:1:1:0:5\nrotateLeft64:1:2:2:0:5\nrotateRight64:1:2:2:0:5\nclmul64:1:2:2:0:0\ncrc32cU8:1:2:2:0:0\ncrc32cU32:1:2:2:0:0\ncrc32cU64:1:2:2:0:0\n"
    }

    private static fun constantTimeCatalog() -> Span<u8> spec { effects no_alloc, no_recursion } {
        b"beginTimingSafe:1:0:0:0:0\nendTimingSafe:1:1:1:0:0\nisDITEnabled:1:0:0:0:0\nselect:1:3:3:0:0\nwipe:1:1:2:0:0\nbarrier:1:1:1:0:0\nspecBarrier:1:0:0:0:0\n"
    }

    private static fun unsafeRawBufferCatalog() -> Span<u8> spec { effects no_alloc, no_recursion } {
        b"alloc:5:1:1:0:0\nrealloc:5:2:2:0:0\nfree:5:1:1:0:0\nload:5:2:2:0:0\nstore:5:3:3:0:0\nstringByte:5:2:2:0:0\nstride:5:0:0:0:0\natomicLoad:5:2:2:0:0\natomicStore:5:3:3:0:0\nloadSIMD16:5:2:2:0:0\nargvAt:5:2:2:0:0\nu64ToPointer:5:1:1:0:0\npointerToU64:5:1:1:0:0\ntrap:5:0:0:0:0\ntlsGet:5:0:0:0:0\ntlsSet:5:1:1:0:0\ncall0:5:1:1:0:0\ncall1:5:2:2:0:0\ncall2:5:3:3:0:0\ncall3:5:4:4:0:0\ncall4:5:5:5:0:0\ncall5:5:6:6:0:0\ncall6:5:7:7:0:0\ncall7:5:8:8:0:0\n"
    }

    private static fun simd2Catalog() -> Span<u8> spec { effects no_alloc, no_recursion } {
        b"zero:1:0:0:0:0\nsplat:1:1:1:0:0\nmake:1:2:2:0:0\nload:1:2:2:0:0\nstore:2:2:2:0:0\nlane:2:1:1:0:0\nadd:2:1:1:0:0\nsub:2:1:1:0:0\nmul:2:1:1:0:0\ndiv:2:1:1:0:0\nfma:2:2:2:0:0\nsqrt:2:0:0:0:0\nmin:2:1:1:0:0\nmax:2:1:1:0:0\nxor:2:1:1:0:0\nand:2:1:1:0:0\nor:2:1:1:0:0\nshl:2:1:1:0:0\nshr:2:1:1:0:0\nbswap:2:0:0:0:0\nswap:2:0:0:0:0\nblendHL:2:1:1:0:0\nzipLo:2:1:1:0:0\nzipHi:2:1:1:0:0\nasSimd4:2:0:0:0:0\numlalLo:2:2:2:0:0\numlalHi:2:2:2:0:0\nblamka:2:1:1:0:0\nxar:2:2:2:0:0\neor3:2:2:2:0:0\nbcax:2:2:2:0:0\nrax1:2:1:1:0:0\npmull:2:1:1:4:0\npmullHi:2:1:1:4:0\nsha512h:2:2:2:8:0\nsha512h2:2:2:2:8:0\nsha512su0:2:1:1:8:0\nsha512su1:2:2:2:8:0\nreduceAdd:2:0:0:0:0\nreduceOr:2:0:0:0:0\nreduceXor:2:0:0:0:0\nallZero:2:0:0:0:0\nanyNonzero:2:0:0:0:0\n"
    }

    private static fun simd8Catalog() -> Span<u8> spec { effects no_alloc, no_recursion } {
        b"splat:1:1:1:0:0\nmake:1:8:8:0:0\nload:1:2:2:0:0\nstore:2:2:2:0:0\nlane:2:1:1:0:0\nadd:2:1:1:0:0\nsub:2:1:1:0:0\nmul:2:1:1:0:0\ndiv:2:1:1:0:0\nfma:2:2:2:0:0\nsqrt:2:0:0:0:0\nmin:2:1:1:0:0\nmax:2:1:1:0:0\nreduceAdd:2:0:0:0:0\nand:2:1:1:0:0\nor:2:1:1:0:0\nxor:2:1:1:0:0\nshl:2:1:1:0:0\nshr:2:1:1:0:0\n"
    }

    private static fun simd4Catalog() -> Span<u8> spec { effects no_alloc, no_recursion } {
        b"zero:1:0:0:0:0\nsplat:1:1:1:0:0\nmake:1:4:4:0:0\nload:1:2:2:0:0\nloadF16:1:2:2:0:0\nstore:2:2:2:0:0\nlane:2:1:1:0:0\nadd:2:1:1:0:0\nsub:2:1:1:0:0\nmul:2:1:1:0:0\ndiv:2:1:1:0:0\nsqrt:2:0:0:0:0\nmin:2:1:1:0:0\nmax:2:1:1:0:0\nxor:2:1:1:0:0\nand:2:1:1:0:0\nshl:2:1:1:0:0\nshr:2:1:1:0:0\nzipLo:2:1:1:0:0\nzipHi:2:1:1:0:0\numullLo:2:1:1:0:0\numullHi:2:1:1:0:0\nasSimd2:2:0:0:0:0\nasSimd16:2:0:0:0:0\nrotl:2:1:1:0:0\nrotateLanes:2:1:1:0:0\nfma:2:2:2:0:0\nbswap:2:0:0:0:0\nsdot:2:2:2:0:0\nudot:2:2:2:0:0\nsmmla:2:2:2:0:0\nummla:2:2:2:0:0\nusdot:2:2:2:0:0\nbfdot:2:2:2:0:0\nbfmmla:2:2:2:0:0\nfmlal:2:2:2:0:0\nfmlal2:2:2:2:0:0\nsqrdmlah:2:2:2:0:0\nsha256su0:2:1:1:2:0\nsha256su1:2:2:2:2:0\nsha256h:2:2:2:2:0\nsha256h2:2:2:2:2:0\nsha256hPair:2:3:3:2:0\nreduceAdd:2:0:0:0:0\nallZero:2:0:0:0:0\nanyNonzero:2:0:0:0:0\n"
    }

    private static fun simd16Catalog() -> Span<u8> spec { effects no_alloc, no_recursion } {
        b"zero:1:0:0:0:0\nsplat:1:1:1:0:0\nmake:1:16:16:0:0\nload:1:2:2:0:0\nstore:2:2:2:0:0\nlane:2:1:1:0:0\nand:2:1:1:0:0\nor:2:1:1:0:0\nxor:2:1:1:0:0\nmin:2:1:1:0:0\nsub:2:1:1:0:0\nshl:2:1:1:0:0\nshr:2:1:1:0:0\neqMask:2:1:1:0:0\nallZero:2:0:0:0:0\nanyNonzero:2:0:0:0:0\nmovemask:2:0:0:0:0\ntbl:2:1:1:0:0\ntbl4:1:5:5:0:0\nasSimd4:2:0:0:0:0\naese:2:1:1:1:0\naesd:2:1:1:1:0\naesmc:2:0:0:1:0\naesimc:2:0:0:1:0\nmovemask64:2:3:3:0:0\n"
    }

    private static fun atomicCatalog() -> Span<u8> spec { effects no_alloc, no_recursion } {
        b"load:2:0:1:0:0\nstore:2:1:2:0:0\nfetchAdd:2:1:2:0:0\nfetchSubtract:2:1:2:0:0\ncompareExchange:2:2:4:0:0\nfence:2:0:1:0:0\n"
    }

    private static fun spanCatalog() -> Span<u8> spec { effects no_alloc, no_recursion } {
        b"init:3:1:2:0:0\nallocate:1:1:1:0:0\ndeallocate:2:0:0:0:0\n"
    }

    private static fun mutexCatalog() -> Span<u8> spec { effects no_alloc, no_recursion } {
        b"withLock:2:1:1:0:0\n"
    }

    private static fun taskGroupCatalog() -> Span<u8> spec { effects no_alloc, no_recursion } {
        b"run:1:2:2:0:0\n"
    }

    private static fun objcCatalog() -> Span<u8> spec { effects no_alloc, no_recursion } {
        b"metalDevice:1:0:0:0:0\ncls:1:1:1:0:0\nnsstring:1:1:1:0:0\nmsg0:1:2:2:0:0\nmsg1:1:3:3:0:0\nmsg2:1:4:4:0:0\nmsg3:1:5:5:0:0\nmsg4:1:6:6:0:0\nmsgFloat0:1:2:2:0:0\nmsgWithFloat1:1:3:3:0:0\nmsgPoint0:1:3:3:0:0\nmsgRect0:1:3:3:0:0\nmsgRect3:1:9:9:0:0\nvoid0:1:2:2:0:0\nvoid1:1:3:3:0:0\nvoid2:1:4:4:0:0\nvoid3:1:5:5:0:0\nvoidFloat1:1:3:3:0:0\nvoidFloat2:1:4:4:0:0\nvoidFloat4:1:6:6:0:0\ncompileLibrary:1:2:2:0:0\nsetBytes:1:3:3:0:0\ndispatch1D:1:3:3:0:0\ndispatch2D:1:5:5:0:0\nload:1:2:2:0:0\nstore:1:3:3:0:0\nautoreleasePush:1:0:0:0:0\nautoreleasePop:1:1:1:0:0\nattachResizeDelegate:1:1:2:0:0\nsendEventWithResize:1:2:3:0:0\ninvokeLiveResize:1:0:0:0:0\n"
    }

    private static fun catalogForOwner(_ ownerKind: u8) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch ownerKind {
            case 1 { IntrinsicRegistry.mathCatalog() }
            case 2 { IntrinsicRegistry.bitsCatalog() }
            case 3 { IntrinsicRegistry.constantTimeCatalog() }
            case 4 { IntrinsicRegistry.unsafeRawBufferCatalog() }
            case 5 { IntrinsicRegistry.simd2Catalog() }
            case 6 { IntrinsicRegistry.simd4Catalog() }
            case 7 { IntrinsicRegistry.simd16Catalog() }
            case 8 { IntrinsicRegistry.atomicCatalog() }
            case 9 { IntrinsicRegistry.spanCatalog() }
            case 10 { IntrinsicRegistry.mutexCatalog() }
            case 11 { IntrinsicRegistry.simd8Catalog() }
            case 12 { IntrinsicRegistry.taskGroupCatalog() }
            case 13 { IntrinsicRegistry.objcCatalog() }
            default { b"" }
        }
    }

    private static fun ownerBaseId(_ ownerKind: u8) -> u32
    spec { effects no_alloc, no_recursion } {
        ((ownerKind as u32) -% 1) *% 48 +% 1
    }

    private static fun parseSmallDec(_ cat: Span<u8>, pos: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion } {
        var v: u32 = 0
        var p: usize = pos[0]
        while p < cat.count limit 4 {
            let c: u8 = cat[p]
            if c < 48 || c > 57 { break }
            v = v *% 10 +% ((c -% 48) as u32)
            p +%= 1
        }
        if p < cat.count && cat[p] == 58 { p +%= 1 }
        pos[0] = p
        v
    }

    private static fun parseEntryTail(_ cat: Span<u8>, start: usize, id: u32, ownerKind: u8) -> u64
    spec { effects no_alloc, no_recursion } {
        var pos = Span<usize>(stack: 1)
        pos[0] = start
        let fl: u32 = IntrinsicRegistry.parseSmallDec(cat, &pos)
        let minA: u32 = IntrinsicRegistry.parseSmallDec(cat, &pos)
        let maxA: u32 = IntrinsicRegistry.parseSmallDec(cat, &pos)
        let feat: u32 = IntrinsicRegistry.parseSmallDec(cat, &pos)
        let proof: u32 = IntrinsicRegistry.parseSmallDec(cat, &pos)
        IntrinsicRegistry.packDesc(id: id, minArity: minA, maxArity: maxA, flags: fl, reqFeat: feat, proofRule: proof, ownerKind: ownerKind)
    }

    private static fun findNextByte(_ cat: Span<u8>, from: usize, needle: u8) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = from
        while p < cat.count limit 64 {
            if cat[p] == needle { return p }
            p +%= 1
        }
        cat.count
    }

    private static fun matchSlice(_ a: Span<u8>, aOff: usize, aLen: usize, _ b: Span<u8>, bOff: usize, bLen: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if aLen != bLen { return false }
        for i in 0..aLen {
            if aOff +% i >= a.count || bOff +% i >= b.count || a[aOff +% i] != b[bOff +% i] { return false }
        }
        true
    }

    /// Collision-free lookup by `(ownerKind, nameBytes[nameOff ..< nameOff + nameLen])` (`0` if not found).
    pub static fun lookupBytes(_ ownerKind: u8, _ src: Span<u8>, nameOff: usize, nameLen: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        let cat: Span<u8> = IntrinsicRegistry.catalogForOwner(ownerKind)
        if cat.count == 0 || nameLen == 0 { return 0 }
        var p: usize = 0
        var idx: u32 = 0
        while p < cat.count limit 64 {
            let colon: usize = IntrinsicRegistry.findNextByte(cat, from: p, needle: 58)
            let nl: usize = IntrinsicRegistry.findNextByte(cat, from: colon, needle: 10)
            if IntrinsicRegistry.matchSlice(src, aOff: nameOff, aLen: nameLen, cat, bOff: p, bLen: colon -% p) {
                return IntrinsicRegistry.parseEntryTail(cat, start: colon +% 1, id: IntrinsicRegistry.ownerBaseId(ownerKind) +% idx, ownerKind: ownerKind)
            }
            p = nl < cat.count ? (nl +% 1) : cat.count
            idx +%= 1
        }
        0
    }

    /// Collision-free lookup by `(ownerKind, nameTok)` directly from lexer token spans (`0` if not found).
    pub static fun lookupToken(_ src: Span<u8>, _ tokens: Span<u64>, ownerKind: u8, nameTok: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        if ownerKind == 0 || (nameTok as usize) >= tokens.count { return 0 }
        let t: u64 = tokens[nameTok as usize]
        IntrinsicRegistry.lookupBytes(ownerKind, src, nameOff: tokenOffset(t), nameLen: tokenLength(t))
    }

    /// Lookup by `(ownerHash, nameHash)` FNV-1a hashes (`0` if not found).
    pub static fun lookupByHash(ownerHash: u32, nameHash: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        let ok: u8 = IntrinsicRegistry.ownerKindFromHash(ownerHash)
        let cat: Span<u8> = IntrinsicRegistry.catalogForOwner(ok)
        if cat.count == 0 { return 0 }
        var p: usize = 0
        var idx: u32 = 0
        while p < cat.count limit 64 {
            let colon: usize = IntrinsicRegistry.findNextByte(cat, from: p, needle: 58)
            let nl: usize = IntrinsicRegistry.findNextByte(cat, from: colon, needle: 10)
            if IntrinsicRegistry.hashBytes(cat, off: p, len: colon -% p) == nameHash {
                return IntrinsicRegistry.parseEntryTail(cat, start: colon +% 1, id: IntrinsicRegistry.ownerBaseId(ok) +% idx, ownerKind: ok)
            }
            p = nl < cat.count ? (nl +% 1) : cat.count
            idx +%= 1
        }
        0
    }

    /// Returns `true` iff `nameTok` is a SIMD static constructor returning a `Simd*` value (`splat`, `make`, `load`, `loadF16`, `zero`, `tbl4`).
    pub static fun isSimdCtorName(_ src: Span<u8>, _ tokens: Span<u64>, nameTok: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if (nameTok as usize) >= tokens.count { return false }
        let t: u64 = tokens[nameTok as usize]
        let o: usize = tokenOffset(t)
        let l: usize = tokenLength(t)
        IntrinsicRegistry.bytesEqual(src, aOff: o, aLen: l, b"splat")
            || IntrinsicRegistry.bytesEqual(src, aOff: o, aLen: l, b"make")
            || IntrinsicRegistry.bytesEqual(src, aOff: o, aLen: l, b"load")
            || IntrinsicRegistry.bytesEqual(src, aOff: o, aLen: l, b"loadF16")
            || IntrinsicRegistry.bytesEqual(src, aOff: o, aLen: l, b"zero")
            || IntrinsicRegistry.bytesEqual(src, aOff: o, aLen: l, b"tbl4")
    }
}

test "IntrinsicRegistry resolves Bits, Math, Simd*, ConstantTime, UnsafeRawBuffer & Atomic accurately" {
    let dPop: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerBits(), b"popcount32", nameOff: 0, nameLen: 10)
    expect(dPop != 0 && IntrinsicRegistry.descMinArity(dPop) == 1 && IntrinsicRegistry.descMaxArity(dPop) == 1)
    expect(IntrinsicRegistry.descProofRule(dPop) == IntrinsicRegistry.proofRange0W && IntrinsicRegistry.descRequiredFeatures(dPop) == 0)

    let dFma: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerMath(), b"fma32", nameOff: 0, nameLen: 5)
    expect(dFma != 0 && IntrinsicRegistry.descMinArity(dFma) == 3 && IntrinsicRegistry.descMaxArity(dFma) == 3)

    let dBit: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerMath(), b"bitsToF32", nameOff: 0, nameLen: 9)
    expect(dBit != 0 && IntrinsicRegistry.descProofRule(dBit) == IntrinsicRegistry.proofBitcastBijection)

    let dSha: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerSimd4(), b"sha256h", nameOff: 0, nameLen: 7)
    expect(dSha != 0 && IntrinsicRegistry.descMinArity(dSha) == 2 && IntrinsicRegistry.descRequiredFeatures(dSha) == IntrinsicRegistry.featArm64Sha2)

    let dSha512: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerSimd2(), b"sha512h", nameOff: 0, nameLen: 7)
    let f512: u32 = IntrinsicRegistry.descRequiredFeatures(dSha512)
    expect(dSha512 != 0 && f512 == IntrinsicRegistry.featArm64Sha512)
    expect((f512 & IntrinsicRegistry.arm64Features) == f512 && (f512 & IntrinsicRegistry.x64Features) == 0)

    let dAes: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerSimd16(), b"aese", nameOff: 0, nameLen: 4)
    expect(dAes != 0 && IntrinsicRegistry.descRequiredFeatures(dAes) == IntrinsicRegistry.featArm64Aes)

    let dPm: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerSimd2(), b"pmull", nameOff: 0, nameLen: 5)
    expect(dPm != 0 && IntrinsicRegistry.descRequiredFeatures(dPm) == IntrinsicRegistry.featClmul)

    let dMk16: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerSimd16(), b"make", nameOff: 0, nameLen: 4)
    expect(dMk16 != 0 && IntrinsicRegistry.descMinArity(dMk16) == 16 && IntrinsicRegistry.descMaxArity(dMk16) == 16)

    let dBad: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerMath(), b"sqrtf", nameOff: 0, nameLen: 5)
    let dOldSnake: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerSimd4(), b"reduce_add", nameOff: 0, nameLen: 10)
    let dNewCamel: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerSimd4(), b"reduceAdd", nameOff: 0, nameLen: 9)
    expect(dBad == 0 && dOldSnake == 0 && dNewCamel != 0)

    let hO: u32 = IntrinsicRegistry.hashBytes(b"Bits", off: 0, len: 4)
    let hN: u32 = IntrinsicRegistry.hashBytes(b"clmul64", off: 0, len: 7)
    let dH: u64 = IntrinsicRegistry.lookupByHash(ownerHash: hO, nameHash: hN)
    expect(dH != 0 && IntrinsicRegistry.descMinArity(dH) == 2 && IntrinsicRegistry.descRequiredFeatures(dH) == 0)

    let dT4: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerSimd16(), b"tbl4", nameOff: 0, nameLen: 4)
    let dC8: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerBits(), b"crc32cU8", nameOff: 0, nameLen: 8)
    let dC32: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerBits(), b"crc32cU32", nameOff: 0, nameLen: 9)
    let dC64: u64 = IntrinsicRegistry.lookupBytes(IntrinsicRegistry.ownerBits(), b"crc32cU64", nameOff: 0, nameLen: 9)
    expect(dT4 != 0 && IntrinsicRegistry.descMinArity(dT4) == 5 && IntrinsicRegistry.descMaxArity(dT4) == 5)
    expect(dC8 != 0 && dC32 != 0 && dC64 != 0 && IntrinsicRegistry.descMinArity(dC64) == 2)
}
