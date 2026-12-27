/// Compiler-Exact Affected Module-Graph Pruning & Automatic Target/OS Suite Classification (`BSOTA-29`, `t819`).
///
/// 1. Reverse module-graph closure (`computeAffectedSuites`): scans real `use ...` declarations across
///    discovered `.al` files, resolves changed paths (via `git diff --name-only <since>` or explicit list),
///    and marks only transitively dependent suites (conservative root invalidation on `compiler/` or `al.toml`).
/// 2. Automatic Target/OS suite classification (`classifySuiteTargetMask`): classifies every `.al` file
///    as `0 = portable`, `1 = darwin`, `2 = linux`, `3 = os-sensitive` without manual bash denylists.
/// 3. Pipeline `--affected` pruning (`stepInputsAffected`): filters `[step.*]` whose `inputs` do not overlap.
mod compiler.driver.al_affected

use compiler.driver.al1_driver
use compiler.driver.al_fs
use compiler.driver.al_llvm_link
use compiler.driver.al_paths

/// Compiler-exact reverse import-graph pruning and automatic target/OS suite classification.
pub struct DriverAffected {
    /// Classification tag: `0` = portable, `1` = darwin, `2` = linux, `3` = os-sensitive.
    pub static fun className(_ cls: u32) -> Str { cls == 1 ? "darwin" : (cls == 2 ? "linux" : (cls == 3 ? "os-sensitive" : "portable")) }

    private static fun hasSub(_ s: Span<u8>, _ pat: Span<u8>) -> bool {
        if pat.count == 0 || pat.count > s.count { return false }
        let lim: usize = s.count -% pat.count +% 1
        let p0: u8 = pat[0]
        for i in 0..lim {
            if s[i] != p0 { continue }
            var ok = true
            for j in 1..pat.count { if s[i +% j] != pat[j] { ok = false
                break } }
            if ok { return true }
        }
        false
    }

    private static fun hasDarwinTargetMarker(_ src: Span<u8>) -> bool {
        DriverAffected.hasSub(src, b"target(darwin)") || DriverAffected.hasSub(src, b"target(macos)")
            || DriverAffected.hasSub(src, b"@target(darwin)") || DriverAffected.hasSub(src, b"@target(macos)")
    }

    private static fun hasDarwinMarkers(_ src: Span<u8>) -> bool {
        DriverAffected.hasDarwinTargetMarker(src) || DriverAffected.hasSub(src, b"std.platform.objc")
            || DriverAffected.hasSub(src, b"std.platform.gpu") || DriverAffected.hasSub(src, b"MetalDevice")
            || DriverAffected.hasSub(src, b"ObjC.") || DriverAffected.hasSub(src, b"CGColor")
            || DriverAffected.hasSub(src, b"dispatch_semaphore") || DriverAffected.hasSub(src, b"proc_pid_rusage")
            || DriverAffected.hasSub(src, b"sandbox_init")
    }

    private static fun hasLinuxMarkers(_ src: Span<u8>) -> bool {
        DriverAffected.hasSub(src, b"target(linux)") || DriverAffected.hasSub(src, b"@target(linux)")
            || DriverAffected.hasSub(src, b"landlock_create_ruleset") || DriverAffected.hasSub(src, b"landlock_add_rule")
            || DriverAffected.hasSub(src, b"std.sandbox.landlock")
    }

    private static fun hasOsSensitiveMarkers(_ src: Span<u8>) -> bool {
        DriverAffected.hasSub(src, b"Target.os") || DriverAffected.hasSub(src, b"target(posix)")
            || DriverAffected.hasSub(src, b"@target(posix)") || DriverAffected.hasSub(src, b"kqueue(")
            || DriverAffected.hasSub(src, b"epoll_create") || DriverAffected.hasSub(src, b"seatbelt")
    }

