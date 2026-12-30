/// Unified 32-Bit Target Availability Lattice SSoT + Extended ARM64 ISA Feature Mask (`proven mod`, BSOTA-17 / `W114-C`).
///
/// Pure `u32` bitmask algebra over four orthogonal axes:
/// - `bits  0..7`  (`ArchMask`):    `arm64 | x86_64 | x86 | riscv64 | riscv64-rvv | wasm32 | metal-air`
/// - `bits  8..15` (`OsMask`):      `macos | linux | ios | iossim | wasi | freestanding`
/// - `bits 16..17` (`PtrMask`):     `ptr32 | ptr64`
/// - `bits 18..31` (`ReqFeatMask`): `neon | sha2 | sha512 | aes | avx2 | avx512 | shani | rvv | zbc | simd128 | clmul | sme | arm64-v86 | sme2`
/// Plus fine-grained orthogonal extended ARMv8.2–v9.2 feature bits (`extFeat*`): `crc32 | dotprod | fhm | i8mm | bf16 | sme2`.
///
/// Strictly `no_alloc`, `no_recursion`, and C11-seed-safe (zero `pub static let`, zero `al.std.*` imports).
proven mod compiler.sema.target_mask

/// Pure static namespace for 32-bit `TargetMask` constants, parsing, lattice meet, and formatting.
pub struct TargetMask {
    /// Architecture bits (`bits 0..7`).
    pub static var archArm64: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var archX64: u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static var archX8664: u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static var archX86: u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static var archRiscv64: u32 spec { effects no_alloc, no_recursion } { 8 }
    pub static var archRiscv64Rvv: u32 spec { effects no_alloc, no_recursion } { 16 }
    pub static var archWasm32: u32 spec { effects no_alloc, no_recursion } { 32 }
    pub static var archMetalAir: u32 spec { effects no_alloc, no_recursion } { 64 }
    pub static var archAllCpu: u32 spec { effects no_alloc, no_recursion } { 0x3F }
    pub static var archAll: u32 spec { effects no_alloc, no_recursion } { 0x7F }

    /// Operating system bits (`bits 8..15`).
    pub static var osMacos: u32 spec { effects no_alloc, no_recursion } { 0x100 }
    pub static var osLinux: u32 spec { effects no_alloc, no_recursion } { 0x200 }
    pub static var osIos: u32 spec { effects no_alloc, no_recursion } { 0x400 }
    pub static var osIossim: u32 spec { effects no_alloc, no_recursion } { 0x800 }
    pub static var osWasi: u32 spec { effects no_alloc, no_recursion } { 0x1000 }
    pub static var osFreestanding: u32 spec { effects no_alloc, no_recursion } { 0x2000 }
    pub static var osDarwin: u32 spec { effects no_alloc, no_recursion } { 0xD00 }
    pub static var osPosix: u32 spec { effects no_alloc, no_recursion } { 0xF00 }
    pub static var osAll: u32 spec { effects no_alloc, no_recursion } { 0x3F00 }

    /// Pointer-width bits (`bits 16..17`).
    pub static var ptr32: u32 spec { effects no_alloc, no_recursion } { 0x1_0000 }
    pub static var ptr64: u32 spec { effects no_alloc, no_recursion } { 0x2_0000 }
    pub static var ptrAll: u32 spec { effects no_alloc, no_recursion } { 0x3_0000 }

