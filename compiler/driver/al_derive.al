/// Automatic Inline Protocol Synthesis & `@derive(Codable, Observable)` Expansion Pass.
///
/// Runs zero-overhead byte pre-scans on loaded source files during compile/check/verify/test/run modes
/// and expands macros, `@propertyWrapper`, `@threadLocal` (relocated to EOF for 0 line drift),
/// `@export`, `ExprSugarSynth` (single pass), `ExistentialSynth` (single universe pass), and
/// append-only protocol/derive synthesis (`Equatable`, `Hashable`, `CaseIterable`, `RawRepresentable`,
/// `OptionSet`, `Codable`, `Observable`, `@packed`).
proven mod compiler.driver.al_derive

use compiler.ast.parse_mod
use compiler.emit.attr_synth
use compiler.emit.codable_synth
use compiler.emit.doctest_extract
use compiler.emit.dynamic_synth
use compiler.emit.existential_synth
use compiler.emit.expr_capture_synth
use compiler.emit.expr_op_synth
use compiler.emit.expr_sugar_synth
use compiler.emit.ffi_export_synth
use compiler.emit.keypath_tls_synth
use compiler.emit.macro_expand
use compiler.emit.observable_synth
use compiler.emit.packed_codec_synth
use compiler.emit.proc_macro_synth
use compiler.emit.property_wrapper_synth
use compiler.emit.result_builder_synth
use compiler.emit.synth_core
use compiler.emit.tls_synth
use compiler.emit.value_derive_synth
use compiler.lexer.lexer
use compiler.verify.comptime_reflect

extern "C" {
    fun write(_ fd: i32, _ buf: Str, _ count: usize) -> i64
}

