/// `al` Executable Documentation, Synced Snippets & `FABI` Doc-Parameter Drift Driver (`QAL-P1-3`).
/// Powers `al doc --verify|--sync|--sync-check <file|dir>` and `DriverDocVerify.checkDocParamSync`.
mod compiler.driver.al_docverify

use compiler.driver.al_fs
use compiler.driver.al_llvm_link
use compiler.driver.al_paths
use compiler.emit.doctest_extract
use compiler.emit.md_doctest

extern "C" {
    fun opendir(_ path: Str) -> Str
    fun readdir(_ dir: Str) -> Str
    fun closedir(_ dir: Str) -> i32
    fun unlink(_ path: Str) -> i32
}

/// `al` CLI runner for `al doc --verify|--sync|--sync-check` and `FABI` doc-parameter drift checking.
pub struct DriverDocVerify {
    private static fun endsWith(_ s: Str, _ suffix: Str) -> bool {
        let sl: usize = DriverFS.strLength(s)
        let pl: usize = DriverFS.strLength(suffix)
        if pl > sl { return false }
        let sp: *u8 = s
        let pp: *u8 = suffix
        for i in 0..pl { if sp[sl -% pl +% i] != pp[i] { return false } }
        true
    }
    private static fun isSkippedDirName(_ name: Str) -> bool {
        DriverFS.strEquals(name, ".") || DriverFS.strEquals(name, "..") || DriverFS.strEquals(name, ".git")
            || DriverFS.strEquals(name, ".build") || DriverFS.strEquals(name, ".esperluette") || DriverFS.strEquals(name, "node_modules")
            || DriverFS.strEquals(name, "learn") || DriverFS.strEquals(name, "get-started") || DriverFS.strEquals(name, "changelog")
            || DriverFS.strEquals(name, "roadmap") || DriverFS.strEquals(name, "research")
    }
    private static fun fileKindOfPath(_ path: Str) -> u32 { DriverDocVerify.endsWith(path, ".md") ? 1 : (DriverDocVerify.endsWith(path, ".html") ? 2 : (DriverDocVerify.endsWith(path, ".al") ? 3 : 0)) }
    private static fun appendPath(_ p: Str, pathPool: inout Span<u8>, pathOffs: inout Span<u32>, meta: inout Span<u32>) {
        let n = meta[0] as usize
        let used = meta[1] as usize
        if n >= pathOffs.count || used +% DriverFS.strLength(p) +% 2 >= pathPool.count { return }
        pathOffs[n] = used as u32
        meta[1] = DriverFS.copyStr(p, &pathPool, at: used) as u32
        meta[0] = (n +% 1) as u32
    }
    private static fun joinPath(_ dir: Str, _ name: Str, out: inout Span<u8>) {
        var pos: usize = DriverFS.copyStr(dir, &out, at: 0)
        if pos > 0 && out[pos -% 1] == 0 { pos -%= 1 }
        if pos > 0 && out[pos -% 1] != '/' && pos +% 2 < out.count { out[pos] = '/'
            pos +%= 1 }
        let _end: usize = DriverFS.copyStr(name, &out, at: pos)
    }
    private static fun copySliceToOut(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout usize) {
        for i in lo..hi { if pos < out.count { out[pos] = src[i]
            pos +%= 1 } }
    }
    private static fun maybeAddFile(_ p: Str, mode: u32, pathPool: inout Span<u8>, pathOffs: inout Span<u32>, meta: inout Span<u32>) {
        let fk: u32 = DriverDocVerify.fileKindOfPath(p)
        if fk != 0 && (mode == 1 || fk == 1) { DriverDocVerify.appendPath(p, &pathPool, &pathOffs, &meta) }
    }
    private static fun collectFilesRec(_ rootPath: Str, mode: u32, depth: u32, pathPool: inout Span<u8>, pathOffs: inout Span<u32>, meta: inout Span<u32>) {
        if depth > 64 { return }
        let dir: Str = opendir(rootPath)
        if (dir as u64) == 0 { DriverDocVerify.maybeAddFile(rootPath, mode: mode, &pathPool, &pathOffs, &meta)
            return }
        let nameOff: usize = Target.os == .linux ? 19 : 21
        let typeOff: usize = Target.os == .linux ? 18 : 20
        var child = Span<u8>(stack: 2048)
        for _ in 0..65_536 {
            let ent: Str = readdir(dir)
            if (ent as u64) == 0 { break }
            let ep: *u8 = ent
            let nameStr: Str = (ent as u64) +% (nameOff as u64)
            if DriverDocVerify.isSkippedDirName(nameStr) { continue }
            DriverDocVerify.joinPath(rootPath, nameStr, &child)
            if ep[typeOff] == 4 { DriverDocVerify.collectFilesRec(child.ptr, mode: mode, depth: depth +% 1, &pathPool, &pathOffs, &meta) }
            else { DriverDocVerify.maybeAddFile(child.ptr, mode: mode, &pathPool, &pathOffs, &meta) }
        }
        let _c: i32 = closedir(dir)
    }
    private static fun spawnAl(_ alBin: Str, _ subcmd: Str, _ flag: Str, _ target: Str) -> i32 {
        var argv = Span<u64>(stack: 8)
        argv[0] = alBin as u64
        argv[1] = subcmd as u64
        var idx: usize = 2
        if DriverFS.strLength(flag) > 0 { argv[idx] = flag as u64
            idx +%= 1 }
        argv[idx] = "--auto" as u64
        argv[idx +% 1] = target as u64
        argv[idx +% 2] = 0
        DriverLlvmLink.spawnAndWait(alBin, argv)
    }
    private static fun runSnippetAl(_ alBin: Str, _ code: Span<u8>, kind: u32) -> i32 {
        var wrapped = Span<u8>(heap: 1_048_576)
        var wpos = Span<usize>(stack: 1)
        let act: u32 = MdDocTest.wrapSnippetAsAl(code, &wrapped, &wpos)
        var tmpBuf = Span<u8>(stack: 2048)
        let _tn: usize = DriverPaths.makeUniqueTmpPath("al_docverify_", ".al", &tmpBuf)
        let okW: bool = DriverFS.writeExclusivePrivate(tmpBuf.ptr, wrapped, byteCount: wpos[0])
        wrapped.deallocate()
        if !okW { return 2 }
        let sub: Str = kind == 2 ? "check" : (kind == 3 ? "verify" : (act == 1 ? "test" : (act == 2 ? "run" : "verify")))
        let rc: i32 = DriverDocVerify.spawnAl(alBin, sub, "", tmpBuf.ptr)
        let _u: i32 = unlink(tmpBuf.ptr)
        kind == 3 ? (rc != 0 ? 0 : 1) : rc
    }
    pub static fun splitSnippetSpec(_ mdSrc: Span<u8>, sOff: usize, sLen: usize, pathOut: inout Span<u8>, regOut: inout Span<u8>, regLen: inout Span<usize>) {
        var hashIdx: usize = sLen
        for i in 0..sLen { if mdSrc[sOff +% i] == '#' { hashIdx = i
            break } }
        var pLen: usize = 0
        for i in 0..hashIdx { if pLen +% 1 < pathOut.count { pathOut[pLen] = mdSrc[sOff +% i]
            pLen +%= 1 } }
        pathOut[pLen] = 0
        var rLen: usize = 0
        if hashIdx +% 1 < sLen { for i in (hashIdx +% 1)..sLen { if rLen < regOut.count { regOut[rLen] = mdSrc[sOff +% i]
            rLen +%= 1 } } }
        regLen[0] = rLen
    }
    private static fun printFailLoc(_ label: Str, _ path: Str, lineNo: u32) {
        DriverFS.printStr(label)
        DriverFS.printStr(" ")
        DriverFS.printStr(path)
        DriverFS.printStr(":")
        DriverFS.printU32(lineNo)
        DriverFS.printStr("\n")
    }
    private static fun processSyncedBlock(
        _ alBin: Str, mode: u32, _ mdPath: Str, _ mdSrc: Span<u8>, bOff: usize, bLen: usize, lineNo: u32,
        sOff: usize, sLen: usize, syncOut: inout Span<u8>, syncLen: inout Span<usize>, stats: inout Span<u32>
    ) -> bool {
        var backingPath = Span<u8>(stack: 2048)
        var regName = Span<u8>(stack: 512)
        var regLen = Span<usize>(stack: 1)
        DriverDocVerify.splitSnippetSpec(mdSrc, sOff: sOff, sLen: sLen, &backingPath, &regName, &regLen)
        var alBuf = Span<u8>(heap: 2_097_152)
        let alN: usize = DriverFS.readFileInto(backingPath.ptr, &alBuf, at: 0)
        if alN == 0xFFFF_FFFF || alN == 0 { alBuf.deallocate()
            DriverDocVerify.printFailLoc("MISSING-SNIPPET", mdPath, lineNo: lineNo)
            stats[2] +%= 1
            return false }
        syncLen[0] = 0
        let found: bool = MdDocTest.extractRegion(alBuf[0..alN], regName[0..regLen[0]], &syncOut, &syncLen)
        alBuf.deallocate()
        if !found { DriverDocVerify.printFailLoc("MISSING-REGION", mdPath, lineNo: lineNo)
            stats[2] +%= 1
            return false }
        stats[4] +%= 1
        if !MdDocTest.codeEquals(mdSrc[bOff..(bOff +% bLen)], syncOut[0..syncLen[0]]) {
            if mode == 2 { return true }
            DriverDocVerify.printFailLoc("DRIFT", mdPath, lineNo: lineNo)
            stats[2] +%= 1
            return false
        }
        if mode == 1 {
            if DriverDocVerify.spawnAl(alBin, "test", "", backingPath.ptr) != 0 { DriverDocVerify.printFailLoc("FAIL-BACKING", backingPath.ptr, lineNo: 1)
                stats[2] +%= 1
                return false }
            stats[1] +%= 1
        }
        false
    }
    private static fun rewriteMarkdownWithSynced(_ mdPath: Str, _ mdSrc: Span<u8>, n: usize, _ bOffs: Span<u32>, _ bLens: Span<u32>, _ sOffs: Span<u32>, _ sLens: Span<u32>) -> bool {
        var out = Span<u8>(heap: 4_194_304)
        var regOut = Span<u8>(heap: 1_048_576)
        var alBuf = Span<u8>(heap: 2_097_152)
        defer { out.deallocate()
            regOut.deallocate()
            alBuf.deallocate() }
        var pos: usize = 0
        var cursor: usize = 0
        var changed = false
        var regLen = Span<usize>(stack: 1)
        var backingPath = Span<u8>(stack: 2048)
        var regName = Span<u8>(stack: 512)
        var rNameLen = Span<usize>(stack: 1)
        for k in 0..n {
            if sLens[k] == 0 { continue }
            let bo = bOffs[k] as usize
            let bl = bLens[k] as usize
            DriverDocVerify.splitSnippetSpec(mdSrc, sOff: sOffs[k] as usize, sLen: sLens[k] as usize, &backingPath, &regName, &rNameLen)
            let alN: usize = DriverFS.readFileInto(backingPath.ptr, &alBuf, at: 0)
            regLen[0] = 0
            if alN != 0xFFFF_FFFF && alN > 0 && MdDocTest.extractRegion(alBuf[0..alN], regName[0..rNameLen[0]], &regOut, &regLen) {
                if !MdDocTest.codeEquals(mdSrc[bo..(bo +% bl)], regOut[0..regLen[0]]) { changed = true }
                DriverDocVerify.copySliceToOut(mdSrc, lo: cursor, hi: bo, &out, &pos)
                DriverDocVerify.copySliceToOut(regOut, lo: 0, hi: regLen[0], &out, &pos)
                cursor = bo +% bl
            }
        }
        DriverDocVerify.copySliceToOut(mdSrc, lo: cursor, hi: mdSrc.count, &out, &pos)
        (!changed || DriverFS.writeFile(mdPath, out, byteCount: pos)) && changed
    }
    private static fun runSnippetWithCtx(_ alBin: Str, _ code: Span<u8>, kind: u32, _ ctxBuf: Span<u8>, ctxLen: usize) -> i32 {
        let rc: i32 = DriverDocVerify.runSnippetAl(alBin, code, kind: kind)
        if rc == 0 || kind == 3 || ctxLen == 0 { return rc }
        var comb = Span<u8>(heap: 1_048_576)
        var pos: usize = 0
        DriverDocVerify.copySliceToOut(ctxBuf, lo: 0, hi: ctxLen, &comb, &pos)
        DriverDocVerify.copySliceToOut(code, lo: 0, hi: code.count, &comb, &pos)
        let rc2: i32 = DriverDocVerify.runSnippetAl(alBin, comb[0..pos], kind: kind)
        comb.deallocate()
        rc2
    }
    private static fun verifyOneInlineBlock(_ alBin: Str, _ path: Str, lineNo: u32, _ code: Span<u8>, rawKind: u32, ctxBuf: inout Span<u8>, ctxPos: inout Span<usize>, stats: inout Span<u32>) {
        let kind: u32 = MdDocTest.effectiveKind(code, baseKind: rawKind)
        if kind == 0 { stats[3] +%= 1
            return }
        if DriverDocVerify.runSnippetWithCtx(alBin, code, kind: kind, ctxBuf, ctxLen: ctxPos[0]) == 0 {
            stats[1] +%= 1
            if kind != 3 { MdDocTest.appendPageContext(code, &ctxBuf, &ctxPos) }
        } else { DriverDocVerify.printFailLoc("FAIL", path, lineNo: lineNo)
            stats[2] +%= 1 }
    }
    private static fun verifyDocFile(_ alBin: Str, mode: u32, isHtml: bool, _ path: Str, stats: inout Span<u32>) {
        var buf = Span<u8>(heap: 4_194_304)
        defer { buf.deallocate() }
        let nBytes: usize = DriverFS.readFileInto(path, &buf, at: 0)
        if nBytes == 0xFFFF_FFFF || nBytes == 0 { return }
        var meta = Span<u32>(heap: 6144)
        var scratch = Span<u8>(heap: 1_048_576)
        var ctxBuf = Span<u8>(heap: 524_288)
        defer { meta.deallocate()
            scratch.deallocate()
            ctxBuf.deallocate() }
        var bOffs: Span<u32> = meta[0..1024]
        var bLens: Span<u32> = meta[1024..2048]
        var bLines: Span<u32> = meta[2048..3072]
        var bKinds: Span<u32> = meta[3072..4096]
        var sOffs: Span<u32> = meta[4096..5120]
        var sLens: Span<u32> = meta[5120..6144]
        let n: usize = isHtml ? MdDocTest.scanHtml(buf[0..nBytes], &bOffs, &bLens, &bLines, &bKinds)
            : MdDocTest.scanMarkdown(buf[0..nBytes], &bOffs, &bLens, &bLines, &bKinds, &sOffs, &sLens)
        var auxLen = Span<usize>(stack: 1)
        var ctxPos = Span<usize>(stack: 1)
        var needRewrite = false
        for k in 0..n {
            stats[0] +%= 1
            let bo = bOffs[k] as usize
            let bl = bLens[k] as usize
            if isHtml {
                auxLen[0] = 0
                MdDocTest.decodeHtmlCode(buf[0..nBytes], lo: bo, hi: bo +% bl, &scratch, &auxLen)
                DriverDocVerify.verifyOneInlineBlock(alBin, path, lineNo: bLines[k], scratch[0..auxLen[0]], rawKind: bKinds[k], &ctxBuf, &ctxPos, &stats)
            } else if sLens[k] > 0 {
                if DriverDocVerify.processSyncedBlock(alBin, mode: mode, path, buf[0..nBytes], bOff: bo, bLen: bl, lineNo: bLines[k], sOff: sOffs[k] as usize, sLen: sLens[k] as usize, &scratch, &auxLen, &stats) { needRewrite = true }
            } else if mode == 1 {
                DriverDocVerify.verifyOneInlineBlock(alBin, path, lineNo: bLines[k], buf[bo..(bo +% bl)], rawKind: bKinds[k], &ctxBuf, &ctxPos, &stats)
            }
        }
        if !isHtml && mode == 2 && needRewrite { let _rw: bool = DriverDocVerify.rewriteMarkdownWithSynced(path, buf[0..nBytes], n: n, bOffs, bLens, sOffs, sLens) }
    }
    private static fun verifyAlDocTests(_ alBin: Str, _ path: Str, stats: inout Span<u32>) {
        var buf = Span<u8>(heap: 2_097_152)
        let nBytes: usize = DriverFS.readFileInto(path, &buf, at: 0)
        let hasDt: bool = nBytes != 0xFFFF_FFFF && nBytes > 0 && DocTestExtract.containsDocTest(buf, off: 0, len: nBytes)
        buf.deallocate()
        if !hasDt { return }
        stats[0] +%= 1
        if DriverDocVerify.spawnAl(alBin, "test", "--doc", path) == 0 { stats[1] +%= 1 }
        else { DriverDocVerify.printFailLoc("FAIL-DOCTEST", path, lineNo: 1)
            stats[2] +%= 1 }
    }

