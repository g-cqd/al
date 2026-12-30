/// Native Recursive Workspace Discovery, Test Scanner & Deterministic Partitioning (`BSOTA-16` Phase 1).
///
/// Powers `al test --list [--json] [--partition slice:m/n|hash:m/n] [dirs|files...]`,
/// `al lint <dir|files...>` recursive expansion, zero-alloc `hasTestBlock`, and FNV-1a/slice sharding.
mod compiler.driver.al_discover

use compiler.ast.tok_hash
use compiler.driver.al_affected
use compiler.driver.al_diag
use compiler.driver.al_fs
use compiler.driver.al_llvm_opt
use compiler.driver.al_sandbox

extern "C" {
    fun opendir(_ path: Str) -> Str
    fun readdir(_ dir: Str) -> Str
    fun closedir(_ dir: Str) -> i32
}

/// Native recursive `.al` discovery, test-block scanning, partitioning, and `--list` emitter.
pub struct DriverDiscover {
    /// Returns `true` iff `path` can be opened as a POSIX directory.
    pub static fun isDirectory(_ path: Str) -> bool {
        let dir: Str = opendir(path)
        if (dir as u64) == 0 { return false }
        let _c: i32 = closedir(dir)
        true
    }

    private static fun endsWithAl(_ s: Str) -> bool {
        let n: usize = DriverFS.strLength(s)
        if n < 3 { return false }
        let p = s as *u8
        p[n -% 3] == '.' && p[n -% 2] == 'a' && p[n -% 1] == 'l'
    }

    private static fun isSkippedDir(_ name: Str) -> bool {
        if DriverFS.strEquals(name, ".") || DriverFS.strEquals(name, "..") || DriverFS.strEquals(name, ".git") { return true }
        if DriverFS.strEquals(name, "build") || DriverFS.strEquals(name, ".al-cache") || DriverFS.strEquals(name, ".build") { return true }
        DriverFS.strEquals(name, "seed") || DriverFS.strEquals(name, "node_modules") || DriverFS.strEquals(name, ".esperluette")
    }

    private static fun joinPath(_ dir: Str, _ name: Str, out: inout Span<u8>) {
        var pos: usize = DriverFS.copyStr(dir, &out, at: 0)
        if pos > 0 && out[pos -% 1] == 0 { pos -%= 1 }
        while pos > 1 && out[pos -% 1] == '/' limit 32 { pos -%= 1 }
        if pos > 0 && out[pos -% 1] != '/' && pos +% 2 < out.count { out[pos] = '/'
            pos +%= 1 }
        let _end: usize = DriverFS.copyStr(name, &out, at: pos)
    }

    private static fun appendPath(_ p: Str, pathPool: inout Span<u8>, pathOffs: inout Span<u32>, meta: inout Span<u32>) {
        let n = meta[0] as usize
        let used = meta[1] as usize
        let pl: usize = DriverFS.strLength(p)
        if n >= pathOffs.count || used +% pl +% 2 >= pathPool.count {
            if meta.count >= 3 { meta[2] = 1 }
            return
        }
        pathOffs[n] = used as u32
        meta[1] = DriverFS.copyStr(p, &pathPool, at: used) as u32
        meta[0] = (n +% 1) as u32
    }

    private static fun isSubDirEntry(dt: u8, _ childPath: Str) -> bool { dt == 4 || (dt == 0 && DriverDiscover.isDirectory(childPath)) }

    private static fun collectRec(_ rootPath: Str, depth: u32, pathPool: inout Span<u8>, pathOffs: inout Span<u32>, meta: inout Span<u32>) {
        if depth > 24 { return }
        let dir: Str = opendir(rootPath)
        if (dir as u64) == 0 {
            if DriverDiscover.endsWithAl(rootPath) { DriverDiscover.appendPath(rootPath, &pathPool, &pathOffs, &meta) }
            return
        }
        let nameOff: usize = Target.os == .linux ? 19 : 21
        let typeOff: usize = Target.os == .linux ? 18 : 20
        var child = Span<u8>(stack: 1024)
        for _ in 0..16_384 {
            let ent: Str = readdir(dir)
            if (ent as u64) == 0 { break }
            let nameStr = ((ent as u64) +% (nameOff as u64)) as Str
            if DriverDiscover.isSkippedDir(nameStr) { continue }
            DriverDiscover.joinPath(rootPath, nameStr, &child)
            let dt: u8 = (ent as *u8)[typeOff]
            if DriverDiscover.isSubDirEntry(dt: dt, child.ptr) { DriverDiscover.collectRec(child.ptr, depth: depth +% 1, &pathPool, &pathOffs, &meta) }
            else if dt != 10 && DriverDiscover.endsWithAl(child.ptr) { DriverDiscover.appendPath(child.ptr, &pathPool, &pathOffs, &meta) }
        }
        let _c: i32 = closedir(dir)
    }

