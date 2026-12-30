/// `al` Synthetic Runtime & Builtin Symbol Name Tables (`proven`).
///
/// Maps synthetic token tags emitted by the LLVM binary-IR lowerer (`0xFFFF_FF10..0xFFFF_FFEE`)
/// to their canonical C/LLVM runtime symbol names (`Simd*`, `HeapBuf*`, `UnsafeRawBuffer*`,
/// `Atomic*`, `Hasher*`, `ConstantTime*`, async/sync, and string-interpolation helpers).
proven mod compiler.driver.al_capi_synth

/// Pure lookup table from synthetic token IDs to LLVM/runtime symbol names.
pub struct DriverCapiSynth {
    /// Returns the runtime symbol name for `Simd4<u32>` synthetic tokens (`0xFFFF_FFD0..0xFFFF_FFDC`).
    pub static fun synthSimd4Name(_ nameTok: u32) -> Str
    spec {
        effects no_alloc, no_recursion
    } {
        switch nameTok {
            case 0xFFFF_FFD0 { "Simd4__add" }
            case 0xFFFF_FFD1 { "Simd4__xor" }
            case 0xFFFF_FFD2 { "Simd4__bswap" }
            case 0xFFFF_FFD3 { "Simd4__rotl" }
            case 0xFFFF_FFD4 { "Simd4__rotate_lanes" }
            case 0xFFFF_FFD5 { "Simd4__sha256h" }
            case 0xFFFF_FFD6 { "Simd4__sha256h2" }
            case 0xFFFF_FFD7 { "Simd4__sha256su0" }
            case 0xFFFF_FFD8 { "Simd4__sha256su1" }
            case 0xFFFF_FFD9 { "Simd4__store" }
            case 0xFFFF_FFDA { "Simd4__store_u32" }
            case 0xFFFF_FFDB { "Simd4__load_u32" }
            default { "Simd4__load" }
        }
    }

    /// Returns the runtime symbol name for extended `Simd2<u64>` synthetic tokens (`0xFFFF_FFA0..0xFFFF_FFAF`).
    pub static fun synthSimd2ExtName(_ nameTok: u32) -> Str
    spec {
        effects no_alloc, no_recursion
    } {
        switch nameTok {
            case 0xFFFF_FFA0 { "Simd2__blamka" }
            case 0xFFFF_FFA1 { "Simd2__xar" }
            case 0xFFFF_FFA2 { "Simd2__eor3" }
            case 0xFFFF_FFA3 { "Simd2__reduce_xor" }
            case 0xFFFF_FFA4 { "Simd2__swap" }
            case 0xFFFF_FFA5 { "Simd2__blend_hl" }
            case 0xFFFF_FFA6 { "Simd2__zip_lo" }
            case 0xFFFF_FFA7 { "Simd2__zip_hi" }
            case 0xFFFF_FFA8 { "Simd2__reduce_add" }
            case 0xFFFF_FFA9 { "Simd2__umlal_lo" }
            case 0xFFFF_FFAA { "Simd2__umlal_hi" }
            case 0xFFFF_FFAB { "Simd2__as_simd4" }
            case 0xFFFF_FFAC { "Simd2__shl" }
            case 0xFFFF_FFAD { "Simd2__shr" }
            case 0xFFFF_FFAE { "Simd2__and" }
            default { "Simd2__or" }
        }
    }

    /// Returns the runtime symbol name for `Simd2<u64>` synthetic tokens (`0xFFFF_FFA0..0xFFFF_FFBD`).
    pub static fun synthSimd2Name(_ nameTok: u32) -> Str
    spec {
        effects no_alloc, no_recursion
    } {
        if nameTok >= 0xFFFF_FFA0 && nameTok <= 0xFFFF_FFAF {
            return DriverCapiSynth.synthSimd2ExtName(nameTok)
        }
        switch nameTok {
            case 0xFFFF_FFB0 { "Simd2__lane" }
            case 0xFFFF_FFB1 { "Simd2__add" }
            case 0xFFFF_FFB2 { "Simd2__xor" }
            case 0xFFFF_FFB3 { "Simd2__bswap" }
            case 0xFFFF_FFB4 { "Simd2__pmull" }
            case 0xFFFF_FFB5 { "Simd2__pmull_hi" }
            case 0xFFFF_FFB6 { "Simd2__store" }
            case 0xFFFF_FFB7 { "Simd2__store_u64" }
            case 0xFFFF_FFB8 { "Simd2__load_u64" }
            case 0xFFFF_FFBA { "Simd2__sha512h" }
            case 0xFFFF_FFBB { "Simd2__sha512h2" }
            case 0xFFFF_FFBC { "Simd2__sha512su0" }
            case 0xFFFF_FFBD { "Simd2__sha512su1" }
            default { "Simd2__load" }
        }
    }

