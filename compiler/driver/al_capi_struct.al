/// Exact C11-ABI Value-Struct Shims for `@export("C")` Functions (`BSOTA-34` `ATT-01`, `t859`).
///
/// Internal `al` functions pass/return user structs as `[64 x i64]` / `[N x i64]` slabs, whereas
/// C11/C++/Swift callers follow target ABI coercion rules (AAPCS64 HFA / 8-byte integer packing /
/// SysV x86-64 SSE+GPR classification). After a file's bodies are lowered, `maybeEmitCAbiStructShim`
/// renames any exported function with POD struct params/returns to internal `__al_cabi_<name>` and
/// emits an exported `<name>` wrapper using exact C11 ABI types (`[2 x double]`, `i64`, `[2 x i64]`,
/// etc.), storing into/loading from an aligned C-layout `alloca { T0, T1, ... }` so LLVM SROA folds
/// the entire conversion to pure register ops (`0` stack traffic at `-O2`)!
mod compiler.driver.al_capi_struct

use compiler.driver.al_capi_core
use compiler.driver.al_fs
use compiler.driver.al_paths
use compiler.parser.cursor

/// C-ABI value-struct wrapper synthesizer for `@export("C")` functions.
pub struct DriverCapiStruct {
    /// Resolves an LLVM C-API symbol via `dlsym` (uses `RTLD_DEFAULT`; falls back to `dlopen("libLLVM.so")` on Linux).
    pub static fun llvmSym(_ name: Str) -> u64 {
        var p: Str = dlsym(DriverPaths.rtldDefault(), name)
        if (p as u64) == 0 && Target.os == .linux {
            let dlOpenFn: Str = dlsym(DriverPaths.rtldDefault(), "dlopen")
            if (dlOpenFn as u64) != 0 {
                let h: u64 = DriverCapiCore.c2(dlOpenFn as u64, "libLLVM.so" as u64, 5)
                if h != 0 { p = dlsym(h as Str, name) }
            }
        }
        p as u64
    }

    private static fun tokEq(_ src: Span<u8>, _ tok: u64, _ pat: Span<u8>) -> bool {
        let len: usize = tokenLength(tok)
        if len != pat.count { return false }
        let off: usize = tokenOffset(tok)
        if off +% len > src.count { return false }
        for i in 0..len { if src[off +% i] != pat[i] { return false } }
        true
    }

    private static fun tokSame(_ src: Span<u8>, _ a: u64, _ b: u64) -> bool {
        let la: usize = tokenLength(a)
        if la != tokenLength(b) || la == 0 { return false }
        let oa: usize = tokenOffset(a)
        let ob: usize = tokenOffset(b)
        if oa +% la > src.count || ob +% la > src.count { return false }
        for i in 0..la { if src[oa +% i] != src[ob +% i] { return false } }
        true
    }

    private static fun isMainFnName(_ fname: Span<u8>) -> bool {
        let fl: usize = DriverFS.strLength(fname.ptr)
        (fl == 4 && fname[0] == 'm' && fname[1] == 'a' && fname[2] == 'i' && fname[3] == 'n')
            || DriverFS.strEquals(fname.ptr, "__al_jit_user_main")
    }

    private static fun hasExportAttrBefore(_ src: Span<u8>, _ toks: Span<u64>, nameTok: u32) -> bool {
        let hi = nameTok as usize
        if hi == 0 || hi >= toks.count { return false }
        let lo: usize = hi > 16 ? (hi -% 16) : 0
        var i: usize = hi
        while i > lo limit 16 {
            i -%= 1
            let tk: u8 = tokenKind(toks[i])
            if tk == 33 || tk == 34 || tk == 40 { return false }
            if tk == 32 && DriverCapiStruct.tokEq(src, toks[i], b"@export") { return true }
        }
        false
    }

    private static fun isTopLevelExportCandidate(_ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, fnVal: u64, _ fname: Span<u8>, flags: u32, ownerTok: u32, nameTok: u32, pCnt: usize) -> bool {
        if (flags & 22) != 0 || ownerTok != 0xFFFF_FFFF || nameTok >= 0xFFFF_0000 || pCnt > 24 { return false }
        if !DriverCapiStruct.hasExportAttrBefore(src, toks, nameTok: nameTok) { return false }
        if api.count < 106 || api[105] == 0 || (DriverCapiCore.c1(api[105], fnVal) & 0xFFFF_FFFF) == 8 { return false }
        let getUse: u64 = DriverCapiStruct.llvmSym("LLVMGetFirstUse")
        if getUse != 0 && DriverCapiCore.c1(getUse, fnVal) != 0 { return false }
        !DriverCapiStruct.isMainFnName(fname)
    }

