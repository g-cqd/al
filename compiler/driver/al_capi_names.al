/// 100% `al` Zero-Text Binary `LlvmBuilder` -> Direct `LLVMBuild*` Name & Type Helpers.
///
/// Maps binary IR type IDs to cached `LLVMTypeRef` slots, invokes indirect C-API function pointers,
/// and constructs mangled LLVM function symbol names (delegating synthetic tables to `DriverCapiSynth`).
mod compiler.driver.al_capi_names

use compiler.abi.wire
use compiler.driver.al_capi_core
use compiler.driver.al_capi_objc
use compiler.driver.al_capi_rt
use compiler.driver.al_capi_synth
use compiler.driver.al_fs
use compiler.parser.cursor

native fun dlopen(_ path: Str, _ mode: i32) -> Str
native fun dlsym(_ handle: Str, _ symbol: Str) -> Str

/// `al` C-API type resolver, indirect call trampolines, and LLVM function name builder.
pub struct DriverCapiNames {
    /// Invokes a 1-argument C-API function pointer.
    pub static fun c1(_ fnAddr: u64, _ a: u64) -> u64 { DriverCapiCore.c1(fnAddr, a) }
    /// Invokes a 2-argument C-API function pointer.
    pub static fun c2(_ fnAddr: u64, _ a: u64, _ b: u64) -> u64 { DriverCapiCore.c2(fnAddr, a, b) }
    /// Invokes a 3-argument C-API function pointer.
    pub static fun c3(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64) -> u64 { DriverCapiCore.c3(fnAddr, a, b, c) }
    /// Invokes a 4-argument C-API function pointer.
    pub static fun c4(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64) -> u64 { DriverCapiCore.c4(fnAddr, a, b, c, d) }
    /// Invokes a 5-argument C-API function pointer.
    pub static fun c5(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64) -> u64 { DriverCapiCore.c5(fnAddr, a, b, c, d, e) }
    /// Invokes a 6-argument C-API function pointer.
    pub static fun c6(_ fnAddr: u64, _ a: u64, _ b: u64, _ c: u64, _ d: u64, _ e: u64, _ g: u64) -> u64 { DriverCapiCore.c6(fnAddr, a, b, c, d, e, g) }

    private static fun buildVecTy(_ elemTy: u64, lanes: u64, fallback: u64) -> u64 {
        let rtldDef: u64 = Target.os == .linux ? 0 : 0xFFFF_FFFF_FFFF_FFFE
        var vf: Str = dlsym(rtldDef as Str, "LLVMVectorType")
        if (vf as u64) == 0 && Target.os == .linux {
            let h: Str = dlopen("libLLVM.so", 5)
            if (h as u64) != 0 { vf = dlsym(h, "LLVMVectorType") }
        }
        (vf as u64) != 0 ? DriverCapiNames.c2(vf as u64, elemTy, lanes) : fallback
    }

    private static fun buildSimdHiVecTy(_ ct: Span<u64>, _ id: u32) -> u64 {
        switch id {
            case 50 { DriverCapiNames.buildVecTy(ct[25], lanes: 2, fallback: ct[28]) }
            case 51 { DriverCapiNames.buildVecTy(ct[3], lanes: 8, fallback: ct[27]) }
            case 52 { DriverCapiNames.buildVecTy(ct[24], lanes: 8, fallback: ct[32]) }
            default { DriverCapiNames.buildVecTy(ct[4], lanes: 8, fallback: ct[27]) }
        }
    }

    private static fun tyOfHi(_ ct: Span<u64>, _ id: u32) -> u64 {
        if id >= 50 && id <= 53 { return DriverCapiNames.buildSimdHiVecTy(ct, id) }
        if id >= 44 && id <= 48 && ct.count >= 50 { return ct[(45 +% (id -% 44)) as usize] }
        if id >= 30 && id <= 39 { return ct[6] }
        if id == 40 { return ct[32] }
        if id == 28 || id == 29 { return id == 28 ? ct[2] : ct[3] }
        ct[7]
    }

    /// Maps an internal LLVM binary-IR type ID (`0..43`) to its cached `LLVMTypeRef` in `ct`.
    pub static fun tyOf(_ ct: Span<u64>, _ id: u32) -> u64 {
        if id >= 23 {
            return DriverCapiNames.tyOfHi(ct, id)
        }
        switch id {
            case 14 { ct[4] }
            case 15 { ct[5] }
            case 16, 17 { ct[23] }
            case 18 { ct[24] }
            case 19 { ct[25] }
            case 20 { ct[26] }
            case 21 { ct[27] }
            case 22 { ct[28] }
            default { id <= 13 ? ct[id as usize] : ct[5] }
        }
    }

