/// Automatic Inline Protocol Synthesis & `@derive(Codable, Observable)` Expansion Pass.
///
/// Runs zero-overhead byte pre-scans on loaded source files during compile/check/verify/test/run modes
/// and appends synthesized `extend <Type>` methods directly into `srcPool` (protocol synthesis for
/// `Equatable`, `Hashable`, `CaseIterable`, `RawRepresentable`, `OptionSet`; macro `@derive` ONLY for
/// `Codable` and `Observable`). Fails closed on invalid attributes, duplicate `@field(N)`, or `> 64` observable fields.
mod compiler.driver.al_derive

use compiler.ast.parse_mod
use compiler.driver.al_diag_emit
use compiler.driver.al_fs
use compiler.emit.attr_synth
use compiler.emit.codable_synth
use compiler.emit.doctest_extract
use compiler.emit.dynamic_synth
use compiler.emit.existential_synth
use compiler.emit.expr_sugar_synth
use compiler.emit.ffi_export_synth
use compiler.emit.keypath_tls_synth
use compiler.emit.macro_expand
use compiler.emit.observable_synth
use compiler.emit.proc_macro_synth
use compiler.emit.property_wrapper_synth
use compiler.emit.result_builder_synth
use compiler.emit.synth_core
use compiler.emit.tls_synth
use compiler.emit.value_derive_synth
use compiler.lexer.lexer
use compiler.verify.comptime_reflect

pub struct DriverDerive {
    /// Returns `true` when `modeCode` executes semantic checking/verification/codegen/test/run/expand (not format/lint/doc).
    pub static fun shouldAutoExpand(modeCode: u32) -> bool {
        (modeCode >= 2 && modeCode <= 9) || modeCode == 11 || modeCode == 16 || modeCode == 108
    }

