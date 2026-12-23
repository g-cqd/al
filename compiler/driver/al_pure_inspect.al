/// Pure-`al` Developer/Agent Inspection & Built-In Reference Guide CLI (`al map`, `al show`, `al guide`).
///
/// Mirrors Blood's agent-first developer commands:
/// - `al map [--sig] [--deps] [--auto] <file.al>`: compact module/signature/dependency map.
/// - `al show [--callers] [--auto] <symbol> <file.al>`: symbol declaration + exact `file:line` call sites.
/// - `al guide [overview|prove|perf|ffi|caps|list]`: built-in version-locked language & CLI reference cards.
mod compiler.driver.al_pure_inspect

use compiler.driver.al_pure_fs

/// Pure-`al` CLI handler for `al map`, `al show`, and `al guide`.
pub struct PureInspectCli {
    private static fun isIdentByte(_ b: u8) -> bool {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_'
    }

    private static fun matchAt(_ s: Span<u8>, at idx: usize, hi: usize, _ pat: Span<u8>) -> bool {
        if idx +% pat.count > hi || idx +% pat.count > s.count {
            return false
        }
        for j in 0..pat.count {
            if s[idx +% j] != pat[j] {
                return false
            }
        }
        true
    }

    private static fun matchCStr(_ s: Span<u8>, at idx: usize, hi: usize, _ pat: Str) -> bool {
        let pl: usize = PureFS.strLength(pat)
        if pl == 0 || idx +% pl > hi || idx +% pl > s.count {
            return false
        }
        let pp: *u8 = pat
        for j in 0..pl {
            if s[idx +% j] != pp[j] {
                return false
            }
        }
        true
    }

    private static fun findLineEnd(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        for i < hi && s[i] != '\n' limit 8192 {
            i +%= 1
        }
        i
    }

    private static fun skipHorizWs(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        for i < hi && (s[i] == ' ' || s[i] == '\t') limit 256 {
            i +%= 1
        }
        i
    }

    private static fun printSlice(_ s: Span<u8>, lo: usize, hi: usize) {
        if hi > lo && hi <= s.count {
            let _w: bool = PureFS.writeAll(1, s[lo..hi], byteCount: hi -% lo)
        }
    }

    private static fun printGuideProveOrPerf(_ topic: Str) -> i32 {
        if PureFS.strEquals(topic, "prove") {
            PureFS.printStr("al guide (prove) — RUP/LRAT + Difference-Graph + Beat-CompCert Verification\n")
            PureFS.printStr("  al verify --auto file.al              : check specs + emit RUP-certified proofs\n")
            PureFS.printStr("  al profile --prove --auto file.al     : PROVED vs CHECKED bounds census & % loop-proved\n")
            PureFS.printStr("  al build --cert-llvm / --cert-tpde    : certify LLVM passes / TPDE ARM64 binary with RUP\n")
            return 0
        }
        if PureFS.strEquals(topic, "perf") {
            PureFS.printStr("al guide (perf) — Zero-Overhead Profiling & Incremental Builds\n")
            PureFS.printStr("  al build --fast                       : single-pass TPDE dev backend (<65ms)\n")
            PureFS.printStr("  al build -O3 --cache .al_cache        : parallel per-module SHA-256 cache + seal skip\n")
            PureFS.printStr("  al profile --static bin               : ARM64 .text bytes, insns, BRK traps, BL calls\n")
            return 0
        }
        -1
    }

    private static fun printGuideFfiOrCaps(_ topic: Str) -> i32 {
        if PureFS.strEquals(topic, "ffi") {
            PureFS.printStr("al guide (ffi) — @export(\"C\"), Shared Libraries & Bindgen\n")
            PureFS.printStr("  @export(\"C\") / @export(\"sym\")         : export unmangled C-ABI symbol (keeps spec requires)\n")
            PureFS.printStr("  al build --shared --fp-mode=ftz       : emit .dylib/.so with optional FTZ denormal mode\n")
            PureFS.printStr("  al bindgen --c-header | --python      : emit C11 .h header or Python 3 ctypes wrapper\n")
            return 0
        }
        if PureFS.strEquals(topic, "caps") {
            PureFS.printStr("al guide (caps) — Open-World Trust Boundaries & Manifest Sandboxing\n")
            PureFS.printStr("  al audit --boundaries [--json] file   : classify proven mods, unsafe, native (mmap/gpu/dl/io)\n")
            PureFS.printStr("  al audit --caps al.toml file.al       : fail-closed [capabilities] allow & ffi_symbols check\n")
            return 0
        }
        -1
    }