    /// Required hardware feature bits (`bits 18..29`).
    pub static var featNeon: u32 spec { effects no_alloc, no_recursion } { 0x4_0000 }
    pub static var featSha2: u32 spec { effects no_alloc, no_recursion } { 0x8_0000 }
    pub static var featSha512: u32 spec { effects no_alloc, no_recursion } { 0x10_0000 }
    pub static var featAes: u32 spec { effects no_alloc, no_recursion } { 0x20_0000 }
    pub static var featAvx2: u32 spec { effects no_alloc, no_recursion } { 0x40_0000 }
    pub static var featAvx512: u32 spec { effects no_alloc, no_recursion } { 0x80_0000 }
    pub static var featShani: u32 spec { effects no_alloc, no_recursion } { 0x100_0000 }
    pub static var featRvv: u32 spec { effects no_alloc, no_recursion } { 0x200_0000 }
    pub static var featZbc: u32 spec { effects no_alloc, no_recursion } { 0x400_0000 }
    pub static var featSimd128: u32 spec { effects no_alloc, no_recursion } { 0x800_0000 }
    pub static var featClmul: u32 spec { effects no_alloc, no_recursion } { 0x1000_0000 }
    /// Official ARMv9 / Apple M4+ Scalable Matrix Extension (`@target(sme)`, App Store Guideline 2.5.1 safe, zero raw AMX).
    pub static var featArm64Sme: u32 spec { effects no_alloc, no_recursion } { 0x2000_0000 }
    /// ARMv8.6-A / Apple M2+ matrix & bfloat16 (`@target(i8mm)`, `@target(bf16)`, bit 30).
    pub static var featArm64V86: u32 spec { effects no_alloc, no_recursion } { 0x4000_0000 }
    /// Official ARMv9.2 / Apple M4+ SME2 (`@target(sme2)`, implies `featArm64Sme`, bit 31).
    pub static var featArm64Sme2: u32 spec { effects no_alloc, no_recursion } { 0x8000_0000 }

    /// Fine-grained orthogonal extended ARMv8.2–v9.2 ISA feature bits (for `extFeatsFromName`/`satisfiesExt`).
    pub static var extFeatCrc32: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var extFeatDotprod: u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static var extFeatFhm: u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static var extFeatI8mm: u32 spec { effects no_alloc, no_recursion } { 8 }
    pub static var extFeatBf16: u32 spec { effects no_alloc, no_recursion } { 16 }
    pub static var extFeatSme2: u32 spec { effects no_alloc, no_recursion } { 32 }

    /// Unconstrained portable mask: every arch, every OS, 32/64-bit pointers, zero extra ISA features.
    pub static var portable: u32 spec { effects no_alloc, no_recursion } { 0x0003_FFFF }

    private static var arm64Feats: u32 spec { effects no_alloc, no_recursion } { 0x103C_0000 }
    private static var x64V3Feats: u32 spec { effects no_alloc, no_recursion } { 0x1168_0000 }
    private static var x64V4Feats: u32 spec { effects no_alloc, no_recursion } { 0x11E8_0000 }
    private static var rvvFeats: u32 spec { effects no_alloc, no_recursion } { 0x1600_0000 }

    private static fun fromSubTarget(_ subTgt: u32) -> u32 spec { effects no_alloc, no_recursion } {
        switch subTgt {
            case 1, 2, 3 { TargetMask.archX64 | TargetMask.osLinux | TargetMask.ptr64 | TargetMask.x64V4Feats }
            case 4 { TargetMask.archX86 | TargetMask.osLinux | TargetMask.ptr32 }
            case 5 { TargetMask.archRiscv64 | TargetMask.osLinux | TargetMask.ptr64 | TargetMask.featZbc | TargetMask.featClmul }
            case 6 { TargetMask.archRiscv64 | TargetMask.archRiscv64Rvv | TargetMask.osLinux | TargetMask.ptr64 | TargetMask.rvvFeats }
            default { 0 }
        }
    }

    private static fun fromHostTarget(_ t: u32) -> u32 spec { effects no_alloc, no_recursion } {
        let osBit: u32 = (t & 512) != 0
            ? ((t & 1024) != 0 ? TargetMask.osIossim : TargetMask.osIos)
            : (Target.os == .linux ? TargetMask.osLinux : TargetMask.osMacos)
        let isX64Host: bool = (t & 512) == 0 && ((t >> 12) & 7) == 0 && Target.arch == .x86_64
        let archFeats: u32 = isX64Host
            ? (TargetMask.archX64 | TargetMask.ptr64 | TargetMask.x64V3Feats)
            : (TargetMask.archArm64 | TargetMask.ptr64 | TargetMask.arm64Feats)
        osBit | archFeats
    }

