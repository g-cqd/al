/// SourcererCC-style Type-3 Near-Miss Structural Clone Detector (`compiler.analyze.clones_structural`, `QAL-P1-3`).
///
/// Operates on `al`'s 8-byte packed `Lexer` token stream `[kind:8 | flags:4 | len:20 | off:32]`:
/// - Extracts per-function normalized structural token-bag multisets (filtering punctuation, preserving
///   keywords, operators, and built-in primitive/container types; min-tokens threshold default `20`).
/// - Applies SourcererCC global-frequency ordering + exact integer **prefix-filtering**
///   (`prefixLen = len - ceil(theta * len) + 1`, default Jaccard `>= 800/1000`, zero floats) for
///   sub-quadratic candidate generation with zero false-negative pruning.
/// - Verifies exact multiset Jaccard similarity (`intersection / union >= thresholdPermille`) while
///   exempting `@target(...)` / `target(...)` sibling overloads of the same function name.
proven mod compiler.analyze.clones_structural

/// SourcererCC Type-3 near-miss structural clone detector (`proven`, `no_recursion`, C11-seed-safe).
pub struct CloneStructuralKernel {
    /// Default Jaccard similarity threshold in permille (`800` == `0.80`).
    pub static fun defaultThresholdPermille() -> u32 spec { effects no_alloc, no_recursion; ensures result == 800 } { 800 }
    /// Default minimum normalized structural token count per function (`20`).
    pub static fun defaultMinTokens() -> usize spec { effects no_alloc, no_recursion; ensures result == 20 } { 20 }
    /// Stride in `u32` words per detected clone pair in `outPairs`: `[fnA, fnB, simPermille, startTokA, startTokB]`.
    pub static fun pairStride() -> usize spec { effects no_alloc, no_recursion; ensures result == 5 } { 5 }
    /// Exact SourcererCC integer prefix length: `len - ceil(theta * len / 1000) + 1` (zero floats).
    pub static fun prefixLength(totalLen: usize, thresholdPermille: u32) -> usize
    spec { effects no_alloc, no_recursion; requires totalLen >= 1 && totalLen <= 1_000_000 && thresholdPermille >= 1 && thresholdPermille <= 1000; ensures result >= 1 && result <= totalLen } {
        let req: usize = (totalLen *% (thresholdPermille as usize) +% 999) / 1000
        req <= totalLen ? (totalLen -% req +% 1) : 1
    }
    /// Exact multiset Jaccard similarity in permille (`0..1000`): `(inter * 1000) / (lenA + lenB - inter)`.
    pub static fun jaccardPermille(inter: usize, lenA: usize, lenB: usize) -> u32
    spec { effects no_alloc, no_recursion; requires lenA <= 1_000_000 && lenB <= 1_000_000 && inter <= lenA && inter <= lenB; ensures result <= 1000 } {
        let uni: usize = lenA +% lenB -% inter
        if uni == 0 { return 0 }
        let p: usize = (inter *% 1000) / uni
        (p <= 1000 ? p : 1000) as u32
    }
    private static fun hashSlice(_ src: Span<u8>, off: usize, len n: usize, seed: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        var h: u32 = 0x811C_9DC5 ^ seed
        h *%= 0x0100_0193
        if off <= src.count && n <= src.count - off {
            let cap: usize = n <= 128 ? n : 128
            for i in 0..cap { h = (h ^ (src[off +% i] as u32)) *% 0x0100_0193 }
        }
        (h & 0x6FFF_FFFF) | 1
    }
    private static fun tokKind(_ t: u64) -> u8 spec { effects no_alloc, no_recursion } { ((t >> 56) & 0xFF) as u8 }
    private static fun tokLen(_ t: u64) -> usize spec { effects no_alloc, no_recursion } { ((t >> 32) & 0xFFFFF) as usize }
    private static fun tokOff(_ t: u64) -> usize spec { effects no_alloc, no_recursion } { (t & 0xFFFF_FFFF) as usize }
    private static fun isWord(_ src: Span<u8>, off: usize, len n: usize, _ pat: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if n != pat.count || off > src.count || n > src.count - off { return false }
        for i in 0..n { if src[off +% i] != pat[i] { return false } }
        true
    }
    private static fun isPreservedType(_ src: Span<u8>, off: usize, len n: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if n < 2 || n > 8 || off > src.count || n > src.count - off { return false }
        var w: u64 = 0
        for k in 0..n { w = w | ((src[off +% k] as u64) << ((k as u64) * 8)) }
        switch w {
            case 0x3875, 0x363175, 0x323375, 0x343675 { true }
            case 0x3869, 0x363169, 0x323369, 0x343669 { true }
            case 0x323366, 0x343666, 0x727453, 0x6E617053 { true }
            case 0x657A697375, 0x657A697369, 0x6C6F6F62, 0x666C6573 { true }
            case 0x7961727241, 0x676E69727453 { true }
            default { false }
        }
    }