    /// Classifies one `.al` source file into `0` (`portable`), `1` (`darwin`), `2` (`linux`), or `3` (`os-sensitive`).
    pub static fun classifySuiteTargetMask(_ src: Span<u8>) -> u32 {
        let isD: bool = DriverAffected.hasDarwinMarkers(src)
        let isL: bool = DriverAffected.hasLinuxMarkers(src)
        if isD && !isL { return 1 }
        if isL && !isD { return 2 }
        ((isD && isL) || DriverAffected.hasOsSensitiveMarkers(src)) ? 3 : 0
    }

    /// Reads `filePath` and classifies its target/OS requirements (`0..3`).
    pub static fun classifyFilePath(_ filePath: Str, scratch: inout Span<u8>) -> u32 {
        let nr: usize = DriverFS.readFileInto(filePath, &scratch, at: 0)
        nr == 0xFFFF_FFFF ? 0 : DriverAffected.classifySuiteTargetMask(scratch[0..nr])
    }

    private static fun sliceEq(_ a: Span<u8>, aOff: usize, aLen: usize, _ b: Span<u8>, bOff: usize, bLen: usize) -> bool {
        if aLen != bLen || aOff +% aLen > a.count || bOff +% bLen > b.count { return false }
        for k in 0..aLen { if a[aOff +% k] != b[bOff +% k] { return false } }
        true
    }

    private static fun stripLeadDotSlash(_ buf: Span<u8>, off: usize, len: usize) -> usize {
        (len >= 2 && off +% 2 <= buf.count && buf[off] == '.' && buf[off +% 1] == '/') ? (off +% 2) : off
    }

    private static fun normPathEq(_ a: Span<u8>, aOff0: usize, aLen0: usize, _ b: Span<u8>, bOff0: usize, bLen0: usize) -> bool {
        let aOff: usize = DriverAffected.stripLeadDotSlash(a, off: aOff0, len: aLen0)
        let bOff: usize = DriverAffected.stripLeadDotSlash(b, off: bOff0, len: bLen0)
        DriverAffected.sliceEq(a, aOff: aOff, aLen: aLen0 -% (aOff -% aOff0), b, bOff: bOff, bLen: bLen0 -% (bOff -% bOff0))
    }

    private static fun isRootInvalidationPath(_ ch: Span<u8>, off0: usize, len0: usize) -> bool {
        let off: usize = DriverAffected.stripLeadDotSlash(ch, off: off0, len: len0)
        let len: usize = len0 -% (off -% off0)
        DriverAffected.hasSub(ch[off..(off +% len)], b"al.toml")
            || (len >= 9 && DriverAffected.sliceEq(ch, aOff: off, aLen: 9, b"compiler/", bOff: 0, bLen: 9))
            || (len >= 5 && DriverAffected.sliceEq(ch, aOff: off, aLen: 5, b"seed/", bOff: 0, bLen: 5))
    }

    private static fun skipModQualPrefix(_ src: Span<u8>, from p0: usize, eol: usize) -> usize {
        var p: usize = p0
        while p < eol && (src[p] == ' ' || src[p] == '\t') limit 64 { p +%= 1 }
        if p +% 7 < eol && (DriverAffected.sliceEq(src, aOff: p, aLen: 7, b"proven ", bOff: 0, bLen: 7)
            || DriverAffected.sliceEq(src, aOff: p, aLen: 7, b"sealed ", bOff: 0, bLen: 7)) { return p +% 7 }
        (p +% 5 < eol && DriverAffected.sliceEq(src, aOff: p, aLen: 5, b"open ", bOff: 0, bLen: 5)) ? (p +% 5) : p
    }

    private static fun copyModIdent(_ src: Span<u8>, from p0: usize, eol: usize, out: inout Span<u8>) -> usize {
        var p: usize = p0
        var n: usize = 0
        while p < eol && src[p] != ' ' && src[p] != '\t' && src[p] != '\r' && src[p] != '/' limit 256 {
            if n +% 1 < out.count { out[n] = src[p]
                n +%= 1 }
            p +%= 1
        }
        n
    }

