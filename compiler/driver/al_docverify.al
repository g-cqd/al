/// `al` Executable Documentation & Synced Built-Snippet Driver.
///
/// Powers `al doc --verify <file|dir>`, `al doc --sync <file|dir>`, and `al doc --sync-check <file|dir>`:
/// - Verifies fenced ```` ```al ```` blocks in Markdown (`.md`) files, `<code class="lang-al">` blocks
///   in rendered docs-site HTML (`.html`) pages, and `///` fenced doc tests in `.al` modules.
/// - Syncs & checks `<!-- al:snippet path[#region] -->` blocks directly against compiled `.al` files.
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

/// `al` CLI runner for `al doc --verify`, `al doc --sync`, and `al doc --sync-check`.
pub struct DriverDocVerify {
    private static fun endsWith(_ s: Str, _ suffix: Str) -> bool {
        let sl: usize = DriverFS.strLength(s)
        let pl: usize = DriverFS.strLength(suffix)
        if pl > sl {
            return false
        }
        let sp: *u8 = s
        let pp: *u8 = suffix
        for i in 0..pl {
            if sp[sl -% pl +% i] != pp[i] {
                return false
            }
        }
        true
    }

    private static fun isSkippedDirName(_ name: Str) -> bool {
        DriverFS.strEquals(name, ".") || DriverFS.strEquals(name, "..")
            || DriverFS.strEquals(name, ".git") || DriverFS.strEquals(name, ".build")
            || DriverFS.strEquals(name, ".esperluette") || DriverFS.strEquals(name, "node_modules")
            || DriverFS.strEquals(name, "learn") || DriverFS.strEquals(name, "get-started")
            || DriverFS.strEquals(name, "changelog") || DriverFS.strEquals(name, "roadmap")
            || DriverFS.strEquals(name, "research")
    }

    private static fun fileKindOfPath(_ path: Str) -> u32 {
        DriverDocVerify.endsWith(path, ".md") ? 1 : (DriverDocVerify.endsWith(path, ".html") ? 2 : (DriverDocVerify.endsWith(path, ".al") ? 3 : 0))
    }

    private static fun appendPath(
        _ p: Str, pathPool: inout Span<u8>, pathOffs: inout Span<u32>, meta: inout Span<u32>
    ) {
        let n = meta[0] as usize
        let used = meta[1] as usize
        let pl: usize = DriverFS.strLength(p)
        if n >= pathOffs.count || used +% pl +% 2 >= pathPool.count {
            return
        }
        pathOffs[n] = used as u32
        meta[1] = DriverFS.copyStr(p, &pathPool, at: used) as u32
        meta[0] = (n +% 1) as u32
    }

    private static fun joinPath(_ dir: Str, _ name: Str, out: inout Span<u8>) {
        var pos: usize = DriverFS.copyStr(dir, &out, at: 0)
        if pos > 0 && out[pos -% 1] == 0 {
            pos -%= 1
        }
        if pos > 0 && out[pos -% 1] != '/' && pos +% 2 < out.count {
            out[pos] = '/'
            pos +%= 1
        }
        let _end: usize = DriverFS.copyStr(name, &out, at: pos)
    }

    private static fun copySliceToOut(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout usize) {
        for i in lo..hi {
            if pos < out.count {
                out[pos] = src[i]
                pos +%= 1
            }
        }
    }

    private static fun maybeAddFile(
        _ p: Str, mode: u32, pathPool: inout Span<u8>, pathOffs: inout Span<u32>, meta: inout Span<u32>
    ) {
        let fk: u32 = DriverDocVerify.fileKindOfPath(p)
        if fk != 0 && (mode == 1 || fk == 1) {
            DriverDocVerify.appendPath(p, &pathPool, &pathOffs, &meta)
        }
    }

