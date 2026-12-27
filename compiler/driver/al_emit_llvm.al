/// Unified LLVM Text IR Emitter (`al emit-llvm`, Wave 44 `t808`).
///
/// Prints the real, verified in-memory `LLVMModuleRef` via `LLVMPrintModuleToString` (100% bit-exact parity
/// with `al build-obj` / `al build`), attaches spec-verified `range(i64 0, K)` return attributes and Metal AIR 2.6
/// metadata when requested, and normalizes LLVM 23 text quirks (`f0xXXXXXXXX`, 1-arg `@llvm.lifetime.*`,
/// `captures(none)`, `nocreateundeforpoison`) so the output passes BOTH Homebrew LLVM 23 `opt -passes=verify`
/// AND Apple Clang (LLVM 21) `clang -x ir -O3 -c`!
mod compiler.driver.al_emit_llvm

use compiler.driver.al_fs
use compiler.driver.al_llvm_link
use compiler.driver.al_llvm_opt
use compiler.parser.cursor

extern "C" fun dlsym(_ handle: Str, _ symbol: Str) -> Str

/// Pure-`al` `LLVMPrintModuleToString` text serializer & cross-LLVM IR normalizer.
pub struct DriverEmitLlvm {
    private static fun putB(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) {
        if pos[0] < out.count {
            out[pos[0]] = b
            pos[0] +%= 1
        }
    }

    private static fun putS(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let raw = s as *u8
        var i: usize = 0
        while raw[i] != 0 limit 4096 {
            DriverEmitLlvm.putB(raw[i], &out, &pos)
            i +%= 1
        }
    }

    private static fun putSlice(_ raw: *u8, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lo
        while i < hi limit 262_144 {
            DriverEmitLlvm.putB(raw[i], &out, &pos)
            i +%= 1
        }
    }

    private static fun matchAt(_ raw: *u8, at: usize, lim: usize, _ pat: Str) -> bool {
        let p = pat as *u8
        var i: usize = 0
        while p[i] != 0 limit 64 {
            if at +% i >= lim || raw[at +% i] != p[i] { return false }
            i +%= 1
        }
        true
    }

    private static fun findInLine(_ raw: *u8, lo: usize, hi: usize, _ pat: Str) -> usize {
        var i: usize = lo
        while i < hi limit 16_384 {
            if DriverEmitLlvm.matchAt(raw, at: i, lim: hi, pat) { return i }
            i +%= 1
        }
        hi
    }

    private static fun hexVal(_ b: u8) -> u64 {
        if b >= '0' && b <= '9' { return (b -% '0') as u64 }
        if b >= 'A' && b <= 'F' { return ((b -% 'A') +% 10) as u64 }
        if b >= 'a' && b <= 'f' { return ((b -% 'a') +% 10) as u64 }
        0xFF
    }

    private static fun putHex64(_ v: u64, out: inout Span<u8>, pos: inout Span<usize>) {
        DriverEmitLlvm.putS("0x", &out, &pos)
        var s: u64 = 60
        for _k in 0..16 {
            let nib = ((v >> s) & 15) as u8
            DriverEmitLlvm.putB(nib < 10 ? ('0' +% nib) : ('A' +% (nib -% 10)), &out, &pos)
            if s >= 4 { s -%= 4 }
        }
    }

    private static fun f32BitsToF64Hex(_ u32Bits: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        let f32Val: f32 = Math.bitsToF32(u32Bits)
        DriverEmitLlvm.putHex64(Math.f64ToBits(f32Val as f64), &out, &pos)
    }

    private static fun parseHex8(_ raw: *u8, at: usize, hi: usize, ok: inout Span<u32>) -> u32 {
        ok[0] = 0
        if at +% 8 > hi { return 0 }
        var acc: u64 = 0
        for k in 0..8 {
            let d: u64 = DriverEmitLlvm.hexVal(raw[at +% k])
            if d > 15 { return 0 }
            acc = (acc << 4) | d
        }
        ok[0] = 1
        acc as u32
    }