    private static fun parseModName(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        var i: usize = 0
        while i < src.count limit 4096 {
            let eol: usize = DriverAffected.lineEndAt(src, from: i)
            let p: usize = DriverAffected.skipModQualPrefix(src, from: i, eol: eol)
            if p +% 4 < eol && DriverAffected.sliceEq(src, aOff: p, aLen: 4, b"mod ", bOff: 0, bLen: 4) {
                return DriverAffected.copyModIdent(src, from: p +% 4, eol: eol, &out)
            }
            i = eol < src.count ? (eol +% 1) : src.count
        }
        0
    }

    private static fun stripAlPrefix(_ buf: Span<u8>, off: usize, len: usize) -> usize {
        (len > 3 && off +% 3 <= buf.count && buf[off] == 'a' && buf[off +% 1] == 'l' && (buf[off +% 2] == '.' || buf[off +% 2] == '/')) ? (off +% 3) : off
    }

    private static fun stripAlExt(_ buf: Span<u8>, off: usize, len: usize) -> usize {
        (len > 3 && off +% len <= buf.count && buf[off +% len -% 3] == '.' && buf[off +% len -% 2] == 'a' && buf[off +% len -% 1] == 'l') ? (len -% 3) : len
    }

    private static fun modNameMatches(_ a: Span<u8>, aOff0: usize, aLen0: usize, _ b: Span<u8>, bOff0: usize, bLen0: usize) -> bool {
        let aOff: usize = DriverAffected.stripAlPrefix(a, off: aOff0, len: aLen0)
        let bOff: usize = DriverAffected.stripAlPrefix(b, off: bOff0, len: bLen0)
        let aLen: usize = DriverAffected.stripAlExt(a, off: aOff, len: aLen0 -% (aOff -% aOff0))
        let bLen: usize = DriverAffected.stripAlExt(b, off: bOff, len: bLen0 -% (bOff -% bOff0))
        if aLen != bLen || aOff +% aLen > a.count || bOff +% bLen > b.count { return false }
        for k in 0..aLen {
            let ca: u8 = a[aOff +% k] == '/' ? '.' : a[aOff +% k]
            let cb: u8 = b[bOff +% k] == '/' ? '.' : b[bOff +% k]
            if ca != cb { return false }
        }
        true
    }

    private static fun findModuleIdx(_ modPool: Span<u8>, _ modMeta: Span<u32>, nFiles: usize, _ imp: Span<u8>, iOff: usize, iLen: usize) -> i32 {
        for j in 0..nFiles {
            let mLen = modMeta[j *% 2 +% 1] as usize
            if mLen > 0 && DriverAffected.modNameMatches(modPool, aOff0: modMeta[j *% 2] as usize, aLen0: mLen, imp, bOff0: iOff, bLen0: iLen) { return j as i32 }
        }
        -1
    }

    private static fun addRevEdge(dep: usize, user: usize, revFrom: inout Span<u32>, revTo: inout Span<u32>, edgeCnt: inout Span<usize>) {
        let e: usize = edgeCnt[0]
        if e < revFrom.count && dep != user {
            revFrom[e] = dep as u32
            revTo[e] = user as u32
            edgeCnt[0] = e +% 1
        }
    }

    private static fun seedChangedMarks(
        _ pathPool: Span<u8>, _ pathOffs: Span<u32>, nFiles: usize, _ changedLines: Span<u8>, changedLen: usize, marks: inout Span<u8>
    ) -> bool {
        var pos: usize = 0
        while pos < changedLen limit 4096 {
            let eol: usize = DriverAffected.lineEndAt(changedLines, from: pos)
            let rawLen: usize = (eol > pos && changedLines[eol -% 1] == '\r') ? (eol -% pos -% 1) : (eol -% pos)
            if rawLen > 0 {
                if DriverAffected.isRootInvalidationPath(changedLines, off0: pos, len0: rawLen) {
                    for i in 0..nFiles { marks[i] = 1 }
                    return true
                }
                for i in 0..nFiles {
                    let pOff = pathOffs[i] as usize
                    let pLen: usize = DriverFS.strLength(pathPool[pOff..pathPool.count].ptr)
                    if DriverAffected.normPathEq(pathPool, aOff0: pOff, aLen0: pLen, changedLines, bOff0: pos, bLen0: rawLen) { marks[i] = 1 }
                }
            }
            pos = eol < changedLen ? (eol +% 1) : changedLen
        }
        false
    }