    /// Prints built-in topic documentation (`al guide [topic]`).
    pub static fun runGuide(_ topic: Str) -> i32 {
        if PureFS.strLength(topic) == 0 || PureFS.strEquals(topic, "overview") {
            PureFS.printStr("al guide (overview) — Pure-al Self-Hosted Verified Systems Language\n")
            PureFS.printStr("  Core laws: proven mod (0 unsafe), spec { requires/ensures/effects }, Span<T> bounds-checked, linear RAII.\n")
            PureFS.printStr("  Everyday: al check | al verify | al test [--doc|--check-leaks] | al build [-O3|--fast|--shared]\n")
            PureFS.printStr("  Cert/DX:  al profile --prove|--static | al map --sig | al show --callers | al audit --boundaries|--caps\n")
            PureFS.printStr("  Topics:   al guide list | prove | perf | ffi | caps\n")
            return 0
        }
        if PureFS.strEquals(topic, "list") {
            PureFS.printStr("al guide topics: overview, prove, perf, ffi, caps\n")
            return 0
        }
        let r1: i32 = PureInspectCli.printGuideProveOrPerf(topic)
        if r1 >= 0 {
            return r1
        }
        let r2: i32 = PureInspectCli.printGuideFfiOrCaps(topic)
        if r2 >= 0 {
            return r2
        }
        PureFS.printStr("al guide: unknown topic (run `al guide list`)\n")
        2
    }

    private static fun isPublicDeclLine(_ src: Span<u8>, p: usize, le: usize) -> bool {
        PureInspectCli.matchAt(src, at: p, hi: le, b"pub fun ")
            || PureInspectCli.matchAt(src, at: p, hi: le, b"pub static fun ")
            || PureInspectCli.matchAt(src, at: p, hi: le, b"pub struct ")
            || PureInspectCli.matchAt(src, at: p, hi: le, b"pub enum ")
            || PureInspectCli.matchAt(src, at: p, hi: le, b"pub protocol ")
    }

    private static fun trimBraceEnd(_ src: Span<u8>, p: usize, le: usize) -> usize {
        for k in p..le {
            if src[k] == '{' {
                return k
            }
        }
        le
    }

    private static fun printMapModule(_ path: Str, _ src: Span<u8>, showSig: bool, showDeps: bool) {
        PureFS.printStr(path)
        PureFS.printStr(":\n")
        var pos: usize = 0
        for pos < src.count limit 32_768 {
            let le: usize = PureInspectCli.findLineEnd(src, pos0: pos, hi: src.count)
            let p: usize = PureInspectCli.skipHorizWs(src, pos0: pos, hi: le)
            if showDeps && PureInspectCli.matchAt(src, at: p, hi: le, b"use ") {
                PureFS.printStr("  ")
                PureInspectCli.printSlice(src, lo: p, hi: le)
                PureFS.printStr("\n")
            } else if showSig && PureInspectCli.isPublicDeclLine(src, p: p, le: le) {
                PureFS.printStr("  ")
                PureInspectCli.printSlice(src, lo: p, hi: PureInspectCli.trimBraceEnd(src, p: p, le: le))
                PureFS.printStr("\n")
            }
            pos = le < src.count ? (le +% 1) : src.count
        }
    }

    /// Loads either a single file or full `--auto` dependency graph into caller-provided arenas.
    pub static fun loadTargetGraph(
        isAuto: bool, _ target: Str,
        pathPool: inout Span<u8>, pathOffs: inout Span<u32>,
        srcPool: inout Span<u8>, srcMeta: inout Span<u32>, order: inout Span<u32>
    ) -> usize {
        if isAuto {
            return PureFS.discoverGraph(target, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        }
        let nb: usize = PureFS.readFileInto(target, &srcPool, at: 0)
        if nb == 0xFFFF_FFFF || nb == 0 {
            return 0
        }
        let _c: usize = PureFS.copyStr(target, &pathPool, at: 0)
        pathOffs[0] = 0
        srcMeta[0] = 0
        srcMeta[1] = nb as u32
        order[0] = 0
        1
    }

    private static fun parseMapArgs(argc: i32, _ argv: Str, flags: inout Span<u32>) -> Str {
        var target: Str = ""
        var i: i32 = 2
        for i < argc limit 32 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if PureFS.strEquals(a, "--sig") {
                flags[0] |= 1
            } else if PureFS.strEquals(a, "--deps") {
                flags[0] |= 2
            } else if PureFS.strEquals(a, "--auto") {
                flags[0] |= 4
            } else if PureFS.strLength(a) > 0 && (a as *u8)[0] != '-' {
                target = a
            }
            i +%= 1
        }
        if (flags[0] & 3) == 0 {
            flags[0] |= 1
        }
        target
    }