    private static fun parseExp10(_ raw: *u8, at: usize, hi: usize, outEnd: inout Span<usize>) -> i64 {
        var i: usize = at
        var neg = false
        if i < hi && (raw[i] == '+' || raw[i] == '-') { neg = raw[i] == '-'
            i +%= 1 }
        var exp: i64 = 0
        while i < hi && raw[i] >= '0' && raw[i] <= '9' limit 8 {
            exp = (exp *% 10) +% ((raw[i] -% '0') as i64)
            i +%= 1
        }
        outEnd[0] = i
        neg ? (0 -% exp) : exp
    }

    private static fun scalePow10(_ vIn: f64, exp: i64) -> f64 {
        var v: f64 = vIn
        var e: i64 = exp
        while e > 0 limit 64 { v = v * 10.0
            e -%= 1 }
        while e < 0 limit 64 { v = v / 10.0
            e +%= 1 }
        v
    }

    private static fun parseMantissa(_ raw: *u8, at: usize, hi: usize, st: inout Span<u64>) -> usize {
        var i: usize = at
        var mant: u64 = 0
        var decDigs: u64 = 0
        var seenDot: u64 = 0
        while i < hi limit 24 {
            let b: u8 = raw[i]
            if b == '.' { seenDot = 1 }
            else if b >= '0' && b <= '9' {
                mant = (mant *% 10) +% ((b -% '0') as u64)
                decDigs +%= seenDot
            } else { break }
            i +%= 1
        }
        st[0] = mant
        st[1] = decDigs
        st[2] = seenDot
        i
    }

    /// Parses LLVM decimal scientific float `[-]d.ddddddde[+-]dd` into `f32`-rounded `0x...` hex double (`> at` on match).
    private static fun tryRewriteSciFloat(_ raw: *u8, at: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        var i: usize = at
        let neg: bool = i < hi && raw[i] == '-'
        if neg { i +%= 1 }
        if i +% 5 >= hi || raw[i] < '0' || raw[i] > '9' { return at }
        var st = Span<u64>(stack: 3)
        i = DriverEmitLlvm.parseMantissa(raw, at: i, hi: hi, &st)
        if st[2] == 0 || i +% 2 >= hi || (raw[i] != 'e' && raw[i] != 'E') { return at }
        var endBox = Span<usize>(stack: 1)
        let exp: i64 = DriverEmitLlvm.parseExp10(raw, at: i +% 1, hi: hi, &endBox) -% (st[1] as i64)
        let f64v: f64 = DriverEmitLlvm.scalePow10(st[0] as f64, exp: exp)
        let f32v = (neg ? (0.0 - f64v) : f64v) as f32
        DriverEmitLlvm.putHex64(Math.f64ToBits(f32v as f64), &out, &pos)
        endBox[0]
    }

    private static fun isFloatLitStart(_ raw: *u8, at: usize, lo: usize, hi: usize) -> bool {
        let prevOk: bool = at == lo || raw[at -% 1] == ' ' || raw[at -% 1] == ',' || raw[at -% 1] == '('
        prevOk && at +% 5 < hi && (raw[at] == '-' || (raw[at] >= '0' && raw[at] <= '9'))
    }

    private static fun isTokenLeftBoundary(_ raw: *u8, at: usize, lo: usize) -> bool {
        at == lo || raw[at -% 1] == ' ' || raw[at -% 1] == ',' || raw[at -% 1] == '('
    }

    private static fun tryRewriteF0x(_ raw: *u8, i: usize, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        if !DriverEmitLlvm.matchAt(raw, at: i, lim: hi, "f0x") || !DriverEmitLlvm.isTokenLeftBoundary(raw, at: i, lo: lo) { return i }
        var ok = Span<u32>(stack: 1)
        let u32v: u32 = DriverEmitLlvm.parseHex8(raw, at: i +% 3, hi: hi, &ok)
        if ok[0] == 0 { return i }
        // LLVM 23 emits `f0x` + 16 hex digits for `double` (strip leading `f` -> `0x...`) and `f0x` + 8 hex digits for `float`!
        if i +% 11 < hi && DriverEmitLlvm.hexVal(raw[i +% 11]) <= 15 {
            var okLo = Span<u32>(stack: 1)
            let _lo: u32 = DriverEmitLlvm.parseHex8(raw, at: i +% 11, hi: hi, &okLo)
            if okLo[0] != 0 {
                DriverEmitLlvm.putSlice(raw, lo: i +% 1, hi: i +% 19, &out, &pos)
                return i +% 19
            }
        }
        DriverEmitLlvm.f32BitsToF64Hex(u32v, &out, &pos)
        i +% 11
    }