    private static fun normalizeBodyToken(_ src: Span<u8>, _ tok: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        let kind: u8 = CloneStructuralKernel.tokKind(tok)
        if kind == 0 || (kind >= 33 && kind <= 41) { return 0 }
        if kind == 25 {
            let off: usize = CloneStructuralKernel.tokOff(tok)
            let n: usize = CloneStructuralKernel.tokLen(tok)
            return CloneStructuralKernel.isPreservedType(src, off: off, len: n)
                ? CloneStructuralKernel.hashSlice(src, off: off, len: n, seed: 25)
                : 0x7000_0001
        }
        if kind == 26 || kind == 27 { return 0x7000_0002 }
        if kind == 28 || kind == 29 { return 0x7000_0003 }
        (kind as u32) +% 1
    }

    private static fun hasPrecedingTargetAttr(_ src: Span<u8>, _ tokens: Span<u64>, funIdx: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        var i: usize = funIdx
        var steps: usize = 0
        while i > 0 && steps < 24 limit 24 {
            i -%= 1
            steps +%= 1
            let t: u64 = tokens[i]
            let k: u8 = CloneStructuralKernel.tokKind(t)
            if k == 33 || k == 34 || k == 40 { return false }
            let off: usize = CloneStructuralKernel.tokOff(t)
            let n: usize = CloneStructuralKernel.tokLen(t)
            if (k == 32 && CloneStructuralKernel.isWord(src, off: off, len: n, b"@target"))
                || (k == 25 && CloneStructuralKernel.isWord(src, off: off, len: n, b"target")) { return true }
        }
        false
    }

    private static fun skipBalanced(_ tokens: Span<u64>, tokenCount: usize, from start: usize, openK: u8, closeK: u8) -> usize
    spec { effects no_alloc, no_recursion; requires tokenCount <= tokens.count } {
        var depth: u32 = 0
        var i: usize = start
        while i < tokenCount limit 65_536 {
            let k: u8 = CloneStructuralKernel.tokKind(tokens[i])
            if k == openK { depth +%= 1 }
            else if k == closeK {
                if depth <= 1 { return i +% 1 }
                depth -%= 1
            }
            i +%= 1
        }
        tokenCount
    }

    private static fun isDeclBoundaryKind(_ k: u8) -> bool
    spec { effects no_alloc, no_recursion } { k == 4 || k == 6 || k == 7 || k == 34 }

    private static fun skipOptionalSpec(_ src: Span<u8>, _ tokens: Span<u64>, tokenCount: usize, at i: usize) -> usize
    spec { effects no_alloc, no_recursion; requires tokenCount <= tokens.count && i < tokenCount } {
        let t: u64 = tokens[i]
        let isSpec: bool = CloneStructuralKernel.tokKind(t) == 25
            && CloneStructuralKernel.isWord(src, off: CloneStructuralKernel.tokOff(t), len: CloneStructuralKernel.tokLen(t), b"spec")
        if !isSpec || i +% 1 >= tokenCount || CloneStructuralKernel.tokKind(tokens[i +% 1]) != 33 { return i }
        CloneStructuralKernel.skipBalanced(tokens, tokenCount: tokenCount, from: i +% 1, openK: 33, closeK: 34)
    }

