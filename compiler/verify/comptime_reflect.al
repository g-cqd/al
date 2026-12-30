/// Pure Compile-Time Reflection (`reflect.*`) & `#assert(...)` Gate Evaluator (`proven mod`).
///
/// Evaluates zero-runtime-cost compile-time assertions during compilation/verification:
/// - `#assert(reflect.policy(sym) >= .proven)` (`.draft=0 < .safe=1 < .proven=2 < .sealed=3`)
/// - `#assert(!reflect.effects(fn).contains(.unsafe))` / `.contains(.noAlloc)` / `.contains(.io)` / `.isTotal`
/// - `#assert(reflect.layout(T).bytes == 9)` / `.bits == 72` / `.fieldCount == 3` / `.isPacked`
/// - `#assert(reflect.typeName(T) == "T")`
/// - `#assert(a == b)` / `!=` / `<` / `<=` / `>` / `>=` on compile-time integers and `Target.*` facts
/// Strips passing `#assert(...)` lines (preserving line numbers) and fails closed on any failed gate.
proven mod compiler.verify.comptime_reflect

use compiler.emit.synth_core
use compiler.sema.layout
use compiler.sema.symbols_ty
use compiler.verify.reflect_types
use compiler.verify.target_facts

/// Stateless compile-time reflection & `#assert(...)` gate evaluator.
pub struct ComptimeReflect {
    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` contains `#assert(`.
    pub static fun containsComptimeAssert(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 10 || off > src.count || len > src.count -% off { return false }
        let end: usize = off +% len
        let lim: usize = end -% 8
        for i in off..lim {
            if src[i] == '#' && SynthCore.isAtLineStart(src, idx: i, off: off) && SynthCore.matchAt(src, at: i, hi: end, b"#assert(") { return true }
        }
        false
    }