    private static fun runMap(t0: u64, argc: i32, _ argv: Str) -> i32 {
        var flags = Span<u32>(stack: 1)
        let target: Str = PureInspectCli.parseMapArgs(argc: argc, argv, &flags)
        if PureFS.strLength(target) == 0 {
            PureFS.printStr("usage: al map [--sig] [--deps] [--auto] <file.al>\n")
            return 2
        }
        var pathPool = Span<u8>(heap: 262_144)
        var pathOffs = Span<u32>(heap: 1024)
        var srcPool = Span<u8>(heap: 4_194_304)
        var srcMeta = Span<u32>(heap: 2048)
        var order = Span<u32>(heap: 1024)
        let fc: usize = PureInspectCli.loadTargetGraph(isAuto: (flags[0] & 4) != 0, target, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        for idx in 0..fc {
            let fi = order[idx] as usize
            let pStr: Str = pathPool[(pathOffs[fi] as usize)..pathPool.count].ptr
            let so = srcMeta[fi *% 2] as usize
            let sl = srcMeta[fi *% 2 +% 1] as usize
            PureInspectCli.printMapModule(pStr, srcPool[so..(so +% sl)], showSig: (flags[0] & 1) != 0, showDeps: (flags[0] & 2) != 0)
        }
        PureFS.printStr("al-map: ")
        PureFS.printU32(fc as u32)
        PureFS.printStr(" modules (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        pathPool.deallocate()
        pathOffs.deallocate()
        srcPool.deallocate()
        srcMeta.deallocate()
        order.deallocate()
        0
    }

    private static fun lineContainsSym(_ src: Span<u8>, pos: usize, le: usize, _ sym: Str, sl: usize) -> bool {
        var k: usize = pos
        for k +% sl <= le limit 4096 {
            if PureInspectCli.matchCStr(src, at: k, hi: le, sym) {
                let bOk: bool = k == pos || !PureInspectCli.isIdentByte(src[k -% 1])
                let aOk: bool = k +% sl >= le || !PureInspectCli.isIdentByte(src[k +% sl])
                if bOk && aOk {
                    return true
                }
            }
            k +%= 1
        }
        false
    }

    private static fun scanCallersInModule(_ path: Str, _ src: Span<u8>, _ sym: Str, hits: inout Span<u32>) {
        let sl: usize = PureFS.strLength(sym)
        var pos: usize = 0
        var lineNo: u32 = 1
        for pos < src.count limit 32_768 {
            let le: usize = PureInspectCli.findLineEnd(src, pos0: pos, hi: src.count)
            if PureInspectCli.lineContainsSym(src, pos: pos, le: le, sym, sl: sl) {
                PureFS.printStr("  ")
                PureFS.printStr(path)
                PureFS.printStr(":")
                PureFS.printU32(lineNo)
                PureFS.printStr("  ")
                PureInspectCli.printSlice(src, lo: PureInspectCli.skipHorizWs(src, pos0: pos, hi: le), hi: le)
                PureFS.printStr("\n")
                hits[0] +%= 1
            }
            pos = le < src.count ? (le +% 1) : src.count
            lineNo +%= 1
        }
    }

    private static fun parseShowArgs(argc: i32, _ argv: Str, paths: inout Span<u64>, flags: inout Span<u32>) {
        var i: i32 = 2
        for i < argc limit 32 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if PureFS.strEquals(a, "--auto") {
                flags[0] |= 1
            } else if !PureFS.strEquals(a, "--callers") && !PureFS.strEquals(a, "--sig") && PureFS.strLength(a) > 0 && (a as *u8)[0] != '-' {
                if paths[0] == 0 {
                    paths[0] = a as u64
                } else {
                    paths[1] = a as u64
                }
            }
            i +%= 1
        }
    }

    private static fun runShow(t0: u64, argc: i32, _ argv: Str) -> i32 {
        var paths = Span<u64>(stack: 2)
        var flags = Span<u32>(stack: 1)
        PureInspectCli.parseShowArgs(argc: argc, argv, &paths, &flags)
        let sym: Str = paths[0] != 0 ? (paths[0] as Str) : ""
        let target: Str = paths[1] != 0 ? (paths[1] as Str) : ""
        if PureFS.strLength(sym) == 0 || PureFS.strLength(target) == 0 {
            PureFS.printStr("usage: al show [--callers] [--auto] <symbol> <file.al>\n")
            return 2
        }
        var pathPool = Span<u8>(heap: 262_144)
        var pathOffs = Span<u32>(heap: 1024)
        var srcPool = Span<u8>(heap: 4_194_304)
        var srcMeta = Span<u32>(heap: 2048)
        var order = Span<u32>(heap: 1024)
        let fc: usize = PureInspectCli.loadTargetGraph(isAuto: (flags[0] & 1) != 0, target, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        var hits = Span<u32>(stack: 1)
        for idx in 0..fc {
            let fi = order[idx] as usize
            let pStr: Str = pathPool[(pathOffs[fi] as usize)..pathPool.count].ptr
            let so = srcMeta[fi *% 2] as usize
            let sl = srcMeta[fi *% 2 +% 1] as usize
            PureInspectCli.scanCallersInModule(pStr, srcPool[so..(so +% sl)], sym, &hits)
        }
        PureFS.printStr("al-show: ")
        PureFS.printU32(hits[0])
        PureFS.printStr(" matches for ")
        PureFS.printStr(sym)
        PureFS.printStr(" (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        pathPool.deallocate()
        pathOffs.deallocate()
        srcPool.deallocate()
        srcMeta.deallocate()
        order.deallocate()
        0
    }

    private static fun parseSmallUsize(_ s: Str) -> usize {
        let n: usize = PureFS.strLength(s)
        let p: *u8 = s
        var acc: usize = 0
        for i in 0..n {
            if p[i] >= '0' && p[i] <= '9' {
                acc = (acc *% 10) +% ((p[i] - '0') as usize)
            }
        }
        acc
    }

    private static fun parseContextArgs(argc: i32, _ argv: Str, paths: inout Span<u64>, flags: inout Span<u32>) {
        flags[1] = 800
        var i: i32 = 2
        for i < argc limit 32 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if PureFS.strEquals(a, "--auto") {
                flags[0] |= 1
            } else if PureFS.strEquals(a, "--budget-tokens") && i +% 1 < argc {
                i +%= 1
                let b: usize = PureInspectCli.parseSmallUsize(unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) })
                if b > 0 {
                    flags[1] = b as u32
                }
            } else if PureFS.strLength(a) > 0 && (a as *u8)[0] != '-' {
                if paths[0] == 0 {
                    paths[0] = a as u64
                } else {
                    paths[1] = a as u64
                }
            }
            i +%= 1
        }
    }

