/// Pure `@export("C")` / `@export("symbol_name")` FFI Export Synthesizer (`proven mod`).
///
/// Strips `@export("...")` attributes prior to parsing and synthesizes unmangled top-level C-ABI
/// forwarding wrappers & zero-copy `Span<T>` / `inout Span<T>` / `inout OutputRawSpan` trampolines
/// (BSOTA-9 P0-3) with NULL, alignment, byte-length overflow/wraparound, and wraparound-proof
/// pairwise `(mutable, any)` subtraction disjointness guards — zero heap copies, zero `unsafe` in
/// the exported `proven` kernel body.
proven mod compiler.emit.ffi_export_synth

use compiler.emit.bindgen_lex
use compiler.emit.synth_core

/// Stateless `@export("C")` / `@export("name")` source transform.
pub struct FfiExportSynth {
    private static fun pushByte(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushByte(b, &out, &pos) }
    private static fun pushBytes(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushBytes(s, &out, &pos) }
    private static fun pushSlice(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushSlice(s, lo: lo, hi: hi, &out, &pos) }
    private static fun matchAt(_ s: Span<u8>, at idx: usize, hi: usize, _ pat: Span<u8>) -> bool { SynthCore.matchAt(s, at: idx, hi: hi, pat) }
    private static fun skipWs(_ s: Span<u8>, pos0: usize, hi: usize) -> usize { SynthCore.skipWs(s, pos0: pos0, hi: hi) }
    private static fun scanIdentEnd(_ s: Span<u8>, pos0: usize, hi: usize) -> usize { SynthCore.scanIdentEnd(s, pos0: pos0, hi: hi) }
    private static fun findByte(_ s: Span<u8>, from: usize, hi: usize, ch: u8) -> usize { SynthCore.findByte(s, from: from, hi: hi, ch: ch) }
    private static fun findMatchingParen(_ s: Span<u8>, openIdx: usize, hi: usize) -> usize { SynthCore.findMatchingDelim(s, openIdx: openIdx, hi: hi, openCh: '(', closeCh: ')') }
    private static fun isExportAtLineStart(_ src: Span<u8>, at i: usize, base: usize, end: usize) -> bool {
        if src[i] != '@' || !FfiExportSynth.matchAt(src, at: i, hi: end, b"@export(") { return false }
        var k: usize = i
        while k > base limit 256 {
            k -%= 1
            if src[k] == '\n' { return true }
            if src[k] != ' ' && src[k] != '\t' { return false }
        }
        true
    }
    /// Fast O(n) comment- and string-aware pre-scan returning `true` iff `src[off..off+len]` contains a line-leading `@export(`.
    pub static fun containsExportAttr(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 10 || off > src.count || len > src.count -% off { return false }
        let end: usize = off +% len
        let lim: usize = end -% 7
        var i: usize = off
        while i < lim limit 262_144 {
            let skC: usize = BindgenLex.skipComment(src, at: i)
            if skC > i { i = skC +% 1
                continue }
            if src[i] == '"' { i = BindgenLex.skipString(src, at: i) +% 1
                continue }
            if FfiExportSynth.isExportAtLineStart(src, at: i, base: off, end: end) { return true }
            i +%= 1
        }
        false
    }
    private static fun delimDelta(_ b: u8) -> i32 {
        if b == '<' || b == '(' || b == '[' { return 1 }
        (b == '>' || b == ')' || b == ']') ? -1 : 0
    }
    private static fun parseOneParam(_ src: Span<u8>, lo: usize, hi: usize, idx: usize, pt: inout Span<usize>) {
        let b: usize = idx *% 8
        pt[b] = 0
        pt[b +% 1] = lo
        pt[b +% 2] = hi
        let p0: usize = FfiExportSynth.skipWs(src, pos0: lo, hi: hi)
        let colon: usize = FfiExportSynth.findByte(src, from: p0, hi: hi, ch: ':')
        if colon >= hi { return }
        let eqPos: usize = FfiExportSynth.findByte(src, from: colon +% 1, hi: hi, ch: '=')
        let typeHi: usize = eqPos < hi ? eqPos : hi
        let w1e: usize = FfiExportSynth.scanIdentEnd(src, pos0: p0, hi: colon)
        let w2s: usize = FfiExportSynth.skipWs(src, pos0: w1e, hi: colon)
        let w2e: usize = FfiExportSynth.scanIdentEnd(src, pos0: w2s, hi: colon)
        pt[b +% 3] = w2e > w2s ? w2s : p0
        pt[b +% 4] = w2e > w2s ? w2e : w1e
        var meta = Span<usize>(stack: 3)
        pt[b] = BindgenLex.classifyZeroCopyParam(src, lo0: colon +% 1, hi0: typeHi, &meta) as usize
        pt[b +% 5] = meta[0]
        pt[b +% 6] = meta[1]
        pt[b +% 7] = meta[2]
    }
    private static fun parseParamTable(_ src: Span<u8>, lo: usize, hi: usize, pt: inout Span<usize>) -> usize {
        var cur: usize = lo
        var i: usize = lo
        var depth: i32 = 0
        var count: usize = 0
        while i < hi limit 4096 {
            let d: i32 = FfiExportSynth.delimDelta(src[i])
            if d != 0 { depth = (depth +% d) < 0 ? 0 : (depth +% d) }
            else if src[i] == ',' && depth == 0 && count < 24 {
                FfiExportSynth.parseOneParam(src, lo: cur, hi: i, idx: count, &pt)
                count +%= 1
                cur = i +% 1
            }
            i +%= 1
        }
        if FfiExportSynth.skipWs(src, pos0: cur, hi: hi) < hi && count < 24 {
            FfiExportSynth.parseOneParam(src, lo: cur, hi: hi, idx: count, &pt)
            count +%= 1
        }
        count
    }
    private static fun emitOneCallArg(_ src: Span<u8>, lo: usize, hi: usize, zKind: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let p0: usize = FfiExportSynth.skipWs(src, pos0: lo, hi: hi)
        let colon: usize = FfiExportSynth.findByte(src, from: p0, hi: hi, ch: ':')
        if colon >= hi { return }
        let w1e: usize = FfiExportSynth.scanIdentEnd(src, pos0: p0, hi: colon)
        let w2s: usize = FfiExportSynth.skipWs(src, pos0: w1e, hi: colon)
        let w2e: usize = FfiExportSynth.scanIdentEnd(src, pos0: w2s, hi: colon)
        let isAnon: bool = w1e -% p0 == 1 && src[p0] == '_'
        let nameLo: usize = w2e > w2s ? w2s : p0
        let nameHi: usize = w2e > w2s ? w2e : w1e
        let tyS: usize = FfiExportSynth.skipWs(src, pos0: colon +% 1, hi: hi)
        let isInout: bool = FfiExportSynth.matchAt(src, at: tyS, hi: hi, b"inout ")
        if !isAnon && !isInout {
            FfiExportSynth.pushSlice(src, lo: p0, hi: w1e, &out, &pos)
            FfiExportSynth.pushBytes(b": ", &out, &pos)
        }
        if isInout { FfiExportSynth.pushByte('&', &out, &pos) }
        if zKind != 0 { FfiExportSynth.pushBytes(b"_s_", &out, &pos) }
        FfiExportSynth.pushSlice(src, lo: nameLo, hi: nameHi, &out, &pos)
    }
    private static fun emitForwardArgsFromTable(_ src: Span<u8>, _ pt: Span<usize>, pCount: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        for k in 0..pCount {
            if k > 0 { FfiExportSynth.pushBytes(b", ", &out, &pos) }
            let b: usize = k *% 8
            FfiExportSynth.emitOneCallArg(src, lo: pt[b +% 1], hi: pt[b +% 2], zKind: pt[b], &out, &pos)
        }
    }
    private static fun emitZeroCopySigParams(_ src: Span<u8>, _ pt: Span<usize>, pCount: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        for k in 0..pCount {
            if k > 0 { FfiExportSynth.pushBytes(b", ", &out, &pos) }
            let b: usize = k *% 8
            let zk: usize = pt[b]
            if zk == 0 {
                FfiExportSynth.pushSlice(src, lo: pt[b +% 1], hi: pt[b +% 2], &out, &pos)
                continue
            }
            let nLo: usize = pt[b +% 3]
            let nHi: usize = pt[b +% 4]
            FfiExportSynth.pushBytes(b"_ ", &out, &pos)
            FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
            FfiExportSynth.pushBytes(b"_ptr: *", &out, &pos)
            if zk == 3 { FfiExportSynth.pushBytes(b"u8", &out, &pos) } else { FfiExportSynth.pushSlice(src, lo: pt[b +% 5], hi: pt[b +% 6], &out, &pos) }
            FfiExportSynth.pushBytes(b", _ ", &out, &pos)
            FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
            FfiExportSynth.pushBytes(zk == 1 ? b"_len: usize" : b"_cap: usize, _ ", &out, &pos)
            if zk >= 2 {
                FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
                FfiExportSynth.pushBytes(b"_out_len: *usize", &out, &pos)
            }
        }
    }
    private static fun emitOneSpanGuard(_ src: Span<u8>, _ pt: Span<usize>, idx: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let b: usize = idx *% 8
        let zk: usize = pt[b]
        let nLo: usize = pt[b +% 3]
        let nHi: usize = pt[b +% 4]
        let sc = pt[b +% 7] as u32
        let stride: u64 = BindgenLex.scalarStride(sc)
        let lenSfx: Span<u8> = zk == 1 ? b"_len" : b"_cap"
        FfiExportSynth.pushBytes(b"    let _p_", &out, &pos)
        FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
        FfiExportSynth.pushBytes(b": u64 = ", &out, &pos)
        FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
        FfiExportSynth.pushBytes(b"_ptr as u64\n    if ", &out, &pos)
        FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
        FfiExportSynth.pushBytes(lenSfx, &out, &pos)
        FfiExportSynth.pushBytes(stride > 1 ? b" != 0 && (_p_" : b" != 0 && _p_", &out, &pos)
        FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
        FfiExportSynth.pushBytes(b" == 0", &out, &pos)
        if stride > 1 {
            FfiExportSynth.pushBytes(b" || (_p_", &out, &pos)
            FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
            FfiExportSynth.pushBytes(b" & ", &out, &pos)
            SynthCore.pushUsize((stride -% 1) as usize, &out, &pos)
            FfiExportSynth.pushBytes(b") != 0)", &out, &pos)
        }
        FfiExportSynth.pushBytes(b" { unsafe { UnsafeRawBuffer.trap() } }\n    let _b_", &out, &pos)
        FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
        FfiExportSynth.pushBytes(b": u64 = (", &out, &pos)
        FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
        FfiExportSynth.pushBytes(lenSfx, &out, &pos)
        FfiExportSynth.pushBytes(b" as u64) *% ", &out, &pos)
        SynthCore.pushUsize(stride as usize, &out, &pos)
        FfiExportSynth.pushBytes(b"\n    if ", &out, &pos)
        if stride > 1 {
            FfiExportSynth.pushByte('(', &out, &pos)
            FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
            FfiExportSynth.pushBytes(lenSfx, &out, &pos)
            FfiExportSynth.pushBytes(b" as u64) > ", &out, &pos)
            BindgenLex.pushScalarMaxCount(sc, &out, &pos)
            FfiExportSynth.pushBytes(b" || ", &out, &pos)
        }
        FfiExportSynth.pushBytes(b"_p_", &out, &pos)
        FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
        FfiExportSynth.pushBytes(b" > (0xFFFF_FFFF_FFFF_FFFF -% _b_", &out, &pos)
        FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
        FfiExportSynth.pushBytes(b") { unsafe { UnsafeRawBuffer.trap() } }\n", &out, &pos)
    }
    private static fun emitPairDisjointGuard(_ src: Span<u8>, _ pt: Span<usize>, a: usize, b: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let aLo: usize = pt[a *% 8 +% 3]
        let aHi: usize = pt[a *% 8 +% 4]
        let bLo: usize = pt[b *% 8 +% 3]
        let bHi: usize = pt[b *% 8 +% 4]
        FfiExportSynth.pushBytes(b"    if _b_", &out, &pos)
        FfiExportSynth.pushSlice(src, lo: aLo, hi: aHi, &out, &pos)
        FfiExportSynth.pushBytes(b" != 0 && _b_", &out, &pos)
        FfiExportSynth.pushSlice(src, lo: bLo, hi: bHi, &out, &pos)
        FfiExportSynth.pushBytes(b" != 0 {\n        let _d_", &out, &pos)
        SynthCore.pushUsize(a, &out, &pos)
        FfiExportSynth.pushByte('_', &out, &pos)
        SynthCore.pushUsize(b, &out, &pos)
        FfiExportSynth.pushBytes(b": bool = _p_", &out, &pos)
        FfiExportSynth.pushSlice(src, lo: aLo, hi: aHi, &out, &pos)
        FfiExportSynth.pushBytes(b" < _p_", &out, &pos)
        FfiExportSynth.pushSlice(src, lo: bLo, hi: bHi, &out, &pos)
        FfiExportSynth.pushBytes(b" ? ((_p_", &out, &pos)
        FfiExportSynth.pushSlice(src, lo: bLo, hi: bHi, &out, &pos)
        FfiExportSynth.pushBytes(b" -% _p_", &out, &pos)
        FfiExportSynth.pushSlice(src, lo: aLo, hi: aHi, &out, &pos)
        FfiExportSynth.pushBytes(b") >= _b_", &out, &pos)
        FfiExportSynth.pushSlice(src, lo: aLo, hi: aHi, &out, &pos)
        FfiExportSynth.pushBytes(b") : ((_p_", &out, &pos)
        FfiExportSynth.pushSlice(src, lo: aLo, hi: aHi, &out, &pos)
        FfiExportSynth.pushBytes(b" -% _p_", &out, &pos)
        FfiExportSynth.pushSlice(src, lo: bLo, hi: bHi, &out, &pos)
        FfiExportSynth.pushBytes(b") >= _b_", &out, &pos)
        FfiExportSynth.pushSlice(src, lo: bLo, hi: bHi, &out, &pos)
        FfiExportSynth.pushBytes(b")\n        if !_d_", &out, &pos)
        SynthCore.pushUsize(a, &out, &pos)
        FfiExportSynth.pushByte('_', &out, &pos)
        SynthCore.pushUsize(b, &out, &pos)
        FfiExportSynth.pushBytes(b" { unsafe { UnsafeRawBuffer.trap() } }\n    }\n", &out, &pos)
    }
    private static fun emitZeroCopyViews(_ src: Span<u8>, _ pt: Span<usize>, pCount: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        for k in 0..pCount {
            let b: usize = k *% 8
            let zk: usize = pt[b]
            if zk == 0 { continue }
            let nLo: usize = pt[b +% 3]
            let nHi: usize = pt[b +% 4]
            if zk == 3 {
                FfiExportSynth.pushBytes(b"    var _s_", &out, &pos)
                FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
                FfiExportSynth.pushBytes(b" = OutputRawSpan(buffer: unsafe { ", &out, &pos)
                FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
                FfiExportSynth.pushBytes(b"_ptr[0..", &out, &pos)
                FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
                FfiExportSynth.pushBytes(b"_cap] })\n", &out, &pos)
            } else {
                FfiExportSynth.pushBytes(zk == 1 ? b"    let _s_" : b"    var _s_", &out, &pos)
                FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
                FfiExportSynth.pushBytes(b": Span<", &out, &pos)
                FfiExportSynth.pushSlice(src, lo: pt[b +% 5], hi: pt[b +% 6], &out, &pos)
                FfiExportSynth.pushBytes(b"> = unsafe { ", &out, &pos)
                FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
                FfiExportSynth.pushBytes(b"_ptr[0..", &out, &pos)
                FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
                FfiExportSynth.pushBytes(zk == 1 ? b"_len] }\n" : b"_cap] }\n", &out, &pos)
            }
        }
    }
    private static fun emitRetClause(_ src: Span<u8>, rp: usize, bodyBrace: usize, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        let p: usize = FfiExportSynth.skipWs(src, pos0: rp +% 1, hi: bodyBrace)
        if !FfiExportSynth.matchAt(src, at: p, hi: bodyBrace, b"->") { return false }
        var rHi: usize = p +% 2
        while rHi < bodyBrace && src[rHi] != '{' && src[rHi] != '\n' limit 256 {
            if FfiExportSynth.matchAt(src, at: rHi, hi: bodyBrace, b"spec") || FfiExportSynth.matchAt(src, at: rHi, hi: bodyBrace, b"throws") { break }
            rHi +%= 1
        }
        let tHi: usize = SynthCore.trimEndAllWs(src, lo: p, hi0: rHi)
        FfiExportSynth.pushByte(' ', &out, &pos)
        FfiExportSynth.pushSlice(src, lo: p, hi: tHi, &out, &pos)
        tHi > p +% 2
    }
    private static fun emitAllZeroCopyGuards(_ src: Span<u8>, _ pt: Span<usize>, pCount: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        for k in 0..pCount {
            if pt[k *% 8] != 0 { FfiExportSynth.emitOneSpanGuard(src, pt, idx: k, &out, &pos) }
        }
        for a in 0..pCount {
            if pt[a *% 8] < 2 { continue }
            for b in 0..pCount {
                if pt[b *% 8] == 0 || b == a || (pt[b *% 8] >= 2 && a > b) { continue }
                FfiExportSynth.emitPairDisjointGuard(src, pt, a: a, b: b, &out, &pos)
            }
        }
    }
    private static fun emitOutLenWriteBacks(_ src: Span<u8>, _ pt: Span<usize>, pCount: usize, hasRet: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        for k in 0..pCount {
            if pt[k *% 8] < 2 { continue }
            let nLo: usize = pt[k *% 8 +% 3]
            let nHi: usize = pt[k *% 8 +% 4]
            FfiExportSynth.pushBytes(b"    if (", &out, &pos)
            FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
            FfiExportSynth.pushBytes(b"_out_len as u64) != 0 { unsafe { UnsafeRawBuffer.store<usize>(", &out, &pos)
            FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
            FfiExportSynth.pushBytes(b"_out_len as u64, at: 0, _s_", &out, &pos)
            FfiExportSynth.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
            FfiExportSynth.pushBytes(b".count) } }\n", &out, &pos)
        }
        if hasRet { FfiExportSynth.pushBytes(b"    _al_ffi_res\n", &out, &pos) }
    }
    private static fun emitZeroCopyWrapper(
        _ src: Span<u8>, _ info: Span<usize>, ownerLo: usize, ownerHi: usize, isSameTop: bool,
        _ pt: Span<usize>, pCount: usize, hasMutOut: bool, isWit: bool, wrapOut: inout Span<u8>, wrapPos: inout Span<usize>
    ) {
        FfiExportSynth.pushBytes(isWit ? b"\npub fun " : b"\n@export\npub fun ", &wrapOut, &wrapPos)
        FfiExportSynth.pushSlice(src, lo: info[0], hi: info[1], &wrapOut, &wrapPos)
        FfiExportSynth.pushByte('(', &wrapOut, &wrapPos)
        FfiExportSynth.emitZeroCopySigParams(src, pt, pCount: pCount, &wrapOut, &wrapPos)
        FfiExportSynth.pushByte(')', &wrapOut, &wrapPos)
        let hasRet: bool = FfiExportSynth.emitRetClause(src, rp: info[5], bodyBrace: info[6], &wrapOut, &wrapPos)
        FfiExportSynth.pushBytes(b"\nspec { effects unsafe } {\n", &wrapOut, &wrapPos)
        FfiExportSynth.emitAllZeroCopyGuards(src, pt, pCount: pCount, &wrapOut, &wrapPos)
        FfiExportSynth.emitZeroCopyViews(src, pt, pCount: pCount, &wrapOut, &wrapPos)
        FfiExportSynth.pushBytes(hasMutOut && hasRet ? b"    let _al_ffi_res = " : b"    ", &wrapOut, &wrapPos)
        if ownerHi > ownerLo {
            FfiExportSynth.pushSlice(src, lo: ownerLo, hi: ownerHi, &wrapOut, &wrapPos)
            FfiExportSynth.pushByte('.', &wrapOut, &wrapPos)
        } else if isSameTop {
            FfiExportSynth.pushBytes(b"__al_ffi_", &wrapOut, &wrapPos)
        }
        FfiExportSynth.pushSlice(src, lo: info[2], hi: info[3], &wrapOut, &wrapPos)
        FfiExportSynth.pushByte('(', &wrapOut, &wrapPos)
        FfiExportSynth.emitForwardArgsFromTable(src, pt, pCount: pCount, &wrapOut, &wrapPos)
        FfiExportSynth.pushBytes(b")\n", &wrapOut, &wrapPos)
        if hasMutOut { FfiExportSynth.emitOutLenWriteBacks(src, pt, pCount: pCount, hasRet: hasRet, &wrapOut, &wrapPos) }
        FfiExportSynth.pushBytes(b"}\n", &wrapOut, &wrapPos)
    }
    private static fun emitScalarWrapper(
        _ src: Span<u8>, _ info: Span<usize>, ownerLo: usize, ownerHi: usize, _ pt: Span<usize>, pCount: usize, isWit: bool,
        wrapOut: inout Span<u8>, wrapPos: inout Span<usize>
    ) {
        FfiExportSynth.pushBytes(isWit ? b"\npub fun " : b"\n@export\npub fun ", &wrapOut, &wrapPos)
        FfiExportSynth.pushSlice(src, lo: info[0], hi: info[1], &wrapOut, &wrapPos)
        FfiExportSynth.pushSlice(src, lo: info[4], hi: info[6], &wrapOut, &wrapPos)
        FfiExportSynth.pushBytes(b"{\n    ", &wrapOut, &wrapPos)
        if ownerHi > ownerLo {
            FfiExportSynth.pushSlice(src, lo: ownerLo, hi: ownerHi, &wrapOut, &wrapPos)
            FfiExportSynth.pushByte('.', &wrapOut, &wrapPos)
        }
        FfiExportSynth.pushSlice(src, lo: info[2], hi: info[3], &wrapOut, &wrapPos)
        FfiExportSynth.pushByte('(', &wrapOut, &wrapPos)
        FfiExportSynth.emitForwardArgsFromTable(src, pt, pCount: pCount, &wrapOut, &wrapPos)
        FfiExportSynth.pushBytes(b")\n}\n", &wrapOut, &wrapPos)
    }