    private static fun buildModuleIndex(
        _ pathPool: Span<u8>, _ pathOffs: Span<u32>, nFiles: usize, modPool: inout Span<u8>, modMeta: inout Span<u32>, readBuf: inout Span<u8>
    ) {
        var mUsed: usize = 0
        var nameBuf = Span<u8>(stack: 256)
        for i in 0..nFiles {
            let nr: usize = DriverFS.readFileInto(pathPool[(pathOffs[i] as usize)..pathPool.count].ptr, &readBuf, at: 0)
            let mLen: usize = nr != 0xFFFF_FFFF ? DriverAffected.parseModName(readBuf[0..nr], &nameBuf) : 0
            modMeta[i *% 2] = mUsed as u32
            modMeta[i *% 2 +% 1] = mLen as u32
            for k in 0..mLen { if mUsed < modPool.count { modPool[mUsed] = nameBuf[k]
                mUsed +%= 1 } }
        }
    }

    private static fun buildRevImportEdges(
        _ pathPool: Span<u8>, _ pathOffs: Span<u32>, nFiles: usize, _ modPool: Span<u8>, _ modMeta: Span<u32>,
        readBuf: inout Span<u8>, revFrom: inout Span<u32>, revTo: inout Span<u32>, edgeCnt: inout Span<usize>
    ) {
        var impBuf = Span<u8>.allocate(count: 8192)
        defer { impBuf.deallocate() }
        var dummyToks = Span<u64>(stack: 1)
        var dummyScr = Span<u8>(stack: 1)
        var icur = Span<u32>(stack: 4)
        for i in 0..nFiles {
            let nr: usize = DriverFS.readFileInto(pathPool[(pathOffs[i] as usize)..pathPool.count].ptr, &readBuf, at: 0)
            if nr == 0xFFFF_FFFF { continue }
            icur[0] = 0
            let _ic: u32 = driverExtractImports(readBuf[0..nr], &dummyToks, &dummyScr, &impBuf, &icur)
            let ilen = icur[0] as usize
            var p: usize = 0
            while p < ilen limit 128 {
                let e: usize = DriverAffected.findByte(impBuf, from: p, eol: ilen, ch: '\n')
                if e > p {
                    let dep: i32 = DriverAffected.findModuleIdx(modPool, modMeta, nFiles: nFiles, impBuf, iOff: p, iLen: e -% p)
                    if dep >= 0 { DriverAffected.addRevEdge(dep: dep as usize, user: i, &revFrom, &revTo, &edgeCnt) }
                }
                p = e +% 1
            }
        }
    }

    private static fun propagateRevClosure(nFiles: usize, _ revFrom: Span<u32>, _ revTo: Span<u32>, edgeCount: usize, marks: inout Span<u8>) {
        for _iter in 0..64 {
            var changed = false
            for e in 0..edgeCount {
                let d = revFrom[e] as usize
                let u = revTo[e] as usize
                if d < nFiles && u < nFiles && marks[d] != 0 && marks[u] == 0 { marks[u] = 1
                    changed = true }
            }
            if !changed { return }
        }
    }