    private static fun emitDeclSliceAt(
        _ src: Span<u8>, startPos: usize, budgetBytes: usize, used: inout Span<usize>
    ) -> usize {
        var pos: usize = startPos
        var depth: u32 = 0
        var sawOpen = false
        for pos < src.count && used[0] < budgetBytes limit 16_384 {
            let le: usize = PureInspectCli.findLineEnd(src, pos0: pos, hi: src.count)
            let lineLen: usize = le -% pos +% 1
            if used[0] +% lineLen > budgetBytes && sawOpen {
                break
            }
            PureInspectCli.printSlice(src, lo: pos, hi: le)
            PureFS.printStr("\n")
            used[0] +%= lineLen
            for k in pos..le {
                if src[k] == '{' {
                    depth +%= 1
                    sawOpen = true
                } else if src[k] == '}' && depth > 0 {
                    depth -%= 1
                }
            }
            pos = le < src.count ? (le +% 1) : src.count
            if sawOpen && depth == 0 {
                break
            }
        }
        pos
    }

    private static fun isDeclHead(_ src: Span<u8>, p: usize, le: usize) -> bool {
        PureInspectCli.matchAt(src, at: p, hi: le, b"pub ") || PureInspectCli.matchAt(src, at: p, hi: le, b"fun ")
            || PureInspectCli.matchAt(src, at: p, hi: le, b"struct ") || PureInspectCli.matchAt(src, at: p, hi: le, b"private ")
    }