    private static fun skipPubStatic(_ src: Span<u8>, pos0: usize) -> usize {
        var p: usize = FfiExportSynth.skipWs(src, pos0: pos0, hi: src.count)
        if FfiExportSynth.matchAt(src, at: p, hi: src.count, b"pub ") { p = FfiExportSynth.skipWs(src, pos0: p +% 4, hi: src.count) }
        if FfiExportSynth.matchAt(src, at: p, hi: src.count, b"static ") { p = FfiExportSynth.skipWs(src, pos0: p +% 7, hi: src.count) }
        p
    }

    private static fun skipBracedBlock(_ src: Span<u8>, openBrace: usize) -> usize {
        var depth: u32 = 1
        var i: usize = openBrace +% 1
        while i < src.count && depth > 0 limit 4096 {
            if src[i] == '{' { depth +%= 1 }
            else if src[i] == '}' { depth -%= 1 }
            i +%= 1
        }
        i
    }

    private static fun findBodyBrace(_ src: Span<u8>, from: usize) -> usize {
        let b: usize = FfiExportSynth.findByte(src, from: from, hi: src.count, ch: '{')
        if b >= src.count { return src.count }
        var k: usize = b
        while k > from && (src[k -% 1] == ' ' || src[k -% 1] == '\t' || src[k -% 1] == '\r' || src[k -% 1] == '\n') limit 64 { k -%= 1 }
        if k >= 4 && FfiExportSynth.matchAt(src, at: k -% 4, hi: k, b"spec") {
            let afterSpec: usize = FfiExportSynth.skipBracedBlock(src, openBrace: b)
            return FfiExportSynth.findByte(src, from: afterSpec, hi: src.count, ch: '{')
        }
        b
    }