    /// Maps `al`'s packed `targetCode` (`bcur[10]`/`bst[79]`) to its full active 32-bit `TargetMask`.
    pub static fun fromTargetId(_ t: u32) -> u32 spec { effects no_alloc, no_recursion } {
        let subTgt: u32 = (t >> 12) & 7
        if subTgt >= 4 || ((t & 3) != 0 && subTgt != 0) { return TargetMask.fromSubTarget(subTgt) }
        switch t & 3 {
            case 1 { TargetMask.archX64 | TargetMask.osLinux | TargetMask.ptr64 | TargetMask.x64V3Feats }
            case 2 { TargetMask.archWasm32 | TargetMask.osWasi | TargetMask.osFreestanding | TargetMask.ptr32 | TargetMask.featSimd128 }
            case 3 { TargetMask.archMetalAir | TargetMask.osMacos | TargetMask.osIos | TargetMask.ptr64 }
            default { TargetMask.fromHostTarget(t) }
        }
    }

    private static fun eqBytes(_ src: Span<u8>, off: usize, len: usize, _ pat: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if len != pat.count || off > src.count || len > src.count -% off { return false }
        for i in 0..len {
            if src[off +% i] != pat[i] { return false }
        }
        true
    }

    private static fun archArmExtFromName(_ src: Span<u8>, off: usize, len: usize, armBase: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if TargetMask.eqBytes(src, off: off, len: len, b"i8mm") || TargetMask.eqBytes(src, off: off, len: len, b"bf16")
            || TargetMask.eqBytes(src, off: off, len: len, b"arm64-v86") { return armBase | TargetMask.featNeon | TargetMask.featArm64V86 }
        if TargetMask.eqBytes(src, off: off, len: len, b"sme") || TargetMask.eqBytes(src, off: off, len: len, b"arm64-sme") { return armBase | TargetMask.featArm64Sme }
        (TargetMask.eqBytes(src, off: off, len: len, b"sme2") || TargetMask.eqBytes(src, off: off, len: len, b"arm64-sme2")) ? (armBase | TargetMask.featArm64Sme | TargetMask.featArm64Sme2) : 0
    }

    private static fun archArmFromName(_ src: Span<u8>, off: usize, len: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        let armBase: u32 = TargetMask.archArm64 | TargetMask.osAll | TargetMask.ptr64
        if TargetMask.eqBytes(src, off: off, len: len, b"arm64") || TargetMask.eqBytes(src, off: off, len: len, b"aarch64") { return armBase }
        if TargetMask.eqBytes(src, off: off, len: len, b"neon") || TargetMask.eqBytes(src, off: off, len: len, b"crc32")
            || TargetMask.eqBytes(src, off: off, len: len, b"dotprod") || TargetMask.eqBytes(src, off: off, len: len, b"fhm") { return armBase | TargetMask.featNeon }
        TargetMask.archArmExtFromName(src, off: off, len: len, armBase: armBase)
    }

    private static fun archArmX86FromName(_ src: Span<u8>, off: usize, len: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        let arm: u32 = TargetMask.archArmFromName(src, off: off, len: len)
        if arm != 0 { return arm }
        if TargetMask.eqBytes(src, off: off, len: len, b"x86_64") || TargetMask.eqBytes(src, off: off, len: len, b"x64") { return TargetMask.archX64 | TargetMask.osAll | TargetMask.ptr64 }
        if TargetMask.eqBytes(src, off: off, len: len, b"avx2") { return TargetMask.archX64 | TargetMask.osAll | TargetMask.ptr64 | TargetMask.featAvx2 }
        if TargetMask.eqBytes(src, off: off, len: len, b"avx512") || TargetMask.eqBytes(src, off: off, len: len, b"x86_64-avx512") { return TargetMask.archX64 | TargetMask.osAll | TargetMask.ptr64 | TargetMask.featAvx2 | TargetMask.featAvx512 }
        (TargetMask.eqBytes(src, off: off, len: len, b"x86") || TargetMask.eqBytes(src, off: off, len: len, b"i686")) ? (TargetMask.archX86 | TargetMask.osAll | TargetMask.ptr32) : 0
    }