    private static fun locateFunBody(_ src: Span<u8>, _ tokens: Span<u64>, tokenCount: usize, funIdx: usize, outSpan: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires tokenCount <= tokens.count && outSpan.count >= 2 } {
        var i: usize = funIdx +% 1
        while i < tokenCount && CloneStructuralKernel.tokKind(tokens[i]) != 35 limit 64 {
            let k: u8 = CloneStructuralKernel.tokKind(tokens[i])
            if k == 33 || k == 34 || k == 40 { return false }
            i +%= 1
        }
        if i >= tokenCount { return false }
        i = CloneStructuralKernel.skipBalanced(tokens, tokenCount: tokenCount, from: i, openK: 35, closeK: 36)
        while i < tokenCount limit 512 {
            let nextI: usize = CloneStructuralKernel.skipOptionalSpec(src, tokens, tokenCount: tokenCount, at: i)
            if nextI != i { i = nextI
                continue }
            let k: u8 = CloneStructuralKernel.tokKind(tokens[i])
            if k == 33 {
                let endIdx: usize = CloneStructuralKernel.skipBalanced(tokens, tokenCount: tokenCount, from: i, openK: 33, closeK: 34)
                outSpan[0] = i +% 1
                outSpan[1] = endIdx > 0 ? (endIdx -% 1) : i
                return outSpan[1] > outSpan[0]
            }
            if CloneStructuralKernel.isDeclBoundaryKind(k) { return false }
            i +%= 1
        }
        false
    }

    private static fun sortU32Asc(arr: inout Span<u32>, n: usize)
    spec { effects no_alloc, no_recursion; requires n <= arr.count && n <= 1024 } {
        var i: usize = 1
        while i < n limit 1024 {
            let key: u32 = arr[i]
            var j: usize = i
            while j > 0 && arr[j -% 1] > key limit 1024 {
                arr[j] = arr[j -% 1]
                j -%= 1
            }
            arr[j] = key
            i +%= 1
        }
    }

    private static fun sortBagByFreq(ids: inout Span<u32>, freqs: inout Span<u32>, off: usize, n: usize, _ gFreq: Span<u32>)
    spec { effects no_alloc, no_recursion; requires off <= ids.count && n <= ids.count - off && off <= freqs.count && n <= freqs.count - off && gFreq.count >= 1024 && n <= 512 } {
        var i: usize = 1
        while i < n limit 512 {
            let ki: u32 = ids[off +% i]
            let kf: u32 = freqs[off +% i]
            let kg: u32 = gFreq[(ki & 1023) as usize]
            var j: usize = i
            while j > 0 limit 512 {
                let pi: u32 = ids[off +% j -% 1]
                let pg: u32 = gFreq[(pi & 1023) as usize]
                if pg < kg || (pg == kg && pi <= ki) { break }
                ids[off +% j] = pi
                freqs[off +% j] = freqs[off +% j -% 1]
                j -%= 1
            }
            ids[off +% j] = ki
            freqs[off +% j] = kf
            i +%= 1
        }
    }

    private static fun compressRunsToBag(
        raw: inout Span<u32>, rLen: usize, poolUsed: usize,
        bagIds: inout Span<u32>, bagFreqs: inout Span<u32>, gFreq: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires rLen <= raw.count && rLen <= 1024 && gFreq.count >= 1024 } {
        CloneStructuralKernel.sortU32Asc(&raw, n: rLen)
        var uCnt: usize = 0
        var r: usize = 0
        while r < rLen limit 1024 {
            let cur: u32 = raw[r]
            var f: u32 = 1
            while r +% (f as usize) < rLen && raw[r +% (f as usize)] == cur limit 1024 { f +%= 1 }
            if uCnt < 512 && poolUsed +% uCnt < bagIds.count && poolUsed +% uCnt < bagFreqs.count {
                bagIds[poolUsed +% uCnt] = cur
                bagFreqs[poolUsed +% uCnt] = f
                gFreq[(cur & 1023) as usize] +%= f
                uCnt +%= 1
            }
            r +%= f as usize
        }
        uCnt
    }