    private static fun narrowIntFieldTag(_ src: Span<u8>, _ tok: u64) -> u32 {
        if DriverCapiStruct.tokEq(src, tok, b"i32") || DriverCapiStruct.tokEq(src, tok, b"u32") { return 4 }
        if DriverCapiStruct.tokEq(src, tok, b"i16") || DriverCapiStruct.tokEq(src, tok, b"u16") { return 3 }
        if DriverCapiStruct.tokEq(src, tok, b"i8") || DriverCapiStruct.tokEq(src, tok, b"u8") || DriverCapiStruct.tokEq(src, tok, b"bool") { return 2 }
        0
    }

    private static fun scalarFieldTag(_ src: Span<u8>, _ toks: Span<u64>, tyIdx: usize, isWasm32: bool) -> u32 {
        if tyIdx >= toks.count { return 0 }
        let tok: u64 = toks[tyIdx]
        if tokenKind(tok) == 54 || DriverCapiStruct.tokEq(src, tok, b"Str") { return 6 }
        if DriverCapiStruct.tokEq(src, tok, b"f64") { return 19 }
        if DriverCapiStruct.tokEq(src, tok, b"f32") { return 18 }
        if DriverCapiStruct.tokEq(src, tok, b"i64") || DriverCapiStruct.tokEq(src, tok, b"u64") { return 5 }
        if DriverCapiStruct.tokEq(src, tok, b"usize") || DriverCapiStruct.tokEq(src, tok, b"isize") { return isWasm32 ? 4 : 5 }
        DriverCapiStruct.narrowIntFieldTag(src, tok)
    }

    private static fun llvmTyForTag(_ ct: Span<u64>, _ tag: u32) -> u64 {
        switch tag {
            case 2 { ct[2] }
            case 3 { ct[3] }
            case 4 { ct[4] }
            case 5 { ct[5] }
            case 6 { ct[6] }
            case 18 { ct[24] }
            case 19 { ct[25] }
            default { 0 }
        }
    }

    private static fun fieldSizeBytes(_ tag: u32, isWasm32: bool) -> usize {
        if tag == 2 { return 1 }
        if tag == 3 { return 2 }
        if tag == 4 || tag == 18 { return 4 }
        (tag == 6 && isWasm32) ? 4 : 8
    }

    private static fun computeStructSize(_ tags: Span<u32>, nFields: usize, isWasm32: bool) -> usize {
        var off: usize = 0
        var maxAlign: usize = 1
        for k in 0..nFields {
            let sz: usize = DriverCapiStruct.fieldSizeBytes(tags[k], isWasm32: isWasm32)
            if sz > maxAlign { maxAlign = sz }
            off = (off +% sz -% 1) & (0 -% sz)
            off +%= sz
        }
        (off +% maxAlign -% 1) & (0 -% maxAlign)
    }

    private static fun isHomogeneousFloat(_ tags: Span<u32>, nFields: usize) -> u32 {
        if nFields == 0 || nFields > 4 { return 0 }
        let t0: u32 = tags[0]
        if t0 != 18 && t0 != 19 { return 0 }
        for k in 1..nFields { if tags[k] != t0 { return 0 } }
        t0
    }

    private static fun hasAnyFloatField(_ tags: Span<u32>, nFields: usize) -> bool {
        for k in 0..nFields { if tags[k] == 18 || tags[k] == 19 { return true } }
        false
    }

    private static fun buildX64SysVFloatAbiTy(_ ct: Span<u64>, structFn: u64, cLayoutTy: u64, hfa: u32, nFields: usize) -> u64 {
        if hfa == 19 { return nFields <= 2 ? cLayoutTy : 0 }
        let vecFn: u64 = DriverCapiStruct.llvmSym("LLVMVectorType")
        if vecFn == 0 || structFn == 0 || nFields < 2 || nFields > 4 { return cLayoutTy }
        let v2f: u64 = DriverCapiCore.c2(vecFn, ct[24], 2)
        if nFields == 2 { return v2f }
        var pair = Span<u64>(stack: 2)
        pair[0] = v2f
        pair[1] = nFields == 3 ? ct[24] : v2f
        DriverCapiCore.c4(structFn, ct[17], pair.rawPtr as u64, 2, 0)
    }