    private static fun archFromName(_ src: Span<u8>, off: usize, len: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        let m: u32 = TargetMask.archArmX86FromName(src, off: off, len: len)
        if m != 0 { return m }
        if TargetMask.eqBytes(src, off: off, len: len, b"riscv64") { return TargetMask.archRiscv64 | TargetMask.osAll | TargetMask.ptr64 }
        if TargetMask.eqBytes(src, off: off, len: len, b"riscv64-rvv") || TargetMask.eqBytes(src, off: off, len: len, b"rvv") { return TargetMask.archRiscv64Rvv | TargetMask.osAll | TargetMask.ptr64 | TargetMask.featRvv }
        if TargetMask.eqBytes(src, off: off, len: len, b"wasm32") || TargetMask.eqBytes(src, off: off, len: len, b"wasm") { return TargetMask.archWasm32 | TargetMask.osAll | TargetMask.ptr32 }
        (TargetMask.eqBytes(src, off: off, len: len, b"metal-air") || TargetMask.eqBytes(src, off: off, len: len, b"air64")) ? (TargetMask.archMetalAir | TargetMask.osAll | TargetMask.ptrAll) : 0
    }

    private static fun osFromName(_ src: Span<u8>, off: usize, len: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        let base: u32 = TargetMask.archAll | TargetMask.ptrAll
        if TargetMask.eqBytes(src, off: off, len: len, b"macos") { return base | TargetMask.osMacos }
        if TargetMask.eqBytes(src, off: off, len: len, b"linux") { return base | TargetMask.osLinux }
        if TargetMask.eqBytes(src, off: off, len: len, b"ios") { return base | TargetMask.osIos }
        if TargetMask.eqBytes(src, off: off, len: len, b"iossim") { return base | TargetMask.osIossim }
        if TargetMask.eqBytes(src, off: off, len: len, b"darwin") { return base | TargetMask.osDarwin }
        if TargetMask.eqBytes(src, off: off, len: len, b"posix") { return base | TargetMask.osPosix }
        if TargetMask.eqBytes(src, off: off, len: len, b"wasi") { return base | TargetMask.osWasi }
        TargetMask.eqBytes(src, off: off, len: len, b"freestanding") ? (base | TargetMask.osFreestanding) : 0
    }

    private static fun featFromName(_ src: Span<u8>, off: usize, len: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        let all: u32 = TargetMask.portable
        if TargetMask.eqBytes(src, off: off, len: len, b"scalar") || TargetMask.eqBytes(src, off: off, len: len, b"portable") { return all }
        if TargetMask.eqBytes(src, off: off, len: len, b"ptr32") { return TargetMask.archAll | TargetMask.osAll | TargetMask.ptr32 }
        if TargetMask.eqBytes(src, off: off, len: len, b"ptr64") { return TargetMask.archAll | TargetMask.osAll | TargetMask.ptr64 }
        if TargetMask.eqBytes(src, off: off, len: len, b"sha2") { return all | TargetMask.featSha2 }
        if TargetMask.eqBytes(src, off: off, len: len, b"sha512") { return all | TargetMask.featSha512 }
        if TargetMask.eqBytes(src, off: off, len: len, b"aes") { return all | TargetMask.featAes }
        if TargetMask.eqBytes(src, off: off, len: len, b"shani") { return all | TargetMask.featShani }
        if TargetMask.eqBytes(src, off: off, len: len, b"zbc") { return all | TargetMask.featZbc }
        if TargetMask.eqBytes(src, off: off, len: len, b"simd128") { return all | TargetMask.featSimd128 }
        TargetMask.eqBytes(src, off: off, len: len, b"clmul") ? (all | TargetMask.featClmul) : 0
    }

    /// Parses a canonical target tag (`arm64`, `x86_64`, `avx512`, `riscv64-rvv`, `macos`, `posix`, `ptr64`, `sha512`, ...) into a `TargetMask` (`0` = unknown).
    pub static fun fromName(_ src: Span<u8>, off: usize, len: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        let a: u32 = TargetMask.archFromName(src, off: off, len: len)
        if a != 0 { return a }
        let o: u32 = TargetMask.osFromName(src, off: off, len: len)
        o != 0 ? o : TargetMask.featFromName(src, off: off, len: len)
    }

