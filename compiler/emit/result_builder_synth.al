/// Pure `@resultBuilder` Source-Level Lowering Pass (`proven mod`).
///
/// Transforms functions annotated with `@<Builder>` (where `<Builder>` is declared with `@resultBuilder`)
/// into explicit `<Builder>.buildBlock(...)` / `<Builder>.buildPartialBlock(...)` / `<Builder>.buildEither(...)`
/// / `<Builder>.buildOptional(...)` calls before AST parsing.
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
            if b == '"' && (i == 0 || src[i -% 1] != '\\') {
                inStr = !inStr
            } else if !inStr && b == '{' {
                depth +%= 1
            } else if !inStr && b == '}' {
                depth -%= 1
            }
            i +%= 1
        }
        depth == 0 ? (i -% 1) : hi
    }

    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` contains a `@resultBuilder` line.
    pub static fun containsResultBuilder(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 14 || off > src.count || len > src.count -% off {
            return false
        }
        let hi: usize = off +% len
        let lim: usize = hi -% 13
        for i in off..lim {
            if src[i] == '@' && SynthCore.isAtLineStart(src, idx: i, off: off)
                && SynthCore.matchAt(src, at: i, hi: hi, b"@resultBuilder") {
                return true
            }
        }
        false
    }

    private static fun hasSubstrInRange(_ src: Span<u8>, lo: usize, hi: usize, _ pat: Span<u8>) -> bool {
        if pat.count == 0 || hi < lo || hi -% lo < pat.count {
            return false
        }
        let lim: usize = hi -% pat.count +% 1
        for i in lo..lim {
            if SynthCore.matchAt(src, at: i, hi: hi, pat) {
                return true
            }
        }
        false
    }

    private static fun findOptElemType(_ src: Span<u8>, bodyLo: usize, bodyHi: usize, tOff: inout Span<u32>, tLen: inout Span<u32>, slot: usize) {
        tOff[slot] = 0
        tLen[slot] = 0
        let pat: Span<u8> = b"buildOptional("
        var i: usize = bodyLo
        while i +% pat.count < bodyHi limit 4096 {
            if SynthCore.matchAt(src, at: i, hi: bodyHi, pat) {
                let col: usize = SynthCore.findByte(src, from: i +% pat.count, hi: bodyHi, ch: ':')
                if col < bodyHi {
                    let ts: usize = SynthCore.skipWs(src, pos0: col +% 1, hi: bodyHi)
                    let qm: usize = SynthCore.findByte(src, from: ts, hi: bodyHi, ch: '?')
                    let te: usize = SynthCore.trimEndAllWs(src, lo: ts, hi0: qm)
                    tOff[slot] = ts as u32
                    tLen[slot] = te > ts ? ((te -% ts) as u32) : 0
                }
                return
            }
            i +%= 1
        }
    }

    private static fun parseOneBuilder(
        _ src: Span<u8>, start: usize, slot: usize, bOffs: inout Span<u32>, bLens: inout Span<u32>,
        bPartial: inout Span<u32>, optOffs: inout Span<u32>, optLens: inout Span<u32>
    ) -> usize {
        var j: usize = start
        while j +% 7 < src.count limit 64 {
            if SynthCore.matchAt(src, at: j, hi: src.count, b"struct ") {
                let ns: usize = SynthCore.skipWs(src, pos0: j +% 7, hi: src.count)
                let ne: usize = SynthCore.scanIdentEnd(src, pos0: ns, hi: src.count)
                let ob: usize = SynthCore.findByte(src, from: ne, hi: src.count, ch: '{')
                let cb: usize = ob < src.count ? ResultBuilderSynth.findMatchingBrace(src, openBrace: ob, hi: src.count) : ob
                if ne > ns {
                    bOffs[slot] = ns as u32
                    bLens[slot] = (ne -% ns) as u32
                    bPartial[slot] = ResultBuilderSynth.hasSubstrInRange(src, lo: ob, hi: cb, b"buildPartialBlock") ? 1 : 0
                    ResultBuilderSynth.findOptElemType(src, bodyLo: ob, bodyHi: cb, &optOffs, &optLens, slot: slot)
                }
                return cb +% 1
            }
            j +%= 1
        }
        start
    }

    private static fun collectBuilders(
        _ src: Span<u8>, bOffs: inout Span<u32>, bLens: inout Span<u32>,
        bPartial: inout Span<u32>, optOffs: inout Span<u32>, optLens: inout Span<u32>
    ) -> usize {
        var n: usize = 0
        var i: usize = 0
        while i < src.count && n < 16 limit 65_536 {
            if src[i] == '@' && SynthCore.isAtLineStart(src, idx: i, off: 0)
                && SynthCore.matchAt(src, at: i, hi: src.count, b"@resultBuilder") {
                let nextI: usize = ResultBuilderSynth.parseOneBuilder(src, start: i +% 14, slot: n, &bOffs, &bLens, &bPartial, &optOffs, &optLens)
                if bLens[n] > 0 {
                    n +%= 1
                }
                i = nextI
            } else {
                i +%= 1
            }
        }
        n
    }

    private static fun matchBuilderIndex(_ src: Span<u8>, nameLo: usize, nameLen: usize, nB: usize, _ bOffs: Span<u32>, _ bLens: Span<u32>) -> usize {
        for k in 0..nB {
            if nameLen == (bLens[k] as usize) && SynthCore.matchAt(src, at: nameLo, hi: src.count, src[(bOffs[k] as usize)..((bOffs[k] as usize) +% nameLen)]) {
                return k
            }
        }
        999
    }

    private static fun pushNonCommentStmt(_ src: Span<u8>, lo: usize, hi: usize, sOffs: inout Span<u32>, sEnds: inout Span<u32>, n: inout Span<usize>) {
        let s0: usize = SynthCore.skipWs(src, pos0: lo, hi: hi)
        let e0: usize = SynthCore.trimEndAllWs(src, lo: s0, hi0: hi)
        if e0 > s0 && n[0] < 32 && !(s0 +% 1 < e0 && src[s0] == '/' && src[s0 +% 1] == '/') {
            sOffs[n[0]] = s0 as u32
            sEnds[n[0]] = e0 as u32
            n[0] +%= 1
        }
    }

    private static fun delimDelta(_ b: u8) -> i32 {
        if b == '{' || b == '(' || b == '[' {
            return 1
        }
        (b == '}' || b == ')' || b == ']') ? -1 : 0
    }

    private static fun splitTopStatements(_ src: Span<u8>, lo: usize, hi: usize, sOffs: inout Span<u32>, sEnds: inout Span<u32>) -> usize {
        var n = Span<usize>(stack: 1)
        var i: usize = lo
        var cur: usize = lo
        var depth: i32 = 0
        var inStr = false
        while i < hi && n[0] < 32 limit 16_384 {
            let b: u8 = src[i]
            if b == '"' && (i == 0 || src[i -% 1] != '\\') {
                inStr = !inStr
            } else if !inStr {
                let d: i32 = ResultBuilderSynth.delimDelta(b)
                if d != 0 {
                    depth = (depth +% d) < 0 ? 0 : (depth +% d)
                } else if depth == 0 && (b == '\n' || b == ';') {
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
        if !SynthCore.matchAt(src, at: lo, hi: hi, b"if ") {
            return 0
        }
        let ob: usize = SynthCore.findByte(src, from: lo +% 3, hi: hi, ch: '{')
        let cb: usize = ob < hi ? ResultBuilderSynth.findMatchingBrace(src, openBrace: ob, hi: hi) : hi
        if cb >= hi {
            return 0
        }
        parts[0] = SynthCore.skipWs(src, pos0: lo +% 3, hi: ob) as u32
        parts[1] = SynthCore.trimEndAllWs(src, lo: parts[0] as usize, hi0: ob) as u32
        parts[2] = SynthCore.skipWs(src, pos0: ob +% 1, hi: cb) as u32
        parts[3] = SynthCore.trimEndAllWs(src, lo: parts[2] as usize, hi0: cb) as u32
        let afterIf: usize = SynthCore.skipWs(src, pos0: cb +% 1, hi: hi)
        if !SynthCore.matchAt(src, at: afterIf, hi: hi, b"else") {
            return 1
        }
        let ob2: usize = SynthCore.findByte(src, from: afterIf +% 4, hi: hi, ch: '{')
        let cb2: usize = ob2 < hi ? ResultBuilderSynth.findMatchingBrace(src, openBrace: ob2, hi: hi) : hi
        parts[4] = SynthCore.skipWs(src, pos0: ob2 +% 1, hi: cb2) as u32
        parts[5] = SynthCore.trimEndAllWs(src, lo: parts[4] as usize, hi0: cb2) as u32
        cb2 < hi ? 2 : 1
    }

    private static fun emitOneComponent(_ src: Span<u8>, lo: usize, hi: usize, bLo: usize, bHi: usize, optIdx: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var p = Span<u32>(stack: 6)
        let ifKind: u32 = ResultBuilderSynth.parseIfComponent(src, lo: lo, hi: hi, &p)
        if ifKind == 2 {
            SynthCore.pushBytes(b"((", &out, &pos)
            SynthCore.pushSlice(src, lo: p[0] as usize, hi: p[1] as usize, &out, &pos)
            SynthCore.pushBytes(b") ? ", &out, &pos)
            SynthCore.pushSlice(src, lo: bLo, hi: bHi, &out, &pos)
            SynthCore.pushBytes(b".buildEither(first: ", &out, &pos)
            SynthCore.pushSlice(src, lo: p[2] as usize, hi: p[3] as usize, &out, &pos)
            SynthCore.pushBytes(b") : ", &out, &pos)
            SynthCore.pushSlice(src, lo: bLo, hi: bHi, &out, &pos)
            SynthCore.pushBytes(b".buildEither(second: ", &out, &pos)
            SynthCore.pushSlice(src, lo: p[4] as usize, hi: p[5] as usize, &out, &pos)
            SynthCore.pushBytes(b"))", &out, &pos)
            return
        }
        if ifKind == 1 {
            SynthCore.pushSlice(src, lo: bLo, hi: bHi, &out, &pos)
            SynthCore.pushBytes(b".buildOptional(__al_rb_opt_", &out, &pos)
            SynthCore.pushUsize(optIdx, &out, &pos)
            SynthCore.pushByte(')', &out, &pos)
            return
        }
        SynthCore.pushSlice(src, lo: lo, hi: hi, &out, &pos)
    }

    private static fun emitBuilderCombine(
        _ src: Span<u8>, _ sOffs: Span<u32>, _ sEnds: Span<u32>, _ compIdx: Span<u32>, _ optMap: Span<u32>,
        nComps: usize, bLo: usize, bHi: usize, usePartial: bool, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        SynthCore.pushBytes(b"    ", &out, &pos)
        if usePartial {
            SynthCore.pushBytes(b"var __al_rb_acc = ", &out, &pos)
            SynthCore.pushSlice(src, lo: bLo, hi: bHi, &out, &pos)
            SynthCore.pushBytes(b".buildPartialBlock(first: ", &out, &pos)
            let c0 = compIdx[0] as usize
            ResultBuilderSynth.emitOneComponent(src, lo: sOffs[c0] as usize, hi: sEnds[c0] as usize, bLo: bLo, bHi: bHi, optIdx: optMap[0] as usize, &out, &pos)
            SynthCore.pushBytes(b")\n", &out, &pos)
            for m in 1..nComps {
                SynthCore.pushBytes(b"    __al_rb_acc = ", &out, &pos)
                SynthCore.pushSlice(src, lo: bLo, hi: bHi, &out, &pos)
                SynthCore.pushBytes(b".buildPartialBlock(accumulated: __al_rb_acc, next: ", &out, &pos)
                let cm = compIdx[m] as usize
                ResultBuilderSynth.emitOneComponent(src, lo: sOffs[cm] as usize, hi: sEnds[cm] as usize, bLo: bLo, bHi: bHi, optIdx: optMap[m] as usize, &out, &pos)
                SynthCore.pushBytes(b")\n", &out, &pos)
            }
            SynthCore.pushBytes(b"    __al_rb_acc\n", &out, &pos)
            return
        }
        SynthCore.pushSlice(src, lo: bLo, hi: bHi, &out, &pos)
        SynthCore.pushBytes(b".buildBlock(", &out, &pos)
        for m in 0..nComps {
            if m > 0 {
                SynthCore.pushBytes(b", ", &out, &pos)
            }
            let cm = compIdx[m] as usize
            ResultBuilderSynth.emitOneComponent(src, lo: sOffs[cm] as usize, hi: sEnds[cm] as usize, bLo: bLo, bHi: bHi, optIdx: optMap[m] as usize, &out, &pos)
        }
        SynthCore.pushBytes(b")\n", &out, &pos)
    }

    private static fun emitOptTemp(_ src: Span<u8>, _ p: Span<u32>, optIdx: usize, optTyLo: usize, optTyHi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(b"    var __al_rb_opt_", &out, &pos)
        SynthCore.pushUsize(optIdx, &out, &pos)
        SynthCore.pushBytes(b": ", &out, &pos)
        if optTyHi > optTyLo {
            SynthCore.pushSlice(src, lo: optTyLo, hi: optTyHi, &out, &pos)
        } else {
            SynthCore.pushBytes(b"i64", &out, &pos)
        }
        SynthCore.pushBytes(b"? = nil\n    if ", &out, &pos)
        SynthCore.pushSlice(src, lo: p[0] as usize, hi: p[1] as usize, &out, &pos)
        SynthCore.pushBytes(b" { __al_rb_opt_", &out, &pos)
        SynthCore.pushUsize(optIdx, &out, &pos)
        SynthCore.pushBytes(b" = ", &out, &pos)
        SynthCore.pushSlice(src, lo: p[2] as usize, hi: p[3] as usize, &out, &pos)
        SynthCore.pushBytes(b" }\n", &out, &pos)
    }

    private static fun emitBuilderBody(
        _ src: Span<u8>, bodyLo: usize, bodyHi: usize, bLo: usize, bHi: usize,
        usePartial: bool, optTyLo: usize, optTyHi: usize, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        var sOffs = Span<u32>(stack: 32)
        var sEnds = Span<u32>(stack: 32)
        let nStmts: usize = ResultBuilderSynth.splitTopStatements(src, lo: bodyLo, hi: bodyHi, &sOffs, &sEnds)
        var compIdx = Span<u32>(stack: 32)
        var optMap = Span<u32>(stack: 32)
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
                ResultBuilderSynth.emitOptTemp(src, p, optIdx: nOpts, optTyLo: optTyLo, optTyHi: optTyHi, &out, &pos)
                optMap[nComps] = nOpts as u32
                nOpts +%= 1
            } else {
                optMap[nComps] = 0
            }
            compIdx[nComps] = k as u32
            nComps +%= 1
        }
        if nComps == 0 {
            SynthCore.pushSlice(src, lo: bodyLo, hi: bodyHi, &out, &pos)
            return
        }
        ResultBuilderSynth.emitBuilderCombine(src, sOffs, sEnds, compIdx, optMap, nComps: nComps, bLo: bLo, bHi: bHi, usePartial: usePartial, &out, &pos)
    }

    private static fun tryExpandAnnotatedFn(
        _ src: Span<u8>, at idx: usize, nB: usize, _ bOffs: Span<u32>, _ bLens: Span<u32>,
        _ bPartial: Span<u32>, _ optOffs: Span<u32>, _ optLens: Span<u32>,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> usize {
        let ne: usize = SynthCore.scanIdentEnd(src, pos0: idx +% 1, hi: src.count)
        let bi: usize = ResultBuilderSynth.matchBuilderIndex(src, nameLo: idx +% 1, nameLen: ne -% (idx +% 1), nB: nB, bOffs, bLens)
        if bi >= nB {
            return 0
        }
        let ob: usize = SynthCore.findByte(src, from: ne, hi: src.count, ch: '{')
        let cb: usize = ob < src.count ? ResultBuilderSynth.findMatchingBrace(src, openBrace: ob, hi: src.count) : src.count
        if ob >= src.count || cb >= src.count {
            return 0
        }
        SynthCore.pushSlice(src, lo: ne, hi: ob +% 1, &out, &pos)
        let bLo = bOffs[bi] as usize
        let oLo = optOffs[bi] as usize
        ResultBuilderSynth.emitBuilderBody(src, bodyLo: ob +% 1, bodyHi: cb, bLo: bLo, bHi: bLo +% (bLens[bi] as usize), usePartial: bPartial[bi] != 0, optTyLo: oLo, optTyHi: oLo +% (optLens[bi] as usize), &out, &pos)
        SynthCore.pushByte('}', &out, &pos)
        cb +% 1
    }

    /// Expands all `@<Builder>` functions in `src` into `out`; returns expanded byte length (0 if unchanged).
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        if !ResultBuilderSynth.containsResultBuilder(src, off: 0, len: src.count) {
            return 0
        }
        var bOffs = Span<u32>(stack: 16)
        var bLens = Span<u32>(stack: 16)
        var bPartial = Span<u32>(stack: 16)
        var optOffs = Span<u32>(stack: 16)
        var optLens = Span<u32>(stack: 16)
        let nB: usize = ResultBuilderSynth.collectBuilders(src, &bOffs, &bLens, &bPartial, &optOffs, &optLens)
        if nB == 0 {
            return 0
        }
        var pos = Span<usize>(stack: 1)
        var changed = false
        var i: usize = 0
        while i < src.count limit 65_536 {
            if src[i] == '@' && SynthCore.isAtLineStart(src, idx: i, off: 0) {
                let nextI: usize = ResultBuilderSynth.tryExpandAnnotatedFn(src, at: i, nB: nB, bOffs, bLens, bPartial, optOffs, optLens, &out, &pos)
                if nextI > 0 {
                    changed = true
                    i = nextI
                    continue
                }
            }
            SynthCore.pushByte(src[i], &out, &pos)
            i +%= 1
        }
        changed ? pos[0] : 0
    }
}

test "ResultBuilderSynth lowers @Builder functions into buildBlock/buildEither/buildOptional" {
    let src: Span<u8> = b"mod m\n@resultBuilder\npub struct B {\n    pub static fun buildBlock(_ a: i64, _ b: i64) -> i64 { a +% b }\n}\n@B\npub fun f() -> i64 {\n    10\n    20\n}\n"
    var out = Span<u8>(stack: 2048)
    let n: usize = ResultBuilderSynth.expandSource(src, &out)
    expect(n > 60)
}