    /// Recursively collects `.al` files under `rootPath` (or adds `rootPath` directly if a `.al` file).
    pub static fun collectAlFiles(_ rootPath: Str, pathPool: inout Span<u8>, pathOffs: inout Span<u32>, meta: inout Span<u32>) {
        DriverDiscover.collectRec(rootPath, depth: 0, &pathPool, &pathOffs, &meta)
    }

    private static fun cmpPathOffs(_ pathPool: Span<u8>, aOff: u32, bOff: u32) -> i32 {
        var i = aOff as usize
        var j = bOff as usize
        for _ in 0..1024 {
            let ca: u8 = i < pathPool.count ? pathPool[i] : 0
            let cb: u8 = j < pathPool.count ? pathPool[j] : 0
            if ca != cb { return ca < cb ? -1 : 1 }
            if ca == 0 { return 0 }
            i +%= 1
            j +%= 1
        }
        0
    }

    /// Deterministically sorts `pathOffs[0..count)` lexicographically in-place (Shell sort, zero alloc).
    pub static fun sortPaths(_ pathPool: Span<u8>, pathOffs: inout Span<u32>, count: usize) {
        if count <= 1 { return }
        var gap: usize = count / 2
        while gap > 0 limit 32 {
            var i: usize = gap
            while i < count limit 65_536 {
                let key: u32 = pathOffs[i]
                var j: usize = i
                while j >= gap limit 65_536 {
                    if DriverDiscover.cmpPathOffs(pathPool, aOff: pathOffs[j -% gap], bOff: key) <= 0 { break }
                    pathOffs[j] = pathOffs[j -% gap]
                    j -%= gap
                }
                pathOffs[j] = key
                i +%= 1
            }
            gap = gap / 2
        }
    }

    private static fun startsWithLit(_ src: Span<u8>, at i: usize, _ lit: Span<u8>) -> bool {
        if i +% lit.count > src.count { return false }
        for k in 0..lit.count { if src[i +% k] != lit[k] { return false } }
        true
    }

    private static fun matchTestOrSuiteAt(_ src: Span<u8>, at i: usize) -> bool {
        var kwEnd: usize = 0
        if DriverDiscover.startsWithLit(src, at: i, b"test") { kwEnd = i +% 4 }
        else if DriverDiscover.startsWithLit(src, at: i, b"suite") { kwEnd = i +% 5 }
        else { return false }
        if kwEnd >= src.count || (src[kwEnd] != ' ' && src[kwEnd] != '\t') { return false }
        var j: usize = kwEnd +% 1
        while j < src.count && (src[j] == ' ' || src[j] == '\t') limit 64 { j +%= 1 }
        j < src.count && src[j] == '"'
    }

    private static fun skipLineComment(_ src: Span<u8>, from start: usize) -> usize {
        var i: usize = start +% 2
        while i < src.count && src[i] != '\n' limit 65_536 { i +%= 1 }
        i
    }

    private static fun skipStringLit(_ src: Span<u8>, from start: usize) -> usize {
        var i: usize = start +% 1
        while i < src.count limit 1_048_576 {
            if src[i] == '\\' { i +%= 2
                continue }
            if src[i] == '"' { return i +% 1 }
            i +%= 1
        }
        src.count
    }

    private static fun skipCharLit(_ src: Span<u8>, from start: usize) -> usize {
        if start +% 3 < src.count && src[start +% 1] == '\\' && src[start +% 3] == '\'' { return start +% 4 }
        (start +% 2 < src.count && src[start +% 2] == '\'') ? (start +% 3) : (start +% 1)
    }

    private static fun skipBlockComment(_ src: Span<u8>, from start: usize) -> usize {
        var i: usize = start +% 2
        var depth: u32 = 1
        while i < src.count && depth > 0 limit 1_048_576 {
            if DriverDiscover.startsWithLit(src, at: i, b"/*") { depth +%= 1
                i +%= 2 }
            else if DriverDiscover.startsWithLit(src, at: i, b"*/") { depth -%= 1
                i +%= 2 }
            else { i +%= 1 }
        }
        i
    }

