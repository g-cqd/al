/// Automatic Inline Protocol Synthesis & `@derive(Codable, Observable)` Expansion Pass.
///
/// Runs zero-overhead byte pre-scans on loaded source files during compile/check/verify/test/run modes
/// and appends synthesized `extend <Type>` methods directly into `srcPool` (protocol synthesis for
/// `Equatable`, `Hashable`, `CaseIterable`, `RawRepresentable`, `OptionSet`; macro `@derive` ONLY for
/// `Codable` and `Observable`). Fails closed on invalid attributes, duplicate `@field(N)`, or `> 64` observable fields.
mod compiler.driver.al_derive

use compiler.ast.parse_mod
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

    private static fun matchDeriveAt(_ src: Span<u8>, at pos: usize) -> bool {
        let pat: Span<u8> = b"@derive("
        for j in 0..8 {
            if src[pos +% j] != pat[j] {
                return false
            }
        }
        true
    }

    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` contains ASCII `@derive(`.
    pub static fun containsDeriveAttr(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 8 || off > src.count || len > src.count -% off {
            return false
        }
        let lim: usize = off +% len -% 7
        for i in off..lim {
            if src[i] == '@' && DriverDerive.matchDeriveAt(src, at: i) {
                return true
            }
        }
        false
    }

    private static fun findPoolTail(fileCount: usize, _ order: Span<u32>, _ srcMeta: Span<u32>) -> usize {
        var tail: usize = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let end: usize = (srcMeta[fi *% 2] as usize) +% (srcMeta[fi *% 2 +% 1] as usize)
            if end > tail {
                tail = end
            }
        }
        tail
    }

    private static fun hasSubstr(_ src: Span<u8>, _ pat: Span<u8>) -> bool {
        if pat.count == 0 || src.count < pat.count {
            return false
        }
        let lim: usize = src.count -% pat.count +% 1
        for i in 0..lim {
            if src[i] != pat[0] {
                continue
            }
            var ok = true
            for j in 1..pat.count {
                if src[i +% j] != pat[j] {
                    ok = false
                    break
                }
            }
            if ok {
                return true
            }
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
        if root == 0 || st[3] != 0 {
            return true
        }
        var cStats = Span<u32>(stack: 2)
        var oStats = Span<u32>(stack: 2)
        var vStats = Span<u32>(stack: 2)
        let wantEq: bool = true
        let wantHash: bool = true
        ValueDeriveSynth.synthesizeModule(fSrc, toks[0..tn], ast, extra, moduleRoot: root, wantEq: wantEq, wantHash: wantHash, &genBuf, &genPos, &vStats)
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
        if sLen < 2 || sOff > srcPool.count || sLen > srcPool.count -% sOff {
            return false
        }
        let end: usize = sOff +% sLen
        for i in sOff..end {
            if SynthCore.isAttrCandidateAt(srcPool, at: i, off: sOff) {
                return true
            }
        }
        false
    }

    private static fun isWordBefore(_ src: Span<u8>, at i: usize, off: usize) -> bool { i == off || !SynthCore.isIdentByte(src[i -% 1]) }

    private static fun matchesExpandPunctAt(_ src: Span<u8>, at i: usize, end: usize) -> bool {
        let b: u8 = src[i]
        if b == '#' {
            return SynthCore.matchAt(src, at: i, hi: end, b"#assert(")
        }
        if b == '{' {
            return SynthCore.matchAt(src, at: i, hi: end, b"{ [") || SynthCore.matchAt(src, at: i, hi: end, b"{[")
        }
        b == '(' && (SynthCore.matchAt(src, at: i, hi: end, b"(switch ") || SynthCore.matchAt(src, at: i, hi: end, b"(do {"))
    }

    private static fun matchesExpandAnyOrKp(_ src: Span<u8>, at i: usize, off: usize, end: usize) -> bool {
        let b: u8 = src[i]
        if b == 'a' && DriverDerive.isWordBefore(src, at: i, off: off) && i +% 4 < end {
            let c: u8 = src[i +% 4]
            return c >= 'A' && c <= 'Z' && SynthCore.matchAt(src, at: i, hi: end, b"any ")
        }
        b == '\\' && i +% 1 < end && src[i +% 1] >= 'A' && src[i +% 1] <= 'Z'
    }

    private static fun matchesExpandKeywordAt(_ src: Span<u8>, at i: usize, off: usize, end: usize) -> bool {
        let b: u8 = src[i]
        if b == 'm' && DriverDerive.isWordBefore(src, at: i, off: off) {
            return SynthCore.matchAt(src, at: i, hi: end, b"macro ")
        }
        if b == 't' && DriverDerive.isWordBefore(src, at: i, off: off) {
            return SynthCore.matchAt(src, at: i, hi: end, b"threadlocal ")
        }
        DriverDerive.matchesExpandAnyOrKp(src, at: i, off: off, end: end)
    }

    private static fun matchesExpandAt(_ src: Span<u8>, at i: usize, off: usize, end: usize) -> bool {
        if SynthCore.isAttrCandidateAt(src, at: i, off: off) {
            return true
        }
        DriverDerive.matchesExpandPunctAt(src, at: i, end: end) || DriverDerive.matchesExpandKeywordAt(src, at: i, off: off, end: end)
    }

    private static fun scanFileNeedsExpand(modeCode: u32, _ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 2 || off > src.count || len > src.count -% off {
            return false
        }
        let end: usize = off +% len
        var i: usize = off
        for i < end limit 262_144 {
            if src[i] == '/' && i +% 1 < end && src[i +% 1] == '/' {
                if modeCode == 108 && SynthCore.matchAt(src, at: i, hi: end, b"/// ```al") {
                    return true
                }
                i = SynthCore.findByte(src, from: i, hi: end, ch: '\n') +% 1
                continue
            }
            if DriverDerive.matchesExpandAt(src, at: i, off: off, end: end) {
                return true
            }
            i +%= 1
        }
        false
    }

    private static fun hasAnyDeriveOrMacro(modeCode: u32, fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>) -> bool {
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            if DriverDerive.scanFileNeedsExpand(modeCode: modeCode, srcPool, off: sOff, len: sLen)
                || (modeCode != 10 && (ValueDeriveSynth.containsAutoProtoConformance(srcPool, off: sOff, len: sLen) || AttrSynth.containsSynthAttr(srcPool, off: sOff, len: sLen) || CodableSynth.containsCodableConformance(srcPool, off: sOff, len: sLen))) { return true }
        }
        false
    }

    private static fun replaceWithExpanded(
        fi: usize, _ expBuf: Span<u8>, expLen: usize,
        tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>
    ) {
        let curTail: usize = tail[0]
        if expLen == 0 || curTail +% expLen +% 1 >= srcPool.count {
            return
        }
        for i in 0..expLen {
            srcPool[curTail +% i] = expBuf[i]
        }
        srcMeta[fi *% 2] = curTail as u32
        srcMeta[fi *% 2 +% 1] = expLen as u32
        tail[0] = curTail +% expLen +% 1
    }

    private static fun appendExpanded(
        fi: usize, sOff: usize, sLen: usize, _ genBuf: Span<u8>, gLen: usize,
        tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>
    ) {
        let curTail: usize = tail[0]
        if gLen == 0 || curTail +% sLen +% gLen +% 2 > srcPool.count {
            return
        }
        for k in 0..sLen {
            srcPool[curTail +% k] = srcPool[sOff +% k]
        }
        let afterOrig: usize = curTail +% sLen
        srcPool[afterOrig] = '\n'
        for k in 0..gLen {
            srcPool[afterOrig +% 1 +% k] = genBuf[k]
        }
        srcMeta[fi *% 2] = curTail as u32
        srcMeta[fi *% 2 +% 1] = (sLen +% 1 +% gLen) as u32
        tail[0] = afterOrig +% 1 +% gLen
    }

    private static fun expandDynExportAndWrapper(
        fi: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>
    ) {
        var sOff = srcMeta[fi *% 2] as usize
        var sLen = srcMeta[fi *% 2 +% 1] as usize
        if DynamicSynth.containsDynamicAttr(srcPool, off: sOff, len: sLen) {
            let dLen: usize = DynamicSynth.expandSource(srcPool[sOff..(sOff +% sLen)], &genBuf)
            if dLen > 0 {
                DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: dLen, &tail, &srcPool, &srcMeta)
                sOff = srcMeta[fi *% 2] as usize
                sLen = srcMeta[fi *% 2 +% 1] as usize
            }
        }
        if FfiExportSynth.containsExportAttr(srcPool, off: sOff, len: sLen) {
            let eLen: usize = FfiExportSynth.expandSource(srcPool[sOff..(sOff +% sLen)], &genBuf)
            if eLen > 0 {
                DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: eLen, &tail, &srcPool, &srcMeta)
                sOff = srcMeta[fi *% 2] as usize
                sLen = srcMeta[fi *% 2 +% 1] as usize
            }
        }
        if PropertyWrapperSynth.containsPropertyWrapper(srcPool, off: sOff, len: sLen) {
            let pwLen: usize = PropertyWrapperSynth.expandSource(srcPool[sOff..(sOff +% sLen)], &genBuf)
            if pwLen > 0 {
                DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: pwLen, &tail, &srcPool, &srcMeta)
                sOff = srcMeta[fi *% 2] as usize
                sLen = srcMeta[fi *% 2 +% 1] as usize
            }
        }
        if ExprSugarSynth.containsExprSugar(srcPool, off: sOff, len: sLen) {
            let esLen: usize = ExprSugarSynth.expandSource(srcPool[sOff..(sOff +% sLen)], &genBuf)
            if esLen > 0 {
                DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: esLen, &tail, &srcPool, &srcMeta)
            }
        }
    }

    private static fun expandPhase24Transforms(
        fi: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>
    ) {
        var sOff = srcMeta[fi *% 2] as usize
        var sLen = srcMeta[fi *% 2 +% 1] as usize
        if ResultBuilderSynth.containsResultBuilder(srcPool, off: sOff, len: sLen) {
            let rLen: usize = ResultBuilderSynth.expandSource(srcPool[sOff..(sOff +% sLen)], &genBuf)
            if rLen > 0 {
                DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: rLen, &tail, &srcPool, &srcMeta)
                sOff = srcMeta[fi *% 2] as usize
                sLen = srcMeta[fi *% 2 +% 1] as usize
            }
        }
        if KeyPathTlsSynth.containsKeyPathOrTls(srcPool, off: sOff, len: sLen) {
            let kLen: usize = KeyPathTlsSynth.expandSource(srcPool[sOff..(sOff +% sLen)], &genBuf)
            if kLen > 0 {
                DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: kLen, &tail, &srcPool, &srcMeta)
                sOff = srcMeta[fi *% 2] as usize
                sLen = srcMeta[fi *% 2 +% 1] as usize
            }
        }
        if TlsSynth.containsTlsDecl(srcPool, off: sOff, len: sLen) {
            let tLen: usize = TlsSynth.expandSource(srcPool[sOff..(sOff +% sLen)], &genBuf)
            if tLen > 0 {
                DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: tLen, &tail, &srcPool, &srcMeta)
            }
        }
        DriverDerive.expandDynExportAndWrapper(fi: fi, &tail, &srcPool, &srcMeta, &genBuf)
    }

    private static fun runComptimeAssertPass(
        fi: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>
    ) -> bool {
        let sOff = srcMeta[fi *% 2] as usize
        let sLen = srcMeta[fi *% 2 +% 1] as usize
        if !ComptimeReflect.containsComptimeAssert(srcPool, off: sOff, len: sLen) {
            return true
        }
        var errLine = Span<u32>(stack: 1)
        let cLen: usize = ComptimeReflect.evaluateAndStripInUniverse(srcPool[sOff..(sOff +% sLen)], universe: srcPool[0..tail[0]], &genBuf, &errLine)
        if errLine[0] > 0 {
            DriverFS.printStr("al comptime: #assert failed at line ")
            DriverFS.printU32(errLine[0])
            DriverFS.printStr("\n")
            return false
        }
        if cLen > 0 {
            DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: cLen, &tail, &srcPool, &srcMeta)
        }
        true
    }

    private static fun runMacroAndAssertPasses(
        fi: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>
    ) -> bool {
        var sOff = srcMeta[fi *% 2] as usize
        var sLen = srcMeta[fi *% 2 +% 1] as usize
        if ProcMacroSynth.containsProcMacro(srcPool, off: sOff, len: sLen) {
            let pLen: usize = ProcMacroSynth.expandSourceInUniverse(srcPool[sOff..(sOff +% sLen)], universe: srcPool[0..tail[0]], &genBuf)
            if pLen > 0 {
                DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: pLen, &tail, &srcPool, &srcMeta)
                sOff = srcMeta[fi *% 2] as usize
                sLen = srcMeta[fi *% 2 +% 1] as usize
            }
        }
        if MacroExpand.containsMacroDecl(srcPool, off: sOff, len: sLen) {
            let mLen: usize = MacroExpand.expandSource(srcPool[sOff..(sOff +% sLen)], &genBuf)
            if mLen > 0 {
                DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: mLen, &tail, &srcPool, &srcMeta)
            }
        }
        DriverDerive.runComptimeAssertPass(fi: fi, &tail, &srcPool, &srcMeta, &genBuf)
    }

    private static fun expandLintMode(
        fi: usize, tail: inout Span<usize>, srcPool: inout Span<u8>, srcMeta: inout Span<u32>, genBuf: inout Span<u8>
    ) {
        var sOff = srcMeta[fi *% 2] as usize
        var sLen = srcMeta[fi *% 2 +% 1] as usize
        if ExprSugarSynth.containsExprSugar(srcPool, off: sOff, len: sLen) {
            let esLen: usize = ExprSugarSynth.expandSource(srcPool[sOff..(sOff +% sLen)], &genBuf)
            if esLen > 0 {
                DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: esLen, &tail, &srcPool, &srcMeta)
                sOff = srcMeta[fi *% 2] as usize
                sLen = srcMeta[fi *% 2 +% 1] as usize
            }
        }
        if ExistentialSynth.containsAnyProtocol(srcPool, off: sOff, len: sLen) {
            let exLen: usize = ExistentialSynth.expandSource(srcPool[sOff..(sOff +% sLen)], &genBuf)
            if exLen > 0 {
                DriverDerive.replaceWithExpanded(fi: fi, genBuf, expLen: exLen, &tail, &srcPool, &srcMeta)
            }
        }
    }

    private static fun expandSourceTransforms(
        modeCode: u32, fi: usize, tail: inout Span<usize>,
        srcPool: inout Span<u8>, srcMeta: inout Span<u32>,
        genBuf: inout Span<u8>, genPos: inout Span<usize>
    ) -> bool {
        var sOff = srcMeta[fi *% 2] as usize
        var sLen = srcMeta[fi *% 2 +% 1] as usize
        if DriverDerive.hasAnyLineAttr(srcPool, sOff: sOff, sLen: sLen) {
            let badLine: u32 = SynthCore.validateAttributes(srcPool[sOff..(sOff +% sLen)])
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
            if genPos[0] > 0 {
                DriverDerive.appendExpanded(fi: fi, sOff: sOff, sLen: sLen, genBuf, gLen: genPos[0], &tail, &srcPool, &srcMeta)
            }
        }
        if !DriverDerive.runMacroAndAssertPasses(fi: fi, &tail, &srcPool, &srcMeta, &genBuf) {
            return false
        }
        DriverDerive.expandPhase24Transforms(fi: fi, &tail, &srcPool, &srcMeta, &genBuf)
        true
    }

    private static fun needsDeriveExpansion(modeCode: u32, _ srcPool: Span<u8>, sOff: usize, sLen: usize) -> bool {
        modeCode != 10 && (DriverDerive.containsDeriveAttr(srcPool, off: sOff, len: sLen) || AttrSynth.containsSynthAttr(srcPool, off: sOff, len: sLen) || ValueDeriveSynth.containsAutoProtoConformance(srcPool, off: sOff, len: sLen) || CodableSynth.containsCodableConformance(srcPool, off: sOff, len: sLen))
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

    /// Auto-expands all macros, `#assert`, `@propertyWrapper`, `@threadLocal`, `@export`, and `@derive(6)` in `srcPool`; returns `false` on error.
    pub static fun expandEligibleFiles(
        modeCode: u32, fileCount: usize, _ order: Span<u32>,
        srcPool: inout Span<u8>, srcMeta: inout Span<u32>
    ) -> bool {
        if (!DriverDerive.shouldAutoExpand(modeCode: modeCode) && modeCode != 10) || !DriverDerive.hasAnyDeriveOrMacro(modeCode: modeCode, fileCount: fileCount, order, srcPool, srcMeta) {
            return true
        }
        var tail = Span<usize>(stack: 1)
        tail[0] = DriverDerive.findPoolTail(fileCount: fileCount, order, srcMeta)
        var toks = Span<u64>.allocate(count: 65_536)
        var scratch = Span<u8>.allocate(count: 16_384)
        var ast = Span<u32>.allocate(count: 131_072)
        var extra = Span<u32>.allocate(count: 131_072)
        var genBuf = Span<u8>.allocate(count: 65_536)
        var st = Span<u32>(stack: 16)
        var genPos = Span<usize>(stack: 1)
        var ok = true
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff0 = srcMeta[fi *% 2] as usize
            let sLen0 = srcMeta[fi *% 2 +% 1] as usize
            if DriverDerive.scanFileNeedsExpand(modeCode: modeCode, srcPool, off: sOff0, len: sLen0) {
                if !DriverDerive.expandSourceTransforms(modeCode: modeCode, fi: fi, &tail, &srcPool, &srcMeta, &genBuf, &genPos) {
                    ok = false
                    break
                }
            }
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            if !DriverDerive.needsDeriveExpansion(modeCode: modeCode, srcPool, sOff: sOff, sLen: sLen) {
                continue
            }
            if !DriverDerive.expandOneFile(srcPool[sOff..(sOff +% sLen)], &genBuf, &genPos, &toks, &scratch, &ast, &extra, &st) {
                ok = false
                break
            }
            DriverDerive.appendExpanded(fi: fi, sOff: sOff, sLen: sLen, genBuf, gLen: genPos[0], &tail, &srcPool, &srcMeta)
        }
        if ok && modeCode != 10 {
            DriverDerive.expandExistentialUniverse(fileCount: fileCount, order, &tail, &srcPool, &srcMeta, &genBuf)
        }
        toks.deallocate()
        scratch.deallocate()
        ast.deallocate()
        extra.deallocate()
        genBuf.deallocate()
        ok
    }
}

test "DriverDerive pre-scans @derive( and expands @derive(Observable) inline into srcPool" {
    expect(DriverDerive.shouldAutoExpand(modeCode: 6) && DriverDerive.shouldAutoExpand(modeCode: 11) && DriverDerive.shouldAutoExpand(modeCode: 16))
    expect(!DriverDerive.shouldAutoExpand(modeCode: 10) && !DriverDerive.shouldAutoExpand(modeCode: 18))
    let src: Span<u8> = b"mod m\n@derive(Observable)\npub struct S {\n    pub var x: u64\n}\n"
    expect(DriverDerive.containsDeriveAttr(src, off: 0, len: src.count))
    var pool = Span<u8>(stack: 4096)
    for i in 0..src.count {
        pool[i] = src[i]
    }
    var meta = Span<u32>(stack: 4)
    meta[0] = 0
    meta[1] = src.count as u32
    var order = Span<u32>(stack: 2)
    order[0] = 0
    expect(DriverDerive.expandEligibleFiles(modeCode: 11, fileCount: 1, order, &pool, &meta))
    expect((meta[1] as usize) > src.count +% 150)
}