    /// Returns the runtime symbol name for `Simd16<u8>` extended synthetic tokens (`0xFFFF_FFC0..0xFFFF_FFCE`).
    pub static fun synthSimd16ExtName(_ nameTok: u32) -> Str
    spec {
        effects no_alloc, no_recursion
    } {
        switch nameTok {
            case 0xFFFF_FFC0 { "Simd16__aese" }
            case 0xFFFF_FFC1 { "Simd16__aesmc" }
            case 0xFFFF_FFC2 { "Simd16__xor" }
            case 0xFFFF_FFC3 { "Simd16__movemask" }
            case 0xFFFF_FFC4 { "Simd16__min" }
            case 0xFFFF_FFC5 { "Simd16__and" }
            case 0xFFFF_FFC6 { "Simd16__or" }
            case 0xFFFF_FFC7 { "Simd16__movemask64" }
            case 0xFFFF_FFC8 { "Simd16__as_simd4" }
            case 0xFFFF_FFC9 { "Simd4__as_simd16" }
            case 0xFFFF_FFCA { "Simd16__tbl" }
            case 0xFFFF_FFCB { "Simd16__sub" }
            case 0xFFFF_FFCC { "Simd16__shl" }
            case 0xFFFF_FFCD { "Simd16__shr" }
            default { "Simd16__store" }
        }
    }

    /// Returns the runtime symbol name for `HeapBuf` and `UnsafeRawBuffer` synthetic tokens (`0xFFFF_FF60..0xFFFF_FF6F`).
    pub static fun synthModernSpellingName(_ nameTok: u32) -> Str
    spec {
        effects no_alloc, no_recursion
    } {
        switch nameTok {
            case 0xFFFF_FF60 { "HeapBuf__free" }
            case 0xFFFF_FF61 { "UnsafeRawBuffer__load_u8" }
            case 0xFFFF_FF62 { "UnsafeRawBuffer__load_u32" }
            case 0xFFFF_FF63 { "UnsafeRawBuffer__load_u64" }
            case 0xFFFF_FF64 { "UnsafeRawBuffer__store_u8" }
            case 0xFFFF_FF65 { "UnsafeRawBuffer__store_u32" }
            case 0xFFFF_FF66 { "UnsafeRawBuffer__store_u64" }
            case 0xFFFF_FF6A { "UnsafeRawBuffer__load_u16" }
            case 0xFFFF_FF6B { "UnsafeRawBuffer__load_f32" }
            case 0xFFFF_FF6C { "UnsafeRawBuffer__load_f64" }
            case 0xFFFF_FF6D { "UnsafeRawBuffer__store_u16" }
            case 0xFFFF_FF6E { "UnsafeRawBuffer__store_f32" }
            default { "UnsafeRawBuffer__store_f64" }
        }
    }

    /// Returns the runtime symbol name for `Atomic` / `Atomic32` synthetic tokens (`0xFFFF_FF50..0xFFFF_FF59`).
    pub static fun synthAtomicName(_ nameTok: u32) -> Str
    spec {
        effects no_alloc, no_recursion
    } {
        switch nameTok {
            case 0xFFFF_FF50 { "Atomic__load" }
            case 0xFFFF_FF51 { "Atomic__store" }
            case 0xFFFF_FF52 { "Atomic__fetchAdd" }
            case 0xFFFF_FF53 { "Atomic__fetchSubtract" }
            case 0xFFFF_FF54 { "Atomic__compareExchange" }
            case 0xFFFF_FF55 { "Atomic32__load" }
            case 0xFFFF_FF56 { "Atomic32__store" }
            case 0xFFFF_FF57 { "Atomic32__fetchAdd" }
            case 0xFFFF_FF58 { "Atomic32__fetchSubtract" }
            default { "Atomic32__compareExchange" }
        }
    }