    private static fun skipTriviaOrLit(_ src: Span<u8>, at i: usize) -> usize {
        if DriverDiscover.startsWithLit(src, at: i, b"//") { return DriverDiscover.skipLineComment(src, from: i) }
        if DriverDiscover.startsWithLit(src, at: i, b"/*") { return DriverDiscover.skipBlockComment(src, from: i) }
        if src[i] == '"' { return DriverDiscover.skipStringLit(src, from: i) }
        src[i] == '\'' ? DriverDiscover.skipCharLit(src, from: i) : i
    }

    /// Fast zero-allocation scanner returning `true` iff `src` declares a `test "..."` or `suite "..."` block
    /// outside `//` line comments, nested `/* ... */` block comments, string literals, and character literals.
    pub static fun hasTestBlock(_ src: Span<u8>) -> bool {
        var i: usize = 0
        var lineStart = true
        while i < src.count limit 4_194_304 {
            let b: u8 = src[i]
            if b == '\n' { lineStart = true
                i +%= 1
                continue }
            if lineStart && (b == ' ' || b == '\t' || b == '\r') { i +%= 1
                continue }
            let next: usize = DriverDiscover.skipTriviaOrLit(src, at: i)
            if next != i {
                if b == '"' || b == '\'' { lineStart = false }
                i = next
                continue
            }
            if lineStart && DriverDiscover.matchTestOrSuiteAt(src, at: i) { return true }
            lineStart = false
            i +%= 1
        }
        false
    }

    /// Computes deterministic 64-bit FNV-1a hash over `bytes`.
    pub static fun fnv1a64(_ bytes: Span<u8>) -> u64 {
        TokHash.fnv64Slice(bytes, off: 0, len: bytes.count)
    }

    private static fun parseUintSpan(_ p: *u8, from lo: usize, to hi: usize) -> u32 {
        if lo >= hi { return 0 }
        var v: u32 = 0
        for i in lo..hi {
            let c: u8 = p[i]
            if c < '0' || c > '9' { return 0 }
            v = v *% 10 +% ((c -% '0') as u32)
        }
        v
    }

    private static fun hasPrefixStr(_ s: Str, _ pfx: Str) -> bool {
        let n: usize = DriverFS.strLength(pfx)
        for i in 0..n { if (s as *u8)[i] != (pfx as *u8)[i] { return false } }
        true
    }

    private static fun partPrefixKind(_ spec: Str) -> u32 { DriverDiscover.hasPrefixStr(spec, "slice:") ? 1 : (DriverDiscover.hasPrefixStr(spec, "hash:") ? 2 : 0) }

    /// Parses `slice:m/n` (`out[0]=1`) or `hash:m/n` (`out[0]=2`) with 1-based `1 <= m <= n`.
    pub static fun parsePartition(_ spec: Str, out: inout Span<u32>) -> bool {
        let kind: u32 = DriverDiscover.partPrefixKind(spec)
        if kind == 0 { return false }
        let n: usize = DriverFS.strLength(spec)
        let numStart: usize = kind == 1 ? 6 : 5
        let p = spec as *u8
        var slash: usize = n
        for i in numStart..n { if p[i] == '/' { slash = i
            break } }
        if slash <= numStart || slash +% 1 >= n { return false }
        let m: u32 = DriverDiscover.parseUintSpan(p, from: numStart, to: slash)
        let tot: u32 = DriverDiscover.parseUintSpan(p, from: slash +% 1, to: n)
        if m == 0 || tot == 0 || m > tot { return false }
        out[0] = kind
        out[1] = m
        out[2] = tot
        true
    }

    /// Returns `true` iff item `idx` of `total` with relative path `path` belongs to `partCfg`.
    pub static fun matchesPartition(idx: usize, total: usize, _ path: Span<u8>, _ partCfg: Span<u32>) -> bool {
        let kind: u32 = partCfg[0]
        if kind == 0 { return true }
        let m = partCfg[1] as usize
        let n = partCfg[2] as usize
        if n == 0 || m == 0 || m > n { return false }
        if kind == 1 { return idx >= ((m -% 1) *% total) / n && idx < (m *% total) / n }
        ((DriverDiscover.fnv1a64(path) % (n as u64)) as usize) == (m -% 1)
    }