    private static fun checkThrowsReject(isWit: bool, _ src: Span<u8>, rp: usize, outRename: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        if !BindgenLex.signatureHasThrows(src, rp: rp) { return false }
        if !isWit && outRename[1] == 0 {
            FfiExportSynth.pushBytes(b"pub fun __al_ffi_err_export_c_cannot_throw() -> i64 { \"FFI-C8: @export(C) cannot declare throws\" + 0 } ", &out, &pos)
            outRename[1] = 1
        }
        true
    }
    private static fun dispatchExportWrapper(
        _ src: Span<u8>, _ info: Span<usize>, ownerLo: usize, ownerHi: usize, isWit: bool,
        wrapOut: inout Span<u8>, wrapPos: inout Span<usize>, outRename: inout Span<usize>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if FfiExportSynth.checkThrowsReject(isWit: isWit, src, rp: info[5], &outRename, &out, &pos) { return }
        var pt = Span<usize>(stack: 192)
        let pCount: usize = FfiExportSynth.parseParamTable(src, lo: info[4] +% 1, hi: info[5], &pt)
        var hasZeroCopy = false
        var hasMutOut = false
        for k in 0..pCount {
            if pt[k *% 8] != 0 { hasZeroCopy = true }
            if pt[k *% 8] >= 2 { hasMutOut = true }
        }
        let sameName: bool = SynthCore.sliceEq(src, aLo: info[0], aHi: info[1], bLo: info[2], bHi: info[3])
        if hasZeroCopy {
            let isSameTop: bool = ownerHi == ownerLo && sameName
            if isSameTop { outRename[0] = info[2] }
            FfiExportSynth.emitZeroCopyWrapper(src, info, ownerLo: ownerLo, ownerHi: ownerHi, isSameTop: isSameTop, pt, pCount: pCount, hasMutOut: hasMutOut, isWit: isWit, &wrapOut, &wrapPos)
        } else if ownerHi > ownerLo || !sameName { FfiExportSynth.emitScalarWrapper(src, info, ownerLo: ownerLo, ownerHi: ownerHi, pt, pCount: pCount, isWit: isWit, &wrapOut, &wrapPos) }
        else if !isWit { FfiExportSynth.pushBytes(b"@export", &out, &pos) }
    }