    private static fun collectBodyRawTokens(_ src: Span<u8>, _ tokens: Span<u64>, lo: usize, hi: usize, raw: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires hi <= tokens.count && raw.count >= 1024 } {
        var rLen: usize = 0
        for k in lo..hi {
            if rLen >= 1024 { break }
            let nid: u32 = CloneStructuralKernel.normalizeBodyToken(src, tokens[k])
            if nid != 0 { raw[rLen] = nid
                rLen +%= 1 }
        }
        rLen
    }

    private static fun extractFunctionBags(
        _ src: Span<u8>, _ tokens: Span<u64>, tokenCount: usize, minTokens: usize,
        fnMeta: inout Span<u32>, bagIds: inout Span<u32>, bagFreqs: inout Span<u32>,
        bagMeta: inout Span<u32>, gFreq: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires tokenCount <= tokens.count && fnMeta.count >= 2048 && bagMeta.count >= 1536 && gFreq.count >= 1024
    } {
        var fnCnt: usize = 0
        var poolUsed: usize = 0
        var bodySpan = Span<usize>(stack: 2)
        var raw = Span<u32>(stack: 1024)
        var i: usize = 0
        while i < tokenCount && fnCnt < 512 limit 262_144 {
            if CloneStructuralKernel.tokKind(tokens[i]) != 4 || i +% 1 >= tokenCount { i +%= 1
                continue }
            let nameTok: u64 = tokens[i +% 1]
            if CloneStructuralKernel.tokKind(nameTok) != 25 || !CloneStructuralKernel.locateFunBody(src, tokens, tokenCount: tokenCount, funIdx: i, &bodySpan) {
                i +%= 1
                continue
            }
            let rLen: usize = CloneStructuralKernel.collectBodyRawTokens(src, tokens, lo: bodySpan[0], hi: bodySpan[1], &raw)
            if rLen >= minTokens && poolUsed +% rLen <= bagIds.count && poolUsed +% rLen <= bagFreqs.count {
                let uCnt: usize = CloneStructuralKernel.compressRunsToBag(&raw, rLen: rLen, poolUsed: poolUsed, &bagIds, &bagFreqs, &gFreq)
                let fm: usize = fnCnt *% 4
                fnMeta[fm] = CloneStructuralKernel.hashSlice(src, off: CloneStructuralKernel.tokOff(nameTok), len: CloneStructuralKernel.tokLen(nameTok), seed: 7)
                fnMeta[fm +% 1] = i as u32
                fnMeta[fm +% 2] = bodySpan[1] as u32
                fnMeta[fm +% 3] = CloneStructuralKernel.hasPrecedingTargetAttr(src, tokens, funIdx: i) ? 1 : 0
                let bm: usize = fnCnt *% 3
                bagMeta[bm] = poolUsed as u32
                bagMeta[bm +% 1] = uCnt as u32
                bagMeta[bm +% 2] = rLen as u32
                poolUsed +%= uCnt
                fnCnt +%= 1
            }
            i = bodySpan[1] +% 1
        }
        fnCnt
    }

    private static fun multisetIntersection(
        _ bagIds: Span<u32>, _ bagFreqs: Span<u32>,
        offA: usize, uA: usize, offB: usize, uB: usize, _ gFreq: Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires offA <= bagIds.count && uA <= bagIds.count - offA
        requires offB <= bagIds.count && uB <= bagIds.count - offB
        requires bagIds.count == bagFreqs.count && gFreq.count >= 1024
    } {
        var ia: usize = 0
        var ib: usize = 0
        var inter: usize = 0
        while ia < uA && ib < uB limit 1024 {
            let aId: u32 = bagIds[offA +% ia]
            let bId: u32 = bagIds[offB +% ib]
            if aId == bId {
                let fa: u32 = bagFreqs[offA +% ia]
                let fb: u32 = bagFreqs[offB +% ib]
                inter +%= (fa < fb ? fa : fb) as usize
                ia +%= 1
                ib +%= 1
            } else {
                let ga: u32 = gFreq[(aId & 1023) as usize]
                let gb: u32 = gFreq[(bId & 1023) as usize]
                if ga < gb || (ga == gb && aId < bId) { ia +%= 1 } else { ib +%= 1 }
            }
        }
        inter
    }