    private static fun collectFilesRec(
        _ rootPath: Str, mode: u32, depth: u32,
        pathPool: inout Span<u8>, pathOffs: inout Span<u32>, meta: inout Span<u32>
    ) {
        if depth > 64 {
            return
        }
        let dir: Str = opendir(rootPath)
        if (dir as u64) == 0 {
            DriverDocVerify.maybeAddFile(rootPath, mode: mode, &pathPool, &pathOffs, &meta)
            return
        }
        let nameOff: usize = Target.os == .linux ? 19 : 21
        let typeOff: usize = Target.os == .linux ? 18 : 20
        var child = Span<u8>(stack: 2048)
        for _ in 0..65_536 {
            let ent: Str = readdir(dir)
            if (ent as u64) == 0 {
                break
            }
            let ep: *u8 = ent
            let nameStr: Str = (ent as u64) +% (nameOff as u64)
            if DriverDocVerify.isSkippedDirName(nameStr) {
                continue
            }
            DriverDocVerify.joinPath(rootPath, nameStr, &child)
            if ep[typeOff] == 4 {
                DriverDocVerify.collectFilesRec(child.ptr, mode: mode, depth: depth +% 1, &pathPool, &pathOffs, &meta)
            } else {
                DriverDocVerify.maybeAddFile(child.ptr, mode: mode, &pathPool, &pathOffs, &meta)
            }
        }
        let _c: i32 = closedir(dir)
    }

    private static fun spawnAl(_ alBin: Str, _ subcmd: Str, _ flag: Str, _ target: Str) -> i32 {
        var argv = Span<u64>(stack: 8)
        argv[0] = alBin as u64
        argv[1] = subcmd as u64
        var idx: usize = 2
        if DriverFS.strLength(flag) > 0 {
            argv[idx] = flag as u64
            idx +%= 1
        }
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
        if !okW {
            return 2
        }
        let rc: i32 = kind == 2
        ? DriverDocVerify.spawnAl(alBin, "check", "", tmpBuf.ptr)
        : (kind == 3
            ? DriverDocVerify.spawnAl(alBin, "verify", "", tmpBuf.ptr)
            : (act == 1
                ? DriverDocVerify.spawnAl(alBin, "test", "", tmpBuf.ptr)
                : (act == 2
                    ? DriverDocVerify.spawnAl(alBin, "run", "", tmpBuf.ptr)
                    : DriverDocVerify.spawnAl(alBin, "verify", "", tmpBuf.ptr))))
        let _u: i32 = unlink(tmpBuf.ptr)
        kind == 3 ? (rc != 0 ? 0 : 1) : rc
    }

    pub static fun splitSnippetSpec(
        _ mdSrc: Span<u8>, sOff: usize, sLen: usize,
        pathOut: inout Span<u8>, regOut: inout Span<u8>, regLen: inout Span<usize>
    ) {
        var hashIdx: usize = sLen
        for i in 0..sLen {
            if mdSrc[sOff +% i] == '#' {
                hashIdx = i
                break
            }
        }
        var pLen: usize = 0
        for i in 0..hashIdx {
            if pLen +% 1 < pathOut.count {
                pathOut[pLen] = mdSrc[sOff +% i]
                pLen +%= 1
            }
        }
        pathOut[pLen] = 0
        var rLen: usize = 0
        if hashIdx +% 1 < sLen {
            for i in (hashIdx +% 1)..sLen {
                if rLen < regOut.count {
                    regOut[rLen] = mdSrc[sOff +% i]
                    rLen +%= 1
                }
            }
        }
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
        _ alBin: Str, mode: u32, _ mdPath: Str, _ mdSrc: Span<u8>,
        bOff: usize, bLen: usize, lineNo: u32, sOff: usize, sLen: usize,
        syncOut: inout Span<u8>, syncLen: inout Span<usize>, stats: inout Span<u32>
    ) -> bool {
        var backingPath = Span<u8>(stack: 2048)
        var regName = Span<u8>(stack: 512)
        var regLen = Span<usize>(stack: 1)
        DriverDocVerify.splitSnippetSpec(mdSrc, sOff: sOff, sLen: sLen, &backingPath, &regName, &regLen)
        var alBuf = Span<u8>(heap: 2_097_152)
        let alN: usize = DriverFS.readFileInto(backingPath.ptr, &alBuf, at: 0)
        if alN == 0xFFFF_FFFF || alN == 0 {
            alBuf.deallocate()
            DriverDocVerify.printFailLoc("MISSING-SNIPPET", mdPath, lineNo: lineNo)
            stats[2] +%= 1
            return false
        }
        syncLen[0] = 0
        let found: bool = MdDocTest.extractRegion(alBuf[0..alN], regName[0..regLen[0]], &syncOut, &syncLen)
        alBuf.deallocate()
        if !found {
            DriverDocVerify.printFailLoc("MISSING-REGION", mdPath, lineNo: lineNo)
            stats[2] +%= 1
            return false
        }
        let inSync: bool = MdDocTest.codeEquals(mdSrc[bOff..(bOff +% bLen)], syncOut[0..syncLen[0]])
        if !inSync {
            if mode == 2 {
                stats[4] +%= 1
                return true
            }
            DriverDocVerify.printFailLoc("DRIFT", mdPath, lineNo: lineNo)
            stats[4] +%= 1
            stats[2] +%= 1
            return false
        }
        stats[4] +%= 1
        if mode == 1 {
            let rc: i32 = DriverDocVerify.spawnAl(alBin, "test", "", backingPath.ptr)
            if rc != 0 {
                DriverDocVerify.printFailLoc("FAIL-BACKING", backingPath.ptr, lineNo: 1)
                stats[2] +%= 1
                return false
            }
            stats[1] +%= 1
        }
        false
    }