    private static fun stepBodyToken(_ raw: *u8, i: usize, lo: usize, hi: usize, hasFloatTy: bool, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        if DriverEmitLlvm.matchAt(raw, at: i, lim: hi, " nocreateundeforpoison") { return i +% 22 }
        if DriverEmitLlvm.matchAt(raw, at: i, lim: hi, " captures(none)") { DriverEmitLlvm.putS(" nocapture", &out, &pos)
            return i +% 15 }
        if DriverEmitLlvm.matchAt(raw, at: i, lim: hi, " captures(") {
            var j: usize = i +% 10
            while j < hi && raw[j] != ')' limit 64 { j +%= 1 }
            return j < hi ? (j +% 1) : j
        }
        let fx: usize = DriverEmitLlvm.tryRewriteF0x(raw, i: i, lo: lo, hi: hi, &out, &pos)
        if fx > i { return fx }
        if hasFloatTy && DriverEmitLlvm.isFloatLitStart(raw, at: i, lo: lo, hi: hi) {
            let nx: usize = DriverEmitLlvm.tryRewriteSciFloat(raw, at: i, hi: hi, &out, &pos)
            if nx > i { return nx }
        }
        DriverEmitLlvm.putB(raw[i], &out, &pos)
        i +% 1
    }

    private static fun rewriteBodyLine(_ raw: *u8, lo: usize, hi: usize, hasFloatTy: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lo
        while i < hi limit 16_384 { i = DriverEmitLlvm.stepBodyToken(raw, i: i, lo: lo, hi: hi, hasFloatTy: hasFloatTy, &out, &pos) }
    }

    private static fun tryRewriteLifetime(_ raw: *u8, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        let lp: usize = DriverEmitLlvm.findInLine(raw, lo: lo, hi: hi, "@llvm.lifetime.")
        if lp >= hi { return false }
        let isStart: bool = DriverEmitLlvm.matchAt(raw, at: lp +% 15, lim: hi, "start.p0(")
        let isEnd: bool = !isStart && DriverEmitLlvm.matchAt(raw, at: lp +% 15, lim: hi, "end.p0(")
        if !isStart && !isEnd { return false }
        if DriverEmitLlvm.matchAt(raw, at: lo, lim: hi, "declare ") {
            DriverEmitLlvm.putS(isStart ? "declare void @llvm.lifetime.start.p0(i64 immarg, ptr nocapture)" : "declare void @llvm.lifetime.end.p0(i64 immarg, ptr nocapture)", &out, &pos)
            return true
        }
        let argStart: usize = lp +% (isStart ? 24 : 22)
        if DriverEmitLlvm.matchAt(raw, at: argStart, lim: hi, "ptr ") {
            DriverEmitLlvm.putSlice(raw, lo: lo, hi: argStart, &out, &pos)
            DriverEmitLlvm.putS("i64 -1, ", &out, &pos)
            DriverEmitLlvm.putSlice(raw, lo: argStart, hi: hi, &out, &pos)
            return true
        }
        false
    }

    private static fun emitInlinePureAttrs(_ raw: *u8, pLo: usize, pHi: usize, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        if pHi <= pLo || !DriverEmitLlvm.matchAt(raw, at: pLo, lim: pHi, "; Function Attrs:") || !DriverEmitLlvm.matchAt(raw, at: lo, lim: hi, "define ") { return false }
        let hasMemNone: bool = DriverEmitLlvm.findInLine(raw, lo: pLo, hi: pHi, "memory(none)") < pHi
        let hasMemRead: bool = !hasMemNone && DriverEmitLlvm.findInLine(raw, lo: pLo, hi: pHi, "memory(read)") < pHi
        if !hasMemNone && !hasMemRead { return false }
        let lb: usize = DriverEmitLlvm.findInLine(raw, lo: lo, hi: hi, " {")
        if lb >= hi { return false }
        DriverEmitLlvm.rewriteBodyLine(raw, lo: lo, hi: lb, hasFloatTy: false, &out, &pos)
        DriverEmitLlvm.putS(hasMemNone ? " willreturn memory(none) {" : " willreturn memory(argmem: read) {", &out, &pos)
        true
    }