    private static fun indexPrefixes(
        fnCnt: usize, thresholdPermille: u32,
        _ bagIds: Span<u32>, _ bagFreqs: Span<u32>, _ bagMeta: Span<u32>,
        invBuf: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires fnCnt <= 512 && bagMeta.count >= fnCnt * 3 && invBuf.count >= 33_792
        requires thresholdPermille >= 1 && thresholdPermille <= 1000
    } {
        for b in 0..1024 { invBuf[b] = 0xFFFF_FFFF }
        var pUsed: usize = 0
        for f in 0..fnCnt {
            let off = bagMeta[f *% 3] as usize
            let uCnt = bagMeta[f *% 3 +% 1] as usize
            let tot = bagMeta[f *% 3 +% 2] as usize
            if tot == 0 || off +% uCnt > bagIds.count || off +% uCnt > bagFreqs.count { continue }
            let pLim: usize = CloneStructuralKernel.prefixLength(totalLen: tot, thresholdPermille: thresholdPermille)
            var acc: usize = 0
            for k in 0..uCnt {
                if pUsed >= 16_384 { break }
                let bkt = (bagIds[off +% k] & 1023) as usize
                invBuf[1024 +% pUsed *% 2] = f as u32
                invBuf[1024 +% pUsed *% 2 +% 1] = invBuf[bkt]
                invBuf[bkt] = pUsed as u32
                pUsed +%= 1
                acc +%= bagFreqs[off +% k] as usize
                if acc >= pLim { break }
            }
        }
        pUsed
    }

    private static fun isTargetSibling(_ fnMeta: Span<u32>, fa: usize, fb: usize) -> bool
    spec { effects no_alloc, no_recursion; requires fa * 4 + 4 <= fnMeta.count && fb * 4 + 4 <= fnMeta.count } {
        fnMeta[fa *% 4] == fnMeta[fb *% 4] && (fnMeta[fa *% 4 +% 3] != 0 || fnMeta[fb *% 4 +% 3] != 0)
    }

    private static fun lengthFilterPasses(lenA: usize, lenB: usize, thresholdPermille: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        let lo: usize = lenA < lenB ? lenA : lenB
        let hi: usize = lenA > lenB ? lenA : lenB
        hi > 0 && lo *% 1000 >= hi *% (thresholdPermille as usize)
    }

    private static fun verifyCandidatePair(
        fa: usize, fb: usize, thresholdPermille: u32,
        _ fnMeta: Span<u32>, _ bagIds: Span<u32>, _ bagFreqs: Span<u32>, _ bagMeta: Span<u32>, _ gFreq: Span<u32>,
        outPairs: inout Span<u32>, pairCnt: inout usize, maxPairs: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires fa < 512 && fb < 512 && fnMeta.count >= 2048 && bagMeta.count >= 1536 && bagIds.count == bagFreqs.count && gFreq.count >= 1024
    } {
        if CloneStructuralKernel.isTargetSibling(fnMeta, fa: fa, fb: fb) { return }
        let offA = bagMeta[fa *% 3] as usize
        let uA = bagMeta[fa *% 3 +% 1] as usize
        let lenA = bagMeta[fa *% 3 +% 2] as usize
        let offB = bagMeta[fb *% 3] as usize
        let uB = bagMeta[fb *% 3 +% 1] as usize
        let lenB = bagMeta[fb *% 3 +% 2] as usize
        if offA +% uA > bagIds.count || offB +% uB > bagIds.count || !CloneStructuralKernel.lengthFilterPasses(lenA: lenA, lenB: lenB, thresholdPermille: thresholdPermille) { return }
        let inter: usize = CloneStructuralKernel.multisetIntersection(bagIds, bagFreqs, offA: offA, uA: uA, offB: offB, uB: uB, gFreq)
        let sim: u32 = CloneStructuralKernel.jaccardPermille(inter: inter <= lenA && inter <= lenB ? inter : 0, lenA: lenA, lenB: lenB)
        let base: usize = pairCnt *% 5
        if sim >= thresholdPermille && pairCnt < maxPairs && base +% 5 <= outPairs.count {
            outPairs[base] = fa as u32
            outPairs[base +% 1] = fb as u32
            outPairs[base +% 2] = sim
            outPairs[base +% 3] = fnMeta[fa *% 4 +% 1]
            outPairs[base +% 4] = fnMeta[fb *% 4 +% 1]
            pairCnt +%= 1
        }
    }