    private static fun rewriteMarkdownWithSynced(
        _ mdPath: Str, _ mdSrc: Span<u8>, n: usize,
        _ bOffs: Span<u32>, _ bLens: Span<u32>, _ sOffs: Span<u32>, _ sLens: Span<u32>
    ) -> bool {
        var out = Span<u8>(heap: 4_194_304)
        var pos: usize = 0
        var cursor: usize = 0
        var changed = false
        var regOut = Span<u8>(heap: 1_048_576)
        var regLen = Span<usize>(stack: 1)
        var alBuf = Span<u8>(heap: 2_097_152)
        var backingPath = Span<u8>(stack: 2048)
        var regName = Span<u8>(stack: 512)
        var rNameLen = Span<usize>(stack: 1)
        for k in 0..n {
            if sLens[k] == 0 {
                continue
            }
            let bo = bOffs[k] as usize
            let bl = bLens[k] as usize
            DriverDocVerify.splitSnippetSpec(mdSrc, sOff: sOffs[k] as usize, sLen: sLens[k] as usize, &backingPath, &regName, &rNameLen)
            let alN: usize = DriverFS.readFileInto(backingPath.ptr, &alBuf, at: 0)
            regLen[0] = 0
            if alN != 0xFFFF_FFFF && alN > 0 && MdDocTest.extractRegion(alBuf[0..alN], regName[0..rNameLen[0]], &regOut, &regLen) {
                if !MdDocTest.codeEquals(mdSrc[bo..(bo +% bl)], regOut[0..regLen[0]]) {
                    changed = true
                }
                DriverDocVerify.copySliceToOut(mdSrc, lo: cursor, hi: bo, &out, &pos)
                DriverDocVerify.copySliceToOut(regOut, lo: 0, hi: regLen[0], &out, &pos)
                cursor = bo +% bl
            }
        }
        DriverDocVerify.copySliceToOut(mdSrc, lo: cursor, hi: mdSrc.count, &out, &pos)
        let ok: bool = !changed || DriverFS.writeFile(mdPath, out, byteCount: pos)
        out.deallocate()
        regOut.deallocate()
        alBuf.deallocate()
        ok && changed
    }

    private static fun runSnippetWithCtx(
        _ alBin: Str, _ code: Span<u8>, kind: u32, _ ctxBuf: Span<u8>, ctxLen: usize
    ) -> i32 {
        let rc: i32 = DriverDocVerify.runSnippetAl(alBin, code, kind: kind)
        if rc == 0 || kind == 3 || ctxLen == 0 {
            return rc
        }
        var comb = Span<u8>(heap: 1_048_576)
        var pos: usize = 0
        DriverDocVerify.copySliceToOut(ctxBuf, lo: 0, hi: ctxLen, &comb, &pos)
        DriverDocVerify.copySliceToOut(code, lo: 0, hi: code.count, &comb, &pos)
        let rc2: i32 = DriverDocVerify.runSnippetAl(alBin, comb[0..pos], kind: kind)
        comb.deallocate()
        rc2
    }