    private static fun isRawDataLine(_ raw: *u8, lo: usize, hi: usize) -> bool {
        DriverEmitLlvm.matchAt(raw, at: lo, lim: hi, "@.str.") || DriverEmitLlvm.matchAt(raw, at: lo, lim: hi, "@__al_test_title_")
    }

    private static fun emitNormalizedLine(_ raw: *u8, pLo: usize, pHi: usize, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if DriverEmitLlvm.isRawDataLine(raw, lo: lo, hi: hi) {
            DriverEmitLlvm.putSlice(raw, lo: lo, hi: hi, &out, &pos)
            return
        }
        if DriverEmitLlvm.tryRewriteLifetime(raw, lo: lo, hi: hi, &out, &pos) { return }
        if DriverEmitLlvm.emitInlinePureAttrs(raw, pLo: pLo, pHi: pHi, lo: lo, hi: hi, &out, &pos) { return }
        DriverEmitLlvm.rewriteBodyLine(raw, lo: lo, hi: hi, hasFloatTy: DriverEmitLlvm.findInLine(raw, lo: lo, hi: hi, "float ") < hi, &out, &pos)
    }

    private static fun normalizeLlvmText(_ raw: *u8, rawLen: usize, isMetalAir: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        if isMetalAir {
            DriverEmitLlvm.putS("target triple = \"air64-apple-macosx14.0.0\"\ntarget datalayout = \"e-p:64:64:64-i1:8:8-i8:8:8-i16:16:16-i32:32:32-i64:64:64-f32:32:32-f64:64:64-v16:16:16-v32:32:32-v64:64:64-v128:128:128\"\n!air.version = !{!0}\n!0 = !{i32 2, i32 6, i32 0}\n", &out, &pos)
        }
        var i: usize = 0
        var prevLo: usize = 0
        var prevHi: usize = 0
        while i < rawLen limit 500_000 {
            var eol: usize = i
            while eol < rawLen && raw[eol] != 10 limit 16_384 { eol +%= 1 }
            let skipLine: bool = isMetalAir && (DriverEmitLlvm.matchAt(raw, at: i, lim: eol, "target triple = ") || DriverEmitLlvm.matchAt(raw, at: i, lim: eol, "target datalayout = "))
            if !skipLine {
                DriverEmitLlvm.emitNormalizedLine(raw, pLo: prevLo, pHi: prevHi, lo: i, hi: eol, &out, &pos)
                if eol < rawLen { DriverEmitLlvm.putB(10, &out, &pos) }
            }
            prevLo = i
            prevHi = eol
            i = eol < rawLen ? (eol +% 1) : rawLen
        }
    }

    private static fun tokMatchesBytes(_ src: Span<u8>, _ tok: u64, _ pat: Span<u8>) -> bool {
        let len: usize = tokenLength(tok)
        if len != pat.count { return false }
        let off: usize = tokenOffset(tok)
        if off +% len > src.count { return false }
        for i in 0..len { if src[off +% i] != pat[i] { return false } }
        true
    }

    private static fun parseSmallDec(_ src: Span<u8>, _ tok: u64) -> u64 {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        if len == 0 || len > 10 || off +% len > src.count { return 0xFFFF_FFFF }
        var acc: u64 = 0
        for i in 0..len {
            let b: u8 = src[off +% i]
            if b == '_' { continue }
            if b < '0' || b > '9' { return 0xFFFF_FFFF }
            acc = (acc *% 10) +% ((b -% '0') as u64)
        }
        acc
    }

