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

extern "C" {
    fun dlopen(_ path: Str, _ mode: i32) -> Str
    fun dlsym(_ handle: Str, _ symbol: Str) -> Str
}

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
        while v > 0 && n < 12 limit 12 {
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

    private static fun llvmSym(_ name: Str) -> u64 {
        let rtldDef: u64 = Target.os == .linux ? 0 : 0xFFFF_FFFF_FFFF_FFFE
        var p: Str = dlsym(rtldDef as Str, name)
        if (p as u64) == 0 && Target.os == .linux {
            let h: Str = dlopen("libLLVM.so", 5)
            if (h as u64) != 0 { p = dlsym(h, name) }
        }
        p as u64
    }

    private static fun tokMatchesBytes(_ src: Span<u8>, _ tok: u64, _ pat: Span<u8>) -> bool {
        let len: usize = tokenLength(tok)
        if len != pat.count { return false }
        let off: usize = tokenOffset(tok)
        if off +% len > src.count { return false }
        for i in 0..len {
            if src[off +% i] != pat[i] { return false }
        }
        true
    }

    private static fun wasmSizeKind(_ src: Span<u8>, _ tok: u64) -> u32 {
        if DriverCapiNames.tokMatchesBytes(src, tok, b"usize") { return 1 }
        DriverCapiNames.tokMatchesBytes(src, tok, b"isize") ? 2 : 0
    }

    private static fun wasmDelimDelta(_ tk: u8) -> i32 {
        (tk == 35 || tk == 37 || tk == 45) ? 1 : ((tk == 36 || tk == 38 || tk == 46) ? -1 : 0)
    }

    private static fun scanOneWasmParam(
        _ src: Span<u8>, _ toks: Span<u64>, startIdx: usize, lim: usize, outNext: inout Span<usize>
    ) -> u32 {
        var i: usize = startIdx
        var depth: i32 = 0
        var flags: u32 = 0 // bit0=inType, bit1=hasPtr
        var kind: u32 = 0
        while i < lim limit 64 {
            let tk: u8 = tokenKind(toks[i])
            if depth == 0 && tk == 39 {
                outNext[0] = i +% 1
                return kind
            }
            depth +%= DriverCapiNames.wasmDelimDelta(tk)
            if depth == 0 {
                if tk == 41 { flags |= 1 }
                else if (flags & 1) != 0 && tk == 54 { flags |= 2 }
                else if flags == 1 && kind == 0 { kind = DriverCapiNames.wasmSizeKind(src, toks[i]) }
            }
            i +%= 1
        }
        outNext[0] = i
        kind
    }

    private static fun scanWasmParamKinds(_ src: Span<u8>, _ toks: Span<u64>, lpIdx: usize, rpIdx: usize, pKinds: inout Span<u32>, pCnt: usize) -> bool {
        var i: usize = lpIdx +% 1
        let lim: usize = rpIdx <= toks.count ? rpIdx : toks.count
        var pi: usize = 0
        var any = false
        var nextBox = Span<usize>(stack: 1)
        while i < lim && pi < pCnt limit 32 {
            let sk: u32 = DriverCapiNames.scanOneWasmParam(src, toks, startIdx: i, lim: lim, &nextBox)
            if sk != 0 { pKinds[pi] = sk
                any = true }
            i = nextBox[0] > i ? nextBox[0] : (i +% 1)
            pi +%= 1
        }
        any
    }

    private static fun findCloseParen(_ toks: Span<u64>, lpIdx: usize) -> usize {
        var rpIdx: usize = lpIdx +% 1
        var depth: u32 = 1
        while rpIdx < toks.count && depth > 0 limit 256 {
            let tk: u8 = tokenKind(toks[rpIdx])
            if tk == 35 { depth +%= 1 }
            else if tk == 36 { depth -%= 1 }
            if depth > 0 { rpIdx +%= 1 }
        }
        depth == 0 ? rpIdx : toks.count
    }

    /// Scans a top-level function's signature at `nameTok` to classify `usize` (`1`) / `isize` (`2`) params and return type.
    /// Returns `true` iff any parameter or the return type is a non-pointer `usize`/`isize` requiring `wasm32` `i32` ABI wrapping.
    pub static fun collectWasmSizeSig(
        _ src: Span<u8>, _ toks: Span<u64>, nameTok: u32, pCnt: usize, pKinds: inout Span<u32>, retKind: inout Span<u32>
    ) -> bool {
        retKind[0] = 0
        if pCnt > pKinds.count || (nameTok as usize) +% 2 >= toks.count { return false }
        for k in 0..pCnt { pKinds[k] = 0 }
        let lpIdx: usize = (nameTok as usize) +% 1
        if tokenKind(toks[lpIdx]) != 35 { return false }
        let rpIdx: usize = DriverCapiNames.findCloseParen(toks, lpIdx: lpIdx)
        if rpIdx >= toks.count { return false }
        var any: bool = DriverCapiNames.scanWasmParamKinds(src, toks, lpIdx: lpIdx, rpIdx: rpIdx, &pKinds, pCnt: pCnt)
        if rpIdx +% 2 < toks.count && tokenKind(toks[rpIdx +% 1]) == 72 {
            let rk: u32 = DriverCapiNames.wasmSizeKind(src, toks[rpIdx +% 2])
            if rk != 0 { retKind[0] = rk
                any = true }
        }
        any
    }

    private static fun buildWasmShimBody(
        _ api: Span<u64>, _ ct: Span<u64>, shimFn: u64, innerFn: u64, innerTy: u64,
        _ pKinds: Span<u32>, pCnt: usize, retKind: u32, retTyId: u32
    ) {
        let b: u64 = ct[19]
        let em: u64 = ""
        let bb: u64 = DriverCapiNames.c3(api[4], ct[17], shimFn, "entry" as u64)
        let _pos: u64 = DriverCapiNames.c2(api[3], b, bb)
        var callArgs = Span<u64>(stack: 24)
        for i in 0..pCnt {
            let pv: u64 = DriverCapiNames.c2(api[5], shimFn, i as u64)
            callArgs[i] = pKinds[i] == 1 ? DriverCapiNames.c4(api[46], b, pv, ct[5], em) : (pKinds[i] == 2 ? DriverCapiNames.c4(api[67], b, pv, ct[5], em) : pv)
        }
        let rv: u64 = DriverCapiNames.c6(api[57], b, innerTy, innerFn, pCnt > 0 ? callArgs.rawPtr as u64 : 0, pCnt as u64, em)
        if retTyId == 0 {
            let _rv: u64 = DriverCapiNames.c1(api[56], b)
            return
        }
        let outV: u64 = retKind != 0 ? DriverCapiNames.c4(api[47], b, rv, ct[4], em) : rv
        let _r: u64 = DriverCapiNames.c2(api[55], b, outV)
    }

    private static fun hasValidWasmMeta(_ ct: Span<u64>, flags: u32, ownerTok: u32, nameTok: u32, pCnt: usize) -> bool {
        ct.count >= 44 && ct[43] != 0 && (flags & 22) == 0 && ownerTok == 0xFFFF_FFFF && nameTok < 0xFFFF_0000 && pCnt <= 24
    }

    private static fun isWasmExportCandidate(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ fname: Span<u8>, flags: u32, ownerTok: u32, nameTok: u32, pCnt: usize) -> bool {
        if !DriverCapiNames.hasValidWasmMeta(ct, flags: flags, ownerTok: ownerTok, nameTok: nameTok, pCnt: pCnt) { return false }
        if api.count < 106 || api[105] == 0 || (DriverCapiNames.c1(api[105], fnVal) & 0xFFFF_FFFF) == 8 { return false }
        let getUse: u64 = DriverCapiNames.llvmSym("LLVMGetFirstUse")
        if getUse != 0 && DriverCapiNames.c1(getUse, fnVal) != 0 { return false }
        !DriverCapiNames.isMainName(fname, len: DriverFS.strLength(fname.ptr)) && !DriverFS.strEquals(fname.ptr, "__al_jit_user_main")
    }

    private static fun makeWasm32ShimType(_ api: Span<u64>, _ ct: Span<u64>, innerTy: u64, getPT: u64, _ pKinds: Span<u32>, pCnt: usize, retTyId: u32, retIsI64: bool) -> u64 {
        var shimPT = Span<u64>(stack: 24)
        if pCnt > 0 { let _gp: u64 = DriverCapiNames.c2(getPT, innerTy, shimPT.rawPtr as u64) }
        for i in 0..pCnt { if pKinds[i] != 0 && shimPT[i] == ct[5] { shimPT[i] = ct[4] } }
        DriverCapiNames.c4(api[13], retIsI64 ? ct[4] : DriverCapiNames.tyOf(ct, retTyId), pCnt > 0 ? shimPT.rawPtr as u64 : 0, pCnt as u64, 0)
    }

    private static fun emitWasm32ShimFn(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ fname: Span<u8>, _ pKinds: Span<u32>, pCnt: usize, retKind: u32, retTyId: u32) {
        let setNm: u64 = DriverCapiNames.llvmSym("LLVMSetValueName2")
        let getPT: u64 = DriverCapiNames.llvmSym("LLVMGetParamTypes")
        if setNm == 0 || getPT == 0 { return }
        let innerTy: u64 = DriverCapiNames.c1(api[12], fnVal)
        let retIsI64: bool = retKind != 0 && DriverCapiNames.tyOf(ct, retTyId) == ct[5]
        let shimTy: u64 = DriverCapiNames.makeWasm32ShimType(api, ct, innerTy: innerTy, getPT: getPT, pKinds, pCnt: pCnt, retTyId: retTyId, retIsI64: retIsI64)
        var innerNm = Span<u8>(stack: 224)
        let p0: usize = DriverFS.copyStr("__al_w32_", &innerNm, at: 0)
        let p1: usize = DriverFS.copyStr(fname.ptr, &innerNm, at: p0 -% 1)
        let _rn: u64 = DriverCapiNames.c3(setNm, fnVal, innerNm.rawPtr as u64, (p1 -% 1) as u64)
        let _il: u64 = DriverCapiNames.c2(api[6], fnVal, 8)
        let shimFn: u64 = DriverCapiNames.c3(api[10], ct[18], fname.rawPtr as u64, shimTy)
        let _sa: u64 = DriverCapiNames.c3(api[9], shimFn, 0xFFFF_FFFF, ct[16])
        DriverCapiNames.buildWasmShimBody(api, ct, shimFn: shimFn, innerFn: fnVal, innerTy: innerTy, pKinds, pCnt: pCnt, retKind: retIsI64 ? retKind : 0, retTyId: retTyId)
    }

    /// On `wasm32` (`ct[43] != 0`), wraps an externally-visible `@export` function whose signature uses `usize`/`isize`
    /// with a thin `i32`-ABI export shim under the original C symbol name (`__al_w32_<name>` keeps internal 64-bit IR).
    pub static fun maybeEmitWasm32ExportShim(_ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, fnVal: u64, _ fname: Span<u8>, flags: u32, ownerTok: u32, nameTok: u32, retTyId: u32, pCnt: usize) {
        if !DriverCapiNames.isWasmExportCandidate(api, ct, fnVal: fnVal, fname, flags: flags, ownerTok: ownerTok, nameTok: nameTok, pCnt: pCnt) { return }
        var pKinds = Span<u32>(stack: 24)
        var retKind = Span<u32>(stack: 1)
        if !DriverCapiNames.collectWasmSizeSig(src, toks, nameTok: nameTok, pCnt: pCnt, &pKinds, &retKind) { return }
        DriverCapiNames.emitWasm32ShimFn(api, ct, fnVal: fnVal, fname, pKinds, pCnt: pCnt, retKind: retKind[0], retTyId: retTyId)
    }

    /// Resolves `__al_w32_<cname>` when `wasm32` (`ct[43] != 0`) already shimmed an earlier file's top-level function.
    pub static fun lookupWasmInnerCallee(_ api: Span<u64>, _ ct: Span<u64>, _ cname: Span<u8>) -> u64 {
        if ct.count < 44 || ct[43] == 0 { return 0 }
        var wname = Span<u8>(stack: 224)
        let p0: usize = DriverFS.copyStr("__al_w32_", &wname, at: 0)
        let _p1: usize = DriverFS.copyStr(cname.ptr, &wname, at: p0 -% 1)
        DriverCapiNames.c2(api[11], ct[18], wname.rawPtr as u64)
    }

    /// Emits deferred `wasm32` `i32`-ABI export shims for externally-visible `@export` `usize`/`isize` functions
    /// AFTER all function bodies in the file have already resolved direct calls to internal 64-bit definitions.
    pub static fun emitFileWasm32Shims(_ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>, renameMain: bool) {
        if ct.count < 44 || ct[43] == 0 { return }
        var pos: usize = 0
        var fname = Span<u8>(stack: 192)
        while pos +% 5 <= bin.count limit 4096 {
            let w0: u64 = bin[pos]
            let w1: u64 = bin[pos +% 1]
            let w2: u64 = bin[pos +% 2]
            if (w0 & 0xFFFF) != 0xA1F0 { break }
            let flags = ((w0 >> 16) & 0xFFFF) as u32
            let pCnt = ((w0 >> 40) & 0xFF) as usize
            let hdrW: usize = pCnt > 16 ? 6 : 5
            if (flags & 4) == 0 {
                DriverCapiNames.buildFnName(src, toks, flags: flags, testId: ((w0 >> 48) & 0xFFFF) as u32, ownerTok: (w1 & 0xFFFF_FFFF) as u32, nameTok: (w1 >> 32) as u32, renameMain: renameMain, &fname)
                let fnVal: u64 = DriverCapiNames.c2(api[11], ct[18], fname.rawPtr as u64)
                if fnVal != 0 { DriverCapiNames.maybeEmitWasm32ExportShim(api, ct, src, toks, fnVal: fnVal, fname, flags: flags, ownerTok: (w1 & 0xFFFF_FFFF) as u32, nameTok: (w1 >> 32) as u32, retTyId: ((w0 >> 32) & 0xFF) as u32, pCnt: pCnt) }
            }
            pos = pos +% hdrW +% ((w2 & 0xFFFF_FFFF) as usize) *% 2 +% ((((w2 >> 32) as usize) +% 1) / 2)
        }
    }
}