    private static fun verifyOneInlineBlock(
        _ alBin: Str, _ path: Str, lineNo: u32, _ code: Span<u8>, rawKind: u32,
        ctxBuf: inout Span<u8>, ctxPos: inout Span<usize>, stats: inout Span<u32>
    ) {
        let kind: u32 = MdDocTest.effectiveKind(code, baseKind: rawKind)
        if kind == 0 {
            stats[3] +%= 1
            return
        }
        let rc: i32 = DriverDocVerify.runSnippetWithCtx(alBin, code, kind: kind, ctxBuf, ctxLen: ctxPos[0])
        if rc == 0 {
            stats[1] +%= 1
            if kind != 3 {
                MdDocTest.appendPageContext(code, &ctxBuf, &ctxPos)
            }
        } else {
            DriverDocVerify.printFailLoc("FAIL", path, lineNo: lineNo)
            stats[2] +%= 1
        }
    }

    private static fun verifyMarkdownFile(_ alBin: Str, mode: u32, _ path: Str, stats: inout Span<u32>) {
        var buf = Span<u8>(heap: 4_194_304)
        let nBytes: usize = DriverFS.readFileInto(path, &buf, at: 0)
        if nBytes == 0xFFFF_FFFF || nBytes == 0 {
            buf.deallocate()
            return
        }
        var bOffs = Span<u32>(heap: 1024)
        var bLens = Span<u32>(heap: 1024)
        var bLines = Span<u32>(heap: 1024)
        var bKinds = Span<u32>(heap: 1024)
        var sOffs = Span<u32>(heap: 1024)
        var sLens = Span<u32>(heap: 1024)
        let n: usize = MdDocTest.scanMarkdown(buf[0..nBytes], &bOffs, &bLens, &bLines, &bKinds, &sOffs, &sLens)
        var syncOut = Span<u8>(heap: 1_048_576)
        var syncLen = Span<usize>(stack: 1)
        var ctxBuf = Span<u8>(heap: 524_288)
        var ctxPos = Span<usize>(stack: 1)
        var needRewrite = false
        for k in 0..n {
            stats[0] +%= 1
            let bo = bOffs[k] as usize
            let bl = bLens[k] as usize
            if sLens[k] > 0 {
                if DriverDocVerify.processSyncedBlock(alBin, mode: mode, path, buf[0..nBytes], bOff: bo, bLen: bl, lineNo: bLines[k], sOff: sOffs[k] as usize, sLen: sLens[k] as usize, &syncOut, &syncLen, &stats) {
                    needRewrite = true
                }
                continue
            }
            if mode == 1 {
                DriverDocVerify.verifyOneInlineBlock(alBin, path, lineNo: bLines[k], buf[bo..(bo +% bl)], rawKind: bKinds[k], &ctxBuf, &ctxPos, &stats)
            }
        }
        if mode == 2 && needRewrite {
            let _rw: bool = DriverDocVerify.rewriteMarkdownWithSynced(path, buf[0..nBytes], n: n, bOffs, bLens, sOffs, sLens)
        }
        ctxBuf.deallocate()
        syncOut.deallocate()
        buf.deallocate()
    }