    private static fun buildFloatHfaAbiTy(_ api: Span<u64>, _ ct: Span<u64>, structFn: u64, cLayoutTy: u64, hfa: u32, nFields: usize, isWasm32: bool) -> u64 {
        if Target.arch == .x86_64 && !isWasm32 {
            let xTy: u64 = DriverCapiStruct.buildX64SysVFloatAbiTy(ct, structFn: structFn, cLayoutTy: cLayoutTy, hfa: hfa, nFields: nFields)
            if xTy != 0 { return xTy }
        }
        DriverCapiCore.c2(api[23], DriverCapiStruct.llvmTyForTag(ct, hfa), nFields as u64)
    }

    private static fun buildCoercedAbiTy(_ api: Span<u64>, _ ct: Span<u64>, structFn: u64, cLayoutTy: u64, _ tags: Span<u32>, nFields: usize, isWasm32: bool) -> u64 {
        let hfa: u32 = DriverCapiStruct.isHomogeneousFloat(tags, nFields: nFields)
        if hfa != 0 { return DriverCapiStruct.buildFloatHfaAbiTy(api, ct, structFn: structFn, cLayoutTy: cLayoutTy, hfa: hfa, nFields: nFields, isWasm32: isWasm32) }
        let sz: usize = DriverCapiStruct.computeStructSize(tags, nFields: nFields, isWasm32: isWasm32)
        if sz <= 1 { return ct[2] }
        if sz <= 2 { return ct[3] }
        if sz <= 4 { return ct[4] }
        if sz <= 8 { return ct[5] }
        if sz <= 16 {
            if Target.arch == .x86_64 && !isWasm32 && DriverCapiStruct.hasAnyFloatField(tags, nFields: nFields) { return cLayoutTy }
            return DriverCapiCore.c2(api[23], ct[5], 2)
        }
        cLayoutTy
    }

    private static fun findStructOpenBrace(_ src: Span<u8>, _ toks: Span<u64>, tyTok: u64) -> usize {
        for i in 0..toks.count {
            if !DriverCapiStruct.tokEq(src, toks[i], b"struct") || i +% 2 >= toks.count { continue }
            if !DriverCapiStruct.tokSame(src, toks[i +% 1], tyTok) { continue }
            var j: usize = i +% 2
            while j < toks.count && tokenKind(toks[j]) != 33 && tokenKind(toks[j]) != 45 limit 16 { j +%= 1 }
            if j < toks.count && tokenKind(toks[j]) == 33 { return j }
        }
        toks.count
    }

    private static fun skipNestedBraces(_ toks: Span<u64>, openIdx: usize) -> usize {
        var j: usize = openIdx +% 1
        var d: u32 = 1
        while j < toks.count && d > 0 limit 4096 {
            let k: u8 = tokenKind(toks[j])
            if k == 33 { d +%= 1 }
            else if k == 34 { d -%= 1 }
            j +%= 1
        }
        j
    }

    private static fun parseStoredFieldTag(_ src: Span<u8>, _ toks: Span<u64>, from: usize, isWasm32: bool, outNext: inout Span<usize>) -> u32 {
        if from +% 3 >= toks.count || tokenKind(toks[from +% 2]) != 41 { outNext[0] = from +% 1
            return 0 }
        let tyIdx: usize = from +% 3
        let nextAfterTy: usize = tokenKind(toks[tyIdx]) == 54 ? (tyIdx +% 2) : (tyIdx +% 1)
        if nextAfterTy < toks.count && tokenKind(toks[nextAfterTy]) == 33 {
            outNext[0] = DriverCapiStruct.skipNestedBraces(toks, openIdx: nextAfterTy)
            return 0
        }
        outNext[0] = nextAfterTy
        let tag: u32 = DriverCapiStruct.scalarFieldTag(src, toks, tyIdx: tyIdx, isWasm32: isWasm32)
        tag != 0 ? tag : 99
    }