    private static fun synthMisc4xName(_ nameTok: u32) -> Str
    spec {
        effects no_alloc, no_recursion
    } {
        switch nameTok {
            case 0xFFFF_FF40 { "__al_noop_fn" }
            case 0xFFFF_FF41 { "ConstantTime__beginTimingSafe" }
            case 0xFFFF_FF42 { "ConstantTime__endTimingSafe" }
            case 0xFFFF_FF43 { "HeapBuf__munmap" }
            case 0xFFFF_FF44 { "HeapBuf__munmap_u64" }
            case 0xFFFF_FF45 { "__al_str_eq" }
            case 0xFFFF_FF46 { "__al_bytes_eq" }
            case 0xFFFF_FF47 { "UnsafeRawBuffer__pointerToU64" }
            case 0xFFFF_FF48 { "__al_interp_new" }
            case 0xFFFF_FF49 { "__al_interp_bytes" }
            case 0xFFFF_FF4A { "__al_interp_cstr" }
            case 0xFFFF_FF4B { "__al_interp_i64" }
            case 0xFFFF_FF4C { "__al_interp_u64" }
            case 0xFFFF_FF4D { "__al_interp_f64" }
            case 0xFFFF_FF4E { "__al_interp_bool" }
            default { "__al_interp_f64_fixed" }
        }
    }

    private static fun synthWideAndSyncName(_ nameTok: u32) -> Str
    spec {
        effects no_alloc, no_recursion
    } {
        switch nameTok {
            case 0xFFFF_FF37 { "__al_uadd_sat_i128" }
            case 0xFFFF_FF38 { "__al_usub_sat_i128" }
            case 0xFFFF_FF39 { "__al_sadd_sat_i128" }
            case 0xFFFF_FF3A { "__al_ssub_sat_i128" }
            case 0xFFFF_FF3B { "__al_umul_sat_i128" }
            case 0xFFFF_FF3C { "__al_smul_sat_i128" }
            case 0xFFFF_FF3D { "os_unfair_lock_lock" }
            case 0xFFFF_FF3E { "os_unfair_lock_unlock" }
            default { "__al_tg_run" }
        }
    }

    private static fun synthAsyncName(_ nameTok: u32) -> Str
    spec {
        effects no_alloc, no_recursion
    } {
        if nameTok >= 0xFFFF_FF37 {
            return DriverCapiSynth.synthWideAndSyncName(nameTok)
        }
        switch nameTok {
            case 0xFFFF_FF30 { "__al_async_alloc" }
            case 0xFFFF_FF31 { "__al_async_spawn" }
            case 0xFFFF_FF32 { "__al_async_join" }
            case 0xFFFF_FF33 { "__al_async_span" }
            case 0xFFFF_FF34 { "__al_async_drop" }
            case 0xFFFF_FF35 { "__al_cls_set" }
            default { "__al_cls_get" }
        }
    }

    private static fun synthSimd4F32Name(_ nameTok: u32) -> Str
    spec {
        effects no_alloc, no_recursion
    } {
        switch nameTok {
            case 0xFFFF_FF20 { "Simd4F32__make" }
            case 0xFFFF_FF21 { "Simd4F32__splat" }
            case 0xFFFF_FF22 { "Simd4F32__load" }
            case 0xFFFF_FF23 { "Simd4F32__fma" }
            case 0xFFFF_FF24 { "Simd4F32__store" }
            case 0xFFFF_FF25 { "Simd4F32__lane" }
            case 0xFFFF_FF26 { "Simd4F32__reduce_add" }
            case 0xFFFF_FF27 { "Simd4F32__add" }
            case 0xFFFF_FF28 { "Simd4F32__sub" }
            case 0xFFFF_FF29 { "Simd4F32__mul" }
            case 0xFFFF_FF2A { "Simd4F32__min" }
            case 0xFFFF_FF2B { "Simd4F32__max" }
            case 0xFFFF_FF2D { "Simd4F32__div" }
            case 0xFFFF_FF2E { "Simd4F32__sqrt" }
            default { "Simd4F32__loadF16" }
        }
    }