    /// Parses an extended ARMv8.2–v9.2 ISA feature tag (`crc32`, `dotprod`, `fhm`, `i8mm`, `bf16`, `sme2`) into its `extFeat*` bit (`0` if none).
    pub static fun extFeatsFromName(_ src: Span<u8>, off: usize, len: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if TargetMask.eqBytes(src, off: off, len: len, b"crc32") { return TargetMask.extFeatCrc32 }
        if TargetMask.eqBytes(src, off: off, len: len, b"dotprod") { return TargetMask.extFeatDotprod }
        if TargetMask.eqBytes(src, off: off, len: len, b"fhm") { return TargetMask.extFeatFhm }
        if TargetMask.eqBytes(src, off: off, len: len, b"i8mm") { return TargetMask.extFeatI8mm }
        if TargetMask.eqBytes(src, off: off, len: len, b"bf16") { return TargetMask.extFeatBf16 }
        (TargetMask.eqBytes(src, off: off, len: len, b"sme2") || TargetMask.eqBytes(src, off: off, len: len, b"arm64-sme2")) ? TargetMask.extFeatSme2 : 0
    }

    /// Returns the baseline extended ARM64 ISA feature bits guaranteed on `targetCode`.
    /// Apple Silicon (macOS/iOS ARM64) guarantees `crc32 | dotprod | fhm`; generic Linux ARM64 guarantees `crc32`.
    pub static fun extFeatsForTargetId(_ t: u32) -> u32 spec { effects no_alloc, no_recursion } {
        let m: u32 = TargetMask.fromTargetId(t)
        if (m & TargetMask.archArm64) == 0 { return 0 }
        var ext: u32 = TargetMask.extFeatCrc32
        if (m & TargetMask.osDarwin) != 0 { ext |= TargetMask.extFeatDotprod | TargetMask.extFeatFhm }
        if (m & TargetMask.featArm64V86) != 0 { ext |= TargetMask.extFeatI8mm | TargetMask.extFeatBf16 }
        if (m & TargetMask.featArm64Sme2) != 0 { ext |= TargetMask.extFeatSme2 }
        ext
    }

    /// Lattice meet: intersects allowed arch/OS/ptr sets and unions required ISA features (`bits 18..31`).
    pub static fun meet(_ a: u32, _ b: u32) -> u32 spec { effects no_alloc, no_recursion } {
        ((a & b) & 0x0003_FFFF) | ((a | b) & 0xFFFC_0000)
    }

    /// Returns `true` iff `ctxMask` satisfies every arch, OS, pointer-width, and ISA feature constraint in `reqMask`.
    pub static fun satisfies(ctxMask: u32, reqMask: u32) -> bool spec { effects no_alloc, no_recursion } {
        let archOk: bool = (ctxMask & reqMask & 0x0000_00FF) != 0
        let osOk: bool = (ctxMask & reqMask & 0x0000_FF00) != 0
        let ptrOk: bool = (ctxMask & reqMask & 0x0003_0000) != 0
        let featOk: bool = ((reqMask & 0xFFFC_0000) & (~(ctxMask & 0xFFFC_0000))) == 0
        archOk && osOk && ptrOk && featOk
    }

    /// Returns `true` iff `(ctxMask, ctxExt)` satisfies both `reqMask` and every extended ISA bit in `reqExt`.
    pub static fun satisfiesExt(ctxMask: u32, ctxExt: u32, reqMask: u32, reqExt: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        TargetMask.satisfies(ctxMask: ctxMask, reqMask: reqMask) && (reqExt & (~ctxExt)) == 0
    }

    /// Returns the bitmask of requirements from `reqMask` NOT satisfied by `ctxMask` (`0` iff `satisfies` is true).
    pub static fun missingArchMask(ctxMask: u32, reqMask: u32) -> u32 spec { effects no_alloc, no_recursion } {
        var miss: u32 = (reqMask & 0xFFFC_0000) & (~(ctxMask & 0xFFFC_0000))
        if (ctxMask & reqMask & 0x0000_00FF) == 0 { miss |= reqMask & 0x0000_00FF }
        if (ctxMask & reqMask & 0x0000_FF00) == 0 { miss |= reqMask & 0x0000_FF00 }
        if (ctxMask & reqMask & 0x0003_0000) == 0 { miss |= reqMask & 0x0003_0000 }
        miss
    }

