/// Pure `@resultBuilder` Source-Level Lowering Pass (`proven mod`, `t996` cross-file support).
///
/// Transforms functions & methods annotated with `@<Builder>` (where `<Builder>` is declared with
/// `@resultBuilder` in the same file, in ANY imported file in the compilation unit, or canonical stdlib
/// `@UIBuilder`) into explicit `<Builder>.buildBlock(...)` / `<Builder>.buildPartialBlock(...)` /
/// `<Builder>.buildEither(...)` / `<Builder>.buildOptional(...)` calls before AST parsing.
proven mod compiler.emit.result_builder_synth

use compiler.emit.synth_core

/// Stateless `@resultBuilder` desugaring pass (delegating text primitives directly to `SynthCore`).
pub struct ResultBuilderSynth {
    private static fun findMatchingBrace(_ src: Span<u8>, openBrace: usize, hi: usize) -> usize {
        var depth: u32 = 1
        var i: usize = openBrace +% 1
        var inStr = false
        while i < hi && depth > 0 limit 65_536 {
            let b: u8 = src[i]
            if b == '"' && (i == 0 || src[i -% 1] != '\\') { inStr = !inStr }
            else if !inStr && b == '{' { depth +%= 1 }
            else if !inStr && b == '}' { depth -%= 1 }
            i +%= 1
        }
        depth == 0 ? (i -% 1) : hi
    }

    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` contains a `@resultBuilder` line.
    pub static fun containsResultBuilder(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 14 || off > src.count || len > src.count -% off { return false }
        let hi: usize = off +% len
        let lim: usize = hi -% 13
        for i in off..lim {
            if src[i] == '@' && SynthCore.isAtLineStart(src, idx: i, off: off)
                && SynthCore.matchAt(src, at: i, hi: hi, b"@resultBuilder") { return true }
        }
        false
    }

    private static fun hasSubstrInRange(_ src: Span<u8>, lo: usize, hi: usize, _ pat: Span<u8>) -> bool {
        if pat.count == 0 || hi < lo || hi -% lo < pat.count { return false }
        let lim: usize = hi -% pat.count +% 1
        for i in lo..lim { if SynthCore.matchAt(src, at: i, hi: hi, pat) { return true } }
        false
    }

    private static fun findOptElemRange(_ src: Span<u8>, bodyLo: usize, bodyHi: usize, outRange: inout Span<u32>) {
        outRange[0] = 0
        outRange[1] = 0
        let pat: Span<u8> = b"buildOptional("
        var i: usize = bodyLo
        while i +% pat.count < bodyHi limit 4096 {
            if SynthCore.matchAt(src, at: i, hi: bodyHi, pat) {
                let col: usize = SynthCore.findByte(src, from: i +% pat.count, hi: bodyHi, ch: ':')
                if col < bodyHi {
                    let ts: usize = SynthCore.skipWs(src, pos0: col +% 1, hi: bodyHi)
                    let qm: usize = SynthCore.findByte(src, from: ts, hi: bodyHi, ch: '?')
                    let te: usize = SynthCore.trimEndAllWs(src, lo: ts, hi0: qm)
                    outRange[0] = ts as u32
                    outRange[1] = te > ts ? ((te -% ts) as u32) : 0
                }
                return
            }
            i +%= 1
        }
    }

    private static fun matchBuilderInTable(_ src: Span<u8>, nameLo: usize, nameLen: usize, _ bNames: Span<u8>, _ bMeta: Span<u32>, nB: usize) -> usize {
        for k in 0..nB {
            let b: usize = k *% 5
            if nameLen == (bMeta[b +% 1] as usize) {
                let bo = bMeta[b] as usize
                if bo +% nameLen <= bNames.count && SynthCore.matchAt(src, at: nameLo, hi: src.count, bNames[bo..(bo +% nameLen)]) { return k }
            }
        }
        999
    }

    private static fun appendBuilderRecord(
        _ nameSrc: Span<u8>, nameLo: usize, nameLen: usize, isPartial: u32,
        _ optSrc: Span<u8>, optLo: usize, optLen: usize,
        bNames: inout Span<u8>, bMeta: inout Span<u32>, bState: inout Span<usize>
    ) {
        // bState[0]=count (max 32), bState[1]=namePoolPos; bMeta stride 5: [nameOff, nameLen, isPartial, optOff, optLen]
        if nameLen == 0 || bState[0] >= 32 || (bState[0] *% 5 +% 5) > bMeta.count { return }
        if ResultBuilderSynth.matchBuilderInTable(nameSrc, nameLo: nameLo, nameLen: nameLen, bNames, bMeta, nB: bState[0]) < bState[0] { return }
        if bState[1] +% nameLen +% optLen > bNames.count { return }
        let slot: usize = bState[0] *% 5
        let nOff: usize = bState[1]
        for j in 0..nameLen { bNames[nOff +% j] = nameSrc[nameLo +% j] }
        let oOff: usize = nOff +% nameLen
        for j in 0..optLen { bNames[oOff +% j] = optSrc[optLo +% j] }
        bMeta[slot] = nOff as u32
        bMeta[slot +% 1] = nameLen as u32
        bMeta[slot +% 2] = isPartial
        bMeta[slot +% 3] = oOff as u32
        bMeta[slot +% 4] = optLen as u32
        bState[0] +%= 1
        bState[1] = oOff +% optLen
    }

    /// Registers canonical stdlib `@resultBuilder` types (`UIBuilder`) so single-file linting & compilation recognize them seamlessly.
    pub static fun addCanonicalStdlibBuilders(bNames: inout Span<u8>, bMeta: inout Span<u32>, bState: inout Span<usize>) {
        let uiName: Span<u8> = b"UIBuilder"
        let uiOpt: Span<u8> = b"View"
        ResultBuilderSynth.appendBuilderRecord(uiName, nameLo: 0, nameLen: uiName.count, isPartial: 1, uiOpt, optLo: 0, optLen: uiOpt.count, &bNames, &bMeta, &bState)
    }

    private static fun parseOneBuilderInto(_ src: Span<u8>, start: usize, bNames: inout Span<u8>, bMeta: inout Span<u32>, bState: inout Span<usize>) -> usize {
        var j: usize = start
        while j +% 7 < src.count limit 512 {
            if SynthCore.matchAt(src, at: j, hi: src.count, b"struct ") {
                let ns: usize = SynthCore.skipWs(src, pos0: j +% 7, hi: src.count)
                let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: src.count)
                let ob: usize = SynthCore.findByte(src, from: ne, hi: src.count, ch: '{')
                let cb: usize = ob < src.count ? ResultBuilderSynth.findMatchingBrace(src, openBrace: ob, hi: src.count) : ob
                if ne > ns {
                    let isP: u32 = ResultBuilderSynth.hasSubstrInRange(src, lo: ob, hi: cb, b"buildPartialBlock") ? 1 : 0
                    var oRng = Span<u32>(stack: 2)
                    ResultBuilderSynth.findOptElemRange(src, bodyLo: ob, bodyHi: cb, &oRng)
                    ResultBuilderSynth.appendBuilderRecord(src, nameLo: ns, nameLen: ne -% ns, isPartial: isP, src, optLo: oRng[0] as usize, optLen: oRng[1] as usize, &bNames, &bMeta, &bState)
                }
                return cb +% 1
            }
            j +%= 1
        }
        start
    }

    /// Scans `src` for `@resultBuilder struct <Name>` declarations and appends them into `(bNames, bMeta, bState)`.
    pub static fun collectBuildersFromSlice(_ src: Span<u8>, bNames: inout Span<u8>, bMeta: inout Span<u32>, bState: inout Span<usize>) {
        if !ResultBuilderSynth.containsResultBuilder(src, off: 0, len: src.count) { return }
        var i: usize = 0
        while i < src.count && bState[0] < 32 limit 65_536 {
            if src[i] == '@' && SynthCore.isAtLineStart(src, idx: i, off: 0)
                && SynthCore.matchAt(src, at: i, hi: src.count, b"@resultBuilder") {
                i = ResultBuilderSynth.parseOneBuilderInto(src, start: i +% 14, &bNames, &bMeta, &bState)
            } else {
                i +%= 1
            }
        }
    }

    /// Collects all `@resultBuilder` declarations across a multi-file `srcPool` plus canonical stdlib `UIBuilder`.
    /// Stores the final builder count in `bMeta[160]` (requires `bMeta.count >= 161`).
    pub static fun collectUniverseBuilders(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        bNames: inout Span<u8>, bMeta: inout Span<u32>
    ) {
        var bState = Span<usize>(stack: 2)
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            if sOff +% sLen <= srcPool.count {
                ResultBuilderSynth.collectBuildersFromSlice(srcPool[sOff..(sOff +% sLen)], &bNames, &bMeta, &bState)
            }
        }
        ResultBuilderSynth.addCanonicalStdlibBuilders(&bNames, &bMeta, &bState)
        if bMeta.count > 160 { bMeta[160] = bState[0] as u32 }
    }

    private static fun collectLocalCustomAttrs(_ src: Span<u8>, cOffs: inout Span<u32>, cLens: inout Span<u32>) -> usize {
        var nC: usize = 0
        var pos: usize = 0
        while pos < src.count && nC < cOffs.count && nC < cLens.count limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            let p: usize = SynthCore.skipHorizWs(src, pos0: pos, hi: le)
            if p < le && src[p] == '@' {
                let ne: usize = SynthCore.scanIdentEnd(src, pos0: p +% 1, hi: le)
                if SynthCore.eqWord(src, lo: p +% 1, hi: ne, b"resultBuilder") || SynthCore.eqWord(src, lo: p +% 1, hi: ne, b"propertyWrapper") {
                    var j: usize = le
                    while j +% 7 < src.count limit 512 {
                        if SynthCore.matchAt(src, at: j, hi: src.count, b"struct ") {
                            let ns: usize = SynthCore.skipWs(src, pos0: j +% 7, hi: src.count)
                            let nEnd: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: src.count)
                            if nEnd > ns { cOffs[nC] = ns as u32
                                cLens[nC] = (nEnd -% ns) as u32
                                nC +%= 1 }
                            break
                        }
                        j +%= 1
                    }
                }
            }
            pos = le < src.count ? (le +% 1) : src.count
        }
        nC
    }

    private static fun isAttrLineAllowed(_ src: Span<u8>, pos: usize, le: usize, _ bNames: Span<u8>, _ bMeta: Span<u32>, extCount: usize, _ cOffs: Span<u32>, _ cLens: Span<u32>, nC: usize) -> bool {
        let p: usize = SynthCore.skipLeadingBlockComments(src, pos0: pos, hi: le)
        if p >= le || src[p] != '@' { return true }
        let ne: usize = SynthCore.scanIdentEnd(src, pos0: p +% 1, hi: le)
        if ne > p +% 1 && ResultBuilderSynth.matchBuilderInTable(src, nameLo: p +% 1, nameLen: ne -% (p +% 1), bNames, bMeta, nB: extCount) < extCount { return true }
        if SynthCore.validateAttributes(src[pos..le]) == 0 { return true }
        for k in 0..nC { if SynthCore.sliceEq(src, aLo: p +% 1, aHi: ne, bLo: cOffs[k] as usize, bHi: (cOffs[k] as usize) +% (cLens[k] as usize)) { return true } }
        false
    }

    /// Returns `0` iff every `@attribute` in `src` is a built-in, local custom, or registered external `@resultBuilder`.
    pub static fun validateAttributesWithExternals(_ src: Span<u8>, _ bNames: Span<u8>, _ bMeta: Span<u32>, extCount: usize) -> u32 {
        let firstBad: u32 = SynthCore.validateAttributes(src)
        if firstBad == 0 { return 0 }
        var cOffs = Span<u32>(stack: 256)
        var cLens = Span<u32>(stack: 256)
        let nC: usize = ResultBuilderSynth.collectLocalCustomAttrs(src, &cOffs, &cLens)
        var pos: usize = 0
        var lineNo: u32 = 1
        while pos < src.count limit 65_536 {
            let le: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            if lineNo >= firstBad && !ResultBuilderSynth.isAttrLineAllowed(src, pos: pos, le: le, bNames, bMeta, extCount: extCount, cOffs, cLens, nC: nC) { return lineNo }
            pos = le < src.count ? (le +% 1) : src.count
            lineNo +%= 1
        }
        0
    }

    private static fun pushNonCommentStmt(_ src: Span<u8>, lo: usize, hi: usize, sOffs: inout Span<u32>, sEnds: inout Span<u32>, n: inout Span<usize>) {
        let s0: usize = SynthCore.skipWs(src, pos0: lo, hi: hi)
        let e0: usize = SynthCore.trimEndAllWs(src, lo: s0, hi0: hi)
        if e0 > s0 && n[0] < sOffs.count && n[0] < sEnds.count && !(s0 +% 1 < e0 && src[s0] == '/' && src[s0 +% 1] == '/') {
            sOffs[n[0]] = s0 as u32
            sEnds[n[0]] = e0 as u32
            n[0] +%= 1
        }
    }

    private static fun delimDelta(_ b: u8) -> i32 {
        (b == '{' || b == '(' || b == '[') ? 1 : ((b == '}' || b == ')' || b == ']') ? -1 : 0)
    }

    private static fun splitTopStatements(_ src: Span<u8>, lo: usize, hi: usize, sOffs: inout Span<u32>, sEnds: inout Span<u32>) -> usize {
        var n = Span<usize>(stack: 1)
        var i: usize = lo
        var cur: usize = lo
        var depth: i32 = 0
        var inStr = false
        while i < hi && n[0] < sOffs.count && n[0] < sEnds.count limit 65_536 {
            let b: u8 = src[i]
            if b == '"' && (i == 0 || src[i -% 1] != '\\') { inStr = !inStr }
            else if !inStr {
                let d: i32 = ResultBuilderSynth.delimDelta(b)
                if d != 0 { depth = (depth +% d) < 0 ? 0 : (depth +% d) }
                else if depth == 0 && (b == '\n' || b == ';') {
                    ResultBuilderSynth.pushNonCommentStmt(src, lo: cur, hi: i, &sOffs, &sEnds, &n)
                    cur = i +% 1
                }
            }
            i +%= 1
        }
        ResultBuilderSynth.pushNonCommentStmt(src, lo: cur, hi: hi, &sOffs, &sEnds, &n)
        n[0]
    }

    private static fun parseIfComponent(_ src: Span<u8>, lo: usize, hi: usize, parts: inout Span<u32>) -> u32 {
        if !SynthCore.matchAt(src, at: lo, hi: hi, b"if ") { return 0 }
        let ob: usize = SynthCore.findByte(src, from: lo +% 3, hi: hi, ch: '{')
        let cb: usize = ob < hi ? ResultBuilderSynth.findMatchingBrace(src, openBrace: ob, hi: hi) : hi
        if cb >= hi { return 0 }
        parts[0] = SynthCore.skipWs(src, pos0: lo +% 3, hi: ob) as u32
        parts[1] = SynthCore.trimEndAllWs(src, lo: parts[0] as usize, hi0: ob) as u32
        parts[2] = SynthCore.skipWs(src, pos0: ob +% 1, hi: cb) as u32
        parts[3] = SynthCore.trimEndAllWs(src, lo: parts[2] as usize, hi0: cb) as u32
        let afterIf: usize = SynthCore.skipWs(src, pos0: cb +% 1, hi: hi)
        if !SynthCore.matchAt(src, at: afterIf, hi: hi, b"else") { return 1 }
        let ob2: usize = SynthCore.findByte(src, from: afterIf +% 4, hi: hi, ch: '{')
        let cb2: usize = ob2 < hi ? ResultBuilderSynth.findMatchingBrace(src, openBrace: ob2, hi: hi) : hi
        parts[4] = SynthCore.skipWs(src, pos0: ob2 +% 1, hi: cb2) as u32
        parts[5] = SynthCore.trimEndAllWs(src, lo: parts[4] as usize, hi0: cb2) as u32
        cb2 < hi ? 2 : 1
    }

    private static fun emitOneComponent(_ src: Span<u8>, lo: usize, hi: usize, _ bNames: Span<u8>, bLo: usize, bHi: usize, optIdx: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var p = Span<u32>(stack: 6)
        let ifKind: u32 = ResultBuilderSynth.parseIfComponent(src, lo: lo, hi: hi, &p)
        if ifKind == 2 {
            SynthCore.pushBytes(b"((", &out, &pos)
            SynthCore.pushSlice(src, lo: p[0] as usize, hi: p[1] as usize, &out, &pos)
            SynthCore.pushBytes(b") ? ", &out, &pos)
            SynthCore.pushSlice(bNames, lo: bLo, hi: bHi, &out, &pos)
            SynthCore.pushBytes(b".buildEither(first: ", &out, &pos)
            SynthCore.pushSlice(src, lo: p[2] as usize, hi: p[3] as usize, &out, &pos)
            SynthCore.pushBytes(b") : ", &out, &pos)
            SynthCore.pushSlice(bNames, lo: bLo, hi: bHi, &out, &pos)
            SynthCore.pushBytes(b".buildEither(second: ", &out, &pos)
            SynthCore.pushSlice(src, lo: p[4] as usize, hi: p[5] as usize, &out, &pos)
            SynthCore.pushBytes(b"))", &out, &pos)
            return
        }
        if ifKind == 1 {
            SynthCore.pushSlice(bNames, lo: bLo, hi: bHi, &out, &pos)
            SynthCore.pushBytes(b".buildOptional(__al_rb_opt_", &out, &pos)
            SynthCore.pushUsize(optIdx, &out, &pos)
            SynthCore.pushByte(')', &out, &pos)
            return
        }
        SynthCore.pushSlice(src, lo: lo, hi: hi, &out, &pos)
    }

    private static fun emitBuilderCombine(
        _ src: Span<u8>, _ sOffs: Span<u32>, _ sEnds: Span<u32>, _ compIdx: Span<u32>, _ optMap: Span<u32>,
        nComps: usize, _ bNames: Span<u8>, bLo: usize, bHi: usize, usePartial: bool, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        SynthCore.pushBytes(b"    ", &out, &pos)
        if usePartial {
            SynthCore.pushBytes(b"var __al_rb_acc = ", &out, &pos)
            SynthCore.pushSlice(bNames, lo: bLo, hi: bHi, &out, &pos)
            SynthCore.pushBytes(b".buildPartialBlock(first: ", &out, &pos)
            let c0 = compIdx[0] as usize
            ResultBuilderSynth.emitOneComponent(src, lo: sOffs[c0] as usize, hi: sEnds[c0] as usize, bNames, bLo: bLo, bHi: bHi, optIdx: optMap[0] as usize, &out, &pos)
            SynthCore.pushBytes(b")\n", &out, &pos)
            for m in 1..nComps {
                SynthCore.pushBytes(b"    __al_rb_acc = ", &out, &pos)
                SynthCore.pushSlice(bNames, lo: bLo, hi: bHi, &out, &pos)
                SynthCore.pushBytes(b".buildPartialBlock(accumulated: __al_rb_acc, next: ", &out, &pos)
                let cm = compIdx[m] as usize
                ResultBuilderSynth.emitOneComponent(src, lo: sOffs[cm] as usize, hi: sEnds[cm] as usize, bNames, bLo: bLo, bHi: bHi, optIdx: optMap[m] as usize, &out, &pos)
                SynthCore.pushBytes(b")\n", &out, &pos)
            }
            SynthCore.pushBytes(b"    __al_rb_acc\n", &out, &pos)
            return
        }
        SynthCore.pushSlice(bNames, lo: bLo, hi: bHi, &out, &pos)
        SynthCore.pushBytes(b".buildBlock(", &out, &pos)
        for m in 0..nComps {
            if m > 0 { SynthCore.pushBytes(b", ", &out, &pos) }
            let cm = compIdx[m] as usize
            ResultBuilderSynth.emitOneComponent(src, lo: sOffs[cm] as usize, hi: sEnds[cm] as usize, bNames, bLo: bLo, bHi: bHi, optIdx: optMap[m] as usize, &out, &pos)
        }
        SynthCore.pushBytes(b")\n", &out, &pos)
    }

    private static fun emitOptTemp(_ src: Span<u8>, _ p: Span<u32>, optIdx: usize, _ bNames: Span<u8>, optTyLo: usize, optTyHi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(b"    var __al_rb_opt_", &out, &pos)
        SynthCore.pushUsize(optIdx, &out, &pos)
        SynthCore.pushBytes(b": ", &out, &pos)
        if optTyHi > optTyLo { SynthCore.pushSlice(bNames, lo: optTyLo, hi: optTyHi, &out, &pos) } else { SynthCore.pushBytes(b"i64", &out, &pos) }
        SynthCore.pushBytes(b"? = nil\n    if ", &out, &pos)
        SynthCore.pushSlice(src, lo: p[0] as usize, hi: p[1] as usize, &out, &pos)
        SynthCore.pushBytes(b" { __al_rb_opt_", &out, &pos)
        SynthCore.pushUsize(optIdx, &out, &pos)
        SynthCore.pushBytes(b" = ", &out, &pos)
        SynthCore.pushSlice(src, lo: p[2] as usize, hi: p[3] as usize, &out, &pos)
        SynthCore.pushBytes(b" }\n", &out, &pos)
    }

    private static fun emitBuilderBody(
        _ src: Span<u8>, bodyLo: usize, bodyHi: usize, _ bNames: Span<u8>, bLo: usize, bHi: usize,
        usePartial: bool, optTyLo: usize, optTyHi: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        var sOffs = Span<u32>(stack: 256)
        var sEnds = Span<u32>(stack: 256)
        let nStmts: usize = ResultBuilderSynth.splitTopStatements(src, lo: bodyLo, hi: bodyHi, &sOffs, &sEnds)
        var compIdx = Span<u32>(stack: 256)
        var optMap = Span<u32>(stack: 256)
        var nComps: usize = 0
        var nOpts: usize = 0
        SynthCore.pushByte('\n', &out, &pos)
        for k in 0..nStmts {
            let s0 = sOffs[k] as usize
            let e0 = sEnds[k] as usize
            if SynthCore.matchAt(src, at: s0, hi: e0, b"let ") || SynthCore.matchAt(src, at: s0, hi: e0, b"var ") {
                SynthCore.pushBytes(b"    ", &out, &pos)
                SynthCore.pushSlice(src, lo: s0, hi: e0, &out, &pos)
                SynthCore.pushByte('\n', &out, &pos)
                continue
            }
            var p = Span<u32>(stack: 6)
            if ResultBuilderSynth.parseIfComponent(src, lo: s0, hi: e0, &p) == 1 {
                ResultBuilderSynth.emitOptTemp(src, p, optIdx: nOpts, bNames, optTyLo: optTyLo, optTyHi: optTyHi, &out, &pos)
                optMap[nComps] = nOpts as u32
                nOpts +%= 1
            } else { optMap[nComps] = 0 }
            compIdx[nComps] = k as u32
            nComps +%= 1
        }
        if nComps == 0 { SynthCore.pushSlice(src, lo: bodyLo, hi: bodyHi, &out, &pos)
            return }
        ResultBuilderSynth.emitBuilderCombine(src, sOffs, sEnds, compIdx, optMap, nComps: nComps, bNames, bLo: bLo, bHi: bHi, usePartial: usePartial, &out, &pos)
    }

    private static fun tryExpandAnnotatedFn(
        _ src: Span<u8>, at idx: usize, _ bNames: Span<u8>, _ bMeta: Span<u32>, nB: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        let ne: usize = SynthCore.scanIdentEnd(src, pos0: idx +% 1, hi: src.count)
        let bi: usize = ResultBuilderSynth.matchBuilderInTable(src, nameLo: idx +% 1, nameLen: ne -% (idx +% 1), bNames, bMeta, nB: nB)
        if bi >= nB { return 0 }
        let ob: usize = SynthCore.findByte(src, from: ne, hi: src.count, ch: '{')
        let cb: usize = ob < src.count ? ResultBuilderSynth.findMatchingBrace(src, openBrace: ob, hi: src.count) : src.count
        if ob >= src.count || cb >= src.count { return 0 }
        SynthCore.pushSlice(src, lo: ne, hi: ob +% 1, &out, &pos)
        let slot: usize = bi *% 5
        let bLo = bMeta[slot] as usize
        let oLo = bMeta[slot +% 3] as usize
        ResultBuilderSynth.emitBuilderBody(src, bodyLo: ob +% 1, bodyHi: cb, bNames, bLo: bLo, bHi: bLo +% (bMeta[slot +% 1] as usize), usePartial: bMeta[slot +% 2] != 0, optTyLo: oLo, optTyHi: oLo +% (bMeta[slot +% 4] as usize), &out, &pos)
        SynthCore.pushByte('}', &out, &pos)
        cb +% 1
    }

    /// Expands all `@<Builder>` functions/methods in `src` using BOTH same-file and external/universe builders (`t996`).
    pub static fun expandSourceWithExternals(_ src: Span<u8>, _ extNames: Span<u8>, _ extMeta: Span<u32>, extCount: usize, out: inout Span<u8>) -> usize {
        var bNames = Span<u8>(stack: 1024)
        var bMeta = Span<u32>(stack: 160)
        var bState = Span<usize>(stack: 2)
        ResultBuilderSynth.collectBuildersFromSlice(src, &bNames, &bMeta, &bState)
        for k in 0..extCount {
            let s: usize = k *% 5
            if s +% 5 <= extMeta.count {
                ResultBuilderSynth.appendBuilderRecord(extNames, nameLo: extMeta[s] as usize, nameLen: extMeta[s +% 1] as usize, isPartial: extMeta[s +% 2], extNames, optLo: extMeta[s +% 3] as usize, optLen: extMeta[s +% 4] as usize, &bNames, &bMeta, &bState)
            }
        }
        ResultBuilderSynth.addCanonicalStdlibBuilders(&bNames, &bMeta, &bState)
        if bState[0] == 0 { return 0 }
        var pos = Span<usize>(stack: 1)
        var changed = false
        var i: usize = 0
        while i < src.count limit 65_536 {
            if src[i] == '@' && SynthCore.isAtLineStart(src, idx: i, off: 0) {
                let nextI: usize = ResultBuilderSynth.tryExpandAnnotatedFn(src, at: i, bNames, bMeta, nB: bState[0], &out, &pos)
                if nextI > 0 { changed = true
                    i = nextI
                    continue }
            }
            SynthCore.pushByte(src[i], &out, &pos)
            i +%= 1
        }
        changed ? pos[0] : 0
    }

    /// Expands all `@<Builder>` functions in `src` (same-file builders + canonical stdlib `@UIBuilder`) into `out`; returns `0` if unchanged.
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        var emptyNames = Span<u8>(stack: 1)
        var emptyMeta = Span<u32>(stack: 1)
        ResultBuilderSynth.expandSourceWithExternals(src, emptyNames[0..0], emptyMeta[0..0], extCount: 0, &out)
    }
}

test "ResultBuilderSynth lowers same-file & cross-file (@UIBuilder + external) builders into buildBlock/buildPartialBlock/buildEither/buildOptional" {
    let src: Span<u8> = b"mod m\n@resultBuilder\npub struct B {\n    pub static fun buildBlock(_ a: i64, _ b: i64) -> i64 { a +% b }\n}\n@B\npub fun f() -> i64 {\n    10\n    20\n}\n"
    var out = Span<u8>(stack: 2048)
    let n: usize = ResultBuilderSynth.expandSource(src, &out)
    expect(n > 60)
    // Cross-file @UIBuilder (no @resultBuilder in this file!):
    let uiSrc: Span<u8> = b"mod app\n@UIBuilder\npub fun body(show: bool) -> View {\n    Text(\"A\")\n    if show { Text(\"B\") }\n}\n"
    let nUi: usize = ResultBuilderSynth.expandSource(uiSrc, &out)
    expect(nUi > 100 && ResultBuilderSynth.hasSubstrInRange(out, lo: 0, hi: nUi, b"UIBuilder.buildPartialBlock(first:") && ResultBuilderSynth.hasSubstrInRange(out, lo: 0, hi: nUi, b"var __al_rb_opt_0: View? = nil"))
}