    private static fun isNonStaticFieldKw(_ src: Span<u8>, _ toks: Span<u64>, i: usize, lb: usize) -> bool {
        (DriverCapiStruct.tokEq(src, toks[i], b"let") || DriverCapiStruct.tokEq(src, toks[i], b"var"))
            && !(i > lb +% 1 && DriverCapiStruct.tokEq(src, toks[i -% 1], b"static"))
    }

    /// Scans `struct <tyTok> { ... }` in `(src, toks)` for POD scalar/pointer stored fields (`1..16`).
    pub static fun resolvePodStructFields(_ src: Span<u8>, _ toks: Span<u64>, tyTok: u64, isWasm32: bool, outTags: inout Span<u32>) -> usize {
        let lb: usize = DriverCapiStruct.findStructOpenBrace(src, toks, tyTok: tyTok)
        if lb >= toks.count { return 0 }
        var i: usize = lb +% 1
        var nFields: usize = 0
        var nextBox = Span<usize>(stack: 1)
        while i < toks.count limit 2048 {
            let tk: u8 = tokenKind(toks[i])
            if tk == 34 { return nFields }
            if tk == 33 { i = DriverCapiStruct.skipNestedBraces(toks, openIdx: i)
                continue }
            if DriverCapiStruct.isNonStaticFieldKw(src, toks, i: i, lb: lb) {
                let tag: u32 = DriverCapiStruct.parseStoredFieldTag(src, toks, from: i, isWasm32: isWasm32, &nextBox)
                if tag == 99 || (tag != 0 && nFields >= 16) { return 0 }
                if tag != 0 { outTags[nFields] = tag
                    nFields +%= 1 }
                i = nextBox[0] > i ? nextBox[0] : (i +% 1)
                continue
            }
            i +%= 1
        }
        0
    }

    private static fun buildCStructType(_ ct: Span<u64>, structFn: u64, _ tags: Span<u32>, nFields: usize) -> u64 {
        if structFn == 0 || nFields == 0 || nFields > 16 { return 0 }
        var fTys = Span<u64>(stack: 16)
        for k in 0..nFields {
            let lt: u64 = DriverCapiStruct.llvmTyForTag(ct, tags[k])
            if lt == 0 { return 0 }
            fTys[k] = lt
        }
        DriverCapiCore.c4(structFn, ct[17], fTys.rawPtr as u64, nFields as u64, 0)
    }

    private static fun findCloseParen(_ toks: Span<u64>, lpIdx: usize) -> usize {
        var i: usize = lpIdx +% 1
        var d: u32 = 1
        while i < toks.count && d > 0 limit 256 {
            let k: u8 = tokenKind(toks[i])
            if k == 35 { d +%= 1 }
            else if k == 36 { d -%= 1 }
            if d > 0 { i +%= 1 }
        }
        d == 0 ? i : toks.count
    }

    private static fun bracketDelta(_ tk: u8) -> i32 {
        if tk == 35 || tk == 37 || tk == 45 { return 1 }
        (tk == 36 || tk == 38 || tk == 46) ? -1 : 0
    }

    private static fun stepParamTypeTok(tk: u8, i: usize, st: inout Span<u32>, outParamToks: inout Span<u32>) {
        let d: i32 = DriverCapiStruct.bracketDelta(tk)
        if d != 0 {
            let nd: i32 = (st[1] as i32) + d
            st[1] = (nd > 0 ? nd : 0) as u32
            return
        }
        if st[1] != 0 { return }
        if tk == 39 { st[0] +%= 1
            st[2] = 0 }
        else if tk == 41 { st[2] = 1 }
        else if st[2] != 0 && outParamToks[st[0] as usize] == 0xFFFF_FFFF { outParamToks[st[0] as usize] = i as u32 }
    }

    private static fun collectSigTypeToks(_ toks: Span<u64>, nameTok: u32, pCnt: usize, outParamToks: inout Span<u32>, outRetTok: inout Span<u32>) -> bool {
        outRetTok[0] = 0xFFFF_FFFF
        for k in 0..pCnt { outParamToks[k] = 0xFFFF_FFFF }
        let lp: usize = (nameTok as usize) +% 1
        if lp >= toks.count || tokenKind(toks[lp]) != 35 { return false }
        let rp: usize = DriverCapiStruct.findCloseParen(toks, lpIdx: lp)
        if rp >= toks.count { return false }
        var st = Span<u32>(stack: 3)
        for i in (lp +% 1)..rp {
            if (st[0] as usize) >= pCnt { break }
            DriverCapiStruct.stepParamTypeTok(tk: tokenKind(toks[i]), i: i, &st, &outParamToks)
        }
        if rp +% 2 < toks.count && tokenKind(toks[rp +% 1]) == 72 { outRetTok[0] = (rp +% 2) as u32 }
        true
    }