    /// Returns module safety policy rank: `0=.draft`, `1=.safe`, `2=.proven`, `3=.sealed`.
    pub static fun modulePolicyRank(_ src: Span<u8>) -> u64 {
        var pos: usize = 0
        while pos < src.count limit 262_144 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            let p: usize = SynthCore.skipHorizWs(src, pos0: pos, hi: le)
            if SynthCore.matchAt(src, at: p, hi: le, b"sealed mod ") { return 3 }
            if SynthCore.matchAt(src, at: p, hi: le, b"proven mod ") { return 2 }
            if SynthCore.matchAt(src, at: p, hi: le, b"draft mod ") { return 0 }
            if SynthCore.matchAt(src, at: p, hi: le, b"safe mod ") || SynthCore.matchAt(src, at: p, hi: le, b"mod ") { return 1 }
            pos = le < src.count ? (le +% 1) : src.count
        }
        1
    }

    private static fun parseSmallU64(_ src: Span<u8>, lo0: usize, hi0: usize) -> u64 {
        let lo: usize = SynthCore.skipHorizWs(src, pos0: lo0, hi: hi0)
        let hi: usize = SynthCore.trimEnd(src, lo: lo, hi0: hi0)
        var acc: u64 = 0
        for i in lo..hi {
            if SynthCore.isDigit(src[i]) { acc = (acc *% 10) +% ((src[i] - '0') as u64) }
        }
        acc
    }

    private static fun smallSemaTyForText(_ src: Span<u8>, lo: usize, hi: usize) -> u32 {
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"bool") { return SemaTy.typeBool }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"u8") || SynthCore.eqWord(src, lo: lo, hi: hi, b"i8") { return SemaTy.typeU8 }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"u16") || SynthCore.eqWord(src, lo: lo, hi: hi, b"i16") { return SemaTy.typeU16 }
        (SynthCore.eqWord(src, lo: lo, hi: hi, b"u32") || SynthCore.eqWord(src, lo: lo, hi: hi, b"i32") || SynthCore.eqWord(src, lo: lo, hi: hi, b"f32")) ? SemaTy.typeU32 : 0
    }

    private static fun semaTyForText(_ src: Span<u8>, lo0: usize, hi0: usize) -> u32 {
        let lo: usize = SynthCore.skipHorizWs(src, pos0: lo0, hi: hi0)
        let hi: usize = SynthCore.trimEnd(src, lo: lo, hi0: hi0)
        if hi <= lo { return SemaTy.typeVoid }
        if src[lo] == '*' || SynthCore.eqWord(src, lo: lo, hi: hi, b"Str") { return SemaTy.typeString }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"Span<") { return SemaTy.typeSpanU8 }
        let sm: u32 = ComptimeReflect.smallSemaTyForText(src, lo: lo, hi: hi)
        if sm != 0 { return sm }
        let is16: bool = SynthCore.eqWord(src, lo: lo, hi: hi, b"u128") || SynthCore.eqWord(src, lo: lo, hi: hi, b"i128") || SynthCore.matchAt(src, at: lo, hi: hi, b"Simd")
        is16 ? SemaTy.typeU128 : SemaTy.typeU64
    }

    private static fun skipFieldPrefix(_ src: Span<u8>, p: usize, le: usize, bitsOut: inout Span<u32>) -> usize {
        var q: usize = p
        for _ in 0..3 {
            if SynthCore.matchAt(src, at: q, hi: le, b"@bits(") {
                let rp: usize = SynthCore.findByte(src, from: q +% 6, hi: le, ch: ')')
                bitsOut[0] = rp < le ? (ComptimeReflect.parseSmallU64(src, lo0: q +% 6, hi0: rp) as u32) : 0
                q = rp < le ? SynthCore.skipHorizWs(src, pos0: rp +% 1, hi: le) : le
            } else if SynthCore.matchAt(src, at: q, hi: le, b"@") {
                let sp: usize = SynthCore.findByte(src, from: q, hi: le, ch: ' ')
                q = sp < le ? SynthCore.skipHorizWs(src, pos0: sp +% 1, hi: le) : le
            } else if SynthCore.matchAt(src, at: q, hi: le, b"pub ") { q = SynthCore.skipHorizWs(src, pos0: q +% 4, hi: le) }
            else if SynthCore.matchAt(src, at: q, hi: le, b"private ") { q = SynthCore.skipHorizWs(src, pos0: q +% 8, hi: le) }
            else { break }
        }
        q
    }
    private static fun parseFieldLineInfo(_ src: Span<u8>, p: usize, le: usize) -> u32 {
        var bits = Span<u32>(stack: 1)
        let q: usize = ComptimeReflect.skipFieldPrefix(src, p: p, le: le, &bits)
        let isField: bool = (SynthCore.matchAt(src, at: q, hi: le, b"let ") || SynthCore.matchAt(src, at: q, hi: le, b"var ")) && SynthCore.findByte(src, from: q, hi: le, ch: '{') >= le
        if !isField { return 0 }
        let col: usize = SynthCore.findByte(src, from: q +% 4, hi: le, ch: ':')
        let eq: usize = SynthCore.findByte(src, from: q +% 4, hi: le, ch: '=')
        let tHi: usize = eq < le ? eq : le
        let ft: u32 = col < tHi ? ComptimeReflect.semaTyForText(src, lo0: col +% 1, hi0: tHi) : 0
        ft != 0 ? (ft | ((bits[0] & 0x7F) << 16)) : 0
    }

    private static fun writeMeasuredExt(cBytes: u64, cAlign: u64, packBits: u64, isPacked: bool, isReprC: bool, out: inout Span<u64>) {
        if out.count >= 6 {
            out[3] = cBytes
            out[4] = isReprC ? cAlign : (isPacked ? 1 : 8)
            out[5] = cAlign
        }
        if out.count >= 7 { out[6] = isPacked ? packBits : (out[0] *% 8) }
    }
    private static fun writeMeasuredLayout(_ fTys: Span<u32>, fc: usize, alBytes: u64, packBits: u64, isPacked: bool, isReprC: bool, out: inout Span<u64>) {
        var offs = Span<u32>(stack: 256)
        var fSz = Span<u32>(stack: 256)
        var fAl = Span<u32>(stack: 256)
        var sum = Span<u32>(stack: 4)
        let lim: usize = fc <= 256 ? fc : 256
        for i in 0..lim { fSz[i] = SemaLayout.primitiveSize(fTys[i])
            fAl[i] = SemaLayout.primitiveAlign(fTys[i]) }
        let okAbi: bool = fc <= 256 && SemaLayout.computeStructLayout(fSz, fAl, fieldCount: fc, cAbiZst: true, &offs, &sum)
        let cBytes: u64 = isPacked ? ((packBits +% 7) / 8) : (okAbi ? (sum[0] as u64) : alBytes)
        let cAlign: u64 = isPacked ? 1 : (okAbi ? (sum[1] as u64) : 8)
        out[0] = (isPacked || isReprC) ? cBytes : alBytes
        out[1] = fc as u64
        out[2] = isPacked ? 1 : 0
        ComptimeReflect.writeMeasuredExt(cBytes: cBytes, cAlign: cAlign, packBits: packBits, isPacked: isPacked, isReprC: isReprC, &out)
    }
    private static fun stepBraceDepth(_ src: Span<u8>, pos: usize, le: usize, depth0: u32) -> u32 {
        var d: u32 = depth0
        for k in pos..le { d = src[k] == '{' ? (d +% 1) : ((src[k] == '}' && d > 0) ? (d -% 1) : d) }
        d
    }
    private static fun measureStructBody(_ src: Span<u8>, openBrace: usize, isPacked: bool, isReprC: bool, out: inout Span<u64>) {
        var alBytes: u64 = 0
        var packBits: u64 = 0
        var fTys = Span<u32>(stack: 256)
        var fc: usize = 0
        var depth: u32 = 1
        var pos: usize = openBrace +% 1
        while pos < src.count && depth > 0 limit 32_768 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            if depth == 1 {
                let info: u32 = ComptimeReflect.parseFieldLineInfo(src, p: SynthCore.skipHorizWs(src, pos0: pos, hi: le), le: le)
                let ft: u32 = info & 0xFF
                if ft != 0 {
                    let psz = SemaLayout.primitiveSize(ft) as u64
                    let eb = ((info >> 16) & 0x7F) as u64
                    packBits +%= (eb > 0 ? eb : (psz *% 8))
                    alBytes +%= (psz >= 16 ? 16 : 8)
                    if fc < 256 { fTys[fc] = ft }
                    fc +%= 1
                }
            }
            depth = ComptimeReflect.stepBraceDepth(src, pos: pos, le: le, depth0: depth)
            pos = le < src.count ? (le +% 1) : src.count
        }
        ComptimeReflect.writeMeasuredLayout(fTys, fc: fc, alBytes: alBytes, packBits: packBits, isPacked: isPacked, isReprC: isReprC, &out)
    }
    private static fun hasAttrBeforeLine(_ hay: Span<u8>, linePos: usize, _ pat: Span<u8>) -> bool {
        if linePos < pat.count { return false }
        var p: usize = linePos -% 1
        while p > 0 && (hay[p] == '\n' || hay[p] == '\r' || hay[p] == ' ' || hay[p] == '\t') limit 128 { p -%= 1 }
        var ls: usize = p
        while ls > 0 && hay[ls -% 1] != '\n' limit 512 { ls -%= 1 }
        SynthCore.matchAt(hay, at: SynthCore.skipHorizWs(hay, pos0: ls, hi: p +% 1), hi: p +% 1, pat)
    }

    private static fun parseStructHeaderFlags(_ hay: Span<u8>, pos: usize, le: usize, flagsOut: inout Span<u32>) -> usize {
        var q: usize = SynthCore.skipHorizWs(hay, pos0: pos, hi: le)
        var fl: u32 = (ComptimeReflect.hasAttrBeforeLine(hay, linePos: pos, b"@repr(C)") ? 2 : 0) | (ComptimeReflect.hasAttrBeforeLine(hay, linePos: pos, b"@packed(") ? 1 : 0)
        for _ in 0..4 {
            if SynthCore.matchAt(hay, at: q, hi: le, b"@repr(C)") { fl |= 2
                q = SynthCore.skipHorizWs(hay, pos0: q +% 8, hi: le) }
            else if SynthCore.matchAt(hay, at: q, hi: le, b"@packed(") {
                fl |= 1
                let rp: usize = SynthCore.findByte(hay, from: q +% 8, hi: le, ch: ')')
                q = rp < le ? SynthCore.skipHorizWs(hay, pos0: rp +% 1, hi: le) : le
            } else if SynthCore.matchAt(hay, at: q, hi: le, b"pub ") { q = SynthCore.skipHorizWs(hay, pos0: q +% 4, hi: le) }
            else if SynthCore.matchAt(hay, at: q, hi: le, b"packed ") { fl |= 1
                q = SynthCore.skipHorizWs(hay, pos0: q +% 7, hi: le) }
            else if SynthCore.matchAt(hay, at: q, hi: le, b"linear ") { q = SynthCore.skipHorizWs(hay, pos0: q +% 7, hi: le) }
            else if SynthCore.matchAt(hay, at: q, hi: le, b"local ") { q = SynthCore.skipHorizWs(hay, pos0: q +% 6, hi: le) }
            else { break }
        }
        flagsOut[0] = fl
        q
    }

    /// Computes layout `[alBytes, fieldCount, isPacked, cBytes, align, cAlign, bits]` for `struct <needle[nameLo..nameHi]>` in `hay`.
    pub static fun lookupStructLayoutIn(_ hay: Span<u8>, _ needle: Span<u8>, nameLo: usize, nameHi: usize, out: inout Span<u64>) -> bool {
        var pos: usize = 0
        var fl = Span<u32>(stack: 1)
        while pos < hay.count limit 262_144 {
            let le: usize = SynthCore.findByte(hay, from: pos, hi: hay.count, ch: '\n')
            let q: usize = ComptimeReflect.parseStructHeaderFlags(hay, pos: pos, le: le, &fl)
            if SynthCore.matchAt(hay, at: q, hi: le, b"struct ") {
                let ns: usize = SynthCore.skipHorizWs(hay, pos0: q +% 7, hi: le)
                let ne: usize = SynthCore.scanIdentEnd(hay, pos0: ns, hi: le)
                if ReflectTypes.bytesEq(hay, aLo: ns, aHi: ne, needle, bLo: nameLo, bHi: nameHi) {
                    let ob: usize = SynthCore.findByte(hay, from: ne, hi: hay.count, ch: '{')
                    if ob < hay.count {
                        ComptimeReflect.measureStructBody(hay, openBrace: ob, isPacked: (fl[0] & 1) != 0, isReprC: (fl[0] & 2) != 0, &out)
                        return true
                    }
                }
            }
            pos = le < hay.count ? (le +% 1) : hay.count
        }
        false
    }

    /// Single-buffer wrapper for `lookupStructLayoutIn`.
    pub static fun lookupStructLayout(_ src: Span<u8>, nameLo: usize, nameHi: usize, out: inout Span<u64>) -> bool {
        ComptimeReflect.lookupStructLayoutIn(src, src, nameLo: nameLo, nameHi: nameHi, &out)
    }

    private static fun parseEffectsLine(_ src: Span<u8>, lo: usize, hi: usize) -> u64 {
        var mask: u64 = 0
        var i: usize = lo
        while i < hi limit 4096 {
            if SynthCore.matchAt(src, at: i, hi: hi, b"no_alloc") || SynthCore.matchAt(src, at: i, hi: hi, b"noAlloc") { mask |= 1 }
            else if SynthCore.matchAt(src, at: i, hi: hi, b"no_recursion") || SynthCore.matchAt(src, at: i, hi: hi, b"noRecursion") { mask |= 2 }
            else if SynthCore.matchAt(src, at: i, hi: hi, b"constant_time") || SynthCore.matchAt(src, at: i, hi: hi, b"constantTime") { mask |= 4 }
            else if SynthCore.matchAt(src, at: i, hi: hi, b"unsafe") { mask |= 8 }
            else if SynthCore.matchAt(src, at: i, hi: hi, b"io.") || SynthCore.matchAt(src, at: i, hi: hi, b"io<") { mask |= 16 }
            i +%= 1
        }
        mask
    }
    private static fun scanSpecEffectsAfter(_ src: Span<u8>, from ne: usize) -> u64 {
        let specPos: usize = SynthCore.findByte(src, from: ne, hi: src.count, ch: '{')
        var k: usize = ne
        while k +% 7 < src.count && k < specPos +% 1024 limit 2048 {
            if SynthCore.matchAt(src, at: k, hi: src.count, b"effects ") {
                let ele: usize = SynthCore.findByte(src, from: k +% 8, hi: src.count, ch: '\n')
                let ecb: usize = SynthCore.findByte(src, from: k +% 8, hi: ele, ch: '}')
                return ComptimeReflect.parseEffectsLine(src, lo: k +% 8, hi: ecb < ele ? ecb : ele)
            }
            if k == specPos && !SynthCore.matchAt(src, at: k >= 5 ? (k -% 5) : 0, hi: k, b"spec ") {
                return 0
            }
            k +%= 1
        }
        0
    }
    /// Scans `fun <name>`'s `spec { effects ... }` block in `src`, returning effect mask (`1=noAlloc, 2=noRec, 4=ct, 8=unsafe, 16=io`).
    pub static fun lookupFnEffects(_ src: Span<u8>, nameLo: usize, nameHi: usize, found: inout Span<u32>) -> u64 {
        var pos: usize = 0
        while pos < src.count limit 262_144 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            var j: usize = SynthCore.skipHorizWs(src, pos0: pos, hi: le)
            while j +% 4 < le limit 256 {
                if SynthCore.matchAt(src, at: j, hi: le, b"fun ") {
                    let ns: usize = SynthCore.skipHorizWs(src, pos0: j +% 4, hi: le)
                    let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: le)
                    if SynthCore.sliceEq(src, aLo: ns, aHi: ne, bLo: nameLo, bHi: nameHi) {
                        found[0] = 1
                        return ComptimeReflect.scanSpecEffectsAfter(src, from: ne)
                    }
                    break
                }
                j +%= 1
            }
            pos = le < src.count ? (le +% 1) : src.count
        }
        0
    }

    private static fun effectTagBit(_ src: Span<u8>, lo0: usize, hi0: usize) -> u64 {
        var lo: usize = SynthCore.skipHorizWs(src, pos0: lo0, hi: hi0)
        let hi: usize = SynthCore.trimEnd(src, lo: lo, hi0: hi0)
        if lo < hi && src[lo] == '.' { lo +%= 1 }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"noAlloc") || SynthCore.eqWord(src, lo: lo, hi: hi, b"no_alloc") { return 1 }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"noRecursion") || SynthCore.eqWord(src, lo: lo, hi: hi, b"no_recursion") { return 2 }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"constantTime") || SynthCore.eqWord(src, lo: lo, hi: hi, b"constant_time") { return 4 }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"unsafe") { return 8 }
        SynthCore.eqWord(src, lo: lo, hi: hi, b"io") ? 16 : 0
    }
    private static fun lookupLayoutFallback(_ src: Span<u8>, _ uni: Span<u8>, tLo: usize, tHi: usize, out: inout Span<u64>) -> bool {
        ComptimeReflect.lookupStructLayoutIn(src, src, nameLo: tLo, nameHi: tHi, &out) || ComptimeReflect.lookupStructLayoutIn(uni, src, nameLo: tLo, nameHi: tHi, &out)
    }
    private static fun evalLayoutProp(_ src: Span<u8>, _ uni: Span<u8>, lo: usize, hi: usize, okOut: inout Span<u32>) -> u64 {
        let rp: usize = SynthCore.findByte(src, from: lo +% 15, hi: hi, ch: ')')
        var lay = Span<u64>(stack: 7)
        if rp >= hi || !ComptimeReflect.lookupLayoutFallback(src, uni, tLo: SynthCore.skipHorizWs(src, pos0: lo +% 15, hi: rp), tHi: SynthCore.trimEnd(src, lo: lo +% 15, hi0: rp), &lay) { okOut[0] = 0
            return 0 }
        let propLo: usize = rp +% 1 < hi && src[rp +% 1] == '.' ? (rp +% 2) : hi
        if SynthCore.eqWord(src, lo: propLo, hi: hi, b"bytes") { return lay[0] }
        if SynthCore.eqWord(src, lo: propLo, hi: hi, b"bits") { return lay[6] }
        if SynthCore.eqWord(src, lo: propLo, hi: hi, b"cBytes") { return lay[3] }
        if SynthCore.eqWord(src, lo: propLo, hi: hi, b"cAlign") { return lay[5] }
        SynthCore.eqWord(src, lo: propLo, hi: hi, b"fieldCount") ? lay[1] : lay[2]
    }
    private static fun evalSizeOrAlign(_ src: Span<u8>, _ uni: Span<u8>, lo: usize, hi: usize, isAlign: bool, isCAbi: bool, okOut: inout Span<u32>) -> u64 {
        let pref: usize = (isAlign ? 16 : 15) +% (isCAbi ? 1 : 0)
        let rp: usize = SynthCore.findByte(src, from: lo +% pref, hi: hi, ch: ')')
        if rp >= hi { okOut[0] = 0
            return 0 }
        let tLo: usize = SynthCore.skipHorizWs(src, pos0: lo +% pref, hi: rp)
        let tHi: usize = SynthCore.trimEnd(src, lo: tLo, hi0: rp)
        let pVal: u64 = isAlign ? ReflectTypes.primitiveAlign(src, lo: tLo, hi: tHi) : ReflectTypes.primitiveSize(src, lo: tLo, hi: tHi)
        if pVal > 0 { return pVal }
        var lay = Span<u64>(stack: 6)
        if !ComptimeReflect.lookupLayoutFallback(src, uni, tLo: tLo, tHi: tHi, &lay) { okOut[0] = 0
            return 0 }
        isCAbi ? (isAlign ? lay[5] : lay[3]) : (isAlign ? lay[4] : lay[0])
    }

    private static fun evalReflectMetric(_ src: Span<u8>, _ uni: Span<u8>, lo: usize, hi: usize, okOut: inout Span<u32>, matched: inout Span<u32>) -> u64 {
        matched[0] = 1
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.sizeOf(") { return ComptimeReflect.evalSizeOrAlign(src, uni, lo: lo, hi: hi, isAlign: false, isCAbi: false, &okOut) }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.alignOf(") { return ComptimeReflect.evalSizeOrAlign(src, uni, lo: lo, hi: hi, isAlign: true, isCAbi: false, &okOut) }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.cSizeOf(") { return ComptimeReflect.evalSizeOrAlign(src, uni, lo: lo, hi: hi, isAlign: false, isCAbi: true, &okOut) }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.cAlignOf(") { return ComptimeReflect.evalSizeOrAlign(src, uni, lo: lo, hi: hi, isAlign: true, isCAbi: true, &okOut) }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.caseCount(") { return ReflectTypes.evalCountTerm(src, uni, lo: lo, hi: hi, isField: false) }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.fieldCount(") { return ReflectTypes.evalCountTerm(src, uni, lo: lo, hi: hi, isField: true) }
        matched[0] = 0
        0
    }

    private static fun targetExtFactCode(_ src: Span<u8>, lo: usize, hi: usize) -> u32 {
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"Target.hasCrc32") { return 11 }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"Target.hasDotprod") { return 12 }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"Target.hasI8mm") { return 13 }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"Target.hasBf16") { return 14 }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"Target.hasFhm") { return 15 }
        SynthCore.eqWord(src, lo: lo, hi: hi, b"Target.hasSme2") ? 16 : 0
    }
    private static fun targetBaseFactCode(_ src: Span<u8>, lo: usize, hi: usize) -> u32 {
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"Target.pointerBits") || SynthCore.eqWord(src, lo: lo, hi: hi, b"Target.pointerWidth") { return 4 }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"Target.hasNeon") { return 6 }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"Target.hasAvx2") { return 7 }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"Target.hasRvv") { return 8 }
        if SynthCore.eqWord(src, lo: lo, hi: hi, b"Target.hasSimd128") { return 9 }
        SynthCore.eqWord(src, lo: lo, hi: hi, b"Target.hasSha512") ? 10 : ComptimeReflect.targetExtFactCode(src, lo: lo, hi: hi)
    }
    private static fun evalTargetScalar(_ src: Span<u8>, lo: usize, hi: usize, targetCode: u32, hit: inout Span<u32>) -> u64 {
        let fk: u32 = ComptimeReflect.targetBaseFactCode(src, lo: lo, hi: hi)
        hit[0] = fk != 0 ? 1 : 0
        fk != 0 ? TargetFactsEval.activeScalar(fk, targetCode: targetCode) : 0
    }

    private static fun evalIntTerm(_ src: Span<u8>, _ uni: Span<u8>, lo0: usize, hi0: usize, targetCode: u32, okOut: inout Span<u32>) -> u64 {
        let lo: usize = SynthCore.skipHorizWs(src, pos0: lo0, hi: hi0)
        let hi: usize = SynthCore.trimEnd(src, lo: lo, hi0: hi0)
        let pw: u64 = ReflectTypes.evalPolicyWord(src, lo: lo, hi: hi)
        if pw <= 3 { return pw }
        var thit = Span<u32>(stack: 1)
        let tv: u64 = ComptimeReflect.evalTargetScalar(src, lo: lo, hi: hi, targetCode: targetCode, &thit)
        if thit[0] != 0 { return tv }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.policy(") { return ComptimeReflect.modulePolicyRank(src) }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.layout(") { return ComptimeReflect.evalLayoutProp(src, uni, lo: lo, hi: hi, &okOut) }
        var hit = Span<u32>(stack: 1)
        let mv: u64 = ComptimeReflect.evalReflectMetric(src, uni, lo: lo, hi: hi, &okOut, &hit)
        hit[0] != 0 ? mv : ComptimeReflect.parseSmallU64(src, lo0: lo, hi0: hi)
    }

    private static fun evalEffectsPred(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        let rp: usize = SynthCore.findByte(src, from: lo +% 16, hi: hi, ch: ')')
        var fnd = Span<u32>(stack: 1)
        let mask: u64 = rp < hi ? ComptimeReflect.lookupFnEffects(src, nameLo: SynthCore.skipHorizWs(src, pos0: lo +% 16, hi: rp), nameHi: SynthCore.trimEnd(src, lo: lo +% 16, hi0: rp), &fnd) : 0
        if fnd[0] == 0 { return false }
        if SynthCore.matchAt(src, at: rp +% 1, hi: hi, b".isTotal") { return (mask & 24) == 0 }
        if !SynthCore.matchAt(src, at: rp +% 1, hi: hi, b".contains(") { return false }
        let cRp: usize = SynthCore.findByte(src, from: rp +% 11, hi: hi, ch: ')')
        let bit: u64 = cRp < hi ? ComptimeReflect.effectTagBit(src, lo0: rp +% 11, hi0: cRp) : 0
        bit != 0 && (mask & bit) != 0
    }

    private static fun twoCharCmpCode(_ b: u8) -> u32 { b == '=' ? 1 : (b == '!' ? 2 : (b == '>' ? 3 : (b == '<' ? 4 : 0))) }

    private static fun findCmpOp(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<usize>) -> u32 {
        var depth: u32 = 0
        for i in lo..hi {
            let b: u8 = src[i]
            if b == '(' { depth +%= 1 }
            else if b == ')' && depth > 0 { depth -%= 1 }
            else if depth == 0 {
                let c2: u32 = (i +% 1 < hi && src[i +% 1] == '=') ? ComptimeReflect.twoCharCmpCode(b) : 0
                if c2 != 0 { out[0] = i
                    out[1] = 2
                    return c2 }
                if b == '>' || b == '<' {
                    out[0] = i
                    out[1] = 1
                    return b == '>' ? 5 : 6
                }
            }
        }
        0
    }

    private static fun evalCmpExpr(_ src: Span<u8>, _ uni: Span<u8>, lo: usize, hi: usize, targetCode: u32, errLine: inout Span<u32>) -> bool {
        var opInfo = Span<usize>(stack: 2)
        let opCode: u32 = ComptimeReflect.findCmpOp(src, lo: lo, hi: hi, &opInfo)
        if opCode == 0 {
            var thit = Span<u32>(stack: 1)
            let tv: u64 = ComptimeReflect.evalTargetScalar(src, lo: lo, hi: hi, targetCode: targetCode, &thit)
            return thit[0] != 0 ? (tv != 0) : SynthCore.eqWord(src, lo: lo, hi: hi, b"true")
        }
        var ok = Span<u32>(stack: 1)
        ok[0] = 1
        let lhs: u64 = ComptimeReflect.evalIntTerm(src, uni, lo0: lo, hi0: opInfo[0], targetCode: targetCode, &ok)
        let rhs: u64 = ComptimeReflect.evalIntTerm(src, uni, lo0: opInfo[0] +% opInfo[1], hi0: hi, targetCode: targetCode, &ok)
        if ok[0] == 0 { return false }
        let passed: bool = switch opCode {
            case 1 { lhs == rhs }
            case 2 { lhs != rhs }
            case 3 { lhs >= rhs }
            case 4 { lhs <= rhs }
            case 5 { lhs > rhs }
            default { lhs < rhs }
        }
        if !passed && errLine.count >= 4 {
            errLine[1] = 1
            errLine[2] = lhs as u32
            errLine[3] = rhs as u32
        }
        passed
    }

    private static fun evalTypeNamePred(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        let rp: usize = SynthCore.findByte(src, from: lo +% 17, hi: hi, ch: ')')
        let q0: usize = SynthCore.findByte(src, from: rp, hi: hi, ch: '"')
        let q1: usize = q0 +% 1 < hi ? SynthCore.findByte(src, from: q0 +% 1, hi: hi, ch: '"') : hi
        let isNe: bool = rp < q0 && SynthCore.findByte(src, from: rp, hi: q0, ch: '!') < q0
        let eq: bool = rp < q0 && q1 < hi && SynthCore.sliceEq(src, aLo: SynthCore.skipHorizWs(src, pos0: lo +% 17, hi: rp), aHi: SynthCore.trimEnd(src, lo: lo +% 17, hi0: rp), bLo: q0 +% 1, bHi: q1)
        isNe ? !eq : eq
    }

    private static fun evalBoolPredicate(_ src: Span<u8>, _ uni: Span<u8>, lo0: usize, hi0: usize, targetCode: u32, errLine: inout Span<u32>) -> bool {
        var lo: usize = SynthCore.skipHorizWs(src, pos0: lo0, hi: hi0)
        let hi: usize = SynthCore.trimEnd(src, lo: lo, hi0: hi0)
        var neg = false
        if lo < hi && src[lo] == '!' {
            neg = true
            lo = SynthCore.skipHorizWs(src, pos0: lo +% 1, hi: hi)
        }
        var objHit = Span<u32>(stack: 1)
        var res: bool = ReflectTypes.evalObjectPredIn(src, uni, lo: lo, hi: hi, &objHit)
        if objHit[0] != 0 { return neg ? !res : res }
        if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.effects(") {
            res = ComptimeReflect.evalEffectsPred(src, lo: lo, hi: hi)
        } else if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.layout(") && SynthCore.matchAt(src, at: hi >= 9 ? (hi -% 9) : lo, hi: hi, b".isPacked") {
            var ok = Span<u32>(stack: 1)
            ok[0] = 1
            res = ComptimeReflect.evalIntTerm(src, uni, lo0: lo, hi0: hi, targetCode: targetCode, &ok) != 0 && ok[0] != 0
        } else if SynthCore.matchAt(src, at: lo, hi: hi, b"reflect.typeName(") {
            res = ComptimeReflect.evalTypeNamePred(src, lo: lo, hi: hi)
        } else {
            res = ComptimeReflect.evalCmpExpr(src, uni, lo: lo, hi: hi, targetCode: targetCode, &errLine)
        }
        neg ? !res : res
    }

    /// Evaluates every `#assert(...)` gate in `src` for `targetCode` (with cross-module lookup in `universe`), stripping passing gates into `out`.
    pub static fun evaluateAndStripForTarget(_ src: Span<u8>, universe: Span<u8>, targetCode: u32, out: inout Span<u8>, errLine: inout Span<u32>) -> usize {
        errLine[0] = 0
        if errLine.count >= 2 { errLine[1] = 0 }
        if !ComptimeReflect.containsComptimeAssert(src, off: 0, len: src.count) { return 0 }
        var pos = Span<usize>(stack: 1)
        var lineStart: usize = 0
        var lineNo: u32 = 1
        while lineStart < src.count limit 262_144 {
            let le: usize = SynthCore.findByte(src, from: lineStart, hi: src.count, ch: '\n')
            let p: usize = SynthCore.skipHorizWs(src, pos0: lineStart, hi: le)
            if SynthCore.matchAt(src, at: p, hi: le, b"#assert(") {
                let rp: usize = SynthCore.findMatchingDelim(src, openIdx: p +% 7, hi: le, openCh: '(', closeCh: ')')
                if rp >= le || !ComptimeReflect.evalBoolPredicate(src, universe, lo0: p +% 8, hi0: rp, targetCode: targetCode, &errLine) {
                    errLine[0] = lineNo
                    return 0
                }
                SynthCore.pushByte('\n', &out, &pos)
            } else {
                SynthCore.pushSlice(src, lo: lineStart, hi: le, &out, &pos)
                if le < src.count { SynthCore.pushByte('\n', &out, &pos) }
            }
            lineStart = le < src.count ? (le +% 1) : src.count
            lineNo +%= 1
        }
        pos[0]
    }

    pub static fun evaluateAndStripInUniverse(_ src: Span<u8>, universe: Span<u8>, out: inout Span<u8>, errLine: inout Span<u32>) -> usize { ComptimeReflect.evaluateAndStripForTarget(src, universe: universe, targetCode: 0, &out, &errLine) }
    pub static fun evaluateAndStrip(_ src: Span<u8>, out: inout Span<u8>, errLine: inout Span<u32>) -> usize { ComptimeReflect.evaluateAndStripForTarget(src, universe: src, targetCode: 0, &out, &errLine) }
}