    /// Copies token `ti`'s source spelling into `out[pos...]`, returning the updated cursor.
    pub static fun copyTok(_ src: Span<u8>, _ toks: Span<u64>, ti: u32, out: inout Span<u8>, at pos: usize) -> usize {
        if (ti as usize) >= toks.count {
            return pos
        }
        let tok: u64 = toks[ti as usize]
        let off: usize = tokenOffset(tok)
        let n: usize = tokenLength(tok)
        var p: usize = pos
        for i in 0..n {
            if off +% i < src.count && p +% 1 < out.count {
                out[p] = src[off +% i]
                p +%= 1
            }
        }
        p
    }

    /// Writes `__al_async_<id>\0` into `out[0...]`.
    pub static fun formatAsyncName(asyncId: u32, out: inout Span<u8>) {
        let p: usize = DriverFS.copyStr("__al_async_", &out, at: 0)
        var pos: usize = p > 0 ? (p -% 1) : 0
        var rev = Span<u8>(stack: 16)
        var v: u32 = asyncId
        var n: usize = 0
        if v == 0 {
            rev[0] = 48
            n = 1
        }
        for v > 0 && n < 12 limit 12 {
            let q: u32 = v / 10
            rev[n] = (48 +% (v -% q *% 10)) as u8
            v = q
            n +%= 1
        }
        for i in 0..n {
            if pos +% i < out.count {
                out[pos +% i] = rev[n -% 1 -% i]
            }
        }
        if pos +% n < out.count {
            out[pos +% n] = 0
        }
    }

    /// Resolves any synthetic runtime token to its LLVM symbol name.
    pub static fun synthHeapName(_ nameTok: u32) -> Str {
        DriverCapiSynth.synthHeapName(nameTok)
    }

    /// Returns `true` iff `out[0..<len]` spells `"main"`.
    pub static fun isMainName(_ out: Span<u8>, len: usize) -> bool {
        len == 4 && out[0] == 109 && out[1] == 97 && out[2] == 105 && out[3] == 110
    }

    /// Formats `<prefix><d>\0` (for `d < 20`) at `out[p...]`.
    pub static fun copyInitTag(_ prefix: Str, d: u32, p: usize, out: inout Span<u8>) -> bool {
        let endWithNul: usize = DriverFS.copyStr(prefix, &out, at: p)
        let end: usize = endWithNul > p ? (endWithNul -% 1) : p
        if d < 10 {
            if end < out.count {
                out[end] = (48 +% d) as u8
            }
            if end +% 1 < out.count {
                out[end +% 1] = 0
            }
            return true
        }
        if end +% 2 < out.count {
            out[end] = 49
            out[end +% 1] = (48 +% (d -% 10)) as u8
            out[end +% 2] = 0
        }
        true
    }

    /// Formats `init_h<3-hex>\0` at `out[p...]`.
    pub static fun copyInitHash(_ tag: u32, p: usize, out: inout Span<u8>) -> bool {
        let endWithNul: usize = DriverFS.copyStr("init_h", &out, at: p)
        let end: usize = endWithNul > p ? (endWithNul -% 1) : p
        for i in 0..3 {
            let nib: u32 = (tag >> ((8 -% (i *% 4)) as u32)) & 0xF
            if end +% i < out.count {
                out[end +% i] = (nib < 10 ? (48 +% nib) : (87 +% nib)) as u8
            }
        }
        if end +% 3 < out.count {
            out[end +% 3] = 0
        }
        true
    }

    private static fun copySpecialSynthMember(nameTok: u32, p: usize, out: inout Span<u8>) -> bool {
        switch nameTok {
            case 0xFFFF_FFDD { let _c: usize = DriverFS.copyStr("init", &out, at: p) }
            case 0xFFFF_FF97 { let _c: usize = DriverFS.copyStr("fromIntegerLiteral", &out, at: p) }
            case 0xFFFF_FF98 { let _c: usize = DriverFS.copyStr("fromArrayLiteral", &out, at: p) }
            case 0xFFFF_FF9B { let _c: usize = DriverFS.copyStr("release", &out, at: p) }
            case 0xFFFF_FF9C { let _c: usize = DriverFS.copyStr("subscript_get", &out, at: p) }
            case 0xFFFF_FF9D { let _c: usize = DriverFS.copyStr("subscript_set", &out, at: p) }
            default { return false }
        }
        true
    }