    private static fun parseListFlags(argc: i32, _ argv: Str, cfg: inout Span<u32>, partCfg: inout Span<u32>) -> bool {
        let argvPtr = argv as *u64
        var i: usize = 2
        let nArgs = argc as usize
        while i < nArgs limit nArgs +% 1 {
            let arg = argvPtr[i] as Str
            if DriverFS.strEquals(arg, "--list") { cfg[0] = 1
                i +%= 1 }
            else if DriverFS.strEquals(arg, "--json") || DriverFS.strEquals(arg, "--message-format=json") { cfg[1] = 1
                i +%= 1 }
            else if DriverFS.strEquals(arg, "--classify") { cfg[3] = 1
                i +%= 1 }
            else if DriverFS.strEquals(arg, "--partition") && i +% 1 < nArgs {
                if !DriverDiscover.parsePartition(argvPtr[i +% 1] as Str, &partCfg) { cfg[2] = 1 }
                i +%= 2
            } else if (DriverFS.strEquals(arg, "--since") || DriverLlvmOpt.isCliValueFlag(arg)) && i +% 1 < nArgs { i +%= 2 }
            else { i +%= 1 }
        }
        cfg[0] != 0
    }

    private static fun collectListInputs(argc: i32, _ argv: Str, pathPool: inout Span<u8>, pathOffs: inout Span<u32>, meta: inout Span<u32>) {
        let argvPtr = argv as *u64
        var hadPos = false
        var i: usize = 2
        let nArgs = argc as usize
        while i < nArgs limit nArgs +% 1 {
            let arg = argvPtr[i] as Str
            if DriverFS.strEquals(arg, "--partition") || DriverFS.strEquals(arg, "--since") || DriverLlvmOpt.isCliValueFlag(arg) { i +%= 2
                continue }
            if (arg as *u8)[0] == '-' { i +%= 1
                continue }
            hadPos = true
            DriverDiscover.collectAlFiles(arg, &pathPool, &pathOffs, &meta)
            i +%= 1
        }
        if !hadPos { DriverDiscover.collectAlFiles(".", &pathPool, &pathOffs, &meta) }
    }

    private static fun filterTestFiles(_ pathPool: Span<u8>, _ allOffs: Span<u32>, allCnt: usize, testOffs: inout Span<u32>) -> usize {
        var readBuf = Span<u8>.allocate(count: 1_048_576)
        defer { readBuf.deallocate() }
        var kept: usize = 0
        for i in 0..allCnt {
            let off = allOffs[i] as usize
            let pStr: Str = pathPool[off..pathPool.count].ptr
            let nBytes: usize = DriverFS.readFileInto(pStr, &readBuf, at: 0)
            if nBytes != 0xFFFF_FFFF && DriverDiscover.hasTestBlock(readBuf[0..nBytes]) {
                testOffs[kept] = allOffs[i]
                kept +%= 1
            }
        }
        kept
    }

    private static fun emitTestList(_ pathPool: Span<u8>, _ testOffs: Span<u32>, kept: usize, isJson: bool, classify: bool, _ partCfg: Span<u32>) {
        var scratch = Span<u8>.allocate(count: classify ? 1_048_576 : 16)
        defer { scratch.deallocate() }
        if isJson { DriverFS.printStr("[") }
        var first = true
        for i in 0..kept {
            let off = testOffs[i] as usize
            let pStr: Str = pathPool[off..pathPool.count].ptr
            let pSlice: Span<u8> = pathPool[off..(off +% DriverFS.strLength(pStr))]
            if !DriverDiscover.matchesPartition(idx: i, total: kept, pSlice, partCfg) { continue }
            DriverAffected.emitClassifiedListEntry(pStr, pSlice, isJson: isJson, classify: classify, first: first, &scratch)
            first = false
        }
        if isJson { DriverFS.printStr("]\n") }
    }