    private static fun parseExportHeader(
        _ src: Span<u8>, atPos: usize, ownerLo: usize, ownerHi: usize,
        wrapOut: inout Span<u8>, wrapPos: inout Span<usize>, outRename: inout Span<usize>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        let q0: usize = FfiExportSynth.findByte(src, from: atPos +% 8, hi: src.count, ch: '"')
        let q1: usize = q0 +% 1 < src.count ? FfiExportSynth.findByte(src, from: q0 +% 1, hi: src.count, ch: '"') : src.count
        let rpAttr: usize = FfiExportSynth.findByte(src, from: q1, hi: src.count, ch: ')')
        let afterAttr: usize = rpAttr < src.count ? (rpAttr +% 1) : src.count
        let p: usize = FfiExportSynth.skipPubStatic(src, pos0: afterAttr)
        if !FfiExportSynth.matchAt(src, at: p, hi: src.count, b"fun ") { return afterAttr }
        var info = Span<usize>(stack: 7)
        info[2] = FfiExportSynth.skipWs(src, pos0: p +% 4, hi: src.count)
        info[3] = FfiExportSynth.scanIdentEnd(src, pos0: info[2], hi: src.count)
        info[4] = FfiExportSynth.findByte(src, from: info[3], hi: src.count, ch: '(')
        info[5] = info[4] < src.count ? FfiExportSynth.findMatchingParen(src, openIdx: info[4], hi: src.count) : src.count
        info[6] = FfiExportSynth.findBodyBrace(src, from: info[5] +% 1)
        if info[5] >= src.count || info[6] >= src.count { return afterAttr }
        let isDefaultAbi: bool = BindgenLex.isDefaultExportAbi(src, lo: q0 +% 1, hi: q1)
        let isWit: bool = SynthCore.eqWord(src, lo: q0 +% 1, hi: q1, b"wit")
        info[0] = isDefaultAbi ? info[2] : (q0 +% 1)
        info[1] = isDefaultAbi ? info[3] : q1
        FfiExportSynth.dispatchExportWrapper(src, info, ownerLo: ownerLo, ownerHi: ownerHi, isWit: isWit, &wrapOut, &wrapPos, &outRename, &out, &pos)
        afterAttr
    }