    private static fun findSpecBlockStart(_ src: Span<u8>, _ toks: Span<u64>, nameTok: usize) -> usize {
        var i: usize = nameTok +% 1
        for _step in 0..48 {
            if i >= toks.count || tokenKind(toks[i]) == 33 { return toks.count }
            if DriverEmitLlvm.tokMatchesBytes(src, toks[i], b"spec") { return i +% 1 }
            i +%= 1
        }
        toks.count
    }

    private static fun parseResultBoundAt(_ src: Span<u8>, _ toks: Span<u64>, at: usize) -> u64 {
        if at +% 2 >= toks.count || !DriverEmitLlvm.tokMatchesBytes(src, toks[at], b"result") { return 0 }
        let op: u8 = tokenKind(toks[at +% 1])
        if op != 50 && op != 45 { return 0 }
        let k: u64 = DriverEmitLlvm.parseSmallDec(src, toks[at +% 2])
        k < 0x7FFF_FFFF ? (op == 50 ? (k +% 1) : k) : 0
    }

    /// Scans `spec { ... ensures result <= K }` following `nameTok`; returns `K + 1` (non-CT) or `0`.
    private static fun scanEnsuresUpper(_ src: Span<u8>, _ toks: Span<u64>, nameTok: usize) -> u64 {
        var i: usize = DriverEmitLlvm.findSpecBlockStart(src, toks, nameTok: nameTok)
        var depth: i32 = 0
        var bound: u64 = 0
        for _step in 0..96 {
            if i >= toks.count { return bound }
            let tk: u8 = tokenKind(toks[i])
            if tk == 33 { depth +%= 1 }
            else if tk == 34 { depth -%= 1
                if depth <= 0 { return bound } }
            else if DriverEmitLlvm.tokMatchesBytes(src, toks[i], b"constant_time") { return 0 }
            else if bound == 0 { bound = DriverEmitLlvm.parseResultBoundAt(src, toks, at: i) }
            i +%= 1
        }
        bound
    }

    private static fun attachFallbackRangeStrAttr(_ lib: Str, ctx: u64, fnVal: u64, addAttr: Str, hiExcl: u64) {
        let mkStr: Str = dlsym(lib, "LLVMCreateStringAttribute")
        if (mkStr as u64) == 0 { return }
        var buf = Span<u8>(stack: 32)
        var rev = Span<u8>(stack: 24)
        buf[0] = 48
        buf[1] = 44
        var v: u64 = hiExcl
        var rn: usize = 0
        while v > 0 && rn < 20 limit 20 {
            let q: u64 = v / 10
            rev[rn] = (48 +% (v -% q *% 10)) as u8
            v = q
            rn +%= 1
        }
        if rn == 0 {
            rev[0] = 48
            rn = 1
        }
        for k in 0..rn { buf[2 +% k] = rev[rn -% 1 -% k] }
        let sAttr: u64 = unsafe { UnsafeRawBuffer.call5(mkStr, ctx, "al.range" as u64, 8, buf.ptr as u64, (2 +% rn) as u64) }
        if sAttr != 0 { let _a: u64 = unsafe { UnsafeRawBuffer.call3(addAttr, fnVal, 0xFFFF_FFFF, sAttr) } }
    }