    private static fun probeBucket(
        bkt: usize, _ cfg: Span<u32>, _ fnMeta: Span<u32>, _ bagIds: Span<u32>, _ bagFreqs: Span<u32>,
        _ bagMeta: Span<u32>, _ gFreq: Span<u32>, _ invBuf: Span<u32>,
        seen: inout Span<u32>, outPairs: inout Span<u32>, pairCnt: inout usize
    )
    spec {
        effects no_alloc, no_recursion
        requires bkt < 1024 && cfg.count >= 4 && fnMeta.count >= 2048 && bagMeta.count >= 1536
        requires bagIds.count == bagFreqs.count && gFreq.count >= 1024 && invBuf.count >= 33_792 && seen.count >= 512
    } {
        let f = cfg[0] as usize
        let fnCnt = cfg[1] as usize
        let stamp = (f +% 1) as u32
        var cur: u32 = invBuf[bkt]
        while cur != 0xFFFF_FFFF && (cur as usize) < 16_384 limit 512 {
            let pSlot: usize = 1024 +% (cur as usize) *% 2
            let c = invBuf[pSlot] as usize
            cur = invBuf[pSlot +% 1]
            if c <= f || c >= fnCnt || seen[c] == stamp { continue }
            seen[c] = stamp
            CloneStructuralKernel.verifyCandidatePair(fa: f, fb: c, thresholdPermille: cfg[2], fnMeta, bagIds, bagFreqs, bagMeta, gFreq, &outPairs, &pairCnt, maxPairs: cfg[3] as usize)
        }
    }
    private static fun probeCandidatesForFn(
        _ cfg: Span<u32>, _ fnMeta: Span<u32>, _ bagIds: Span<u32>, _ bagFreqs: Span<u32>,
        _ bagMeta: Span<u32>, _ gFreq: Span<u32>, _ invBuf: Span<u32>,
        seen: inout Span<u32>, outPairs: inout Span<u32>, pairCnt: inout usize
    )
    spec {
        effects no_alloc, no_recursion
        requires cfg.count >= 4 && fnMeta.count >= 2048 && bagMeta.count >= 1536
        requires bagIds.count == bagFreqs.count && gFreq.count >= 1024 && invBuf.count >= 33_792 && seen.count >= 512
    } {
        let f = cfg[0] as usize
        if f >= (cfg[1] as usize) || cfg[1] > 512 || cfg[2] < 1 || cfg[2] > 1000 { return }
        let offA = bagMeta[f *% 3] as usize
        let uA = bagMeta[f *% 3 +% 1] as usize
        let lenA = bagMeta[f *% 3 +% 2] as usize
        if lenA == 0 || offA +% uA > bagIds.count { return }
        let pLim: usize = CloneStructuralKernel.prefixLength(totalLen: lenA, thresholdPermille: cfg[2])
        var acc: usize = 0
        for k in 0..uA {
            if pairCnt >= (cfg[3] as usize) { break }
            CloneStructuralKernel.probeBucket(bkt: (bagIds[offA +% k] & 1023) as usize, cfg, fnMeta, bagIds, bagFreqs, bagMeta, gFreq, invBuf, &seen, &outPairs, &pairCnt)
            acc +%= bagFreqs[offA +% k] as usize
            if acc >= pLim { break }
        }
    }