    private static fun verifyHtmlFile(_ alBin: Str, _ path: Str, stats: inout Span<u32>) {
        var buf = Span<u8>(heap: 4_194_304)
        let nBytes: usize = DriverFS.readFileInto(path, &buf, at: 0)
        if nBytes == 0xFFFF_FFFF || nBytes == 0 {
            buf.deallocate()
            return
        }
        var bOffs = Span<u32>(heap: 1024)
        var bLens = Span<u32>(heap: 1024)
        var bLines = Span<u32>(heap: 1024)
        var bKinds = Span<u32>(heap: 1024)
        let n: usize = MdDocTest.scanHtml(buf[0..nBytes], &bOffs, &bLens, &bLines, &bKinds)
        var dec = Span<u8>(heap: 1_048_576)
        var dpos = Span<usize>(stack: 1)
        var ctxBuf = Span<u8>(heap: 524_288)
        var ctxPos = Span<usize>(stack: 1)
        for k in 0..n {
            stats[0] +%= 1
            dpos[0] = 0
            let bo = bOffs[k] as usize
            MdDocTest.decodeHtmlCode(buf[0..nBytes], lo: bo, hi: bo +% (bLens[k] as usize), &dec, &dpos)
            DriverDocVerify.verifyOneInlineBlock(alBin, path, lineNo: bLines[k], dec[0..dpos[0]], rawKind: bKinds[k], &ctxBuf, &ctxPos, &stats)
        }
        ctxBuf.deallocate()
        dec.deallocate()
        buf.deallocate()
    }

    private static fun verifyAlDocTests(_ alBin: Str, _ path: Str, stats: inout Span<u32>) {
        var buf = Span<u8>(heap: 2_097_152)
        let nBytes: usize = DriverFS.readFileInto(path, &buf, at: 0)
        let hasDt: bool = nBytes != 0xFFFF_FFFF && nBytes > 0 && DocTestExtract.containsDocTest(buf, off: 0, len: nBytes)
        buf.deallocate()
        if !hasDt {
            return
        }
        stats[0] +%= 1
        let rc: i32 = DriverDocVerify.spawnAl(alBin, "test", "--doc", path)
        if rc == 0 {
            stats[1] +%= 1
        } else {
            DriverDocVerify.printFailLoc("FAIL-DOCTEST", path, lineNo: 1)
            stats[2] +%= 1
        }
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
            if fk == 1 {
                DriverDocVerify.verifyMarkdownFile(alBin, mode: mode, pStr, &stats)
            } else if fk == 2 && mode == 1 {
                DriverDocVerify.verifyHtmlFile(alBin, pStr, &stats)
            } else if fk == 3 && mode == 1 {
                DriverDocVerify.verifyAlDocTests(alBin, pStr, &stats)
            }
        }
        pathPool.deallocate()
        pathOffs.deallocate()
        DriverDocVerify.printDocSummary(t0: t0, mode: mode, fCount: fCount, stats)
        stats[2] == 0 ? 0 : 1
    }

    /// Dispatches `al doc --verify|--sync|--sync-check <path>` (`-1` when unmatched).
    pub static fun tryDocVerifyOrSync(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if argc < 4 || !DriverFS.strEquals(cmd, "doc") {
            return -1
        }
        var mode: u32 = 0
        var target: Str = ""
        var i: i32 = 2
        while i < argc limit 128 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if DriverFS.strEquals(a, "--verify") {
                mode = 1
            } else if DriverFS.strEquals(a, "--sync") {
                mode = 2
            } else if DriverFS.strEquals(a, "--sync-check") {
                mode = 3
            } else if DriverFS.strLength(a) > 0 && (a as *u8)[0] != '-' {
                target = a
            }
            i +%= 1
        }
        if mode == 0 || DriverFS.strLength(target) == 0 {
            return -1
        }
        var selfBuf = Span<u8>(stack: 4096)
        let selfBin: Str = DriverPaths.resolveExePath(&selfBuf) > 0 ? selfBuf.ptr : unsafe { UnsafeRawBuffer.argvAt(argv, 0) }
        DriverDocVerify.runDocMode(t0: t0, selfBin, mode: mode, target)
    }
}

test "DriverDocVerify classifies file extensions and skipped directory names" {
    expect(DriverDocVerify.fileKindOfPath("docs/book.md") == 1 && DriverDocVerify.fileKindOfPath("dist/index.html") == 2 && DriverDocVerify.fileKindOfPath("std/core/error.al") == 3 && DriverDocVerify.fileKindOfPath("README.txt") == 0)
    expect(DriverDocVerify.isSkippedDirName(".git") && DriverDocVerify.isSkippedDirName(".esperluette") && !DriverDocVerify.isSkippedDirName("book"))
}