    private static fun attachRangeAttr(_ lib: Str, ctx: u64, modVal: u64, _ name: Str, hiExcl: u64) {
        let getFn: Str = dlsym(lib, "LLVMGetNamedFunction")
        let getFTy: Str = dlsym(lib, "LLVMGlobalGetValueType")
        let getRet: Str = dlsym(lib, "LLVMGetReturnType")
        let getIntW: Str = dlsym(lib, "LLVMGetIntTypeWidth")
        if (getFn as u64) == 0 || (getFTy as u64) == 0 || (getRet as u64) == 0 || (getIntW as u64) == 0 { return }
        let fnVal: u64 = unsafe { UnsafeRawBuffer.call2(getFn, modVal, name as u64) }
        if fnVal == 0 { return }
        let retTy: u64 = unsafe { UnsafeRawBuffer.call1(getRet, unsafe { UnsafeRawBuffer.call1(getFTy, fnVal) }) }
        let bw: u64 = unsafe { UnsafeRawBuffer.call1(getIntW, retTy) } & 0xFFFF_FFFF
        if bw != 64 { return }
        let addAttr: Str = dlsym(lib, "LLVMAddAttributeAtIndex")
        if (addAttr as u64) == 0 { return }
        let rk: u64 = unsafe { UnsafeRawBuffer.call2(dlsym(lib, "LLVMGetEnumAttributeKindForName"), "range" as u64, 5) } & 0xFFFF_FFFF
        let mkRng: Str = dlsym(lib, "LLVMCreateConstantRangeAttribute")
        if rk == 0 || (mkRng as u64) == 0 {
            DriverEmitLlvm.attachFallbackRangeStrAttr(lib, ctx: ctx, fnVal: fnVal, addAttr: addAttr, hiExcl: hiExcl)
            return
        }
        var loW = Span<u64>(stack: 1)
        var hiW = Span<u64>(stack: 1)
        loW[0] = 0
        hiW[0] = hiExcl
        let attr: u64 = unsafe { UnsafeRawBuffer.call5(mkRng, ctx, rk, 64, loW.rawPtr as u64, hiW.rawPtr as u64) }
        if attr != 0 { let _a: u64 = unsafe { UnsafeRawBuffer.call3(addAttr, fnVal, 0, attr) } }
    }

    private static fun attachFileSpecRanges(_ lib: Str, ctx: u64, modVal: u64, _ src: Span<u8>, _ toks: Span<u64>, nm: inout Span<u8>) {
        var braceDepth: i32 = 0
        for ti in 0..toks.count {
            let tk: u8 = tokenKind(toks[ti])
            if tk == 33 { braceDepth +%= 1 }
            else if tk == 34 && braceDepth > 0 { braceDepth -%= 1 }
            else if braceDepth == 0 && tk == 4 && ti +% 1 < toks.count && tokenKind(toks[ti +% 1]) == 25 {
                let hiExcl: u64 = DriverEmitLlvm.scanEnsuresUpper(src, toks, nameTok: ti +% 1)
                if hiExcl > 0 { DriverEmitLlvm.attachNamedTokRange(lib, ctx: ctx, modVal: modVal, src, tok: toks[ti +% 1], hiExcl: hiExcl, &nm) }
            }
        }
    }

    private static fun attachNamedTokRange(_ lib: Str, ctx: u64, modVal: u64, _ src: Span<u8>, tok: u64, hiExcl: u64, nm: inout Span<u8>) {
        let o: usize = tokenOffset(tok)
        let l: usize = tokenLength(tok)
        if l == 0 || l >= 127 || o +% l > src.count { return }
        for k in 0..l { nm[k] = src[o +% k] }
        nm[l] = 0
        DriverEmitLlvm.attachRangeAttr(lib, ctx: ctx, modVal: modVal, nm.ptr, hiExcl: hiExcl)
    }