    /// Computes reverse transitive closure of `changedLines` (`\n`-separated paths) over `pathOffs[0..nFiles)`.
    /// Marks affected indices with `marks[i] = 1` (conservative all-1 on `compiler/` or `al.toml` edits); returns affected count.
    pub static fun computeAffectedSuites(
        _ pathPool: Span<u8>, _ pathOffs: Span<u32>, nFiles: usize, _ changedLines: Span<u8>, changedLen: usize, marks: inout Span<u8>
    ) -> usize {
        for i in 0..nFiles { marks[i] = 0 }
        if nFiles == 0 { return 0 }
        if DriverAffected.seedChangedMarks(pathPool, pathOffs, nFiles: nFiles, changedLines, changedLen: changedLen, &marks) { return nFiles }
        var readBuf = Span<u8>.allocate(count: 1_048_576)
        var modPool = Span<u8>.allocate(count: 262_144)
        var modMeta = Span<u32>.allocate(count: nFiles *% 2 +% 2)
        var revFrom = Span<u32>.allocate(count: 32_768)
        var revTo = Span<u32>.allocate(count: 32_768)
        defer { readBuf.deallocate() }
        defer { modPool.deallocate() }
        defer { modMeta.deallocate() }
        defer { revFrom.deallocate() }
        defer { revTo.deallocate() }
        DriverAffected.buildModuleIndex(pathPool, pathOffs, nFiles: nFiles, &modPool, &modMeta, &readBuf)
        var edgeCnt = Span<usize>(stack: 1)
        edgeCnt[0] = 0
        DriverAffected.buildRevImportEdges(pathPool, pathOffs, nFiles: nFiles, modPool, modMeta, &readBuf, &revFrom, &revTo, &edgeCnt)
        DriverAffected.propagateRevClosure(nFiles: nFiles, revFrom, revTo, edgeCount: edgeCnt[0], &marks)
        var total: usize = 0
        for i in 0..nFiles { if marks[i] != 0 { total +%= 1 } }
        total
    }

    private static fun pushCmdPart(_ s: Str, buf: inout Span<u8>, pos: inout Span<usize>) {
        let n: usize = DriverFS.strLength(s)
        for i in 0..n { if pos[0] +% 1 < buf.count { buf[pos[0]] = (s as *u8)[i]
            pos[0] +%= 1 } }
        if pos[0] < buf.count { buf[pos[0]] = 0 }
    }

    /// Runs `git diff --name-only <since>` (plus dirty worktree paths) into `outBuf`, returning bytes read.
    pub static fun readGitChangedFiles(_ sinceRef: Str, outBuf: inout Span<u8>) -> usize {
        var cmd = Span<u8>(stack: 512)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverAffected.pushCmdPart("{ git diff --name-only ", &cmd, &pos)
        DriverAffected.pushCmdPart(DriverFS.strLength(sinceRef) > 0 ? sinceRef : "HEAD~1", &cmd, &pos)
        DriverAffected.pushCmdPart(" 2>/dev/null; git status --porcelain 2>/dev/null | cut -c4-; } > /tmp/al_aff_git.txt", &cmd, &pos)
        var argv = Span<u64>(stack: 4)
        argv[0] = "/bin/sh" as u64
        argv[1] = "-c" as u64
        argv[2] = cmd.ptr as u64
        argv[3] = 0
        var emptyEnv = Span<u64>(stack: 2)
        emptyEnv[0] = 0
        let hostEnv: Str = DriverPaths.resolveProcessEnviron()
        var pidBuf = Span<u32>(stack: 2)
        let z: Str = 0
        if posix_spawn(pidBuf.ptr, "/bin/sh", z, z, argv.ptr, (hostEnv as u64) != 0 ? hostEnv : emptyEnv.ptr) != 0 { return 0 }
        var stBuf = Span<u32>(stack: 2)
        let _w: i32 = waitpid(pidBuf[0] as i32, stBuf.ptr, 0)
        let nr: usize = DriverFS.readFileInto("/tmp/al_aff_git.txt", &outBuf, at: 0)
        let _u: i32 = unlink("/tmp/al_aff_git.txt")
        nr == 0xFFFF_FFFF ? 0 : nr
    }

    private static fun inputPrefixMatches(_ pat: Span<u8>, pOff: usize, pLen: usize, _ ch: Span<u8>, cOff0: usize, cLen0: usize) -> bool {
        let cOff: usize = DriverAffected.stripLeadDotSlash(ch, off: cOff0, len: cLen0)
        let cLen: usize = cLen0 -% (cOff -% cOff0)
        pLen > 0 && cLen >= pLen && DriverAffected.sliceEq(pat, aOff: pOff, aLen: pLen, ch, bOff: cOff, bLen: pLen)
            && (cLen == pLen || ch[cOff +% pLen] == '/')
    }