    private static fun trackScope(_ src: Span<u8>, at i: usize, braceDepth: u32, owner: inout Span<usize>) -> u32 {
        if braceDepth == 0 && FfiExportSynth.matchAt(src, at: i, hi: src.count, b"struct ") {
            let ns: usize = FfiExportSynth.skipWs(src, pos0: i +% 7, hi: src.count)
            let ne: usize = FfiExportSynth.scanIdentEnd(src, pos0: ns, hi: src.count)
            if ne > ns {
                owner[0] = ns
                owner[1] = ne
            }
        }
        if src[i] == '{' { return braceDepth +% 1 }
        if src[i] == '}' && braceDepth > 0 {
            let nd: u32 = braceDepth -% 1
            if nd == 0 { owner[0] = 0 }
            if nd == 0 { owner[1] = 0 }
            return nd
        }
        braceDepth
    }

    /// Strips `@export("...")` from `src` and appends unmangled C-ABI wrappers & zero-copy trampolines into `out`.
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        if !FfiExportSynth.containsExportAttr(src, off: 0, len: src.count) { return 0 }
        var pos = Span<usize>(stack: 1)
        var wrapBuf = Span<u8>(heap: 65_536)
        var wrapPos = Span<usize>(stack: 1)
        var owner = Span<usize>(stack: 2)
        var renameBox = Span<usize>(stack: 2)
        var braceDepth: u32 = 0
        var i: usize = 0
        while i < src.count limit 262_144 {
            let skC: usize = BindgenLex.skipComment(src, at: i)
            if skC > i { let eC: usize = skC < src.count ? (skC +% 1) : src.count
                FfiExportSynth.pushSlice(src, lo: i, hi: eC, &out, &pos)
                i = eC
                continue }
            if src[i] == '"' { let skS: usize = BindgenLex.skipString(src, at: i)
                let eS: usize = skS < src.count ? (skS +% 1) : src.count
                FfiExportSynth.pushSlice(src, lo: i, hi: eS, &out, &pos)
                i = eS
                continue }
            braceDepth = FfiExportSynth.trackScope(src, at: i, braceDepth: braceDepth, &owner)
            if FfiExportSynth.isExportAtLineStart(src, at: i, base: 0, end: src.count) {
                i = FfiExportSynth.parseExportHeader(src, atPos: i, ownerLo: braceDepth > 0 ? owner[0] : 0, ownerHi: braceDepth > 0 ? owner[1] : 0, &wrapBuf, &wrapPos, &renameBox, &out, &pos)
                continue
            }
            if renameBox[0] != 0 && i == renameBox[0] {
                FfiExportSynth.pushBytes(b"__al_ffi_", &out, &pos)
                renameBox[0] = 0
            }
            FfiExportSynth.pushByte(src[i], &out, &pos)
            i +%= 1
        }
        if wrapPos[0] > 0 { FfiExportSynth.pushSlice(wrapBuf, lo: 0, hi: wrapPos[0], &out, &pos) }
        wrapBuf.deallocate()
        pos[0]
    }
}