    /// Scans top-level `fun` declarations across all files and attaches LLVM `range(i64 0, hi)` return attributes
    /// for spec-verified `ensures result <= K` (skipping `constant_time` functions per CT-6).
    pub static fun attachSpecRanges(
        _ lib: Str, ctx: u64, modVal: u64, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) {
        var nm = Span<u8>(stack: 128)
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[mBase] as usize
            DriverEmitLlvm.attachFileSpecRanges(lib, ctx: ctx, modVal: modVal, srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))], tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))], &nm)
        }
    }

    private static fun stampTargetCpuAttrs(_ lib: Str, ctx: u64, modVal: u64, tgtCode: u32, subTgt: u32) {
        let cpu: Str = DriverLlvmLink.cpuForSpec(tgtCode: tgtCode, subTgt: subTgt)
        let cpuLen: usize = DriverFS.strLength(cpu)
        if cpuLen == 0 { return }
        let mkStr: Str = dlsym(lib, "LLVMCreateStringAttribute")
        let addAttr: Str = dlsym(lib, "LLVMAddAttributeAtIndex")
        let firstFn: Str = dlsym(lib, "LLVMGetFirstFunction")
        let nextFn: Str = dlsym(lib, "LLVMGetNextFunction")
        let isDecl: Str = dlsym(lib, "LLVMIsDeclaration")
        if (mkStr as u64) == 0 || (addAttr as u64) == 0 || (firstFn as u64) == 0 || (nextFn as u64) == 0 || (isDecl as u64) == 0 { return }
        let attr: u64 = unsafe { UnsafeRawBuffer.call5(mkStr, ctx, "target-cpu" as u64, 10, cpu as u64, cpuLen as u64) }
        if attr == 0 { return }
        var fnVal: u64 = unsafe { UnsafeRawBuffer.call1(firstFn, modVal) }
        while fnVal != 0 limit 65_536 {
            if (unsafe { UnsafeRawBuffer.call1(isDecl, fnVal) } & 0xFFFF_FFFF) == 0 {
                let _a: u64 = unsafe { UnsafeRawBuffer.call3(addAttr, fnVal, 0xFFFF_FFFF, attr) }
            }
            fnVal = unsafe { UnsafeRawBuffer.call1(nextFn, fnVal) }
        }
    }

    /// Prints verified `modVal` via `LLVMPrintModuleToString`, normalizes cross-LLVM syntax, and writes `outPath`.
    pub static fun emitModuleToFile(_ lib: Str, ctx: u64, modVal: u64, optLevel: u32, _ outPath: Str, outBytes: inout Span<u64>) -> i32 {
        let tgtCode: u32 = (optLevel >> 5) & 3
        let subTgt: u32 = tgtCode != 0 ? ((optLevel >> 24) & 7) : (((optLevel >> 30) & 3) == 3 ? 1 : 0)
        let isMetalAir: bool = tgtCode == 3
        if !isMetalAir {
            let triple: u64 = DriverLlvmLink.tripleForSpec(tgtCode: tgtCode, subTgt: subTgt, applePlat: (optLevel >> 30) & 3)
            let _st: u64 = unsafe { UnsafeRawBuffer.call2(dlsym(lib, "LLVMSetTarget"), modVal, triple) }
            DriverEmitLlvm.stampTargetCpuAttrs(lib, ctx: ctx, modVal: modVal, tgtCode: tgtCode, subTgt: subTgt)
        }
        let rawPtr: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMPrintModuleToString"), modVal) }
        if rawPtr == 0 {
            DriverFS.printStr("al emit-llvm: LLVMPrintModuleToString failed\n")
            return 24
        }
        let rawLen: usize = DriverFS.strLength(rawPtr as Str)
        let cap: usize = rawLen +% (rawLen / 4) +% 4096
        var outBuf = Span<u8>.allocate(count: cap)
        defer { outBuf.deallocate() }
        var pos = Span<usize>(stack: 1)
        DriverEmitLlvm.normalizeLlvmText(rawPtr as *u8, rawLen: rawLen, isMetalAir: isMetalAir, &outBuf, &pos)
        let _disp: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeMessage"), rawPtr) }
        if outBytes.count > 0 { outBytes[0] = pos[0] as u64 }
        DriverFS.writeFile(outPath, outBuf[0..pos[0]], len: pos[0]) ? 0 : 5
    }

    /// Attaches spec-verified return ranges, prints `modVal` to `outPath`, and disposes `(modVal, ctx)`.
    pub static fun finishEmitAndDispose(
        _ lib: Str, ctx: u64, modVal: u64, optLevel: u32, _ outPath: Str, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        DriverEmitLlvm.attachSpecRanges(lib, ctx: ctx, modVal: modVal, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta)
        var outBytes = Span<u64>(stack: 1)
        let erc: i32 = DriverEmitLlvm.emitModuleToFile(lib, ctx: ctx, modVal: modVal, optLevel: optLevel, outPath, &outBytes)
        let _dmd: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeModule"), modVal) }
        let _dctx: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMContextDispose"), ctx) }
        if erc == 0 {
            DriverFS.printStr("al: compiled ")
            DriverFS.printU32(fileCount as u32)
            DriverFS.printStr(" files -> ")
            DriverFS.printStr(outPath)
            DriverFS.printStr(" (")
            DriverFS.printU32(outBytes[0] as u32)
            DriverFS.printStr(" B LLVM-IR)\n")
        }
        erc
    }
}