pub struct DriverDerive {
    /// Returns `true` when `modeCode` executes semantic checking/verification/codegen/test/run/expand (not format/lint/doc).
    pub static fun shouldAutoExpand(modeCode: u32) -> bool { (modeCode >= 2 && modeCode <= 9) || modeCode == 11 || modeCode == 16 || modeCode == 108 }
    private static fun matchDeriveAt(_ src: Span<u8>, at pos: usize) -> bool { SynthCore.matchAt(src, at: pos, hi: src.count, b"@derive(") }
    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` contains ASCII `@derive(`.
    pub static fun containsDeriveAttr(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 8 || off > src.count || len > src.count -% off { return false }
        let lim: usize = off +% len -% 7
        for i in off..lim { if src[i] == '@' && DriverDerive.matchDeriveAt(src, at: i) { return true } }
        false
    }
    private static fun findPoolTail(fileCount: usize, _ order: Span<u32>, _ srcMeta: Span<u32>) -> usize {
        var tail: usize = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let end: usize = (srcMeta[fi *% 2] as usize) +% (srcMeta[fi *% 2 +% 1] as usize)
            if end > tail { tail = end }
        }
        tail
    }
    private static fun hasSubstr(_ src: Span<u8>, _ pat: Span<u8>) -> bool {
        if pat.count == 0 || src.count < pat.count { return false }
        let lim: usize = src.count -% pat.count +% 1
        for i in 0..lim { if src[i] == pat[0] && SynthCore.matchAt(src, at: i, hi: src.count, pat) { return true } }
        false
    }
    private static fun writeStderrStr(_ msg: Str, len: usize) {
        if Target.os == .macOS || Target.os == .linux || Target.os == .iOS { let _w: i64 = write(2, msg, len) }
    }
    private static fun expandOneFile(_ fSrc: Span<u8>, genBuf: inout Span<u8>, genPos: inout Span<usize>, toks: inout Span<u64>, scratch: inout Span<u8>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>, errOut: inout Span<u32>) -> bool {
        genPos[0] = 0
        let tn: usize = lexTokenize(fSrc, &toks, &scratch)
        let root: u32 = AstModParser.parseModule(fSrc, toks[0..tn], &ast, &extra, &st)
        if root == 0 || st[3] != 0 { return true }
        var cStats = Span<u32>(stack: 2)
        var oStats = Span<u32>(stack: 2)
        var vStats = Span<u32>(stack: 2)
        var pStats = Span<u32>(stack: 2)
        ValueDeriveSynth.synthesizeModule(fSrc, toks[0..tn], ast, extra, moduleRoot: root, wantEq: true, wantHash: true, &genBuf, &genPos, &vStats)
        CodableSynth.synthesizeModule(fSrc, toks[0..tn], ast, extra, moduleRoot: root, &genBuf, &genPos, &cStats)
        PackedCodecSynth.synthesizeModule(fSrc, toks[0..tn], ast, extra, moduleRoot: root, &genBuf, &genPos, &pStats)
        if !DriverDerive.hasSubstr(fSrc, b"fun trackedFieldCount(") { ObservableSynth.synthesizeModule(fSrc, toks[0..tn], ast, extra, moduleRoot: root, &genBuf, &genPos, &oStats) }
        AttrSynth.synthesizeModule(fSrc, &genBuf, &genPos)
        if cStats[1] != 0 || oStats[1] != 0 || pStats[1] != 0 { errOut[0] = 3
            return false }
        true
    }
    private static fun hasAnyLineAttr(_ srcPool: Span<u8>, sOff: usize, sLen: usize) -> bool {
        if sLen < 2 || sOff > srcPool.count || sLen > srcPool.count -% sOff { return false }
        for i in sOff..(sOff +% sLen) { if SynthCore.isAttrCandidateAt(srcPool, at: i, off: sOff) { return true } }
        false
    }
    private static fun isWordBefore(_ src: Span<u8>, at i: usize, off: usize) -> bool { i == off || !SynthCore.isIdentByte(src[i -% 1]) }
    private static fun isPreScanTriggerByte(_ b: u8) -> bool {
        let word: u64 = b < 64 ? 0x7400_FD6A_0000_0000 : 0x5811_2202_5000_0001
        b < 128 && ((word >> ((b & 63) as u64)) & 1) != 0
    }
    private static fun isTrustedBoundaryAttrAt(_ src: Span<u8>, at i: usize, end: usize) -> bool { i +% 16 <= end && (i +% 16 == end || !SynthCore.isIdentByte(src[i +% 16])) && SynthCore.matchAt(src, at: i, hi: end, b"@trustedBoundary") }
    private static fun isCompilerOnlyAttrAt(_ src: Span<u8>, at i: usize, end: usize) -> bool {
        if DriverDerive.isTrustedBoundaryAttrAt(src, at: i, end: end) { return true }
        if i +% 5 <= end && (i +% 5 == end || !SynthCore.isIdentByte(src[i +% 5])) && (SynthCore.matchAt(src, at: i, hi: end, b"@repr") || SynthCore.matchAt(src, at: i, hi: end, b"@bits")) { return true }
        i +% 7 <= end && (i +% 7 == end || !SynthCore.isIdentByte(src[i +% 7])) && (SynthCore.matchAt(src, at: i, hi: end, b"@inline") || SynthCore.matchAt(src, at: i, hi: end, b"@budget") || SynthCore.matchAt(src, at: i, hi: end, b"@target"))
    }
    private static fun matchesCodableOrObsAt(_ src: Span<u8>, at ts: usize, end: usize) -> bool {
        let c: u8 = src[ts]
        if c == 'C' { return SynthCore.matchAt(src, at: ts, hi: end, b"Codable") || SynthCore.matchAt(src, at: ts, hi: end, b"CaseIterable") }
        if c == 'E' { return SynthCore.matchAt(src, at: ts, hi: end, b"Encodable") || SynthCore.matchAt(src, at: ts, hi: end, b"Equatable") }
        c == 'D' && SynthCore.matchAt(src, at: ts, hi: end, b"Decodable")
    }
    private static fun matchesDeriveProtoAt(_ src: Span<u8>, at ts: usize, end: usize) -> bool {
        if ts >= end { return false }
        if DriverDerive.matchesCodableOrObsAt(src, at: ts, end: end) { return true }
        let c: u8 = src[ts]
        if c == 'O' { return SynthCore.matchAt(src, at: ts, hi: end, b"Observable") || SynthCore.matchAt(src, at: ts, hi: end, b"OptionSet") }
        if c == 'H' { return SynthCore.matchAt(src, at: ts, hi: end, b"Hashable") }
        c == 'R' && SynthCore.matchAt(src, at: ts, hi: end, b"RawRepresentable")
    }
    private static fun matchesExpandPunctAt(_ src: Span<u8>, at i: usize, off: usize, end: usize) -> bool {
        let b: u8 = src[i]
        if b == '#' { return SynthCore.matchAt(src, at: i, hi: end, b"#assert(") || SynthCore.matchAt(src, at: i, hi: end, b"#macro") }
        if b == '{' { return ExprSugarSynth.matchesBraceSugarAt(src, at: i, off: off, end: end) || ExprOpSynth.matchesTriggerAt(src, at: i, off: off, end: end) }
        if b == '=' { return SynthCore.matchAt(src, at: i, hi: end, b"= [") || SynthCore.matchAt(src, at: i, hi: end, b"=[") || ExprOpSynth.matchesTriggerAt(src, at: i, off: off, end: end) }
        if b == '(' { return SynthCore.matchAt(src, at: i, hi: end, b"(switch ") || SynthCore.matchAt(src, at: i, hi: end, b"(do {") }
        ExprOpSynth.matchesTriggerAt(src, at: i, off: off, end: end) || ExprCaptureSynth.matchesTriggerAt(src, at: i, off: off, end: end)
    }
    private static fun matchesExpandAny(_ src: Span<u8>, at i: usize, off: usize, end: usize) -> bool {
        src[i] == 'a' && DriverDerive.isWordBefore(src, at: i, off: off) && i +% 4 < end && src[i +% 4] >= 'A' && src[i +% 4] <= 'Z' && SynthCore.matchAt(src, at: i, hi: end, b"any ")
    }
    private static fun matchesExpandKeywordAt(_ src: Span<u8>, at i: usize, off: usize, end: usize) -> bool { (src[i] == 'm' && DriverDerive.isWordBefore(src, at: i, off: off) && SynthCore.matchAt(src, at: i, hi: end, b"macro ")) || (src[i] == '\\' && i +% 1 < end && src[i +% 1] >= 'A' && src[i +% 1] <= 'Z') }
    private static fun classifyAtSign(modeCode: u32, _ src: Span<u8>, at i: usize, off: usize, end: usize) -> u32 {
        if modeCode != 10 && i +% 8 <= end && (DriverDerive.matchDeriveAt(src, at: i) || SynthCore.matchAt(src, at: i, hi: end, b"@packed(")) { return 3 }
        if !SynthCore.isAttrCandidateAt(src, at: i, off: off) { return 0 }
        DriverDerive.isCompilerOnlyAttrAt(src, at: i, end: end) ? 0 : 1
    }
    private static fun classifyTriggerAt(modeCode: u32, _ src: Span<u8>, at i: usize, off: usize, end: usize) -> u32 {
        let b: u8 = src[i]
        if b == '@' { return DriverDerive.classifyAtSign(modeCode: modeCode, src, at: i, off: off, end: end) }
        if b == ':' || b == ',' { return modeCode == 10 ? 0 : (DriverDerive.matchesDeriveProtoAt(src, at: SynthCore.skipHorizWs(src, pos0: i +% 1, hi: end), end: end) ? 2 : 0) }
        if DriverDerive.matchesExpandAny(src, at: i, off: off, end: end) { return 5 }
        (DriverDerive.matchesExpandPunctAt(src, at: i, off: off, end: end) || DriverDerive.matchesExpandKeywordAt(src, at: i, off: off, end: end)) ? 1 : 0
    }
    /// Single-pass branchless-dispatch pre-scan returning file expansion bitmask:
    /// `0` = skip file completely (~90% of files), `1` = source transform/attr/macro, `2` = derive/protocol synth, `4` = existential `any`.
    pub static fun scanFileFlags(modeCode: u32, _ src: Span<u8>, off: usize, len: usize) -> u32 {
        if len < 2 || off > src.count || len > src.count -% off { return 0 }
        let end: usize = off +% len
        var flags: u32 = 0
        var i: usize = off
        while i < end limit 262_144 {
            let b: u8 = src[i]
            if !DriverDerive.isPreScanTriggerByte(b) { i +%= 1
                continue }
            if b == '/' {
                if i +% 1 < end && src[i +% 1] == '/' {
                    if modeCode == 108 && SynthCore.matchAt(src, at: i, hi: end, b"/// ```al") { flags |= 1 }
                    i = SynthCore.findByte(src, from: i, hi: end, ch: '\n') +% 1
                    continue
                }
                i +%= 1
                continue
            }
            flags |= DriverDerive.classifyTriggerAt(modeCode: modeCode, src, at: i, off: off, end: end)
            if flags == 7 { return 7 }
            i +%= 1
        }
        flags
    }

    private static fun effectiveFileMode(modeCode: u32, idx: usize, fileCount: usize) -> u32 { (modeCode == 108 && idx +% 1 != fileCount) ? 8 : modeCode }
    private static fun preScanAllFiles(modeCode: u32, fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, fileFlags: inout Span<u8>) -> u32 {
        var anyFlags: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let f: u32 = DriverDerive.scanFileFlags(modeCode: DriverDerive.effectiveFileMode(modeCode: modeCode, idx: idx, fileCount: fileCount), srcPool, off: srcMeta[fi *% 2] as usize, len: srcMeta[fi *% 2 +% 1] as usize)
            fileFlags[idx] = f as u8
            anyFlags |= f
        }
        anyFlags
    }

    private static fun replaceWithExpanded(fi: usize, _ expBuf: Span<u8>, expLen: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>) {
        let curTail: usize = tail[0]
        if expLen == 0 || curTail +% expLen +% 1 >= srcPool.count { return }
        for i in 0..expLen { srcPool[curTail +% i] = expBuf[i] }
        srcMeta[fi *% 2] = curTail as u32
        srcMeta[fi *% 2 +% 1] = expLen as u32
        tail[0] = curTail +% expLen +% 1
    }

    private static fun appendExpanded(fi: usize, sOff: usize, sLen: usize, _ genBuf: Span<u8>, gLen: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>) {
        let curTail: usize = tail[0]
        if gLen == 0 || curTail +% sLen +% gLen +% 2 > srcPool.count { return }
        for k in 0..sLen { srcPool[curTail +% k] = srcPool[sOff +% k] }
        let afterOrig: usize = curTail +% sLen
        srcPool[afterOrig] = '\n'
        for k in 0..gLen { srcPool[afterOrig +% 1 +% k] = genBuf[k] }
        srcMeta[fi *% 2] = curTail as u32
        srcMeta[fi *% 2 +% 1] = (sLen +% 1 +% gLen) as u32
        tail[0] = afterOrig +% 1 +% gLen
    }

    /// Relocates inline `pub struct AlTls_* { ... }` blocks emitted by `TlsSynth` to EOF (leaving a blank line at the declaration) so user line numbers have 0 drift!
    pub static fun relocateTlsStructsToEof(_ exp: Span<u8>, out: inout Span<u8>) -> usize {
        var ho = Span<usize>(stack: 64)
        var pos = Span<usize>(stack: 1)
        var nH: usize = 0
        var i: usize = 0
        while i < exp.count limit 262_144 {
            let le: usize = SynthCore.findByte(exp, from: i, hi: exp.count, ch: '\n')
            let nxt: usize = le < exp.count ? (le +% 1) : exp.count
            if SynthCore.matchAt(exp, at: i, hi: le, b"pub struct AlTls_") && nH < 32 {
                let ob: usize = SynthCore.findByte(exp, from: i, hi: exp.count, ch: '{')
                let cb: usize = ob < exp.count ? SynthCore.findMatchingDelim(exp, openIdx: ob, hi: exp.count, openCh: '{', closeCh: '}') : exp.count
                let bEnd: usize = (cb +% 1 < exp.count && exp[cb +% 1] == '\n') ? (cb +% 2) : (cb < exp.count ? (cb +% 1) : exp.count)
                ho[nH *% 2] = i
                ho[nH *% 2 +% 1] = bEnd
                nH +%= 1
                SynthCore.pushByte('\n', &out, &pos)
                i = bEnd
                continue
            }
            SynthCore.pushSlice(exp, lo: i, hi: nxt, &out, &pos)
            i = nxt
        }
        if nH == 0 { return 0 }
        for h in 0..nH { SynthCore.pushSlice(exp, lo: ho[h *% 2], hi: ho[h *% 2 +% 1], &out, &pos) }
        pos[0]
    }

    private static fun lineEndAt(_ s: Span<u8>, at lo: usize) -> usize { lo < s.count ? SynthCore.findByte(s, from: lo, hi: s.count, ch: '\n') : s.count }

    private static fun collapseGetSetAt(_ exp: Span<u8>, i: usize, le: usize, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        let s2: usize = le < exp.count ? (le +% 1) : exp.count
        let l2: usize = DriverDerive.lineEndAt(exp, at: s2)
        let s3: usize = l2 < exp.count ? (l2 +% 1) : exp.count
        let l3: usize = DriverDerive.lineEndAt(exp, at: s3)
        let s4: usize = l3 < exp.count ? (l3 +% 1) : exp.count
        let l4: usize = DriverDerive.lineEndAt(exp, at: s4)
        let p2: usize = SynthCore.skipHorizWs(exp, pos0: s2, hi: l2)
        let p3: usize = SynthCore.skipHorizWs(exp, pos0: s3, hi: l3)
        let p4: usize = SynthCore.skipHorizWs(exp, pos0: s4, hi: l4)
        if p2 >= l2 || p3 >= l3 || p4 >= l4 || exp[p4] != '}' || !SynthCore.matchAt(exp, at: p2, hi: l2, b"get {") || !SynthCore.matchAt(exp, at: p3, hi: l3, b"set {") { return 0 }
        SynthCore.pushSlice(exp, lo: i, hi: le, &out, &pos)
        SynthCore.pushByte(' ', &out, &pos)
        SynthCore.pushSlice(exp, lo: p2, hi: l2, &out, &pos)
        SynthCore.pushByte(' ', &out, &pos)
        SynthCore.pushSlice(exp, lo: p3, hi: l3, &out, &pos)
        SynthCore.pushByte(' ', &out, &pos)
        let fin: usize = l4 < exp.count ? (l4 +% 1) : l4
        SynthCore.pushSlice(exp, lo: p4, hi: fin, &out, &pos)
        fin
    }

    private static fun advanceOrigLine(_ orig: Span<u8>, at oi: usize) -> usize {
        if oi >= orig.count { return orig.count }
        let le: usize = SynthCore.findByte(orig, from: oi, hi: orig.count, ch: '\n')
        le < orig.count ? (le +% 1) : orig.count
    }

    private static fun isPwTwoLineAt(_ orig: Span<u8>, at oi: usize) -> bool {
        if oi >= orig.count { return false }
        let le: usize = SynthCore.findByte(orig, from: oi, hi: orig.count, ch: '\n')
        let q: usize = SynthCore.skipHorizWs(orig, pos0: oi, hi: le)
        q < le && orig[q] == '@' && SynthCore.skipHorizWs(orig, pos0: SynthCore.scanIdentEnd(orig, pos0: q +% 1, hi: le), hi: le) >= le
    }

    private static fun emitCollapsedPwPair(_ orig: Span<u8>, _ exp: Span<u8>, ei: usize, ele: usize, enxt: usize, oi: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        let l2: usize = SynthCore.findByte(exp, from: enxt, hi: exp.count, ch: '\n')
        let p2: usize = SynthCore.skipHorizWs(exp, pos0: enxt, hi: l2)
        if !(p2 < l2 && (SynthCore.matchAt(exp, at: p2, hi: l2, b"pub var ") || SynthCore.matchAt(exp, at: p2, hi: l2, b"var "))) { return 0 }
        let twoLine: bool = DriverDerive.isPwTwoLineAt(orig, at: oi[0])
        if twoLine { SynthCore.pushSlice(exp, lo: ei, hi: enxt, &out, &pos) }
        else { SynthCore.pushSlice(exp, lo: ei, hi: ele, &out, &pos)
            SynthCore.pushBytes(b" ; ", &out, &pos) }
        let cNext: usize = DriverDerive.collapseGetSetAt(exp, i: twoLine ? enxt : p2, le: l2, &out, &pos)
        let after: usize = cNext > 0 ? cNext : (l2 < exp.count ? (l2 +% 1) : l2)
        if cNext == 0 { SynthCore.pushSlice(exp, lo: twoLine ? enxt : p2, hi: after, &out, &pos) }
        oi[0] = DriverDerive.advanceOrigLine(orig, at: oi[0])
        if twoLine { oi[0] = DriverDerive.advanceOrigLine(orig, at: oi[0]) }
        after
    }

    /// Re-aligns `PropertyWrapperSynth` output line-for-line with `orig` (preserving blank `@propertyWrapper` lines and compacting getter/setter pairs) for 0 line drift!
    pub static fun realignPropertyWrapperLines(_ orig: Span<u8>, _ exp: Span<u8>, out: inout Span<u8>) -> usize {
        var pos = Span<usize>(stack: 1)
        var oi = Span<usize>(stack: 1)
        var ei: usize = 0
        while ei < exp.count limit 262_144 {
            while oi[0] < orig.count limit 64 {
                let ole: usize = SynthCore.findByte(orig, from: oi[0], hi: orig.count, ch: '\n')
                let op: usize = SynthCore.skipHorizWs(orig, pos0: oi[0], hi: ole)
                if !(op < ole && SynthCore.matchAt(orig, at: op, hi: ole, b"@propertyWrapper")) { break }
                SynthCore.pushByte('\n', &out, &pos)
                oi[0] = ole < orig.count ? (ole +% 1) : orig.count
            }
            let ele: usize = SynthCore.findByte(exp, from: ei, hi: exp.count, ch: '\n')
            let enxt: usize = ele < exp.count ? (ele +% 1) : exp.count
            let ep: usize = SynthCore.skipHorizWs(exp, pos0: ei, hi: ele)
            let pwNext: usize = (ep < ele && SynthCore.matchAt(exp, at: ep, hi: ele, b"@ignored ") && enxt < exp.count)
                ? DriverDerive.emitCollapsedPwPair(orig, exp, ei: ei, ele: ele, enxt: enxt, &oi, &out, &pos)
                : 0
            if pwNext > 0 { ei = pwNext
                continue }
            SynthCore.pushSlice(exp, lo: ei, hi: enxt, &out, &pos)
            ei = enxt
            oi[0] = DriverDerive.advanceOrigLine(orig, at: oi[0])
        }
        pos[0]
    }

    private static fun expandSingleExprSugar(fi: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>) {
        let oc = srcMeta[fi *% 2] as usize
        if ExprCaptureSynth.containsCustomOpOrCapture(srcPool, off: oc, len: srcMeta[fi *% 2 +% 1] as usize) { DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: ExprCaptureSynth.expandSource(srcPool[oc..(oc +% (srcMeta[fi *% 2 +% 1] as usize))], &genBuf), &tail, &srcPool, &srcMeta) }
        let o0 = srcMeta[fi *% 2] as usize
        if ExprOpSynth.containsOpOrTrailingSugar(srcPool, off: o0, len: srcMeta[fi *% 2 +% 1] as usize) { DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: ExprOpSynth.expandSource(srcPool[o0..(o0 +% (srcMeta[fi *% 2 +% 1] as usize))], &genBuf), &tail, &srcPool, &srcMeta) }
        let o = srcMeta[fi *% 2] as usize
        if ExprSugarSynth.containsExprSugar(srcPool, off: o, len: srcMeta[fi *% 2 +% 1] as usize) { DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: ExprSugarSynth.expandSourceSeeded(srcPool[o..(o +% (srcMeta[fi *% 2 +% 1] as usize))], seed: fi *% 1000, &genBuf), &tail, &srcPool, &srcMeta) }
    }
    private static fun expandPropertyWrapperAligned(fi: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>) {
        let o = srcMeta[fi *% 2] as usize
        let origLen = srcMeta[fi *% 2 +% 1] as usize
        if !PropertyWrapperSynth.containsPropertyWrapper(srcPool, off: o, len: origLen) { return }
        let pLen: usize = PropertyWrapperSynth.expandSource(srcPool[o..(o +% origLen)], &genBuf)
        if pLen == 0 { return }
        var aligned = Span<u8>.allocate(count: pLen +% 1024)
        let aLen: usize = DriverDerive.realignPropertyWrapperLines(srcPool[o..(o +% origLen)], genBuf[0..pLen], &aligned)
        DriverDerive.replaceWithExpanded(fi: fi, aLen > 0 ? aligned : genBuf, expLen: aLen > 0 ? aLen : pLen, &tail, &srcPool, &srcMeta)
        aligned.deallocate()
    }
    private static fun expandTlsRelocated(fi: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>) {
        let o = srcMeta[fi *% 2] as usize
        let origLen = srcMeta[fi *% 2 +% 1] as usize
        if !TlsSynth.containsTlsDecl(srcPool, off: o, len: origLen) { return }
        let tLen: usize = TlsSynth.expandSource(srcPool[o..(o +% origLen)], &genBuf)
        if tLen == 0 { return }
        var reloc = Span<u8>.allocate(count: tLen +% 256)
        let rLen: usize = DriverDerive.relocateTlsStructsToEof(genBuf[0..tLen], &reloc)
        DriverDerive.replaceWithExpanded(fi: fi, rLen > 0 ? reloc : genBuf, expLen: rLen > 0 ? rLen : tLen, &tail, &srcPool, &srcMeta)
        reloc.deallocate()
    }
    private static fun expandPhase24Transforms(fi: usize, _ rbNames: Span<u8>, _ rbMeta: Span<u32>, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>) {
        DriverDerive.expandPropertyWrapperAligned(fi: fi, &tail, &srcPool, &srcMeta, &genBuf)
        let o1 = srcMeta[fi *% 2] as usize
        let l1 = srcMeta[fi *% 2 +% 1] as usize
        if rbMeta[160] > 0 && DriverDerive.hasAnyLineAttr(srcPool, sOff: o1, sLen: l1) { DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: ResultBuilderSynth.expandSourceWithExternals(srcPool[o1..(o1 +% l1)], rbNames, rbMeta, extCount: rbMeta[160] as usize, &genBuf), &tail, &srcPool, &srcMeta) }
        let o2 = srcMeta[fi *% 2] as usize
        if KeyPathTlsSynth.containsKeyPathOrTls(srcPool, off: o2, len: srcMeta[fi *% 2 +% 1] as usize) { DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: KeyPathTlsSynth.expandSource(srcPool[o2..(o2 +% (srcMeta[fi *% 2 +% 1] as usize))], &genBuf), &tail, &srcPool, &srcMeta) }
        DriverDerive.expandTlsRelocated(fi: fi, &tail, &srcPool, &srcMeta, &genBuf)
        let o3 = srcMeta[fi *% 2] as usize
        if DynamicSynth.containsDynamicAttr(srcPool, off: o3, len: srcMeta[fi *% 2 +% 1] as usize) { DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: DynamicSynth.expandSource(srcPool[o3..(o3 +% (srcMeta[fi *% 2 +% 1] as usize))], &genBuf), &tail, &srcPool, &srcMeta) }
        let o4 = srcMeta[fi *% 2] as usize
        if FfiExportSynth.containsExportAttr(srcPool, off: o4, len: srcMeta[fi *% 2 +% 1] as usize) { DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: FfiExportSynth.expandSource(srcPool[o4..(o4 +% (srcMeta[fi *% 2 +% 1] as usize))], &genBuf), &tail, &srcPool, &srcMeta) }
        DriverDerive.expandSingleExprSugar(fi: fi, &tail, &srcPool, &srcMeta, &genBuf)
    }
    private static fun runComptimeAssertPass(fi: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>, errOut: inout Span<u32>) -> bool {
        let sOff = srcMeta[fi *% 2] as usize
        let sLen = srcMeta[fi *% 2 +% 1] as usize
        if !ComptimeReflect.containsComptimeAssert(srcPool, off: sOff, len: sLen) { return true }
        var errLine = Span<u32>(stack: 4)
        let cLen: usize = ComptimeReflect.evaluateAndStripInUniverse(srcPool[sOff..(sOff +% sLen)], universe: srcPool[0..tail[0]], &genBuf, &errLine)
        if errLine[0] > 0 { errOut[0] = 2
            errOut[1] = errLine[0]
            errOut[2] = errLine[1]
            errOut[3] = errLine[2]
            return false }
        DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: cLen, &tail, &srcPool, &srcMeta)
        true
    }
    private static fun runMacroAndAssertPasses(fi: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>, errOut: inout Span<u32>) -> bool {
        let o1 = srcMeta[fi *% 2] as usize
        if ProcMacroSynth.containsProcMacro(srcPool, off: o1, len: srcMeta[fi *% 2 +% 1] as usize) { DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: ProcMacroSynth.expandSourceInUniverse(srcPool[o1..(o1 +% (srcMeta[fi *% 2 +% 1] as usize))], universe: srcPool[0..tail[0]], &genBuf), &tail, &srcPool, &srcMeta) }
        let o2 = srcMeta[fi *% 2] as usize
        if MacroExpand.containsMacroDecl(srcPool, off: o2, len: srcMeta[fi *% 2 +% 1] as usize) { DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: MacroExpand.expandSource(srcPool[o2..(o2 +% (srcMeta[fi *% 2 +% 1] as usize))], &genBuf), &tail, &srcPool, &srcMeta) }
        DriverDerive.runComptimeAssertPass(fi: fi, &tail, &srcPool, &srcMeta, &genBuf, &errOut)
    }
    private static fun expandSourceTransforms(modeCode: u32, fi: usize, _ rbNames: Span<u8>, _ rbMeta: Span<u32>, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>, genPos: inout Span<usize>, errOut: inout Span<u32>) -> bool {
        let sOff = srcMeta[fi *% 2] as usize
        let sLen = srcMeta[fi *% 2 +% 1] as usize
        if DriverDerive.hasAnyLineAttr(srcPool, sOff: sOff, sLen: sLen) {
            let badLine: u32 = ResultBuilderSynth.validateAttributesWithExternals(srcPool[sOff..(sOff +% sLen)], rbNames, rbMeta, extCount: rbMeta[160] as usize)
            if badLine > 0 { errOut[0] = 1
                errOut[1] = badLine
                return false }
        }
        if modeCode == 10 {
            DriverDerive.expandSingleExprSugar(fi: fi, &tail, &srcPool, &srcMeta, &genBuf)
            let lo = srcMeta[fi *% 2] as usize
            let ll = srcMeta[fi *% 2 +% 1] as usize
            if ExistentialSynth.containsAnyProtocol(srcPool, off: lo, len: ll) { DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: ExistentialSynth.expandSource(srcPool[lo..(lo +% ll)], &genBuf), &tail, &srcPool, &srcMeta) }
            return true
        }
        if modeCode == 108 && DocTestExtract.containsDocTest(srcPool, off: sOff, len: sLen) {
            genPos[0] = 0
            let _dn: usize = DocTestExtract.extractModule(srcPool[sOff..(sOff +% sLen)], &genBuf, &genPos)
            DriverDerive.appendExpanded(fi: fi, sOff: sOff, sLen: sLen, genBuf, gLen: genPos[0], &tail, &srcPool, &srcMeta)
        }
        if !DriverDerive.runMacroAndAssertPasses(fi: fi, &tail, &srcPool, &srcMeta, &genBuf, &errOut) { return false }
        DriverDerive.expandPhase24Transforms(fi: fi, rbNames, rbMeta, &tail, &srcPool, &srcMeta, &genBuf)
        true
    }
    private static fun expandExistentialUniverse(fileCount: usize, _ order: Span<u32>, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>) {
        let uniLen: usize = tail[0]
        if !ExistentialSynth.containsAnyProtocol(srcPool, off: 0, len: uniLen) { return }
        var anySpan = Span<usize>(stack: 128)
        var refMask = Span<u64>(stack: 1)
        let anyCnt: usize = ExistentialSynth.collectUniverseAnyInfo(srcPool[0..uniLen], &anySpan, &refMask)
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let exLen: usize = ExistentialSynth.expandSourceWithRefs(srcPool[(srcMeta[fi *% 2] as usize)..((srcMeta[fi *% 2] as usize) +% (srcMeta[fi *% 2 +% 1] as usize))], universe: srcPool[0..uniLen], anySpan, anyCnt: anyCnt, refMask: refMask[0], &genBuf)
            if exLen > 0 { DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: exLen, &tail, &srcPool, &srcMeta) }
        }
    }
    private static fun runTransformAndRescan(fi: usize, effMode: u32, fFlags: u32, _ rbNames: Span<u8>, _ rbMeta: Span<u32>, tail: inout Span<usize>, ctxBox: inout Span<u32>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>, genPos: inout Span<usize>, errOut: inout Span<u32>) -> u32 {
        if (fFlags & 1) == 0 { return fFlags }
        let prevOff: u32 = srcMeta[fi *% 2]
        if !DriverDerive.expandSourceTransforms(modeCode: effMode, fi: fi, rbNames, rbMeta, &tail, &srcPool, &srcMeta, &genBuf, &genPos, &errOut) { return 0x8000_0000 }
        if srcMeta[fi *% 2] == prevOff { return fFlags }
        let nf: u32 = DriverDerive.scanFileFlags(modeCode: effMode, srcPool, off: srcMeta[fi *% 2] as usize, len: srcMeta[fi *% 2 +% 1] as usize)
        ctxBox[0] |= nf
        nf
    }
    private static fun processFlaggedFiles(fileCount: usize, _ order: Span<u32>, _ fileFlags: Span<u8>, _ rbNames: Span<u8>, _ rbMeta: Span<u32>, tail: inout Span<usize>, ctxBox: inout Span<u32>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>, errOut: inout Span<u32>) -> bool {
        let modeCode: u32 = ctxBox[1]
        let needParser: bool = (ctxBox[0] & 3) != 0 && modeCode != 10
        var toks = Span<u64>.allocate(count: needParser ? 65_536 : 1)
        var scratch = Span<u8>.allocate(count: needParser ? 16_384 : 1)
        var ast = Span<u32>.allocate(count: needParser ? 131_072 : 1)
        var extra = Span<u32>.allocate(count: needParser ? 131_072 : 1)
        var st = Span<u32>(stack: 16)
        var genPos = Span<usize>(stack: 1)
        var ok = true
        for idx in 0..fileCount {
            if fileFlags[idx] == 0 { continue }
            let fi = order[idx] as usize
            let fFlags: u32 = DriverDerive.runTransformAndRescan(fi: fi, effMode: DriverDerive.effectiveFileMode(modeCode: modeCode, idx: idx, fileCount: fileCount), fFlags: fileFlags[idx] as u32, rbNames, rbMeta, &tail, &ctxBox, &srcPool, &srcMeta, &genBuf, &genPos, &errOut)
            if (fFlags & 0x8000_0000) != 0 { ok = false
                break }
            if (fFlags & 2) == 0 || modeCode == 10 { continue }
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            if !DriverDerive.expandOneFile(srcPool[sOff..(sOff +% sLen)], &genBuf, &genPos, &toks, &scratch, &ast, &extra, &st, &errOut) { ok = false
                break }
            DriverDerive.appendExpanded(fi: fi, sOff: sOff, sLen: sLen, genBuf, gLen: genPos[0], &tail, &srcPool, &srcMeta)
        }
        toks.deallocate()
        scratch.deallocate()
        ast.deallocate()
        extra.deallocate()
        ok
    }
    /// Pure zero-POSIX multi-file expansion engine shared by CLI `expandEligibleFiles` and `DriverFrontend.expandAll` (`wasm32`-clean!).
    pub static fun expandEligibleInPool(modeCode: u32, fileCount: usize, _ order: Span<u32>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, errOut: inout Span<u32>) -> bool {
        errOut[0] = 0
        if (!DriverDerive.shouldAutoExpand(modeCode: modeCode) && modeCode != 10) || fileCount == 0 { return true }
        var fileFlags = Span<u8>.allocate(count: fileCount)
        let anyFlags: u32 = DriverDerive.preScanAllFiles(modeCode: modeCode, fileCount: fileCount, order, srcPool, srcMeta, &fileFlags)
        if anyFlags == 0 { fileFlags.deallocate()
            return true }
        var rbNames = Span<u8>(stack: 1024)
        var rbMeta = Span<u32>(stack: 161)
        ResultBuilderSynth.collectUniverseBuilders(fileCount: fileCount, order, srcPool, srcMeta, &rbNames, &rbMeta)
        var tail = Span<usize>(stack: 1)
        tail[0] = DriverDerive.findPoolTail(fileCount: fileCount, order, srcMeta)
        var ctxBox = Span<u32>(stack: 2)
        ctxBox[0] = anyFlags
        ctxBox[1] = modeCode
        var genBuf = Span<u8>.allocate(count: 65_536)
        let ok: bool = DriverDerive.processFlaggedFiles(fileCount: fileCount, order, fileFlags, rbNames, rbMeta, &tail, &ctxBox, &srcPool, &srcMeta, &genBuf, &errOut)
        if ok && modeCode != 10 && (ctxBox[0] & 4) != 0 { DriverDerive.expandExistentialUniverse(fileCount: fileCount, order, &tail, &srcPool, &srcMeta, &genBuf) }
        genBuf.deallocate()
        fileFlags.deallocate()
        ok
    }
    /// Auto-expands all macros, `#assert`, `@propertyWrapper`, `@threadLocal`, `@export`, `any P`, and `@derive` in `srcPool`; returns `false` on error.
    pub static fun expandEligibleFiles(modeCode: u32, fileCount: usize, _ order: Span<u32>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>) -> bool {
        var errOut = Span<u32>(stack: 4)
        let ok: bool = DriverDerive.expandEligibleInPool(modeCode: modeCode, fileCount: fileCount, order, &srcPool, &srcMeta, &errOut)
        if !ok {
            if errOut[0] == 1 { DriverDerive.writeStderrStr("al attr: unknown or invalid @attribute\n", len: 39) }
            else if errOut[0] == 2 { DriverDerive.writeStderrStr("al reflect: #assert(...) failed at compile time\n", len: 48) }
            else if errOut[0] == 3 { DriverDerive.writeStderrStr("al derive: Codable/Observable/@packed synthesis error\n", len: 54) }
        }
        ok
    }
}
test "DriverDerive fast pre-scan skips clean/@trustedBoundary files, expands @derive, and rejects @bogus_attr" {
    expect(DriverDerive.shouldAutoExpand(modeCode: 6) && DriverDerive.shouldAutoExpand(modeCode: 11) && DriverDerive.shouldAutoExpand(modeCode: 16) && !DriverDerive.shouldAutoExpand(modeCode: 10) && !DriverDerive.shouldAutoExpand(modeCode: 18))
    let clean: Span<u8> = b"mod m\n@inline(always)\n@budget(maxTraps: 0)\n@trustedBoundary(\"posix\")\npub fun add(_ a: u64, _ b: u64) -> u64 { a +% b }\n"
    expect(DriverDerive.scanFileFlags(modeCode: 6, clean, off: 0, len: clean.count) == 0 && SynthCore.validateAttributes(clean) == 0)
    expect(SynthCore.validateAttributes(b"mod m\n@trustedBoundary(\"posix\")\n@bogus_attr\npub fun f() {}\n") == 3 && SynthCore.validateAttributes(b"mod m\n@trusted_boundary(\"posix\")\npub fun f() {}\n") == 2)
    expect((DriverDerive.scanFileFlags(modeCode: 6, b"mod m\npub struct P: Equatable { pub let x: i64 }\n", off: 0, len: 47) & 2) != 0)
    expect((DriverDerive.scanFileFlags(modeCode: 6, b"mod m\n@propertyWrapper\npub struct W { pub var wrappedValue: i64 }\n", off: 0, len: 66) & 1) != 0)
    let src: Span<u8> = b"mod m\n@derive(Observable)\npub struct S {\n    pub var x: u64\n}\n"
    var pool = Span<u8>(stack: 4096)
    for i in 0..src.count { pool[i] = src[i] }
    var meta = Span<u32>(stack: 4)
    meta[1] = src.count as u32
    var order = Span<u32>(stack: 2)
    expect(DriverDerive.containsDeriveAttr(src, off: 0, len: src.count) && DriverDerive.expandEligibleFiles(modeCode: 11, fileCount: 1, order, &pool, &meta) && (meta[1] as usize) > src.count +% 150)
}