    /// Executes `al test --list [--classify] [--json] [--partition slice:m/n|hash:m/n] [dirs|files...]`, returning `-1` if `--list` is absent.
    pub static fun tryRunTestList(argc: i32, _ argv: Str) -> i32 {
        var cfg = Span<u32>(stack: 4)
        var partCfg = Span<u32>(stack: 4)
        if !DriverDiscover.parseListFlags(argc: argc, argv, &cfg, &partCfg) { return -1 }
        if cfg[2] != 0 {
            DriverFS.printStr("al test --list: invalid --partition spec (expected slice:m/n or hash:m/n)\n")
            return 2
        }
        let listCap: usize = (argc > 4096 ? (argc as usize) : 4096) +% 16
        let poolCap: usize = listCap > 4096 ? (listCap *% 128) : 1_048_576
        var pathPool = Span<u8>.allocate(count: poolCap)
        var allOffs = Span<u32>.allocate(count: listCap)
        var testOffs = Span<u32>.allocate(count: listCap)
        defer { pathPool.deallocate() }
        defer { allOffs.deallocate() }
        defer { testOffs.deallocate() }
        var meta = Span<u32>(stack: 3)
        DriverDiscover.collectListInputs(argc: argc, argv, &pathPool, &allOffs, &meta)
        let allCnt = meta[0] as usize
        DriverDiscover.sortPaths(pathPool, &allOffs, count: allCnt)
        let kept: usize = DriverDiscover.filterTestFiles(pathPool, allOffs, allCnt: allCnt, &testOffs)
        DriverDiscover.emitTestList(pathPool, testOffs, kept: kept, isJson: cfg[1] != 0, classify: cfg[3] != 0, partCfg)
        0
    }

    /// Strips `--sandbox*` flags for dynamically-sized CLI argument arrays, failing closed (`sbCfg[2]=2`) if `argc >= cleanArgv.count`.
    /// Delegates directly to `DriverSandbox.stripSandboxArgs` (which stops at `--`, `-`, or the first `.al` path and handles uncapped `argc`, `F-01`).
    pub static fun prepareCleanArgv(argc: i32, _ argv: Str, cleanArgv: inout Span<u64>, sbCfg: inout Span<u32>) -> i32 {
        sbCfg[0] = 0
        sbCfg[1] = 0
        sbCfg[2] = 0
        if argc < 0 || (argc as usize) >= cleanArgv.count {
            sbCfg[2] = 2
            return 0
        }
        DriverSandbox.stripSandboxArgs(argc: argc, argv, &cleanArgv, &sbCfg)
    }

    /// Returns `true` iff any positional CLI argument in `argv[firstArg..argc)` is a directory.
    pub static fun hasDirectoryArg(argc: i32, _ argv: Str, firstArg: usize) -> bool {
        let argvPtr = argv as *u64
        var i: usize = firstArg
        let nArgs = argc as usize
        while i < nArgs limit nArgs +% 1 {
            let arg = argvPtr[i] as Str
            if DriverLlvmOpt.isCliValueFlag(arg) || DriverFS.strEquals(arg, "--partition") { i +%= 2
                continue }
            if (arg as *u8)[0] == '-' { i +%= 1
                continue }
            if DriverDiscover.isDirectory(arg) { return true }
            i +%= 1
        }
        false
    }

    /// Resolves source pool byte capacity (`64 MiB` when expanding directory trees or `> 4` explicit files).
    pub static fun resolveSrcCap(modeCode: u32, cArgc: i32, _ cArgv: Str, isAuto: bool) -> usize {
        if (modeCode == 10 || (modeCode >= 19 && modeCode <= 22)) && DriverDiscover.hasDirectoryArg(argc: cArgc, cArgv, firstArg: 2) { return 67_108_864 }
        DriverDiag.resolveSrcPoolCap(cArgc: cArgc, isAuto: isAuto)
    }

    private static fun isAutoValueFlag(_ arg: Str) -> bool {
        DriverLlvmOpt.isCliValueFlag(arg) || DriverDiag.isDiagValueFlag(arg)
            || DriverFS.strEquals(arg, "--partition") || DriverFS.strEquals(arg, "--emit")
            || DriverFS.strEquals(arg, "--cert") || DriverFS.strEquals(arg, "-j")
            || DriverFS.strEquals(arg, "--jobs") || DriverFS.strEquals(arg, "-framework")
    }

    /// Collects all positional root file arguments in `argv[firstArg..argc)` before `--` for multi-root `--auto`.
    pub static fun collectAutoRoots(argc: i32, _ argv: Str, firstArg: usize, outRoots: inout Span<u64>) -> usize {
        let argvPtr = argv as *u64
        var i: usize = firstArg
        var count: usize = 0
        let nArgs = argc as usize
        while i < nArgs limit nArgs +% 1 {
            let arg = argvPtr[i] as Str
            if DriverFS.strEquals(arg, "--") { break }
            if DriverDiscover.isAutoValueFlag(arg) { i +%= 2
                continue }
            if (arg as *u8)[0] == '-' { i +%= 1
                continue }
            if count < outRoots.count { outRoots[count] = argvPtr[i]
                count +%= 1 }
            i +%= 1
        }
        count
    }