    private static fun fieldValToI64(_ api: Span<u64>, _ ct: Span<u64>, fv: u64, tag: u32) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = ""
        if tag == 19 { return DriverCapiCore.c4(api[76], b, fv, ct[5], em) }
        if tag == 18 { return DriverCapiCore.c4(api[46], b, DriverCapiCore.c4(api[76], b, fv, ct[4], em), ct[5], em) }
        if tag == 6 { return DriverCapiCore.c4(api[48], b, fv, ct[5], em) }
        (tag == 2 || tag == 3 || tag == 4) ? DriverCapiCore.c4(api[46], b, fv, ct[5], em) : fv
    }

    private static fun i64ToFieldVal(_ api: Span<u64>, _ ct: Span<u64>, w64: u64, tag: u32) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = ""
        if tag == 19 { return DriverCapiCore.c4(api[76], b, w64, ct[25], em) }
        if tag == 18 { return DriverCapiCore.c4(api[76], b, DriverCapiCore.c4(api[47], b, w64, ct[4], em), ct[24], em) }
        if tag == 6 { return DriverCapiCore.c4(api[49], b, w64, ct[6], em) }
        (tag == 2 || tag == 3 || tag == 4) ? DriverCapiCore.c4(api[47], b, w64, DriverCapiStruct.llvmTyForTag(ct, tag), em) : w64
    }

    private static fun packCoercedArgToSlab(_ api: Span<u64>, _ ct: Span<u64>, cArg: u64, abiTy: u64, cLayoutTy: u64, _ tags: Span<u32>, nFields: usize) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = ""
        let slot: u64 = DriverCapiCore.c3(api[31], b, abiTy, em)
        let _st: u64 = DriverCapiCore.c3(api[34], b, cArg, slot)
        let loaded: u64 = DriverCapiCore.c4(api[33], b, cLayoutTy, slot, em)
        var slab: u64 = DriverCapiCore.c1(api[26], ct[13])
        for k in 0..nFields {
            let fv: u64 = DriverCapiCore.c4(api[51], b, loaded, k as u64, em)
            slab = DriverCapiCore.c5(api[52], b, slab, DriverCapiStruct.fieldValToI64(api, ct, fv: fv, tag: tags[k]), k as u64, em)
        }
        slab
    }

    private static fun unpackSlabToCoercedRet(_ api: Span<u64>, _ ct: Span<u64>, slab: u64, cLayoutTy: u64, abiRetTy: u64, _ tags: Span<u32>, nFields: usize) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = ""
        var cVal: u64 = DriverCapiCore.c1(api[26], cLayoutTy)
        for k in 0..nFields {
            let w64: u64 = DriverCapiCore.c4(api[51], b, slab, k as u64, em)
            cVal = DriverCapiCore.c5(api[52], b, cVal, DriverCapiStruct.i64ToFieldVal(api, ct, w64: w64, tag: tags[k]), k as u64, em)
        }
        let slot: u64 = DriverCapiCore.c3(api[31], b, abiRetTy, em)
        let _st: u64 = DriverCapiCore.c3(api[34], b, cVal, slot)
        DriverCapiCore.c4(api[33], b, abiRetTy, slot, em)
    }

    private static fun isStructRetLlvmTy(_ ct: Span<u64>, retTy: u64) -> bool {
        if retTy == ct[13] { return true }
        ct.count >= 50 && (retTy == ct[45] || retTy == ct[46] || retTy == ct[47] || retTy == ct[48] || retTy == ct[49])
    }

    private static fun buildCAbiShimBody(
        _ api: Span<u64>, _ ct: Span<u64>, _ fnRef: Span<u64>, pCnt: usize,
        _ shimPT: Span<u64>, _ paramLayout: Span<u64>, _ paramTags: Span<u32>, _ paramNFCnt: Span<u32>,
        _ retMeta: Span<u64>, _ retTags: Span<u32>
    ) {
        let shimFn: u64 = fnRef[0]
        let innerFn: u64 = fnRef[1]
        let innerTy: u64 = fnRef[2]
        let retLayoutTy: u64 = retMeta[0]
        let retAbiTy: u64 = retMeta[1]
        let retNF = retMeta[2] as usize
        let retTyId = retMeta[3] as u32
        let b: u64 = ct[19]
        let bb: u64 = DriverCapiCore.c3(api[4], ct[17], shimFn, "entry" as u64)
        let _pos: u64 = DriverCapiCore.c2(api[3], b, bb)
        var callArgs = Span<u64>(stack: 24)
        for i in 0..pCnt {
            let pv: u64 = DriverCapiCore.c2(api[5], shimFn, i as u64)
            let nf = paramNFCnt[i] as usize
            callArgs[i] = nf > 0 ? DriverCapiStruct.packCoercedArgToSlab(api, ct, cArg: pv, abiTy: shimPT[i], cLayoutTy: paramLayout[i], paramTags[(i *% 16)..((i +% 1) *% 16)], nFields: nf) : pv
        }
        let rv: u64 = DriverCapiCore.c6(api[57], b, innerTy, innerFn, pCnt > 0 ? callArgs.rawPtr as u64 : 0, pCnt as u64, "" as u64)
        if retTyId == 0 {
            let _rv: u64 = DriverCapiCore.c1(api[56], b)
            return
        }
        let outV: u64 = retNF > 0 ? DriverCapiStruct.unpackSlabToCoercedRet(api, ct, slab: rv, cLayoutTy: retLayoutTy, abiRetTy: retAbiTy, retTags, nFields: retNF) : rv
        let _r: u64 = DriverCapiCore.c2(api[55], b, outV)
    }

    private static fun prepareParamShims(
        _ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, _ pToks: Span<u32>, pCnt: usize, structFn: u64,
        shimPT: inout Span<u64>, paramLayout: inout Span<u64>, paramTags: inout Span<u32>, paramNFCnt: inout Span<u32>
    ) -> bool {
        let isWasm32: bool = ct.count >= 44 && ct[43] != 0
        var any = false
        var tmpTags = Span<u32>(stack: 16)
        for i in 0..pCnt {
            paramNFCnt[i] = 0
            paramLayout[i] = 0
            if shimPT[i] != ct[13] || pToks[i] >= toks.count as u32 { continue }
            let nf: usize = DriverCapiStruct.resolvePodStructFields(src, toks, tyTok: toks[pToks[i] as usize], isWasm32: isWasm32, &tmpTags)
            let cLayoutTy: u64 = DriverCapiStruct.buildCStructType(ct, structFn: structFn, tmpTags, nFields: nf)
            if cLayoutTy != 0 {
                shimPT[i] = DriverCapiStruct.buildCoercedAbiTy(api, ct, structFn: structFn, cLayoutTy: cLayoutTy, tmpTags, nFields: nf, isWasm32: isWasm32)
                paramLayout[i] = cLayoutTy
                paramNFCnt[i] = nf as u32
                for k in 0..nf { paramTags[i *% 16 +% k] = tmpTags[k] }
                any = true
            }
        }
        any
    }

    private static fun resolveRetStructShim(
        _ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, retTy: u64, retTok: u32, structFn: u64,
        retTags: inout Span<u32>, outRetNF: inout Span<usize>, outLayoutTy: inout Span<u64>
    ) -> u64 {
        let isWasm32: bool = ct.count >= 44 && ct[43] != 0
        outRetNF[0] = 0
        outLayoutTy[0] = 0
        if !DriverCapiStruct.isStructRetLlvmTy(ct, retTy: retTy) || retTok >= toks.count as u32 { return retTy }
        let rnf: usize = DriverCapiStruct.resolvePodStructFields(src, toks, tyTok: toks[retTok as usize], isWasm32: isWasm32, &retTags)
        let cLayoutTy: u64 = DriverCapiStruct.buildCStructType(ct, structFn: structFn, retTags, nFields: rnf)
        if cLayoutTy == 0 { return retTy }
        outRetNF[0] = rnf
        outLayoutTy[0] = cLayoutTy
        DriverCapiStruct.buildCoercedAbiTy(api, ct, structFn: structFn, cLayoutTy: cLayoutTy, retTags, nFields: rnf, isWasm32: isWasm32)
    }

    /// Wraps one externally-visible top-level function whose LLVM signature uses `[64 x i64]` / `[N x i64]` POD structs.
    pub static fun maybeEmitCAbiStructShim(
        _ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, fnVal: u64, _ fname: Span<u8>,
        flags: u32, ownerTok: u32, nameTok: u32, retTyId: u32, retTy: u64, pCnt: usize
    ) {
        if !DriverCapiStruct.isTopLevelExportCandidate(api, ct, src, toks, fnVal: fnVal, fname, flags: flags, ownerTok: ownerTok, nameTok: nameTok, pCnt: pCnt) { return }
        let setNm: u64 = DriverCapiStruct.llvmSym("LLVMSetValueName2")
        let getPT: u64 = DriverCapiStruct.llvmSym("LLVMGetParamTypes")
        let structFn: u64 = DriverCapiStruct.llvmSym("LLVMStructTypeInContext")
        if setNm == 0 || getPT == 0 || structFn == 0 { return }
        let innerTy: u64 = DriverCapiCore.c1(api[12], fnVal)
        var shimPT = Span<u64>(stack: 24)
        if pCnt > 0 { let _gp: u64 = DriverCapiCore.c2(getPT, innerTy, shimPT.rawPtr as u64) }
        var pToks = Span<u32>(stack: 24)
        var retTok = Span<u32>(stack: 1)
        if !DriverCapiStruct.collectSigTypeToks(toks, nameTok: nameTok, pCnt: pCnt, &pToks, &retTok) { return }
        var paramLayout = Span<u64>(stack: 24)
        var paramTags = Span<u32>(stack: 384)
        var paramNFCnt = Span<u32>(stack: 24)
        let anyParam: bool = DriverCapiStruct.prepareParamShims(api, ct, src, toks, pToks, pCnt: pCnt, structFn: structFn, &shimPT, &paramLayout, &paramTags, &paramNFCnt)
        var retTags = Span<u32>(stack: 16)
        var retNF = Span<usize>(stack: 1)
        var retLayout = Span<u64>(stack: 1)
        let shimRetTy: u64 = DriverCapiStruct.resolveRetStructShim(api, ct, src, toks, retTy: retTy, retTok: retTok[0], structFn: structFn, &retTags, &retNF, &retLayout)
        if !anyParam && retNF[0] == 0 { return }
        var innerNm = Span<u8>(stack: 224)
        let p0: usize = DriverFS.copyStr("__al_cabi_", &innerNm, at: 0)
        let p1: usize = DriverFS.copyStr(fname.ptr, &innerNm, at: p0 -% 1)
        let _rn: u64 = DriverCapiCore.c3(setNm, fnVal, innerNm.rawPtr as u64, (p1 -% 1) as u64)
        let _il: u64 = DriverCapiCore.c2(api[6], fnVal, 8)
        let shimTy: u64 = DriverCapiCore.c4(api[13], shimRetTy, pCnt > 0 ? shimPT.rawPtr as u64 : 0, pCnt as u64, 0)
        let shimFn: u64 = DriverCapiCore.c3(api[10], ct[18], fname.rawPtr as u64, shimTy)
        let _sa: u64 = DriverCapiCore.c3(api[9], shimFn, 0xFFFF_FFFF, ct[16])
        var fnRef = Span<u64>(stack: 3)
        fnRef[0] = shimFn
        fnRef[1] = fnVal
        fnRef[2] = innerTy
        var retMeta = Span<u64>(stack: 4)
        retMeta[0] = retLayout[0]
        retMeta[1] = shimRetTy
        retMeta[2] = retNF[0] as u64
        retMeta[3] = retTyId as u64
        DriverCapiStruct.buildCAbiShimBody(api, ct, fnRef, pCnt: pCnt, shimPT, paramLayout, paramTags, paramNFCnt, retMeta, retTags)
    }

    /// Resolves `__al_cabi_<cname>` when an earlier file already wrapped an `@export("C")` struct function.
    pub static fun lookupCAbiInnerCallee(_ api: Span<u64>, _ ct: Span<u64>, _ cname: Span<u8>) -> u64 {
        var wname = Span<u8>(stack: 224)
        let p0: usize = DriverFS.copyStr("__al_cabi_", &wname, at: 0)
        let _p1: usize = DriverFS.copyStr(cname.ptr, &wname, at: p0 -% 1)
        DriverCapiCore.c2(api[11], ct[18], wname.rawPtr as u64)
    }
}