    private static fun synthSimd4ExtName(_ nameTok: u32) -> Str
    spec {
        effects no_alloc, no_recursion
    } {
        if nameTok >= 0xFFFF_FF20 {
            return DriverCapiSynth.synthSimd4F32Name(nameTok)
        }
        switch nameTok {
            case 0xFFFF_FF10 { "Simd4__lane" }
            case 0xFFFF_FF11 { "Simd4__min" }
            case 0xFFFF_FF12 { "Simd4__max" }
            case 0xFFFF_FF13 { "Simd4__reduce_add" }
            case 0xFFFF_FF14 { "Simd4__sub" }
            case 0xFFFF_FF15 { "Simd4__mul" }
            case 0xFFFF_FF16 { "Simd4__sdot" }
            case 0xFFFF_FF17 { "Simd4__udot" }
            case 0xFFFF_FF18 { "Simd4__zip_lo" }
            case 0xFFFF_FF19 { "Simd4__zip_hi" }
            case 0xFFFF_FF1A { "Simd4__umull_lo" }
            case 0xFFFF_FF1B { "Simd4__umull_hi" }
            case 0xFFFF_FF1C { "Simd4__as_simd2" }
            case 0xFFFF_FF1D { "Simd4__and" }
            case 0xFFFF_FF1E { "Simd4__shl" }
            default { "Simd4__shr" }
        }
    }

    private static fun synthCtOrPtrName(_ nameTok: u32) -> Str
    spec {
        effects no_alloc, no_recursion
    } {
        switch nameTok {
            case 0xFFFF_FF95 { "UnsafeRawBuffer__trap" }
            case 0xFFFF_FF96 { "ConstantTime__select_u8" }
            case 0xFFFF_FF97 { "ConstantTime__select_u32" }
            case 0xFFFF_FF98 { "ConstantTime__select_u64" }
            case 0xFFFF_FF99 { "UnsafeRawBuffer__u64ToPointer" }
            case 0xFFFF_FF9A { "ConstantTime__wipe_bytes" }
            case 0xFFFF_FF9B { "__al_trap_fork" }
            case 0xFFFF_FF9C { "__al_trap_exit" }
            case 0xFFFF_FF9D { "__al_trap_wait" }
            case 0xFFFF_FF9E { "__al_expect_fail" }
            default { "" }
        }
    }

    /// Returns the runtime symbol name for `Simd2<f64>` & `Simd8<u16>` synthetic tokens (`0xFFFF_FF70..0xFFFF_FF80`).
    private static fun synthSimd2F64Or8Name(_ nameTok: u32) -> Str
    spec { effects no_alloc, no_recursion } {
        switch nameTok {
            case 0xFFFF_FF70 { "Simd2F64__make" }
            case 0xFFFF_FF71 { "Simd2F64__splat" }
            case 0xFFFF_FF72 { "Simd2F64__lane" }
            case 0xFFFF_FF73 { "Simd2__add_f64" }
            case 0xFFFF_FF74 { "Simd2__sub_f64" }
            case 0xFFFF_FF75 { "Simd2__mul_f64" }
            case 0xFFFF_FF76 { "Simd2__div_f64" }
            case 0xFFFF_FF78 { "Simd8__make" }
            case 0xFFFF_FF79 { "Simd8__splat" }
            case 0xFFFF_FF7A { "Simd8__lane" }
            case 0xFFFF_FF7B { "Simd8__add" }
            case 0xFFFF_FF7C { "Simd8__sub" }
            case 0xFFFF_FF7D { "Simd8__mul" }
            case 0xFFFF_FF7E { "Simd8__and" }
            case 0xFFFF_FF7F { "Simd8__or" }
            default { "Simd8__xor" }
        }
    }