    private static fun matchDeriveAt(_ src: Span<u8>, at pos: usize) -> bool { SynthCore.matchAt(src, at: pos, hi: src.count, b"@derive(") }

    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` contains ASCII `@derive(`.
    pub static fun containsDeriveAttr(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 8 || off > src.count || len > src.count -% off { return false }
        let lim: usize = off +% len -% 7
        for i in off..lim {
            if src[i] == '@' && DriverDerive.matchDeriveAt(src, at: i) { return true }
        }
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
        for i in 0..lim {
            if src[i] == pat[0] && SynthCore.matchAt(src, at: i, hi: src.count, pat) { return true }
        }
        false
    }

    private static fun expandOneFile(
        _ fSrc: Span<u8>, genBuf: inout Span<u8>, genPos: inout Span<usize>,
        toks: inout Span<u64>, scratch: inout Span<u8>, ast: inout Span<u32>, extra: inout Span<u32>, st: inout Span<u32>
    ) -> bool {
        genPos[0] = 0
        let tn: usize = al_lex_tokenize(fSrc, &toks, &scratch)
        let root: u32 = AstModParser.parseModule(fSrc, toks[0..tn], &ast, &extra, &st)
        if root == 0 || st[3] != 0 { return true }
        var cStats = Span<u32>(stack: 2)
        var oStats = Span<u32>(stack: 2)
        var vStats = Span<u32>(stack: 2)
        ValueDeriveSynth.synthesizeModule(fSrc, toks[0..tn], ast, extra, moduleRoot: root, wantEq: true, wantHash: true, &genBuf, &genPos, &vStats)
        CodableSynth.synthesizeModule(fSrc, toks[0..tn], ast, extra, moduleRoot: root, &genBuf, &genPos, &cStats)
        if !DriverDerive.hasSubstr(fSrc, b"fun trackedFieldCount(") {
            ObservableSynth.synthesizeModule(fSrc, toks[0..tn], ast, extra, moduleRoot: root, &genBuf, &genPos, &oStats)
        }
        AttrSynth.synthesizeModule(fSrc, &genBuf, &genPos)
        if cStats[1] != 0 || oStats[1] != 0 {
            DriverFS.printStr("al derive: Codable/Observable synthesis error (duplicate @field(N), secret Codable field, or >64 tracked fields)\n")
            return false
        }
        true
    }
    private static fun hasAnyLineAttr(_ srcPool: Span<u8>, sOff: usize, sLen: usize) -> bool {
        if sLen < 2 || sOff > srcPool.count || sLen > srcPool.count -% sOff { return false }
        let end: usize = sOff +% sLen
        for i in sOff..end {
            if SynthCore.isAttrCandidateAt(srcPool, at: i, off: sOff) { return true }
        }
        false
    }
    private static fun isWordBefore(_ src: Span<u8>, at i: usize, off: usize) -> bool { i == off || !SynthCore.isIdentByte(src[i -% 1]) }
    private static fun isPreScanTriggerByte(_ b: u8) -> bool {
        let word: u64 = b < 64 ? 0x0400_9108_0000_0000 : 0x0810_2002_1000_0001
        b < 128 && ((word >> ((b & 63) as u64)) & 1) != 0
    }
    private static fun isTrustedBoundaryAttrAt(_ src: Span<u8>, at i: usize, end: usize) -> bool {
        i +% 17 <= end && (i +% 17 == end || !SynthCore.isIdentByte(src[i +% 17]))
            && SynthCore.matchAt(src, at: i, hi: end, b"@trusted_boundary")
    }
    private static fun isCompilerOnlyAttrAt(_ src: Span<u8>, at i: usize, end: usize) -> bool {
        if DriverDerive.isTrustedBoundaryAttrAt(src, at: i, end: end) { return true }
        if i +% 7 > end { return false }
        let atBoundary: bool = i +% 7 == end || !SynthCore.isIdentByte(src[i +% 7])
        atBoundary && (SynthCore.matchAt(src, at: i, hi: end, b"@inline") || SynthCore.matchAt(src, at: i, hi: end, b"@budget"))
    }

    private static fun matchesCodableOrObsAt(_ src: Span<u8>, at ts: usize, end: usize) -> bool {
        let c: u8 = src[ts]
        if c == 'C' { return SynthCore.matchAt(src, at: ts, hi: end, b"Codable") || SynthCore.matchAt(src, at: ts, hi: end, b"CaseIterable") }
        if c == 'E' { return SynthCore.matchAt(src, at: ts, hi: end, b"Encodable") || SynthCore.matchAt(src, at: ts, hi: end, b"Equatable") }
        if c == 'D' { return SynthCore.matchAt(src, at: ts, hi: end, b"Decodable") }
        false
    }

    private static fun matchesDeriveProtoAt(_ src: Span<u8>, at ts: usize, end: usize) -> bool {
        if ts >= end { return false }
        if DriverDerive.matchesCodableOrObsAt(src, at: ts, end: end) { return true }
        let c: u8 = src[ts]
        if c == 'O' { return SynthCore.matchAt(src, at: ts, hi: end, b"Observable") || SynthCore.matchAt(src, at: ts, hi: end, b"OptionSet") }
        if c == 'H' { return SynthCore.matchAt(src, at: ts, hi: end, b"Hashable") }
        c == 'R' && SynthCore.matchAt(src, at: ts, hi: end, b"RawRepresentable")
    }

    private static fun matchesExpandPunctAt(_ src: Span<u8>, at i: usize, end: usize) -> bool {
        let b: u8 = src[i]
        if b == '#' { return SynthCore.matchAt(src, at: i, hi: end, b"#assert(") || SynthCore.matchAt(src, at: i, hi: end, b"#macro") }
        if b == '{' { return SynthCore.matchAt(src, at: i, hi: end, b"{ [") || SynthCore.matchAt(src, at: i, hi: end, b"{[") }
        b == '(' && (SynthCore.matchAt(src, at: i, hi: end, b"(switch ") || SynthCore.matchAt(src, at: i, hi: end, b"(do {"))
    }

    private static fun matchesExpandAny(_ src: Span<u8>, at i: usize, off: usize, end: usize) -> bool {
        src[i] == 'a' && DriverDerive.isWordBefore(src, at: i, off: off) && i +% 4 < end
            && src[i +% 4] >= 'A' && src[i +% 4] <= 'Z' && SynthCore.matchAt(src, at: i, hi: end, b"any ")
    }

    private static fun matchesExpandKeywordAt(_ src: Span<u8>, at i: usize, off: usize, end: usize) -> bool {
        let b: u8 = src[i]
        if b == 'm' && DriverDerive.isWordBefore(src, at: i, off: off) { return SynthCore.matchAt(src, at: i, hi: end, b"macro ") }
        if b == 't' && DriverDerive.isWordBefore(src, at: i, off: off) { return SynthCore.matchAt(src, at: i, hi: end, b"threadlocal ") }
        b == '\\' && i +% 1 < end && src[i +% 1] >= 'A' && src[i +% 1] <= 'Z'
    }

    private static fun classifyAtSign(modeCode: u32, _ src: Span<u8>, at i: usize, off: usize, end: usize) -> u32 {
        if modeCode != 10 && i +% 8 <= end && DriverDerive.matchDeriveAt(src, at: i) { return 3 }
        if !SynthCore.isAttrCandidateAt(src, at: i, off: off) { return 0 }
        DriverDerive.isCompilerOnlyAttrAt(src, at: i, end: end) ? 0 : 1
    }

    private static fun classifyTriggerAt(modeCode: u32, _ src: Span<u8>, at i: usize, off: usize, end: usize) -> u32 {
        let b: u8 = src[i]
        if b == '@' { return DriverDerive.classifyAtSign(modeCode: modeCode, src, at: i, off: off, end: end) }
        if b == ':' || b == ',' {
            if modeCode == 10 { return 0 }
            let ts: usize = SynthCore.skipHorizWs(src, pos0: i +% 1, hi: end)
            return DriverDerive.matchesDeriveProtoAt(src, at: ts, end: end) ? 2 : 0
        }
        if DriverDerive.matchesExpandAny(src, at: i, off: off, end: end) { return 5 }
        (DriverDerive.matchesExpandPunctAt(src, at: i, end: end) || DriverDerive.matchesExpandKeywordAt(src, at: i, off: off, end: end)) ? 1 : 0
    }

    /// Single-pass branchless-dispatch pre-scan returning file expansion bitmask:
    /// `0` = skip file completely (~90% of files), `1` = source transform/attr/macro, `2` = derive/protocol synth, `4` = existential `any`.
    pub static fun scanFileFlags(modeCode: u32, _ src: Span<u8>, off: usize, len: usize) -> u32 {
        if len < 2 || off > src.count || len > src.count -% off { return 0 }
        let end: usize = off +% len
        var flags: u32 = 0
        var i: usize = off
        for i < end limit 262_144 {
            let b: u8 = src[i]
            if !DriverDerive.isPreScanTriggerByte(b) {
                i +%= 1
                continue
            }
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

    private static fun preScanAllFiles(
        modeCode: u32, fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, fileFlags: inout Span<u8>
    ) -> u32 {
        var anyFlags: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let f: u32 = DriverDerive.scanFileFlags(modeCode: modeCode, srcPool, off: srcMeta[fi *% 2] as usize, len: srcMeta[fi *% 2 +% 1] as usize)
            fileFlags[idx] = f as u8
            anyFlags |= f
        }
        anyFlags
    }

    private static fun replaceWithExpanded(
        fi: usize, _ expBuf: Span<u8>, expLen: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>
    ) {
        let curTail: usize = tail[0]
        if expLen == 0 || curTail +% expLen +% 1 >= srcPool.count { return }
        for i in 0..expLen { srcPool[curTail +% i] = expBuf[i] }
        srcMeta[fi *% 2] = curTail as u32
        srcMeta[fi *% 2 +% 1] = expLen as u32
        tail[0] = curTail +% expLen +% 1
    }

    private static fun appendExpanded(
        fi: usize, sOff: usize, sLen: usize, _ genBuf: Span<u8>, gLen: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>
    ) {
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

    private static fun expandDynExportAndWrapper(
        fi: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>
    ) {
        if DynamicSynth.containsDynamicAttr(srcPool, off: srcMeta[fi *% 2] as usize, len: srcMeta[fi *% 2 +% 1] as usize) {
            let o = srcMeta[fi *% 2] as usize
            DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: DynamicSynth.expandSource(srcPool[o..(o +% (srcMeta[fi *% 2 +% 1] as usize))], &genBuf), &tail, &srcPool, &srcMeta)
        }
        if FfiExportSynth.containsExportAttr(srcPool, off: srcMeta[fi *% 2] as usize, len: srcMeta[fi *% 2 +% 1] as usize) {
            let o = srcMeta[fi *% 2] as usize
            DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: FfiExportSynth.expandSource(srcPool[o..(o +% (srcMeta[fi *% 2 +% 1] as usize))], &genBuf), &tail, &srcPool, &srcMeta)
        }
        if PropertyWrapperSynth.containsPropertyWrapper(srcPool, off: srcMeta[fi *% 2] as usize, len: srcMeta[fi *% 2 +% 1] as usize) {
            let o = srcMeta[fi *% 2] as usize
            DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: PropertyWrapperSynth.expandSource(srcPool[o..(o +% (srcMeta[fi *% 2 +% 1] as usize))], &genBuf), &tail, &srcPool, &srcMeta)
        }
        if ExprSugarSynth.containsExprSugar(srcPool, off: srcMeta[fi *% 2] as usize, len: srcMeta[fi *% 2 +% 1] as usize) {
            let o = srcMeta[fi *% 2] as usize
            DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: ExprSugarSynth.expandSource(srcPool[o..(o +% (srcMeta[fi *% 2 +% 1] as usize))], &genBuf), &tail, &srcPool, &srcMeta)
        }
    }

    private static fun expandPhase24Transforms(
        fi: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>
    ) {
        if ResultBuilderSynth.containsResultBuilder(srcPool, off: srcMeta[fi *% 2] as usize, len: srcMeta[fi *% 2 +% 1] as usize) {
            let o = srcMeta[fi *% 2] as usize
            DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: ResultBuilderSynth.expandSource(srcPool[o..(o +% (srcMeta[fi *% 2 +% 1] as usize))], &genBuf), &tail, &srcPool, &srcMeta)
        }
        if KeyPathTlsSynth.containsKeyPathOrTls(srcPool, off: srcMeta[fi *% 2] as usize, len: srcMeta[fi *% 2 +% 1] as usize) {
            let o = srcMeta[fi *% 2] as usize
            DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: KeyPathTlsSynth.expandSource(srcPool[o..(o +% (srcMeta[fi *% 2 +% 1] as usize))], &genBuf), &tail, &srcPool, &srcMeta)
        }
        if TlsSynth.containsTlsDecl(srcPool, off: srcMeta[fi *% 2] as usize, len: srcMeta[fi *% 2 +% 1] as usize) {
            let o = srcMeta[fi *% 2] as usize
            DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: TlsSynth.expandSource(srcPool[o..(o +% (srcMeta[fi *% 2 +% 1] as usize))], &genBuf), &tail, &srcPool, &srcMeta)
        }
        DriverDerive.expandDynExportAndWrapper(fi: fi, &tail, &srcPool, &srcMeta, &genBuf)
    }

    private static fun runComptimeAssertPass(
        fi: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>
    ) -> bool {
        let sOff = srcMeta[fi *% 2] as usize
        let sLen = srcMeta[fi *% 2 +% 1] as usize
        if !ComptimeReflect.containsComptimeAssert(srcPool, off: sOff, len: sLen) { return true }
        var errLine = Span<u32>(stack: 4)
        let cLen: usize = ComptimeReflect.evaluateAndStripInUniverse(srcPool[sOff..(sOff +% sLen)], universe: srcPool[0..tail[0]], &genBuf, &errLine)
        if errLine[0] > 0 {
            DriverDiagEmit.printComptimeAssertFail(errLine)
            return false
        }
        DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: cLen, &tail, &srcPool, &srcMeta)
        true
    }

    private static fun runMacroAndAssertPasses(
        fi: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>
    ) -> bool {
        if ProcMacroSynth.containsProcMacro(srcPool, off: srcMeta[fi *% 2] as usize, len: srcMeta[fi *% 2 +% 1] as usize) {
            let o = srcMeta[fi *% 2] as usize
            DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: ProcMacroSynth.expandSourceInUniverse(srcPool[o..(o +% (srcMeta[fi *% 2 +% 1] as usize))], universe: srcPool[0..tail[0]], &genBuf), &tail, &srcPool, &srcMeta)
        }
        if MacroExpand.containsMacroDecl(srcPool, off: srcMeta[fi *% 2] as usize, len: srcMeta[fi *% 2 +% 1] as usize) {
            let o = srcMeta[fi *% 2] as usize
            DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: MacroExpand.expandSource(srcPool[o..(o +% (srcMeta[fi *% 2 +% 1] as usize))], &genBuf), &tail, &srcPool, &srcMeta)
        }
        DriverDerive.runComptimeAssertPass(fi: fi, &tail, &srcPool, &srcMeta, &genBuf)
    }

    private static fun expandLintMode(
        fi: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>
    ) {
        if ExprSugarSynth.containsExprSugar(srcPool, off: srcMeta[fi *% 2] as usize, len: srcMeta[fi *% 2 +% 1] as usize) {
            let o = srcMeta[fi *% 2] as usize
            DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: ExprSugarSynth.expandSource(srcPool[o..(o +% (srcMeta[fi *% 2 +% 1] as usize))], &genBuf), &tail, &srcPool, &srcMeta)
        }
        if ExistentialSynth.containsAnyProtocol(srcPool, off: srcMeta[fi *% 2] as usize, len: srcMeta[fi *% 2 +% 1] as usize) {
            let o = srcMeta[fi *% 2] as usize
            DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: ExistentialSynth.expandSource(srcPool[o..(o +% (srcMeta[fi *% 2 +% 1] as usize))], &genBuf), &tail, &srcPool, &srcMeta)
        }
    }

    private static fun nthLineStart(_ src: Span<u8>, from cur: usize, lineNum: u32) -> usize {
        var pos: usize = cur
        var ln: u32 = 1
        for pos < src.count && ln < lineNum limit 65_536 {
            let nl: usize = SynthCore.findByte(src, from: pos, hi: src.count, ch: '\n')
            pos = nl < src.count ? (nl +% 1) : src.count
            ln +%= 1
        }
        pos
    }

    private static fun isValidTrustedBoundaryLine(_ src: Span<u8>, lineStart: usize, lineEnd: usize) -> bool {
        let p: usize = SynthCore.skipHorizWs(src, pos0: lineStart, hi: lineEnd)
        if !DriverDerive.isTrustedBoundaryAttrAt(src, at: p, end: lineEnd) { return false }
        let after: usize = p +% 17
        if after < lineEnd && src[after] == '(' {
            return SynthCore.findByte(src, from: after +% 1, hi: lineEnd, ch: ')') < lineEnd
        }
        true
    }

    /// Validates `@attributes` via `SynthCore.validateAttributes`, permitting `@trusted_boundary` / `@trusted_boundary("...")`
    /// while preserving fail-closed rejection (with exact 1-based line number) for all unknown attributes.
    pub static fun validateAttributesAllowTrusted(_ src: Span<u8>) -> u32 {
        var cur: usize = 0
        var baseLine: u32 = 0
        for cur < src.count limit 256 {
            let rel: u32 = SynthCore.validateAttributes(src[cur..src.count])
            if rel == 0 { return 0 }
            let ls: usize = DriverDerive.nthLineStart(src, from: cur, lineNum: rel)
            let le: usize = SynthCore.findByte(src, from: ls, hi: src.count, ch: '\n')
            if !DriverDerive.isValidTrustedBoundaryLine(src, lineStart: ls, lineEnd: le) { return baseLine +% rel }
            cur = le < src.count ? (le +% 1) : src.count
            baseLine +%= rel
        }
        0
    }

    private static fun expandSourceTransforms(
        modeCode: u32, fi: usize, tail: inout Span<usize>,
        srcPool: inout Span<u8>, srcMeta: inout Span<u32>,
        genBuf: inout Span<u8>, genPos: inout Span<usize>
    ) -> bool {
        let sOff = srcMeta[fi *% 2] as usize
        let sLen = srcMeta[fi *% 2 +% 1] as usize
        if DriverDerive.hasAnyLineAttr(srcPool, sOff: sOff, sLen: sLen) {
            let badLine: u32 = DriverDerive.validateAttributesAllowTrusted(srcPool[sOff..(sOff +% sLen)])
            if badLine > 0 {
                DriverFS.printStr("al attr: unknown or invalid @attribute at line ")
                DriverFS.printU32(badLine)
                DriverFS.printStr("\n")
                return false
            }
        }
        if modeCode == 10 {
            DriverDerive.expandLintMode(fi: fi, &tail, &srcPool, &srcMeta, &genBuf)
            return true
        }
        if modeCode == 108 && DocTestExtract.containsDocTest(srcPool, off: sOff, len: sLen) {
            genPos[0] = 0
            let _dn: usize = DocTestExtract.extractModule(srcPool[sOff..(sOff +% sLen)], &genBuf, &genPos)
            DriverDerive.appendExpanded(fi: fi, sOff: sOff, sLen: sLen, genBuf, gLen: genPos[0], &tail, &srcPool, &srcMeta)
        }
        if !DriverDerive.runMacroAndAssertPasses(fi: fi, &tail, &srcPool, &srcMeta, &genBuf) { return false }
        DriverDerive.expandPhase24Transforms(fi: fi, &tail, &srcPool, &srcMeta, &genBuf)
        true
    }

    private static fun expandExistentialUniverse(
        fileCount: usize, _ order: Span<u32>, tail: inout Span<usize>,
        srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>
    ) {
        if !ExistentialSynth.containsAnyProtocol(srcPool, off: 0, len: tail[0]) { return }
        let uniLen: usize = tail[0]
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let exLen: usize = ExistentialSynth.expandSourceInUniverse(srcPool[(srcMeta[fi *% 2] as usize)..((srcMeta[fi *% 2] as usize) +% (srcMeta[fi *% 2 +% 1] as usize))], universe: srcPool[0..uniLen], &genBuf)
            if exLen > 0 { DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: exLen, &tail, &srcPool, &srcMeta) }
        }
    }

    private static fun runTransformAndRescan(
        modeCode: u32, fi: usize, fFlags: u32,
        tail: inout Span<usize>, anyFlagsBox: inout Span<u32>,
        srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>, genPos: inout Span<usize>
    ) -> u32 {
        if (fFlags & 1) == 0 { return fFlags }
        let prevOff: u32 = srcMeta[fi *% 2]
        if !DriverDerive.expandSourceTransforms(modeCode: modeCode, fi: fi, &tail, &srcPool, &srcMeta, &genBuf, &genPos) { return 0x8000_0000 }
        if srcMeta[fi *% 2] == prevOff { return fFlags }
        let nf: u32 = DriverDerive.scanFileFlags(modeCode: modeCode, srcPool, off: srcMeta[fi *% 2] as usize, len: srcMeta[fi *% 2 +% 1] as usize)
        anyFlagsBox[0] |= nf
        nf
    }

    private static fun processFlaggedFiles(
        modeCode: u32, fileCount: usize, _ order: Span<u32>, _ fileFlags: Span<u8>,
        tail: inout Span<usize>, anyFlagsBox: inout Span<u32>,
        srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>
    ) -> bool {
        let needParser: bool = (anyFlagsBox[0] & 3) != 0 && modeCode != 10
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
            let fFlags: u32 = DriverDerive.runTransformAndRescan(modeCode: modeCode, fi: fi, fFlags: fileFlags[idx] as u32, &tail, &anyFlagsBox, &srcPool, &srcMeta, &genBuf, &genPos)
            if (fFlags & 0x8000_0000) != 0 {
                ok = false
                break
            }
            if (fFlags & 2) == 0 || modeCode == 10 { continue }
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            if !DriverDerive.expandOneFile(srcPool[sOff..(sOff +% sLen)], &genBuf, &genPos, &toks, &scratch, &ast, &extra, &st) {
                ok = false
                break
            }
            DriverDerive.appendExpanded(fi: fi, sOff: sOff, sLen: sLen, genBuf, gLen: genPos[0], &tail, &srcPool, &srcMeta)
        }
        toks.deallocate()
        scratch.deallocate()
        ast.deallocate()
        extra.deallocate()
        ok
    }

    /// Auto-expands all macros, `#assert`, `@propertyWrapper`, `@threadLocal`, `@export`, and `@derive(6)` in `srcPool`; returns `false` on error.
    pub static fun expandEligibleFiles(
        modeCode: u32, fileCount: usize, _ order: Span<u32>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>
    ) -> bool {
        if (!DriverDerive.shouldAutoExpand(modeCode: modeCode) && modeCode != 10) || fileCount == 0 { return true }
        var fileFlags = Span<u8>.allocate(count: fileCount)
        let anyFlags: u32 = DriverDerive.preScanAllFiles(modeCode: modeCode, fileCount: fileCount, order, srcPool, srcMeta, &fileFlags)
        if anyFlags == 0 {
            fileFlags.deallocate()
            return true
        }
        var tail = Span<usize>(stack: 1)
        tail[0] = DriverDerive.findPoolTail(fileCount: fileCount, order, srcMeta)
        var anyFlagsBox = Span<u32>(stack: 1)
        anyFlagsBox[0] = anyFlags
        var genBuf = Span<u8>.allocate(count: 65_536)
        let ok: bool = DriverDerive.processFlaggedFiles(modeCode: modeCode, fileCount: fileCount, order, fileFlags, &tail, &anyFlagsBox, &srcPool, &srcMeta, &genBuf)
        if ok && modeCode != 10 && (anyFlagsBox[0] & 4) != 0 {
            DriverDerive.expandExistentialUniverse(fileCount: fileCount, order, &tail, &srcPool, &srcMeta, &genBuf)
        }
        genBuf.deallocate()
        fileFlags.deallocate()
        ok
    }
}

test "DriverDerive fast pre-scan skips clean/@trusted_boundary files, expands @derive, and rejects @bogus_attr" {
    expect(DriverDerive.shouldAutoExpand(modeCode: 6) && DriverDerive.shouldAutoExpand(modeCode: 11) && DriverDerive.shouldAutoExpand(modeCode: 16))
    expect(!DriverDerive.shouldAutoExpand(modeCode: 10) && !DriverDerive.shouldAutoExpand(modeCode: 18))
    let clean: Span<u8> = b"mod m\n@inline(always)\n@budget(maxTraps: 0)\n@trusted_boundary(\"posix\")\npub fun add(_ a: u64, _ b: u64) -> u64 { a +% b }\n"
    expect(DriverDerive.scanFileFlags(modeCode: 6, clean, off: 0, len: clean.count) == 0)
    expect(DriverDerive.validateAttributesAllowTrusted(clean) == 0)
    let bogusAfter: Span<u8> = b"mod m\n@trusted_boundary(\"posix\")\n@bogus_attr\npub fun f() {}\n"
    expect(DriverDerive.validateAttributesAllowTrusted(bogusAfter) == 3)
    expect((DriverDerive.scanFileFlags(modeCode: 6, b"mod m\npub struct P: Equatable { pub let x: i64 }\n", off: 0, len: 47) & 2) != 0)
    expect((DriverDerive.scanFileFlags(modeCode: 6, b"mod m\n@propertyWrapper\npub struct W { pub var wrappedValue: i64 }\n", off: 0, len: 66) & 1) != 0)
    let src: Span<u8> = b"mod m\n@derive(Observable)\npub struct S {\n    pub var x: u64\n}\n"
    expect(DriverDerive.containsDeriveAttr(src, off: 0, len: src.count))
    var pool = Span<u8>(stack: 4096)
    for i in 0..src.count { pool[i] = src[i] }
    var meta = Span<u32>(stack: 4)
    meta[0] = 0
    meta[1] = src.count as u32
    var order = Span<u32>(stack: 2)
    order[0] = 0
    expect(DriverDerive.expandEligibleFiles(modeCode: 11, fileCount: 1, order, &pool, &meta))
    expect((meta[1] as usize) > src.count +% 150)
}