    // ==================== FABI Doc-Parameter Drift Verifier (`QAL-P1-3`) ====================
    private static fun isIdentCh(_ b: u8) -> bool { (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_' }
    private static fun hashIdent(_ src: Span<u8>, lo: usize, hi: usize) -> u64 {
        var h: u64 = 0xCBF2_9CE4_8422_2325
        for i in lo..hi { h = (h ^ (src[i] as u64)) *% 0x0000_0100_0000_01B3 }
        h | 1
    }
    private static fun hasParamHash(_ hashes: Span<u64>, count: usize, h: u64) -> bool {
        for i in 0..count { if hashes[i] == h { return true } }
        false
    }
    private static fun startsWithCi(_ src: Span<u8>, at pos: usize, hi: usize, _ pat: Span<u8>) -> bool {
        if pos +% pat.count > hi { return false }
        for i in 0..pat.count {
            let b: u8 = src[pos +% i]
            if ((b >= 'A' && b <= 'Z') ? (b +% 32) : b) != pat[i] { return false }
        }
        true
    }
    private static fun skipWs(_ src: Span<u8>, at pos: usize, hi: usize) -> usize {
        var p: usize = pos
        while p < hi && (src[p] == ' ' || src[p] == '\t') limit 256 { p +%= 1 }
        p
    }
    private static fun prevLineRange(_ src: Span<u8>, before lineStart: usize, out: inout Span<usize>) -> bool {
        if lineStart == 0 { return false }
        var pEnd: usize = lineStart -% 1
        if pEnd > 0 && src[pEnd -% 1] == '\r' { pEnd -%= 1 }
        var pStart: usize = pEnd
        while pStart > 0 && src[pStart -% 1] != '\n' limit 4096 { pStart -%= 1 }
        out[0] = pStart
        out[1] = pEnd
        true
    }
    private static fun findOpenParen(_ tokens: Span<u64>, after funIdx: usize) -> usize {
        var i: usize = funIdx +% 1
        while i < tokens.count limit 64 {
            let k = ((tokens[i] >> 56) & 0xFF) as u8
            if k == 35 { return i }
            if k == 33 || k == 34 || k == 40 { return tokens.count }
            i +%= 1
        }
        tokens.count
    }
    private static fun nestDelta(_ k: u8) -> i32 { switch k { case 35, 37, 45 { 1 } case 36, 38, 46 { -1 } default { 0 } } }
    private static fun recordParamTok(_ src: Span<u8>, tok: u64, hashes: inout Span<u64>, pCnt: inout usize) {
        let off = (tok & 0xFFFF_FFFF) as usize
        let n = ((tok >> 32) & 0xFFFFF) as usize
        if pCnt < hashes.count && off +% n <= src.count && !(n == 1 && src[off] == '_') {
            hashes[pCnt] = DriverDocVerify.hashIdent(src, lo: off, hi: off +% n)
            pCnt +%= 1
        }
    }
    private static fun collectSigParamHashes(_ src: Span<u8>, _ tokens: Span<u64>, funIdx: usize, hashes: inout Span<u64>) -> usize {
        let openP: usize = DriverDocVerify.findOpenParen(tokens, after: funIdx)
        if openP >= tokens.count { return 0 }
        var i: usize = openP +% 1
        var pCnt: usize = 0
        var depth: i32 = 1
        var inType = false
        while i < tokens.count && depth > 0 limit 512 {
            let t: u64 = tokens[i]
            let k = ((t >> 56) & 0xFF) as u8
            let d: i32 = DriverDocVerify.nestDelta(k)
            if d != 0 { depth +%= d }
            else if depth == 1 && (k == 39 || k == 41) { inType = (k == 41) }
            else if depth == 1 && !inType && k == 25 { DriverDocVerify.recordParamTok(src, tok: t, &hashes, &pCnt) }
            i +%= 1
        }
        pCnt
    }
    private static fun isAttrOrTargetLine(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        let ws: usize = DriverDocVerify.skipWs(src, at: lo, hi: hi)
        ws < hi && (src[ws] == '@' || DriverDocVerify.startsWithCi(src, at: ws, hi: hi, b"target("))
    }
    private static fun isDocLine(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        let ws: usize = DriverDocVerify.skipWs(src, at: lo, hi: hi)
        ws +% 3 <= hi && src[ws] == '/' && src[ws +% 1] == '/' && src[ws +% 2] == '/'
    }
    private static fun findDocBlockAbove(_ src: Span<u8>, funOff: usize, outSpan: inout Span<usize>) -> bool {
        var lineStart: usize = funOff
        while lineStart > 0 && src[lineStart -% 1] != '\n' limit 4096 { lineStart -%= 1 }
        var lr = Span<usize>(stack: 2)
        for _a in 0..8 {
            if !DriverDocVerify.prevLineRange(src, before: lineStart, &lr) || !DriverDocVerify.isAttrOrTargetLine(src, lo: lr[0], hi: lr[1]) { break }
            lineStart = lr[0]
        }
        outSpan[1] = lineStart
        var docLo: usize = lineStart
        for _ln in 0..64 {
            if !DriverDocVerify.prevLineRange(src, before: docLo, &lr) || !DriverDocVerify.isDocLine(src, lo: lr[0], hi: lr[1]) { break }
            docLo = lr[0]
        }
        outSpan[0] = docLo
        docLo < lineStart
    }
    private static fun checkNameOrTick(_ src: Span<u8>, at pos: usize, hi: usize, requireColon: bool, _ pHashes: Span<u64>, pCnt: usize) -> u32 {
        var p: usize = DriverDocVerify.skipWs(src, at: pos, hi: hi)
        let ticked: bool = p < hi && src[p] == '`'
        if ticked { p +%= 1 }
        var nEnd: usize = p
        while nEnd < hi && DriverDocVerify.isIdentCh(src[nEnd]) limit 128 { nEnd +%= 1 }
        if nEnd == p { return 0 }
        var after: usize = nEnd
        if ticked { if after >= hi || src[after] != '`' { return 0 }
            after +%= 1 }
        if requireColon { after = DriverDocVerify.skipWs(src, at: after, hi: hi)
            if after >= hi || src[after] != ':' { return 0 } }
        DriverDocVerify.hasParamHash(pHashes, count: pCnt, h: DriverDocVerify.hashIdent(src, lo: p, hi: nEnd)) ? 0 : 1
    }
    private static fun prosePrefixLen(_ src: Span<u8>, at i: usize, hi: usize) -> usize {
        if DriverDocVerify.startsWithCi(src, at: i, hi: hi, b"parameter ") { return 10 }
        if DriverDocVerify.startsWithCi(src, at: i, hi: hi, b"param ") { return 6 }
        DriverDocVerify.startsWithCi(src, at: i, hi: hi, b"argument ") ? 9 : 0
    }
    private static fun checkProseParamRefs(_ src: Span<u8>, lo: usize, hi: usize, _ pHashes: Span<u64>, pCnt: usize) -> u32 {
        var added: u32 = 0
        var i: usize = lo
        while i +% 7 < hi limit 2048 {
            if i == lo || !DriverDocVerify.isIdentCh(src[i -% 1]) {
                let adv: usize = DriverDocVerify.prosePrefixLen(src, at: i, hi: hi)
                if adv != 0 {
                    let q: usize = DriverDocVerify.skipWs(src, at: i +% adv, hi: hi)
                    if q < hi && src[q] == '`' { added +%= DriverDocVerify.checkNameOrTick(src, at: q, hi: hi, requireColon: false, pHashes, pCnt: pCnt) }
                }
            }
            i +%= 1
        }
        added
    }
    private static fun auditDocLine(_ src: Span<u8>, p: usize, lineEnd: usize, _ pHashes: Span<u64>, pCnt: usize, st: inout Span<u32>) {
        if DriverDocVerify.startsWithCi(src, at: p, hi: lineEnd, b"- parameters:") {
            st[1] = 1
            return
        }
        if DriverDocVerify.startsWithCi(src, at: p, hi: lineEnd, b"- parameter ") { st[1] = 0
            st[0] +%= DriverDocVerify.checkNameOrTick(src, at: p +% 12, hi: lineEnd, requireColon: true, pHashes, pCnt: pCnt)
            return }
        if DriverDocVerify.startsWithCi(src, at: p, hi: lineEnd, b"@param ") { st[0] +%= DriverDocVerify.checkNameOrTick(src, at: p +% 7, hi: lineEnd, requireColon: false, pHashes, pCnt: pCnt) }
        else if st[1] != 0 && p +% 2 < lineEnd && src[p] == '-' && src[p +% 1] == ' ' { st[0] +%= DriverDocVerify.checkNameOrTick(src, at: p +% 2, hi: lineEnd, requireColon: true, pHashes, pCnt: pCnt) }
        else { if p < lineEnd && src[p] == '-' { st[1] = 0 }
            st[0] +%= DriverDocVerify.checkProseParamRefs(src, lo: p, hi: lineEnd, pHashes, pCnt: pCnt) }
    }
    private static fun auditDocBlockParams(_ src: Span<u8>, docLo: usize, docHi: usize, _ pHashes: Span<u64>, pCnt: usize, st: inout Span<u32>) {
        var inFence = false
        st[1] = 0
        var i: usize = docLo
        while i < docHi limit 128 {
            var lineEnd: usize = i
            while lineEnd < docHi && src[lineEnd] != '\n' limit 4096 { lineEnd +%= 1 }
            let nextI: usize = lineEnd < docHi ? (lineEnd +% 1) : lineEnd
            var p: usize = DriverDocVerify.skipWs(src, at: i, hi: lineEnd)
            if p +% 3 <= lineEnd && src[p] == '/' && src[p +% 1] == '/' && src[p +% 2] == '/' {
                p = DriverDocVerify.skipWs(src, at: p +% 3, hi: lineEnd)
                if p +% 3 <= lineEnd && src[p] == '`' && src[p +% 1] == '`' && src[p +% 2] == '`' { inFence = !inFence }
                else if !inFence { DriverDocVerify.auditDocLine(src, p: p, lineEnd: lineEnd, pHashes, pCnt: pCnt, &st) }
            }
            i = nextI
        }
    }
    /// `FABI` Doc-Parameter Drift Checker (`QAL-P1-3`): verifies documented parameter refs match signature params.
    pub static fun checkDocParamSync(_ src: Span<u8>, _ tokens: Span<u64>, driftCount: inout u32) -> u32 {
        var docSpan = Span<usize>(stack: 2)
        var pHashes = Span<u64>(stack: 32)
        var st = Span<u32>(stack: 2)
        st[0] = driftCount
        for i in 0..tokens.count {
            if (((tokens[i] >> 56) & 0xFF) as u8) != 4 { continue }
            let funOff = (tokens[i] & 0xFFFF_FFFF) as usize
            if funOff >= src.count || !DriverDocVerify.findDocBlockAbove(src, funOff: funOff, &docSpan) { continue }
            let pCnt: usize = DriverDocVerify.collectSigParamHashes(src, tokens, funIdx: i, &pHashes)
            DriverDocVerify.auditDocBlockParams(src, docLo: docSpan[0], docHi: docSpan[1], pHashes, pCnt: pCnt, &st)
        }
        driftCount = st[0]
        st[0]
    }
    private static fun printDocSummary(t0: u64, mode: u32, fCount: usize, _ stats: Span<u32>) {
        DriverFS.printStr(mode == 2 ? "al doc --sync: " : (mode == 3 ? "al doc --sync-check: " : "al doc --verify: "))
        DriverFS.printU32(fCount as u32)
        DriverFS.printStr(" files | ")
        DriverFS.printU32(stats[0])
        DriverFS.printStr(" snippets (")
        DriverFS.printU32(stats[1])
        DriverFS.printStr(" passed, ")
        DriverFS.printU32(stats[2])
        DriverFS.printStr(" failed, ")
        DriverFS.printU32(stats[3])
        DriverFS.printStr(" skipped, ")
        DriverFS.printU32(stats[4])
        DriverFS.printStr(" synced) (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
    }
    private static fun runDocMode(t0: u64, _ alBin: Str, mode: u32, _ targetPath: Str) -> i32 {
        var pathPool = Span<u8>(heap: 1_048_576)
        var pathOffs = Span<u32>(heap: 16_384)
        var meta = Span<u32>(stack: 2)
        DriverDocVerify.collectFilesRec(targetPath, mode: mode, depth: 0, &pathPool, &pathOffs, &meta)
        let fCount = meta[0] as usize
        var stats = Span<u32>(stack: 5)
        for i in 0..fCount {
            let pStr: Str = pathPool[(pathOffs[i] as usize)..pathPool.count].ptr
            let fk: u32 = DriverDocVerify.fileKindOfPath(pStr)
            if fk == 1 { DriverDocVerify.verifyDocFile(alBin, mode: mode, isHtml: false, pStr, &stats) }
            else if fk == 2 && mode == 1 { DriverDocVerify.verifyDocFile(alBin, mode: mode, isHtml: true, pStr, &stats) }
            else if fk == 3 && mode == 1 { DriverDocVerify.verifyAlDocTests(alBin, pStr, &stats) }
        }
        pathPool.deallocate()
        pathOffs.deallocate()
        DriverDocVerify.printDocSummary(t0: t0, mode: mode, fCount: fCount, stats)
        stats[2] == 0 ? 0 : 1
    }
    /// Dispatches `al doc --verify|--sync|--sync-check <path>` (`-1` when unmatched).
    pub static fun tryDocVerifyOrSync(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if argc < 4 || !DriverFS.strEquals(cmd, "doc") { return -1 }
        var mode: u32 = 0
        var target: Str = ""
        var i: i32 = 2
        while i < argc limit 128 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if DriverFS.strEquals(a, "--verify") { mode = 1 }
            else if DriverFS.strEquals(a, "--sync") { mode = 2 }
            else if DriverFS.strEquals(a, "--sync-check") { mode = 3 }
            else if DriverFS.strLength(a) > 0 && (a as *u8)[0] != '-' { target = a }
            i +%= 1
        }
        if mode == 0 || DriverFS.strLength(target) == 0 { return -1 }
        var selfBuf = Span<u8>(stack: 4096)
        let selfBin: Str = DriverPaths.resolveExePath(&selfBuf) > 0 ? selfBuf.ptr : unsafe { UnsafeRawBuffer.argvAt(argv, 0) }
        DriverDocVerify.runDocMode(t0: t0, selfBin, mode: mode, target)
    }
}

test "DriverDocVerify classifies file extensions and skipped directory names" {
    expect(DriverDocVerify.fileKindOfPath("docs/book.md") == 1 && DriverDocVerify.fileKindOfPath("dist/index.html") == 2 && DriverDocVerify.fileKindOfPath("std/core/error.al") == 3 && DriverDocVerify.fileKindOfPath("README.txt") == 0)
    expect(DriverDocVerify.isSkippedDirName(".git") && DriverDocVerify.isSkippedDirName(".esperluette") && !DriverDocVerify.isSkippedDirName("book"))
}