    /// Loads the deduplicated transitive module graph for ALL positional root files under `--auto`.
    pub static fun loadAutoGraph(
        argc: i32, _ argv: Str, firstArg: usize, _ fallbackPath: Str,
        pathPool: inout Span<u8>, pathOffs: inout Span<u32>,
        srcPool: inout Span<u8>, srcMeta: inout Span<u32>, order: inout Span<u32>
    ) -> usize {
        let cap: usize = (argc > 0 ? (argc as usize) : 1) +% 2
        var roots = Span<u64>.allocate(count: cap)
        defer { roots.deallocate() }
        var nRoots: usize = DriverDiscover.collectAutoRoots(argc: argc, argv, firstArg: firstArg, &roots)
        if nRoots == 0 && (fallbackPath as u64) != 0 {
            roots[0] = fallbackPath as u64
            nRoots = 1
        }
        DriverFS.discoverGraphRoots(roots, rootCount: nRoots, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
    }

    /// Loads explicit `.al` files AND recursively expands any directory arguments (sorted) for `al lint`.
    pub static fun loadLintFiles(
        argc: i32, _ argv: Str, firstArg: usize,
        pathPool: inout Span<u8>, pathOffs: inout Span<u32>,
        srcPool: inout Span<u8>, srcMeta: inout Span<u32>, order: inout Span<u32>
    ) -> usize {
        let argvPtr = argv as *u64
        var meta = Span<u32>(stack: 3)
        var i: usize = firstArg
        let nArgs = argc as usize
        while i < nArgs limit nArgs +% 1 {
            let arg = argvPtr[i] as Str
            if DriverLlvmOpt.isCliValueFlag(arg) || DriverFS.strEquals(arg, "--partition") { i +%= 2
                continue }
            if (arg as *u8)[0] == '-' { i +%= 1
                continue }
            if DriverDiscover.isDirectory(arg) { DriverDiscover.collectAlFiles(arg, &pathPool, &pathOffs, &meta) }
            else { DriverDiscover.appendPath(arg, &pathPool, &pathOffs, &meta) }
            i +%= 1
        }
        if meta[2] != 0 {
            DriverFS.printStr("al lint: input file pool exceeded\n")
            return 0
        }
        let nFiles = meta[0] as usize
        DriverDiscover.sortPaths(pathPool, &pathOffs, count: nFiles)
        var sOff: usize = 0
        for fi in 0..nFiles {
            let pOff = pathOffs[fi] as usize
            let pStr: Str = pathPool[pOff..pathPool.count].ptr
            let slen: usize = DriverFS.readFileInto(pStr, &srcPool, at: sOff)
            if slen == 0xFFFF_FFFF { DriverFS.printStr("al: cannot read: ")
                DriverFS.printStr(pStr)
                DriverFS.printStr("\n")
                return 0 }
            srcMeta[fi *% 2] = sOff as u32
            srcMeta[fi *% 2 +% 1] = slen as u32
            order[fi] = fi as u32
            sOff +%= slen
        }
        nFiles
    }
}

test "DriverDiscover hasTestBlock, partition parsing, and deterministic sharding" {
    expect(DriverDiscover.hasTestBlock(b"mod a\ntest \"ok\" { expect(true) }\n"))
    expect(DriverDiscover.hasTestBlock(b"mod a\nsuite \"grp\" {\n    test \"inner\" { expect(true) }\n}\n"))
    expect(!DriverDiscover.hasTestBlock(b"mod a\n// test \"commented\"\n/*\n  /* nested */\n  test \"in block\"\n*/\nlet s: Str = \"test \\\"str\\\"\"\n"))
    expect(!DriverDiscover.hasTestBlock(b"mod a\npub fun testHelper() -> u32 { 1 }\n"))
    var pc = Span<u32>(stack: 4)
    expect(DriverDiscover.parsePartition("slice:2/4", &pc) && pc[0] == 1 && pc[1] == 2 && pc[2] == 4)
    expect(DriverDiscover.parsePartition("hash:1/3", &pc) && pc[0] == 2 && pc[1] == 1 && pc[2] == 3)
    expect(!DriverDiscover.parsePartition("slice:0/3", &pc) && !DriverDiscover.parsePartition("hash:4/3", &pc))
}