    /// Copies a synthetic member name (`init`, `init_N`, `init_hXXX`, `op_N`, `release`, `subscript_*`) into `out[p...]`.
    pub static fun copySyntheticMemberName(nameTok: u32, p: usize, out: inout Span<u8>) -> bool {
        if nameTok >= 0xFFFF_E000 && nameTok <= 0xFFFF_EFFF {
            return DriverCapiNames.copyInitHash(nameTok & 0x0FFF, p: p, &out)
        }
        if nameTok >= 0xFFFF_FF80 && nameTok <= 0xFFFF_FF8F {
            return DriverCapiNames.copyInitTag("init_", d: nameTok -% 0xFFFF_FF80, p: p, &out)
        }
        if nameTok >= 0xFFFF_FF91 && nameTok <= 0xFFFF_FF96 {
            let _co: usize = DriverFS.copyStr("op_0", &out, at: p)
            if p +% 3 < out.count {
                out[p +% 3] = (48 +% (nameTok -% 0xFFFF_FF90)) as u8
            }
            return true
        }
        DriverCapiNames.copySpecialSynthMember(nameTok: nameTok, p: p, &out)
    }

    /// Copies an overloaded method name `<base>_ov<3-hex>\0` into `out[pIn...]`.
    pub static fun copyOverloadName(
        _ src: Span<u8>, _ toks: Span<u64>, nameTok: u32, pIn: usize, out: inout Span<u8>
    ) {
        let ovTag: u32 = nameTok >> 20
        let p: usize = DriverCapiNames.copyTok(src, toks, ti: nameTok & 0xFFFFF, &out, at: pIn)
        let endWithNul: usize = DriverFS.copyStr("_ov", &out, at: p)
        let end: usize = endWithNul > p ? (endWithNul -% 1) : p
        for i in 0..3 {
            let nib: u32 = (ovTag >> ((8 -% (i *% 4)) as u32)) & 0xF
            if end +% i < out.count {
                out[end +% i] = (nib < 10 ? (48 +% nib) : (87 +% nib)) as u8
            }
        }
        if end +% 3 < out.count {
            out[end +% 3] = 0
        }
    }

    private static fun buildSynthFnName(flags: u32, testId: u32, ownerTok: u32, nameTok: u32, out: inout Span<u8>) -> bool {
        if (flags & 16) != 0 {
            DriverCapiNames.formatAsyncName(asyncId: testId, &out)
            return true
        }
        if (flags & 2) != 0 {
            DriverCapiRt.formatTestName(testId: testId, &out)
            return true
        }
        if ownerTok == 0xFFFF_FFDD {
            DriverCapiNames.formatAsyncName(asyncId: nameTok, &out)
            return true
        }
        if ownerTok == 0xFFFF_FFDF {
            let _c: usize = DriverFS.copyStr(DriverCapiSynth.synthHeapName(nameTok), &out, at: 0)
            return true
        }
        false
    }

    private static fun copyOwnerPrefix(_ src: Span<u8>, _ toks: Span<u64>, ownerTok: u32, out: inout Span<u8>) -> usize {
        if ownerTok == 0xFFFF_FE01 || ownerTok == 0xFFFF_FE02 {
            let end: usize = DriverFS.copyStr(ownerTok == 0xFFFF_FE01 ? "Array__" : "Dictionary__", &out, at: 0)
            return end > 0 ? (end -% 1) : 0
        }
        if ownerTok == 0xFFFF_FFFF {
            return 0
        }
        let p: usize = DriverCapiNames.copyTok(src, toks, ti: ownerTok & 0xFFFF, &out, at: 0)
        if p +% 2 < out.count {
            out[p] = 95
            out[p +% 1] = 95
            var pos: usize = p +% 2
            let argTok: u32 = ownerTok >> 16
            if argTok != 0 {
                pos = DriverCapiNames.copyTok(src, toks, ti: argTok -% 1, &out, at: pos)
                if pos +% 2 < out.count {
                    out[pos] = 95
                    out[pos +% 1] = 95
                    pos +%= 2
                }
            }
            return pos
        }
        p
    }

    /// Formats the canonical NUL-terminated LLVM function symbol name into `out`.
    pub static fun buildFnName(
        _ src: Span<u8>, _ toks: Span<u64>, flags: u32, testId: u32, ownerTok: u32, nameTok: u32, renameMain: bool, out: inout Span<u8>
    ) {
        if DriverCapiNames.buildSynthFnName(flags: flags, testId: testId, ownerTok: ownerTok, nameTok: nameTok, &out) {
            return
        }
        var p: usize = DriverCapiNames.copyOwnerPrefix(src, toks, ownerTok: ownerTok, &out)
        if DriverCapiNames.copySyntheticMemberName(nameTok: nameTok, p: p, &out) {
            return
        }
        if nameTok < 0xFFFF_0000 && (nameTok >> 20) != 0 {
            DriverCapiNames.copyOverloadName(src, toks, nameTok: nameTok, pIn: p, &out)
            return
        }
        p = DriverCapiNames.copyTok(src, toks, ti: nameTok, &out, at: p)
        if p < out.count {
            out[p] = 0
        }
        if renameMain && ownerTok == 0xFFFF_FFFF && DriverCapiNames.isMainName(out, len: p) {
            let _c: usize = DriverFS.copyStr("__al_jit_user_main", &out, at: 0)
        }
    }
}