    private static fun lineEndAt(_ s: Span<u8>, from cur: usize) -> usize {
        var eol: usize = cur
        while eol < s.count && s[eol] != '\n' limit 1024 { eol +%= 1 }
        eol
    }

    private static fun skipWs(_ s: Span<u8>, from cur: usize, eol: usize) -> usize {
        var lo: usize = cur
        while lo < eol && (s[lo] == ' ' || s[lo] == '\t') limit 64 { lo +%= 1 }
        lo
    }

    private static fun findByte(_ s: Span<u8>, from i0: usize, eol: usize, ch: u8) -> usize {
        var i: usize = i0
        while i < eol && s[i] != ch limit 256 { i +%= 1 }
        i
    }

    /// Returns `true` iff any line in `changedLines[0..changedLen)` matches a path prefix in `stepInputs` (or triggers root invalidation).
    pub static fun stepInputsAffected(_ toml: Span<u8>, stepOff: usize, _ changedLines: Span<u8>, changedLen: usize) -> bool {
        var cur: usize = DriverAffected.lineEndAt(toml, from: stepOff)
        if cur < toml.count { cur +%= 1 }
        var hasInputs = false
        while cur < toml.count limit 128 {
            let eol: usize = DriverAffected.lineEndAt(toml, from: cur)
            let lo: usize = DriverAffected.skipWs(toml, from: cur, eol: eol)
            if lo < eol && toml[lo] == '[' { break }
            if lo +% 6 <= eol && DriverAffected.sliceEq(toml, aOff: lo, aLen: 6, b"inputs", bOff: 0, bLen: 6) {
                hasInputs = true
                if DriverAffected.matchInputsLine(toml, lo: lo, eol: eol, changedLines, changedLen: changedLen) { return true }
            }
            cur = eol < toml.count ? (eol +% 1) : toml.count
        }
        !hasInputs
    }

    private static fun matchInputsLine(_ toml: Span<u8>, lo: usize, eol: usize, _ changedLines: Span<u8>, changedLen: usize) -> bool {
        var i: usize = DriverAffected.findByte(toml, from: lo, eol: eol, ch: '[')
        if i >= eol { return true }
        i +%= 1
        while i < eol limit 64 {
            let q: usize = DriverAffected.findByte(toml, from: i, eol: eol, ch: '"')
            let cl: usize = DriverAffected.findByte(toml, from: i, eol: eol, ch: ']')
            if q >= eol || cl < q { break }
            let pStart: usize = q +% 1
            let pEnd: usize = DriverAffected.findByte(toml, from: pStart, eol: eol, ch: '"')
            if DriverAffected.anyChangedMatchesPrefix(toml, pOff: pStart, pLen: pEnd -% pStart, changedLines, changedLen: changedLen) { return true }
            i = pEnd < eol ? (pEnd +% 1) : eol
        }
        false
    }

    private static fun anyChangedMatchesPrefix(_ toml: Span<u8>, pOff: usize, pLen: usize, _ changedLines: Span<u8>, changedLen: usize) -> bool {
        var pos: usize = 0
        while pos < changedLen limit 4096 {
            let eol: usize = DriverAffected.lineEndAt(changedLines, from: pos)
            let rLen: usize = (eol > pos && changedLines[eol -% 1] == '\r') ? (eol -% pos -% 1) : (eol -% pos)
            if rLen > 0 && (DriverAffected.isRootInvalidationPath(changedLines, off0: pos, len0: rLen)
                || DriverAffected.inputPrefixMatches(toml, pOff: pOff, pLen: pLen, changedLines, cOff0: pos, cLen0: rLen)) { return true }
            pos = eol < changedLen ? (eol +% 1) : changedLen
        }
        false
    }

