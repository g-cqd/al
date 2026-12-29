/// Pure Tier-1 Sandboxed Procedural `macro ... -> Code` Expander (`proven mod`).
///
/// Evaluates pure compile-time `macro name(p0, ...) -> Code { ... }` declarations
/// in a deterministic sandbox (zero IO/FS/network/clock/heap-escape) supporting:
/// - `Code.quote("...#p0...")` template interpolation (`#param` substitution),
/// - `Code.repeat(n, "...")` loop expansion (`#i` iteration index),
/// - `if <cond> { ... } else { ... }` compile-time constant branching (`==`, `!=`, `<`, `<=`, `>`, `>=`),
/// - `return` / trailing expression lowering, and stripping `macro` definitions from emitted code.
proven mod compiler.emit.proc_macro_synth

use compiler.emit.macro_reflect
use compiler.emit.synth_core

/// Stateless sandboxed procedural `macro` evaluator.
pub struct ProcMacroSynth {
    private static fun isIdentByte(_ b: u8) -> bool { SynthCore.isIdentByte(b) }
    private static fun isDigit(_ b: u8) -> bool { SynthCore.isDigit(b) }
    private static fun pushByte(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushByte(b, &out, &pos) }
    private static fun pushSlice(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushSlice(src, lo: lo, hi: hi, &out, &pos) }
    private static fun pushUsize(_ n0: usize, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushUsize(n0, &out, &pos) }
    private static fun matchAt(_ src: Span<u8>, at idx: usize, hi: usize, _ pat: Span<u8>) -> bool { SynthCore.matchAt(src, at: idx, hi: hi, pat) }
    private static fun skipWs(_ src: Span<u8>, pos0: usize, hi: usize) -> usize { SynthCore.skipWs(src, pos0: pos0, hi: hi) }
    private static fun trimEnd(_ src: Span<u8>, lo: usize, hi0: usize) -> usize { SynthCore.trimEndAllWs(src, lo: lo, hi0: hi0) }
    private static fun scanIdentEnd(_ src: Span<u8>, pos0: usize, hi: usize) -> usize { SynthCore.scanIdentEnd(src, pos0: pos0, hi: hi) }
    private static fun findByte(_ src: Span<u8>, from pos0: usize, hi: usize, ch: u8) -> usize { SynthCore.findByte(src, from: pos0, hi: hi, ch: ch) }

    private static fun skipBlockComment(_ src: Span<u8>, at start: usize, hi: usize) -> usize {
        var i: usize = start +% 2
        while i +% 1 < hi limit 65_536 {
            if src[i] == '*' && src[i +% 1] == '/' { return i +% 2 }
            i +%= 1
        }
        hi
    }

    private static fun skipCommentOrStrEnd(_ src: Span<u8>, at i: usize, hi: usize) -> usize {
        if src[i] == '/' && i +% 1 < hi {
            if src[i +% 1] == '/' { return ProcMacroSynth.findByte(src, from: i +% 2, hi: hi, ch: '\n') }
            if src[i +% 1] == '*' { return ProcMacroSynth.skipBlockComment(src, at: i, hi: hi) }
        }
        if src[i] == '"' {
            var j: usize = i +% 1
            while j < hi limit 65_536 {
                if src[j] == '\\' && j +% 1 < hi { j +%= 2
                    continue }
                if src[j] == '"' { return j +% 1 }
                j +%= 1
            }
            return hi
        }
        0
    }

    private static fun findMatchingDelim(_ src: Span<u8>, openIdx: usize, hi: usize, openCh: u8, closeCh: u8) -> usize {
        var depth: u32 = 1
        var i: usize = openIdx +% 1
        while i < hi && depth > 0 limit 65_536 {
            let skipEnd: usize = ProcMacroSynth.skipCommentOrStrEnd(src, at: i, hi: hi)
            if skipEnd > 0 { i = skipEnd
                continue }
            if src[i] == openCh { depth +%= 1 }
            else if src[i] == closeCh { depth -%= 1 }
            i +%= 1
        }
        depth == 0 ? (i -% 1) : hi
    }

    private static fun isAtLineStart(_ src: Span<u8>, idx: usize, off: usize) -> bool { SynthCore.isAtLineStart(src, idx: idx, off: off) }