test "ComptimeReflect evaluates #assert(reflect.* & Target.*) per targetCode and fails closed" {
    let good: Span<u8> = b"proven mod demo\n@packed(be) pub struct Hdr {\n    pub let a: u8\n    pub let b: u64\n}\npub struct Mixed {\n    pub let x: u32\n    pub let y: u16\n    pub let z: u8\n    pub let s: Str\n}\npub fun pureFn(_ x: u64) -> u64 spec { effects no_alloc, no_recursion } { x }\n#assert(reflect.policy(pureFn) >= .proven)\n#assert(!reflect.effects(pureFn).contains(.unsafe))\n#assert(reflect.effects(pureFn).contains(.noAlloc))\n#assert(reflect.effects(pureFn).isTotal)\n#assert(reflect.layout(Hdr).bytes == 9)\n#assert(reflect.layout(Hdr).bits == 72)\n#assert(reflect.layout(Hdr).fieldCount == 2)\n#assert(reflect.layout(Hdr).isPacked)\n#assert(reflect.cSizeOf(Mixed) == 16)\n#assert(reflect.cAlignOf(Mixed) == 8)\n#assert(reflect.typeName(Hdr) == \"Hdr\")\n"
    var out = Span<u8>(stack: 4096)
    var err = Span<u32>(stack: 1)
    let n: usize = ComptimeReflect.evaluateAndStrip(good, &out, &err)
    expect(err[0] == 0 && n > 50 && !ComptimeReflect.containsComptimeAssert(out, off: 0, len: n))
    let _n2: usize = ComptimeReflect.evaluateAndStrip(b"mod safe_only\n#assert(reflect.policy() == .sealed)\n", &out, &err)
    expect(err[0] == 2)
    let rv: Span<u8> = b"mod rv\n#assert(Target.pointerWidth == 64)\n#assert(Target.hasRvv)\n#assert(!Target.hasSha512)\n"
    expect(ComptimeReflect.evaluateAndStripForTarget(rv, universe: rv, targetCode: 2 | (6 << 12), &out, &err) > 0 && err[0] == 0)
    let i32Src: Span<u8> = b"mod x86m\n#assert(Target.pointerBits == 32)\n#assert(!Target.hasNeon)\n"
    expect(ComptimeReflect.evaluateAndStripForTarget(i32Src, universe: i32Src, targetCode: 2 | (4 << 12), &out, &err) > 0 && err[0] == 0)
}