    private static fun sliceContextInModule(_ src: Span<u8>, _ sym: Str, budgetBytes: usize, used: inout Span<usize>) -> bool {
        let sl: usize = PureFS.strLength(sym)
        var pos: usize = 0
        var docStart: usize = 0
        var hasDoc = false
        for pos < src.count && used[0] < budgetBytes limit 32_768 {
            let le: usize = PureInspectCli.findLineEnd(src, pos0: pos, hi: src.count)
            let p: usize = PureInspectCli.skipHorizWs(src, pos0: pos, hi: le)
            if PureInspectCli.matchAt(src, at: p, hi: le, b"///") {
                docStart = hasDoc ? docStart : pos
                hasDoc = true
            } else if PureInspectCli.isDeclHead(src, p: p, le: le) && PureInspectCli.lineContainsSym(src, pos: p, le: le, sym, sl: sl) {
                let _end: usize = PureInspectCli.emitDeclSliceAt(src, startPos: hasDoc ? docStart : pos, budgetBytes: budgetBytes, &used)
                return true
            } else if p < le {
                hasDoc = false
            }
            pos = le < src.count ? (le +% 1) : src.count
        }
        false
    }

    private static fun runContext(t0: u64, argc: i32, _ argv: Str) -> i32 {
        var paths = Span<u64>(stack: 2)
        var flags = Span<u32>(stack: 2)
        PureInspectCli.parseContextArgs(argc: argc, argv, &paths, &flags)
        let sym: Str = paths[0] != 0 ? (paths[0] as Str) : ""
        let target: Str = paths[1] != 0 ? (paths[1] as Str) : ""
        if PureFS.strLength(sym) == 0 || PureFS.strLength(target) == 0 {
            PureFS.printStr("usage: al context <symbol> [--budget-tokens N] [--auto] <file.al>\n")
            return 2
        }
        var pathPool = Span<u8>(heap: 262_144)
        var pathOffs = Span<u32>(heap: 1024)
        var srcPool = Span<u8>(heap: 4_194_304)
        var srcMeta = Span<u32>(heap: 2048)
        var order = Span<u32>(heap: 1024)
        let fc: usize = PureInspectCli.loadTargetGraph(isAuto: (flags[0] & 1) != 0, target, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        let budgetBytes: usize = (flags[1] as usize) *% 4
        var used = Span<usize>(stack: 1)
        PureFS.printStr("// al-context: symbol=")
        PureFS.printStr(sym)
        PureFS.printStr(" budget_tokens=")
        PureFS.printU32(flags[1])
        PureFS.printStr("\n")
        for idx in 0..fc {
            let fi = order[idx] as usize
            let so = srcMeta[fi *% 2] as usize
            let sl = srcMeta[fi *% 2 +% 1] as usize
            if PureInspectCli.sliceContextInModule(srcPool[so..(so +% sl)], sym, budgetBytes: budgetBytes, &used) {
                break
            }
        }
        PureFS.printStr("// al-context: used_tokens=")
        PureFS.printU32(((used[0] +% 3) >> 2) as u32)
        PureFS.printStr(" (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        pathPool.deallocate()
        pathOffs.deallocate()
        srcPool.deallocate()
        srcMeta.deallocate()
        order.deallocate()
        0
    }

    /// Dispatches `al guide`, `al map`, `al show`, and `al context` (`-1` if unmatched).
    pub static fun tryInspect(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if PureFS.strEquals(cmd, "guide") {
            let topic: Str = argc >= 3 ? unsafe { UnsafeRawBuffer.argvAt(argv, 2) } : "overview"
            return PureInspectCli.runGuide(topic)
        }
        if PureFS.strEquals(cmd, "map") {
            return PureInspectCli.runMap(t0: t0, argc: argc, argv)
        }
        if PureFS.strEquals(cmd, "show") {
            return PureInspectCli.runShow(t0: t0, argc: argc, argv)
        }
        if PureFS.strEquals(cmd, "context") {
            return PureInspectCli.runContext(t0: t0, argc: argc, argv)
        }
        -1
    }
}

test "PureInspectCli guide dispatch works across topics" {
    expect(PureInspectCli.runGuide("list") == 0)
    expect(PureInspectCli.runGuide("prove") == 0)
    expect(PureInspectCli.runGuide("caps") == 0)
    expect(PureInspectCli.runGuide("nonexistent_topic") == 2)
}