    /// Returns the runtime symbol name for 256-bit `Simd8<f32>` (`0xFFFF_FE80..0xFFFF_FE8D`) & `Simd8<u32>` (`0xFFFF_FE90..0xFFFF_FE9E`).
    private static fun synthSimd8WideName(_ nameTok: u32) -> Str
    spec { effects no_alloc, no_recursion } {
        if nameTok <= 0xFFFF_FE8F {
            switch nameTok {
                case 0xFFFF_FE80 { "Simd8F32__make" }
                case 0xFFFF_FE81 { "Simd8F32__splat" }
                case 0xFFFF_FE82 { "Simd8F32__load" }
                case 0xFFFF_FE83 { "Simd8F32__store" }
                case 0xFFFF_FE84 { "Simd8F32__lane" }
                case 0xFFFF_FE85 { "Simd8F32__add" }
                case 0xFFFF_FE86 { "Simd8F32__sub" }
                case 0xFFFF_FE87 { "Simd8F32__mul" }
                case 0xFFFF_FE88 { "Simd8F32__div" }
                case 0xFFFF_FE89 { "Simd8F32__fma" }
                case 0xFFFF_FE8A { "Simd8F32__sqrt" }
                case 0xFFFF_FE8B { "Simd8F32__min" }
                case 0xFFFF_FE8C { "Simd8F32__max" }
                default { "Simd8F32__reduce_add" }
            }
        } else {
            switch nameTok {
                case 0xFFFF_FE90 { "Simd8U32__make" }
                case 0xFFFF_FE91 { "Simd8U32__splat" }
                case 0xFFFF_FE92 { "Simd8U32__load" }
                case 0xFFFF_FE93 { "Simd8U32__store" }
                case 0xFFFF_FE94 { "Simd8U32__lane" }
                case 0xFFFF_FE95 { "Simd8U32__add" }
                case 0xFFFF_FE96 { "Simd8U32__sub" }
                case 0xFFFF_FE97 { "Simd8U32__mul" }
                case 0xFFFF_FE98 { "Simd8U32__and" }
                case 0xFFFF_FE99 { "Simd8U32__or" }
                case 0xFFFF_FE9A { "Simd8U32__xor" }
                case 0xFFFF_FE9B { "Simd8U32__shl" }
                case 0xFFFF_FE9C { "Simd8U32__shr" }
                case 0xFFFF_FE9D { "Simd8U32__load_u8" }
                default { "Simd8U32__store_u8" }
            }
        }
    }

    /// Returns the runtime symbol name for `Simd2<f64>` (`0xFFFF_FE70..76`) & ARMv8.6-A AI/crypto/DSP (`0xFFFF_FE6E..6F, FE77..7F`).
    private static fun synthSimd2F64ExtName(_ nameTok: u32) -> Str
    spec { effects no_alloc, no_recursion } {
        switch nameTok {
            case 0xFFFF_FE6E { "Simd4__sha256h_pair" }
            case 0xFFFF_FE6F { "Simd4__sqrdmlah" }
            case 0xFFFF_FE70 { "Simd2__load_f64" }
            case 0xFFFF_FE71 { "Simd2__store_f64" }
            case 0xFFFF_FE72 { "Simd2__fma_f64" }
            case 0xFFFF_FE73 { "Simd2__sqrt_f64" }
            case 0xFFFF_FE74 { "Simd2__min_f64" }
            case 0xFFFF_FE75 { "Simd2__max_f64" }
            case 0xFFFF_FE77 { "Simd4F32__bfmmla" }
            case 0xFFFF_FE78 { "Simd2__bcax" }
            case 0xFFFF_FE79 { "Simd2__rax1" }
            case 0xFFFF_FE7A { "Simd4__smmla" }
            case 0xFFFF_FE7B { "Simd4__ummla" }
            case 0xFFFF_FE7C { "Simd4__usdot" }
            case 0xFFFF_FE7D { "Simd4F32__bfdot" }
            case 0xFFFF_FE7E { "Simd4F32__fmlal" }
            case 0xFFFF_FE7F { "Simd4F32__fmlal2" }
            default { "Simd2__reduce_add_f64" }
        }
    }

    /// Resolves synthetic runtime tokens in `0xFFFF_FE6E..0xFFFF_FF9F`.
    pub static fun synthModernOrAtomicName(_ nameTok: u32) -> Str
    spec {
        effects no_alloc, no_recursion
    } {
        if nameTok >= 0xFFFF_FE6E && nameTok <= 0xFFFF_FE7F {
            return DriverCapiSynth.synthSimd2F64ExtName(nameTok)
        }
        if nameTok >= 0xFFFF_FE80 && nameTok <= 0xFFFF_FE9F {
            return DriverCapiSynth.synthSimd8WideName(nameTok)
        }
        if nameTok <= 0xFFFF_FF2F {
            return DriverCapiSynth.synthSimd4ExtName(nameTok)
        }
        if nameTok <= 0xFFFF_FF3F {
            return DriverCapiSynth.synthAsyncName(nameTok)
        }
        if nameTok <= 0xFFFF_FF4F {
            return DriverCapiSynth.synthMisc4xName(nameTok)
        }
        if nameTok <= 0xFFFF_FF59 {
            return DriverCapiSynth.synthAtomicName(nameTok)
        }
        if nameTok <= 0xFFFF_FF6F {
            return DriverCapiSynth.synthModernSpellingName(nameTok)
        }
        if nameTok <= 0xFFFF_FF80 {
            return DriverCapiSynth.synthSimd2F64Or8Name(nameTok)
        }
        DriverCapiSynth.synthCtOrPtrName(nameTok)
    }