    /// Detects Type-3 near-miss structural clones across all functions in `(src, tokens[0..tokenCount))`.
    /// Writes stride-5 records `[fnA, fnB, simPermille, startTokA, startTokB]` into `outPairs` and returns pair count.
    pub static fun findType3Clones(
        _ src: Span<u8>, _ tokens: Span<u64>, tokenCount: usize,
        minTokens: usize, thresholdPermille: u32,
        outPairs: inout Span<u32>, maxPairs: usize
    ) -> usize
    spec {
        effects no_recursion
        requires tokenCount <= tokens.count && thresholdPermille >= 500 && thresholdPermille <= 1000
    } {
        if tokenCount == 0 || maxPairs == 0 { return 0 }
        let effMin: usize = minTokens >= 4 ? minTokens : 4
        var fnMeta = Span<u32>(heap: 2048)
        var bagIds = Span<u32>(heap: 65_536)
        var bagFreqs = Span<u32>(heap: 65_536)
        var bagMeta = Span<u32>(heap: 1536)
        var gFreq = Span<u32>(heap: 1024)
        var invBuf = Span<u32>(heap: 33_792)
        var seen = Span<u32>(heap: 512)
        defer {
            fnMeta.deallocate()
            bagIds.deallocate()
            bagFreqs.deallocate()
            bagMeta.deallocate()
            gFreq.deallocate()
            invBuf.deallocate()
            seen.deallocate()
        }
        let fnCnt: usize = CloneStructuralKernel.extractFunctionBags(src, tokens, tokenCount: tokenCount, minTokens: effMin, &fnMeta, &bagIds, &bagFreqs, &bagMeta, &gFreq)
        if fnCnt < 2 { return 0 }
        for f in 0..fnCnt {
            let off = bagMeta[f *% 3] as usize
            let uCnt = bagMeta[f *% 3 +% 1] as usize
            if uCnt > 1 && uCnt <= 512 && off +% uCnt <= bagIds.count {
                CloneStructuralKernel.sortBagByFreq(&bagIds, &bagFreqs, off: off, n: uCnt, gFreq)
            }
        }
        let _pCnt: usize = CloneStructuralKernel.indexPrefixes(fnCnt: fnCnt, thresholdPermille: thresholdPermille, bagIds, bagFreqs, bagMeta, &invBuf)
        var cfg = Span<u32>(stack: 4)
        cfg[1] = fnCnt as u32
        cfg[2] = thresholdPermille
        cfg[3] = maxPairs as u32
        var pairCnt: usize = 0
        for f in 0..fnCnt {
            if pairCnt >= maxPairs { break }
            cfg[0] = f as u32
            CloneStructuralKernel.probeCandidatesForFn(cfg, fnMeta, bagIds, bagFreqs, bagMeta, gFreq, invBuf, &seen, &outPairs, &pairCnt)
        }
        pairCnt
    }
}

test "CloneStructuralKernel prefixLength, jaccardPermille & multiset invariants hold" {
    expect(CloneStructuralKernel.defaultThresholdPermille() == 800 && CloneStructuralKernel.defaultMinTokens() == 20 && CloneStructuralKernel.pairStride() == 5)
    expect(CloneStructuralKernel.prefixLength(totalLen: 25, thresholdPermille: 800) == 6)
    expect(CloneStructuralKernel.prefixLength(totalLen: 10, thresholdPermille: 800) == 3)
    expect(CloneStructuralKernel.jaccardPermille(inter: 20, lenA: 22, lenB: 23) == 800)
    expect(CloneStructuralKernel.jaccardPermille(inter: 25, lenA: 25, lenB: 25) == 1000)
    expect(CloneStructuralKernel.jaccardPermille(inter: 5, lenA: 25, lenB: 25) == 111)
}