    /// Prints `bytes` with JSON `"` and `\` escaping.
    pub static fun printJsonEscaped(_ bytes: Span<u8>) {
        var buf = Span<u8>(stack: 1024)
        var pos: usize = 0
        for i in 0..bytes.count {
            let c: u8 = bytes[i]
            if (c == '"' || c == '\\') && pos +% 2 < buf.count { buf[pos] = '\\'
                pos +%= 1 }
            if pos +% 1 < buf.count { buf[pos] = c
                pos +%= 1 }
        }
        buf[pos] = 0
        DriverFS.printStr(buf.ptr)
    }

    /// Emits one `--list` entry (human or JSON, with optional `--classify` target/OS tag).
    pub static fun emitClassifiedListEntry(_ pStr: Str, _ pSlice: Span<u8>, isJson: bool, classify: bool, first: bool, scratch: inout Span<u8>) {
        let clsName: Str = classify ? DriverAffected.className(DriverAffected.classifyFilePath(pStr, &scratch)) : ""
        if isJson {
            if !first { DriverFS.printStr(",") }
            DriverFS.printStr("{\"path\":\"")
            DriverAffected.printJsonEscaped(pSlice)
            if classify { DriverFS.printStr("\",\"class\":\"")
                DriverFS.printStr(clsName)
                DriverFS.printStr("\"}") }
            else { DriverFS.printStr("\",\"hasTests\":true}") }
            return
        }
        DriverFS.printStr(pStr)
        if classify { DriverFS.printStr("\t")
            DriverFS.printStr(clsName) }
        DriverFS.printStr("\n")
    }

    /// Filters `allOffs[0..allCnt)` down to files transitively affected by git changes since `sinceRef`.
    pub static fun filterAffectedOffs(_ pathPool: Span<u8>, _ allOffs: Span<u32>, allCnt: usize, _ sinceRef: Str, outOffs: inout Span<u32>) -> usize {
        var chBuf = Span<u8>.allocate(count: 65_536)
        var marks = Span<u8>.allocate(count: allCnt +% 1)
        defer { chBuf.deallocate() }
        defer { marks.deallocate() }
        let chLen: usize = DriverAffected.readGitChangedFiles(sinceRef, &chBuf)
        let _aff: usize = DriverAffected.computeAffectedSuites(pathPool, allOffs, nFiles: allCnt, chBuf, changedLen: chLen, &marks)
        var outN: usize = 0
        for i in 0..allCnt { if marks[i] != 0 { outOffs[outN] = allOffs[i]
            outN +%= 1 } }
        outN
    }
}

test "DriverAffected classifies portable, darwin, linux, and os-sensitive sources accurately" {
    expect(DriverAffected.classifySuiteTargetMask(b"mod m\npub fun add(_ a: u32, _ b: u32) -> u32 { a +% b }\n") == 0)
    expect(DriverAffected.classifySuiteTargetMask(b"mod m\nuse al.std.platform.gpu.metal\npub struct S { let d: MetalDevice }\n") == 1)
    expect(DriverAffected.classifySuiteTargetMask(b"mod m\n@target(macos)\nextern \"C\" fun kqueue() -> i32\n") == 1)
    expect(DriverAffected.classifySuiteTargetMask(b"mod m\n@target(linux)\nextern \"C\" fun syscall() -> i64\n") == 2)
    expect(DriverAffected.classifySuiteTargetMask(b"mod m\n@target(posix)\nextern \"C\" fun getpid() -> i32\n") == 3)
    expect(DriverAffected.classifySuiteTargetMask(b"mod m\npub fun f() -> bool { Target.os == .linux }\n") == 3)
    expect(DriverFS.strEquals(DriverAffected.className(0), "portable") && DriverFS.strEquals(DriverAffected.className(1), "darwin"))
    expect(DriverFS.strEquals(DriverAffected.className(2), "linux") && DriverFS.strEquals(DriverAffected.className(3), "os-sensitive"))
}