    /// Resolves any synthetic runtime token in `0xFFFF_FF10..0xFFFF_FFEE` to its LLVM symbol name.
    pub static fun synthHeapName(_ nameTok: u32) -> Str
    spec {
        effects no_alloc, no_recursion
    } {
        if nameTok <= 0xFFFF_FF9F {
            return DriverCapiSynth.synthModernOrAtomicName(nameTok)
        }
        if nameTok >= 0xFFFF_FFA0 && nameTok <= 0xFFFF_FFBD {
            return DriverCapiSynth.synthSimd2Name(nameTok)
        }
        if nameTok >= 0xFFFF_FFC0 && nameTok <= 0xFFFF_FFCE {
            return DriverCapiSynth.synthSimd16ExtName(nameTok)
        }
        if nameTok >= 0xFFFF_FFD0 && nameTok <= 0xFFFF_FFDC {
            return DriverCapiSynth.synthSimd4Name(nameTok)
        }
        switch nameTok {
            case 0xFFFF_FFEF { "HeapBuf__alloc_obj" }
            case 0xFFFF_FFE4 { "HeapBuf__mmap_u64" }
            case 0xFFFF_FFE3 { "HeapBuf__mmap" }
            case 0xFFFF_FFE2 { "HeapBuf__alloc_u64" }
            case 0xFFFF_FFE1 { "HeapBuf__alloc_u32" }
            case 0xFFFF_FFE5 { "Simd16__eq_mask" }
            case 0xFFFF_FFE6 { "Simd16__any_nonzero" }
            case 0xFFFF_FFE7 { "Simd16__all_zero" }
            case 0xFFFF_FFE8 { "Hasher__combineI64" }
            case 0xFFFF_FFE9 { "Hasher__combineU32" }
            case 0xFFFF_FFEA { "Hasher__combineI32" }
            case 0xFFFF_FFEB { "Hasher__combineU8" }
            case 0xFFFF_FFEC { "Hasher__combineBool" }
            case 0xFFFF_FFED { "Hasher__combineBytes" }
            case 0xFFFF_FFEE { "Hasher__combineU64" }
            default { "HeapBuf__alloc" }
        }
    }
}

test "DriverCapiSynth maps SIMD, Atomic, ConstantTime, and HeapBuf synthetic tokens accurately" {
    expect(DriverCapiSynth.synthHeapName(0xFFFF_FF20) == "Simd4F32__make")
    expect(DriverCapiSynth.synthHeapName(0xFFFF_FF30) == "__al_async_alloc")
    expect(DriverCapiSynth.synthHeapName(0xFFFF_FF3D) == "os_unfair_lock_lock")
    expect(DriverCapiSynth.synthHeapName(0xFFFF_FF50) == "Atomic__load")
    expect(DriverCapiSynth.synthHeapName(0xFFFF_FF61) == "UnsafeRawBuffer__load_u8")
    expect(DriverCapiSynth.synthHeapName(0xFFFF_FF9A) == "ConstantTime__wipe_bytes")
    expect(DriverCapiSynth.synthHeapName(0xFFFF_FF9B) == "__al_trap_fork")
    expect(DriverCapiSynth.synthHeapName(0xFFFF_FF9C) == "__al_trap_exit")
    expect(DriverCapiSynth.synthHeapName(0xFFFF_FF9D) == "__al_trap_wait")
    expect(DriverCapiSynth.synthHeapName(0xFFFF_FFA0) == "Simd2__blamka")
    expect(DriverCapiSynth.synthHeapName(0xFFFF_FFBA) == "Simd2__sha512h")
    expect(DriverCapiSynth.synthHeapName(0xFFFF_FFBD) == "Simd2__sha512su1")
    expect(DriverCapiSynth.synthHeapName(0xFFFF_FFC0) == "Simd16__aese")
    expect(DriverCapiSynth.synthHeapName(0xFFFF_FFD5) == "Simd4__sha256h")
    expect(DriverCapiSynth.synthHeapName(0xFFFF_FFEE) == "Hasher__combineU64")
}