    private static fun appendTag(out: inout Span<u8>, pos: inout Span<usize>, _ tag: Span<u8>)
    spec { effects no_alloc, no_recursion } {
        if pos.count == 0 { return }
        var p: usize = pos[0]
        if p > 0 && p < out.count {
            out[p] = 44
            p +%= 1
        }
        for i in 0..tag.count {
            if p >= out.count { break }
            out[p] = tag[i]
            p +%= 1
        }
        pos[0] = p
    }

    private static fun formatArchBits(_ mask: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        if (mask & TargetMask.archArm64) != 0 { TargetMask.appendTag(&out, &pos, b"arm64") }
        if (mask & TargetMask.archX64) != 0 { TargetMask.appendTag(&out, &pos, b"x86_64") }
        if (mask & TargetMask.archX86) != 0 { TargetMask.appendTag(&out, &pos, b"x86") }
        if (mask & TargetMask.archRiscv64) != 0 { TargetMask.appendTag(&out, &pos, b"riscv64") }
        if (mask & TargetMask.archRiscv64Rvv) != 0 { TargetMask.appendTag(&out, &pos, b"riscv64-rvv") }
        if (mask & TargetMask.archWasm32) != 0 { TargetMask.appendTag(&out, &pos, b"wasm32") }
        if (mask & TargetMask.archMetalAir) != 0 { TargetMask.appendTag(&out, &pos, b"metal-air") }
    }

    private static fun formatOsAndPtrBits(_ mask: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        if (mask & TargetMask.osMacos) != 0 { TargetMask.appendTag(&out, &pos, b"macos") }
        if (mask & TargetMask.osLinux) != 0 { TargetMask.appendTag(&out, &pos, b"linux") }
        if (mask & TargetMask.osIos) != 0 { TargetMask.appendTag(&out, &pos, b"ios") }
        if (mask & TargetMask.osIossim) != 0 { TargetMask.appendTag(&out, &pos, b"iossim") }
        if (mask & TargetMask.osWasi) != 0 { TargetMask.appendTag(&out, &pos, b"wasi") }
        if (mask & TargetMask.osFreestanding) != 0 { TargetMask.appendTag(&out, &pos, b"freestanding") }
        if (mask & TargetMask.ptr32) != 0 { TargetMask.appendTag(&out, &pos, b"ptr32") }
        if (mask & TargetMask.ptr64) != 0 { TargetMask.appendTag(&out, &pos, b"ptr64") }
    }

    private static fun formatFeatBitsHi(_ mask: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        if (mask & TargetMask.featShani) != 0 { TargetMask.appendTag(&out, &pos, b"shani") }
        if (mask & TargetMask.featRvv) != 0 { TargetMask.appendTag(&out, &pos, b"rvv") }
        if (mask & TargetMask.featZbc) != 0 { TargetMask.appendTag(&out, &pos, b"zbc") }
        if (mask & TargetMask.featSimd128) != 0 { TargetMask.appendTag(&out, &pos, b"simd128") }
        if (mask & TargetMask.featClmul) != 0 { TargetMask.appendTag(&out, &pos, b"clmul") }
        if (mask & TargetMask.featArm64Sme) != 0 { TargetMask.appendTag(&out, &pos, b"sme") }
        if (mask & TargetMask.featArm64V86) != 0 { TargetMask.appendTag(&out, &pos, b"arm64-v86") }
        if (mask & TargetMask.featArm64Sme2) != 0 { TargetMask.appendTag(&out, &pos, b"sme2") }
    }

    /// Formats set extended ARMv8.2–v9.2 ISA feature bits (`extFeat*`) as comma-separated ASCII tags into `out`.
    pub static fun formatExtFeats(_ extMask: u32, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        if (extMask & TargetMask.extFeatCrc32) != 0 { TargetMask.appendTag(&out, &pos, b"crc32") }
        if (extMask & TargetMask.extFeatDotprod) != 0 { TargetMask.appendTag(&out, &pos, b"dotprod") }
        if (extMask & TargetMask.extFeatFhm) != 0 { TargetMask.appendTag(&out, &pos, b"fhm") }
        if (extMask & TargetMask.extFeatI8mm) != 0 { TargetMask.appendTag(&out, &pos, b"i8mm") }
        if (extMask & TargetMask.extFeatBf16) != 0 { TargetMask.appendTag(&out, &pos, b"bf16") }
        if (extMask & TargetMask.extFeatSme2) != 0 { TargetMask.appendTag(&out, &pos, b"sme2") }
        pos[0]
    }