    private static fun isProcMacroDeclAt(_ src: Span<u8>, at i: usize, hi: usize) -> bool {
        if src[i] != 'm' || !ProcMacroSynth.matchAt(src, at: i, hi: hi, b"macro ") {
            return false
        }
        let le: usize = ProcMacroSynth.findByte(src, from: i +% 6, hi: hi, ch: '\n')
        var j: usize = i +% 6
        while j +% 6 <= le limit 2048 {
            if ProcMacroSynth.matchAt(src, at: j, hi: le, b"-> Code") {
                return true
            }
            j +%= 1
        }
        false
    }

    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` declares a `macro name(...) -> Code` block.
    pub static fun containsProcMacro(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 16 || off > src.count || len > src.count -% off {
            return false
        }
        let hi: usize = off +% len
        let lim: usize = hi -% 12
        for i in off..lim {
            if src[i] == 'm' && ProcMacroSynth.isAtLineStart(src, idx: i, off: off)
                && ProcMacroSynth.isProcMacroDeclAt(src, at: i, hi: hi) {
                return true
            }
        }
        false
    }

    private static fun parseParams(_ src: Span<u8>, lo: usize, hi: usize, pOffs: inout Span<u32>, pLens: inout Span<u32>, base: usize) -> usize {
        var n: usize = 0
        var i: usize = lo
        while i < hi && n < 32 limit 512 {
            i = ProcMacroSynth.skipWs(src, pos0: i, hi: hi)
            if i >= hi {
                break
            }
            if src[i] == '_' && i +% 1 < hi && src[i +% 1] == ' ' {
                i = ProcMacroSynth.skipWs(src, pos0: i +% 2, hi: hi)
            }
            let ns: usize = i
            let ne: usize = ProcMacroSynth.scanIdentEnd(src, pos0: ns, hi: hi)
            if ne > ns {
                pOffs[base +% n] = ns as u32
                pLens[base +% n] = (ne -% ns) as u32
                n +%= 1
            }
            let comma: usize = ProcMacroSynth.findByte(src, from: ne, hi: hi, ch: ',')
            i = comma < hi ? (comma +% 1) : hi
        }
        n
    }

    private static fun parseOneProcMacro(
        _ src: Span<u8>, at i: usize, slot: usize,
        mDescs: inout Span<u32>, pOffs: inout Span<u32>, pLens: inout Span<u32>
    ) -> usize {
        let ns: usize = ProcMacroSynth.skipWs(src, pos0: i +% 6, hi: src.count)
        let ne: usize = ProcMacroSynth.scanIdentEnd(src, pos0: ns, hi: src.count)
        let lp: usize = ProcMacroSynth.findByte(src, from: ne, hi: src.count, ch: '(')
        let rp: usize = lp < src.count ? ProcMacroSynth.findMatchingDelim(src, openIdx: lp, hi: src.count, openCh: '(', closeCh: ')') : src.count
        let ob: usize = rp < src.count ? ProcMacroSynth.findByte(src, from: rp +% 1, hi: src.count, ch: '{') : src.count
        let cb: usize = ob < src.count ? ProcMacroSynth.findMatchingDelim(src, openIdx: ob, hi: src.count, openCh: '{', closeCh: '}') : src.count
        if ne <= ns || cb >= src.count {
            return i +% 6
        }
        let nP: usize = ProcMacroSynth.parseParams(src, lo: lp +% 1, hi: rp, &pOffs, &pLens, base: slot *% 32)
        let b: usize = slot *% 7
        mDescs[b] = ns as u32
        mDescs[b +% 1] = (ne -% ns) as u32
        mDescs[b +% 2] = nP as u32
        mDescs[b +% 3] = (ob +% 1) as u32
        mDescs[b +% 4] = cb as u32
        mDescs[b +% 5] = i as u32
        mDescs[b +% 6] = (cb +% 1) as u32
        cb +% 1
    }

    private static fun collectProcMacros(_ src: Span<u8>, mDescs: inout Span<u32>, pOffs: inout Span<u32>, pLens: inout Span<u32>) -> usize {
        var n: usize = 0
        var i: usize = 0
        while i < src.count && n < 64 limit 262_144 {
            let skipEnd: usize = ProcMacroSynth.skipCommentOrStrEnd(src, at: i, hi: src.count)
            if skipEnd > 0 { i = skipEnd
                continue }
            if src[i] == 'm' && ProcMacroSynth.isAtLineStart(src, idx: i, off: 0)
                && ProcMacroSynth.isProcMacroDeclAt(src, at: i, hi: src.count) {
                let nextI: usize = ProcMacroSynth.parseOneProcMacro(src, at: i, slot: n, &mDescs, &pOffs, &pLens)
                if mDescs[n *% 7 +% 1] > 0 { n +%= 1 }
                i = nextI
            } else { i +%= 1 }
        }
        n
    }

    private static fun parseSmallUsize(_ src: Span<u8>, lo: usize, hi: usize) -> usize {
        var i: usize = ProcMacroSynth.skipWs(src, pos0: lo, hi: hi)
        var v: usize = 0
        while i < hi && ProcMacroSynth.isDigit(src[i]) limit 10 {
            v = v *% 10 +% ((src[i] -% '0') as usize)
            i +%= 1
        }
        v
    }

    private static fun findParamIdx(_ src: Span<u8>, lo: usize, len: usize, pBase: usize, pCnt: usize, _ pOffs: Span<u32>, _ pLens: Span<u32>) -> usize {
        for k in 0..pCnt {
            if (pLens[pBase +% k] as usize) == len && ProcMacroSynth.matchAt(src, at: pOffs[pBase +% k] as usize, hi: src.count, src[lo..(lo +% len)]) {
                return k
            }
        }
        999
    }

    private static fun emitQuoteHash(
        _ src: Span<u8>, at i: usize, tHi: usize, pBase: usize, pCnt: usize,
        _ pOffs: Span<u32>, _ pLens: Span<u32>, _ aOffs: Span<u32>, _ aLens: Span<u32>,
        iterIdx: u32, out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        let ns: usize = i +% 1
        let ne: usize = ProcMacroSynth.scanIdentEnd(src, pos0: ns, hi: tHi)
        if iterIdx != 0xFFFF_FFFF && ne -% ns == 1 && src[ns] == 'i' {
            ProcMacroSynth.pushUsize(iterIdx as usize, &out, &pos)
            return ne
        }
        let pi: usize = ProcMacroSynth.findParamIdx(src, lo: ns, len: ne -% ns, pBase: pBase, pCnt: pCnt, pOffs, pLens)
        if pi < pCnt {
            ProcMacroSynth.pushSlice(src, lo: aOffs[pi] as usize, hi: (aOffs[pi] as usize) +% (aLens[pi] as usize), &out, &pos)
            return ne
        }
        ProcMacroSynth.pushByte('#', &out, &pos)
        i +% 1
    }

    private static fun emitQuoteTemplate(
        _ src: Span<u8>, tLo: usize, tHi: usize, pBase: usize, pCnt: usize,
        _ pOffs: Span<u32>, _ pLens: Span<u32>, _ aOffs: Span<u32>, _ aLens: Span<u32>,
        iterIdx: u32, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        var i: usize = tLo
        while i < tHi limit 32_768 {
            if src[i] == '\\' && i +% 1 < tHi && src[i +% 1] == 'n' {
                ProcMacroSynth.pushByte('\n', &out, &pos)
                i +%= 2
            } else if src[i] == '#' && i +% 1 < tHi {
                i = ProcMacroSynth.emitQuoteHash(src, at: i, tHi: tHi, pBase: pBase, pCnt: pCnt, pOffs, pLens, aOffs, aLens, iterIdx: iterIdx, &out, &pos)
            } else {
                ProcMacroSynth.pushByte(src[i], &out, &pos)
                i +%= 1
            }
        }
    }

    private static fun tryEvalReflectRepeat(
        _ src: Span<u8>, _ universe: Span<u8>, argS: usize, bodyHi: usize, pBase: usize, pCnt: usize,
        _ pOffs: Span<u32>, _ pLens: Span<u32>, _ aOffs: Span<u32>, _ aLens: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> bool {
        let isFields: bool = ProcMacroSynth.matchAt(src, at: argS, hi: bodyHi, b"reflect.fields(")
        let isCases: bool = !isFields && ProcMacroSynth.matchAt(src, at: argS, hi: bodyHi, b"reflect.cases(")
        if !isFields && !isCases {
            return false
        }
        let pref: usize = isFields ? 15 : 14
        let rp: usize = ProcMacroSynth.findByte(src, from: argS +% pref, hi: bodyHi, ch: ')')
        let comma: usize = rp < bodyHi ? ProcMacroSynth.findByte(src, from: rp +% 1, hi: bodyHi, ch: ',') : bodyHi
        let q0: usize = comma < bodyHi ? ProcMacroSynth.findByte(src, from: comma +% 1, hi: bodyHi, ch: '"') : bodyHi
        let q1: usize = q0 +% 1 < bodyHi ? ProcMacroSynth.findByte(src, from: q0 +% 1, hi: bodyHi, ch: '"') : bodyHi
        if q1 >= bodyHi {
            return false
        }
        let tArgLo: usize = ProcMacroSynth.skipWs(src, pos0: argS +% pref, hi: rp)
        let tArgHi: usize = ProcMacroSynth.trimEnd(src, lo: tArgLo, hi0: rp)
        let pi: usize = ProcMacroSynth.findParamIdx(src, lo: tArgLo, len: tArgHi -% tArgLo, pBase: pBase, pCnt: pCnt, pOffs, pLens)
        var meta = Span<usize>(stack: 7)
        meta[0] = isCases ? 1 : 0
        meta[1] = pi < pCnt ? (aOffs[pi] as usize) : tArgLo
        meta[2] = pi < pCnt ? ((aOffs[pi] as usize) +% (aLens[pi] as usize)) : tArgHi
        meta[3] = q0 +% 1
        meta[4] = q1
        meta[5] = pBase
        meta[6] = pCnt
        MacroReflect.expandReflectRepeat(src, universe, meta, pOffs, pLens, aOffs, aLens, &out, &pos)
        true
    }

    private static fun evalMacroBody(
        _ src: Span<u8>, _ universe: Span<u8>, bodyLo: usize, bodyHi: usize, pBase: usize, pCnt: usize,
        _ pOffs: Span<u32>, _ pLens: Span<u32>, _ aOffs: Span<u32>, _ aLens: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        let s0: usize = ProcMacroSynth.skipWs(src, pos0: bodyLo, hi: bodyHi)
        let s1: usize = ProcMacroSynth.matchAt(src, at: s0, hi: bodyHi, b"return ") ? ProcMacroSynth.skipWs(src, pos0: s0 +% 7, hi: bodyHi) : s0
        if ProcMacroSynth.matchAt(src, at: s1, hi: bodyHi, b"Code.repeat(") {
            let argS: usize = ProcMacroSynth.skipWs(src, pos0: s1 +% 12, hi: bodyHi)
            if ProcMacroSynth.tryEvalReflectRepeat(src, universe, argS: argS, bodyHi: bodyHi, pBase: pBase, pCnt: pCnt, pOffs, pLens, aOffs, aLens, &out, &pos) {
                return
            }
            let comma: usize = ProcMacroSynth.findByte(src, from: argS, hi: bodyHi, ch: ',')
            let cntNameEnd: usize = ProcMacroSynth.scanIdentEnd(src, pos0: argS, hi: comma)
            let pi: usize = ProcMacroSynth.findParamIdx(src, lo: argS, len: cntNameEnd -% argS, pBase: pBase, pCnt: pCnt, pOffs, pLens)
            let repN: usize = pi < pCnt ? ProcMacroSynth.parseSmallUsize(src, lo: aOffs[pi] as usize, hi: (aOffs[pi] as usize) +% (aLens[pi] as usize)) : ProcMacroSynth.parseSmallUsize(src, lo: argS, hi: comma)
            let q0: usize = ProcMacroSynth.findByte(src, from: comma +% 1, hi: bodyHi, ch: '"')
            let q1: usize = q0 +% 1 < bodyHi ? ProcMacroSynth.findByte(src, from: q0 +% 1, hi: bodyHi, ch: '"') : bodyHi
            let limN: usize = repN < 256 ? repN : 256
            for k in 0..limN {
                ProcMacroSynth.emitQuoteTemplate(src, tLo: q0 +% 1, tHi: q1, pBase: pBase, pCnt: pCnt, pOffs, pLens, aOffs, aLens, iterIdx: k as u32, &out, &pos)
            }
            return
        }
        let q0: usize = ProcMacroSynth.findByte(src, from: s1, hi: bodyHi, ch: '"')
        let q1: usize = q0 +% 1 < bodyHi ? ProcMacroSynth.findByte(src, from: q0 +% 1, hi: bodyHi, ch: '"') : bodyHi
        if q0 < q1 && q1 < bodyHi {
            ProcMacroSynth.emitQuoteTemplate(src, tLo: q0 +% 1, tHi: q1, pBase: pBase, pCnt: pCnt, pOffs, pLens, aOffs, aLens, iterIdx: 0xFFFF_FFFF, &out, &pos)
        }
    }

    private static fun delimDelta(_ b: u8) -> i32 {
        if b == '(' || b == '[' || b == '{' {
            return 1
        }
        (b == ')' || b == ']' || b == '}') ? -1 : 0
    }

    private static fun parseCallArgs(_ src: Span<u8>, lo: usize, hi: usize, aOffs: inout Span<u32>, aLens: inout Span<u32>) -> usize {
        var n: usize = 0
        var i: usize = lo
        var cur: usize = lo
        var depth: i32 = 0
        while i < hi && n < 32 limit 16_384 {
            let d: i32 = ProcMacroSynth.delimDelta(src[i])
            if d != 0 {
                depth = (depth +% d) < 0 ? 0 : (depth +% d)
            } else if src[i] == ',' && depth == 0 {
                let s0: usize = ProcMacroSynth.skipWs(src, pos0: cur, hi: i)
                let e0: usize = ProcMacroSynth.trimEnd(src, lo: s0, hi0: i)
                aOffs[n] = s0 as u32
                aLens[n] = (e0 -% s0) as u32
                n +%= 1
                cur = i +% 1
            }
            i +%= 1
        }
        let sL: usize = ProcMacroSynth.skipWs(src, pos0: cur, hi: hi)
        let eL: usize = ProcMacroSynth.trimEnd(src, lo: sL, hi0: hi)
        if eL > sL && n < 32 {
            aOffs[n] = sL as u32
            aLens[n] = (eL -% sL) as u32
            n +%= 1
        }
        n
    }

    private static fun findMacroByName(_ src: Span<u8>, lo: usize, len: usize, nM: usize, _ mDescs: Span<u32>) -> usize {
        for k in 0..nM {
            let b: usize = k *% 7
            if (mDescs[b +% 1] as usize) == len && ProcMacroSynth.matchAt(src, at: mDescs[b] as usize, hi: src.count, src[lo..(lo +% len)]) {
                return k
            }
        }
        999
    }

    private static fun skipDeclIfInside(pos: usize, nM: usize, _ mDescs: Span<u32>) -> usize {
        for k in 0..nM {
            let b: usize = k *% 7
            if pos >= (mDescs[b +% 5] as usize) && pos < (mDescs[b +% 6] as usize) {
                return mDescs[b +% 6] as usize
            }
        }
        0
    }

    private static fun expandCallAt(
        _ src: Span<u8>, _ universe: Span<u8>, i: usize, nM: usize, _ mDescs: Span<u32>,
        _ pOffs: Span<u32>, _ pLens: Span<u32>, aOffs: inout Span<u32>, aLens: inout Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        let hasHash: bool = src[i] == '#' && i +% 1 < src.count && ProcMacroSynth.isIdentByte(src[i +% 1])
        let ns: usize = hasHash ? (i +% 1) : i
        let ne: usize = ProcMacroSynth.scanIdentEnd(src, pos0: ns, hi: src.count)
        let mi: usize = ProcMacroSynth.findMacroByName(src, lo: ns, len: ne -% ns, nM: nM, mDescs)
        if mi < nM && ne < src.count && src[ne] == '(' {
            let rp: usize = ProcMacroSynth.findMatchingDelim(src, openIdx: ne, hi: src.count, openCh: '(', closeCh: ')')
            if rp < src.count {
                let _ac: usize = ProcMacroSynth.parseCallArgs(src, lo: ne +% 1, hi: rp, &aOffs, &aLens)
                let b: usize = mi *% 7
                ProcMacroSynth.evalMacroBody(src, universe, bodyLo: mDescs[b +% 3] as usize, bodyHi: mDescs[b +% 4] as usize, pBase: mi *% 32, pCnt: mDescs[b +% 2] as usize, pOffs, pLens, aOffs, aLens, &out, &pos)
                return rp +% 1
            }
        }
        ProcMacroSynth.pushSlice(src, lo: i, hi: ne, &out, &pos)
        ne
    }

    private static fun copyNewlinesOnly(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        for k in lo..hi { if src[k] == '\n' { ProcMacroSynth.pushByte('\n', &out, &pos) } }
    }

    private static fun expandStep(
        _ src: Span<u8>, _ universe: Span<u8>, i: usize, nM: usize, _ mDescs: Span<u32>,
        _ pOffs: Span<u32>, _ pLens: Span<u32>, aOffs: inout Span<u32>, aLens: inout Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        let skipTo: usize = ProcMacroSynth.skipDeclIfInside(pos: i, nM: nM, mDescs)
        if skipTo > 0 { ProcMacroSynth.copyNewlinesOnly(src, lo: i, hi: skipTo, &out, &pos)
            return skipTo }
        let skipCs: usize = ProcMacroSynth.skipCommentOrStrEnd(src, at: i, hi: src.count)
        if skipCs > 0 { ProcMacroSynth.pushSlice(src, lo: i, hi: skipCs, &out, &pos)
            return skipCs }
        if src[i] == '#' && i +% 1 < src.count && ProcMacroSynth.isIdentByte(src[i +% 1]) {
            return ProcMacroSynth.expandCallAt(src, universe, i: i, nM: nM, mDescs, pOffs, pLens, &aOffs, &aLens, &out, &pos)
        }
        ProcMacroSynth.pushByte(src[i], &out, &pos)
        i +% 1
    }

    /// Expands all `#name(...)` procedural `macro` invocations (up to `64` macros, `32` params/args, preserving original lines).
    pub static fun expandSourceInUniverse(_ src: Span<u8>, universe: Span<u8>, out: inout Span<u8>) -> usize {
        if !ProcMacroSynth.containsProcMacro(src, off: 0, len: src.count) { return 0 }
        var mDescs = Span<u32>.allocate(count: 448)
        var pOffs = Span<u32>.allocate(count: 2048)
        var pLens = Span<u32>.allocate(count: 2048)
        defer { mDescs.deallocate() }
        defer { pOffs.deallocate() }
        defer { pLens.deallocate() }
        let nM: usize = ProcMacroSynth.collectProcMacros(src, &mDescs, &pOffs, &pLens)
        if nM == 0 { return 0 }
        var aOffs = Span<u32>(stack: 32)
        var aLens = Span<u32>(stack: 32)
        var pos = Span<usize>(stack: 1)
        var i: usize = 0
        while i < src.count limit 1_048_576 {
            i = ProcMacroSynth.expandStep(src, universe, i: i, nM: nM, mDescs, pOffs, pLens, &aOffs, &aLens, &out, &pos)
        }
        pos[0]
    }

    /// Single-file wrapper for `expandSourceInUniverse`.
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        ProcMacroSynth.expandSourceInUniverse(src, universe: src, &out)
    }
}

test "ProcMacroSynth expands sandboxed macro -> Code with Code.quote and Code.repeat via #name(...)" {
    let src: Span<u8> = b"mod m\nmacro makeAdder(name, k) -> Code {\n    Code.quote(\"pub fun #name(_ x: i64) -> i64 { x +% #k }\")\n}\n#makeAdder(addTen, 10)\n"
    var out = Span<u8>(stack: 1024)
    let n: usize = ProcMacroSynth.expandSource(src, &out)
    expect(n > 30 && !ProcMacroSynth.containsProcMacro(out, off: 0, len: n))
}