test "FfiExportSynth synthesizes scalar wrappers and zero-copy Span/OutputRawSpan trampolines with guards" {
    let src: Span<u8> = b"mod m\npub struct Kernels {\n    @export(\"al_add_c\")\n    pub static fun add(_ a: i64, b: i64) -> i64 { a +% b }\n}\n@export(\"al_scale\")\npub fun scale(_ x: Span<f32>, _ dst: inout Span<f32>) -> usize { dst.count }\n"
    expect(FfiExportSynth.containsExportAttr(src, off: 0, len: src.count))
    var out = Span<u8>(stack: 4096)
    let n: usize = FfiExportSynth.expandSource(src, &out)
    expect(n > src.count && !FfiExportSynth.containsExportAttr(out, off: 0, len: n) && BindgenLex.containsBytes(out, len: n, b"_ x_ptr: *f32, _ x_len: usize, _ dst_ptr: *f32, _ dst_cap: usize, _ dst_out_len: *usize"))
    expect(BindgenLex.containsBytes(out, len: n, b"UnsafeRawBuffer.trap()") && BindgenLex.containsBytes(out, len: n, b"UnsafeRawBuffer.store<usize>(dst_out_len as u64, at: 0, _s_dst.count)"))
    let badSrc: Span<u8> = b"mod m\n@export(\"C\")\npub fun bad(_ x: i64) -> i64 throws(i32) { x }\n"
    let nBad: usize = FfiExportSynth.expandSource(badSrc, &out)
    expect(nBad > 0 && BindgenLex.containsBytes(out, len: nBad, b"FFI-C8: @export(C) cannot declare throws"))
}