    private static fun formatFeatBits(_ mask: u32, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        if (mask & TargetMask.featNeon) != 0 { TargetMask.appendTag(&out, &pos, b"neon") }
        if (mask & TargetMask.featSha2) != 0 { TargetMask.appendTag(&out, &pos, b"sha2") }
        if (mask & TargetMask.featSha512) != 0 { TargetMask.appendTag(&out, &pos, b"sha512") }
        if (mask & TargetMask.featAes) != 0 { TargetMask.appendTag(&out, &pos, b"aes") }
        if (mask & TargetMask.featAvx2) != 0 { TargetMask.appendTag(&out, &pos, b"avx2") }
        if (mask & TargetMask.featAvx512) != 0 { TargetMask.appendTag(&out, &pos, b"avx512") }
        TargetMask.formatFeatBitsHi(mask, &out, &pos)
    }

    /// Formats the set bits of `mask` as comma-separated ASCII tags into `out` and returns bytes written.
    pub static fun formatArchMask(_ mask: u32, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        TargetMask.formatArchBits(mask, &out, &pos)
        TargetMask.formatOsAndPtrBits(mask, &out, &pos)
        TargetMask.formatFeatBits(mask, &out, &pos)
        pos[0]
    }
}

test "TargetMask resolves all 9 targets, lattice meet, satisfies, missingArchMask, and formatting" {
    let arm: u32 = TargetMask.fromTargetId(0)
    let x64: u32 = TargetMask.fromTargetId(1)
    let x64V4: u32 = TargetMask.fromTargetId(1 | (1 << 12))
    let i686: u32 = TargetMask.fromTargetId(2 | (4 << 12))
    let rv64: u32 = TargetMask.fromTargetId(2 | (5 << 12))
    let rvv: u32 = TargetMask.fromTargetId(2 | (6 << 12))
    let wasm: u32 = TargetMask.fromTargetId(2)

    expect(TargetMask.satisfies(ctxMask: arm, reqMask: TargetMask.portable))
    expect(TargetMask.satisfies(ctxMask: x64, reqMask: TargetMask.fromName(b"avx2", off: 0, len: 4)))
    expect(!TargetMask.satisfies(ctxMask: x64, reqMask: TargetMask.fromName(b"avx512", off: 0, len: 6)))
    expect(TargetMask.satisfies(ctxMask: x64V4, reqMask: TargetMask.fromName(b"avx512", off: 0, len: 6)))
    expect(!TargetMask.satisfies(ctxMask: x64, reqMask: TargetMask.fromName(b"sha512", off: 0, len: 6)))
    expect(TargetMask.satisfies(ctxMask: i686, reqMask: TargetMask.fromName(b"ptr32", off: 0, len: 5)))
    expect(!TargetMask.satisfies(ctxMask: i686, reqMask: TargetMask.fromName(b"ptr64", off: 0, len: 5)))
    expect(TargetMask.satisfies(ctxMask: rv64, reqMask: TargetMask.fromName(b"riscv64", off: 0, len: 7)))
    expect(TargetMask.satisfies(ctxMask: rvv, reqMask: TargetMask.fromName(b"rvv", off: 0, len: 3)))
    expect(TargetMask.satisfies(ctxMask: wasm, reqMask: TargetMask.fromName(b"simd128", off: 0, len: 7)))

    let reqArmSha512: u32 = TargetMask.meet(TargetMask.fromName(b"arm64", off: 0, len: 5), TargetMask.fromName(b"sha512", off: 0, len: 6))
    let miss: u32 = TargetMask.missingArchMask(ctxMask: x64, reqMask: reqArmSha512)
    expect(miss == (TargetMask.archArm64 | TargetMask.featSha512))
    var buf = Span<u8>(stack: 64)
    let n: usize = TargetMask.formatArchMask(miss, &buf)
    expect(n == 12 && buf[0] == 'a' && buf[5] == ',' && buf[6] == 's')
}
