/// `al` Developer/Agent Inspection & Built-In Reference Guide CLI (`al map`, `al show`, `al guide`).
///
/// Mirrors Blood's agent-first developer commands:
/// - `al map [--sig] [--deps] [--auto] <file.al>`: compact module/signature/dependency map.
/// - `al show [--callers] [--auto] <symbol> <file.al>`: symbol declaration + exact `file:line` call sites.
/// - `al guide [overview|prove|perf|ffi|caps|list]`: built-in version-locked language & CLI reference cards.
mod compiler.driver.al_inspect

use compiler.driver.al_fs

/// `al` CLI handler for `al map`, `al show`, and `al guide`.
pub struct DriverInspectCli {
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
        let pl: usize = DriverFS.strLength(pat)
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
        while i < hi && s[i] != '\n' limit 32_768 {
            i +%= 1
        }
        i
    }

    private static fun skipHorizWs(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        while i < hi && (s[i] == ' ' || s[i] == '\t') limit 1024 {
            i +%= 1
        }
        i
    }

    private static fun printSlice(_ s: Span<u8>, lo: usize, hi: usize) {
        if hi > lo && hi <= s.count {
            let _w: bool = DriverFS.writeAll(1, s[lo..hi], byteCount: hi -% lo)
        }
    }

    private static fun printGuideProveOrPerf(_ topic: Str) -> i32 {
        if DriverFS.strEquals(topic, "prove") {
            DriverFS.printStr("al guide (prove) — RUP/LRAT + Difference-Graph + Certified Translation Validation\n")
            DriverFS.printStr("  al verify --auto file.al              : check specs + emit RUP-certified proofs\n")
            DriverFS.printStr("  al profile --prove --auto file.al     : PROVED vs CHECKED bounds census & % loop-proved\n")
            DriverFS.printStr("  al build --cert-llvm / --cert-tpde    : certify LLVM passes / TPDE ARM64 binary with RUP\n")
            return 0
        }
        if DriverFS.strEquals(topic, "perf") {
            DriverFS.printStr("al guide (perf) — Zero-Overhead Profiling & Incremental Builds\n")
            DriverFS.printStr("  al build --fast                       : single-pass TPDE dev backend (<65ms)\n")
            DriverFS.printStr("  al build -O3 --cache .al_cache        : parallel per-module SHA-256 cache + seal skip\n")
            DriverFS.printStr("  al profile --static bin               : ARM64 .text bytes, insns, BRK traps, BL calls\n")
            return 0
        }
        -1
    }

    private static fun printGuideFfiOrCaps(_ topic: Str) -> i32 {
        if DriverFS.strEquals(topic, "ffi") {
            DriverFS.printStr("al guide (ffi) — @export(\"C\"), Shared Libraries & Bindgen\n")
            DriverFS.printStr("  @export(\"C\") / @export(\"sym\")         : export unmangled C-ABI symbol (keeps spec requires)\n")
            DriverFS.printStr("  al build --shared --fp-mode=ftz       : emit .dylib/.so with optional FTZ denormal mode\n")
            DriverFS.printStr("  al bindgen --c-header | --python      : emit C11 .h header or Python 3 ctypes wrapper\n")
            return 0
        }
        if DriverFS.strEquals(topic, "caps") {
            DriverFS.printStr("al guide (caps) — Open-World Trust Boundaries & Manifest Sandboxing\n")
            DriverFS.printStr("  al audit --boundaries [--json] file   : classify proven mods, unsafe, native (mmap/gpu/dl/io)\n")
            DriverFS.printStr("  al audit --caps al.toml file.al       : fail-closed [capabilities] allow & ffi_symbols check\n")
            return 0
        }
        -1
    }

    /// Prints built-in topic documentation (`al guide [topic]`).
    pub static fun runGuide(_ topic: Str) -> i32 {
        if DriverFS.strLength(topic) == 0 || DriverFS.strEquals(topic, "overview") {
            DriverFS.printStr("al guide (overview) — al Self-Hosted Verified Systems Language\n")
            DriverFS.printStr("  Core laws: proven mod (0 unsafe), spec { requires/ensures/effects }, Span<T> bounds-checked, linear RAII.\n")
            DriverFS.printStr("  Project:  al new <name> | al init | al clean | al doctor | al bundle <--static-lib|--shared-lib|--xcframework|--app|--tarball> | al release\n")
            DriverFS.printStr("  Everyday: al check | al verify | al test [--doc] | al build [-O3|--fast|--shared] [--message-format=human|short|json|xcode] [--color=auto|always|never]\n")
            DriverFS.printStr("  Config:   unified al.toml ([package], [capabilities], [format], [lint]); al format -i | al lint\n")
            DriverFS.printStr("  Cert/DX:  al profile --prove|--static | al map --sig | al show --callers | al audit --boundaries|--caps\n")
            DriverFS.printStr("  Topics:   al guide list | prove | perf | ffi | caps\n")
            return 0
        }
        if DriverFS.strEquals(topic, "list") {
            DriverFS.printStr("al guide topics: overview, prove, perf, ffi, caps\n")
            return 0
        }
        let r1: i32 = DriverInspectCli.printGuideProveOrPerf(topic)
        if r1 >= 0 {
            return r1
        }
        let r2: i32 = DriverInspectCli.printGuideFfiOrCaps(topic)
        if r2 >= 0 {
            return r2
        }
        DriverFS.printStr("al guide: unknown topic (run `al guide list`)\n")
        2
    }

    private static fun isPublicDeclLine(_ src: Span<u8>, p: usize, le: usize) -> bool {
        DriverInspectCli.matchAt(src, at: p, hi: le, b"pub fun ")
            || DriverInspectCli.matchAt(src, at: p, hi: le, b"pub static fun ")
            || DriverInspectCli.matchAt(src, at: p, hi: le, b"pub struct ")
            || DriverInspectCli.matchAt(src, at: p, hi: le, b"pub enum ")
            || DriverInspectCli.matchAt(src, at: p, hi: le, b"pub protocol ")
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
        DriverFS.printStr(path)
        DriverFS.printStr(":\n")
        var pos: usize = 0
        while pos < src.count limit 131_072 {
            let le: usize = DriverInspectCli.findLineEnd(src, pos0: pos, hi: src.count)
            let p: usize = DriverInspectCli.skipHorizWs(src, pos0: pos, hi: le)
            if showDeps && DriverInspectCli.matchAt(src, at: p, hi: le, b"use ") {
                DriverFS.printStr("  ")
                DriverInspectCli.printSlice(src, lo: p, hi: le)
                DriverFS.printStr("\n")
            } else if showSig && DriverInspectCli.isPublicDeclLine(src, p: p, le: le) {
                DriverFS.printStr("  ")
                DriverInspectCli.printSlice(src, lo: p, hi: DriverInspectCli.trimBraceEnd(src, p: p, le: le))
                DriverFS.printStr("\n")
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
            return DriverFS.discoverGraph(target, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        }
        let nb: usize = DriverFS.readFileInto(target, &srcPool, at: 0)
        if nb == 0xFFFF_FFFF || nb == 0 {
            return 0
        }
        let _c: usize = DriverFS.copyStr(target, &pathPool, at: 0)
        pathOffs[0] = 0
        srcMeta[0] = 0
        srcMeta[1] = nb as u32
        order[0] = 0
        1
    }

    private static fun parseMapArgs(argc: i32, _ argv: Str, flags: inout Span<u32>) -> Str {
        var target: Str = ""
        var i: i32 = 2
        while i < argc limit 128 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if DriverFS.strEquals(a, "--sig") {
                flags[0] |= 1
            } else if DriverFS.strEquals(a, "--deps") {
                flags[0] |= 2
            } else if DriverFS.strEquals(a, "--auto") {
                flags[0] |= 4
            } else if DriverFS.strLength(a) > 0 && (a as *u8)[0] != '-' {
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
        let target: Str = DriverInspectCli.parseMapArgs(argc: argc, argv, &flags)
        if DriverFS.strLength(target) == 0 {
            DriverFS.printStr("usage: al map [--sig] [--deps] [--auto] <file.al>\n")
            return 2
        }
        var pathPool = Span<u8>(heap: 1_048_576)
        var pathOffs = Span<u32>(heap: 4096)
        var srcPool = Span<u8>(heap: 16_777_216)
        var srcMeta = Span<u32>(heap: 8192)
        var order = Span<u32>(heap: 4096)
        let fc: usize = DriverInspectCli.loadTargetGraph(isAuto: (flags[0] & 4) != 0, target, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        for idx in 0..fc {
            let fi = order[idx] as usize
            let pStr: Str = pathPool[(pathOffs[fi] as usize)..pathPool.count].ptr
            let so = srcMeta[fi *% 2] as usize
            let sl = srcMeta[fi *% 2 +% 1] as usize
            DriverInspectCli.printMapModule(pStr, srcPool[so..(so +% sl)], showSig: (flags[0] & 1) != 0, showDeps: (flags[0] & 2) != 0)
        }
        DriverFS.printStr("al-map: ")
        DriverFS.printU32(fc as u32)
        DriverFS.printStr(" modules (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        pathPool.deallocate()
        pathOffs.deallocate()
        srcPool.deallocate()
        srcMeta.deallocate()
        order.deallocate()
        0
    }

    private static fun lineContainsSym(_ src: Span<u8>, pos: usize, le: usize, _ sym: Str, sl: usize) -> bool {
        var k: usize = pos
        while k +% sl <= le limit 16_384 {
            if DriverInspectCli.matchCStr(src, at: k, hi: le, sym) {
                let bOk: bool = k == pos || !DriverInspectCli.isIdentByte(src[k -% 1])
                let aOk: bool = k +% sl >= le || !DriverInspectCli.isIdentByte(src[k +% sl])
                if bOk && aOk {
                    return true
                }
            }
            k +%= 1
        }
        false
    }

    private static fun scanCallersInModule(_ path: Str, _ src: Span<u8>, _ sym: Str, hits: inout Span<u32>) {
        let sl: usize = DriverFS.strLength(sym)
        var pos: usize = 0
        var lineNo: u32 = 1
        while pos < src.count limit 131_072 {
            let le: usize = DriverInspectCli.findLineEnd(src, pos0: pos, hi: src.count)
            if DriverInspectCli.lineContainsSym(src, pos: pos, le: le, sym, sl: sl) {
                DriverFS.printStr("  ")
                DriverFS.printStr(path)
                DriverFS.printStr(":")
                DriverFS.printU32(lineNo)
                DriverFS.printStr("  ")
                DriverInspectCli.printSlice(src, lo: DriverInspectCli.skipHorizWs(src, pos0: pos, hi: le), hi: le)
                DriverFS.printStr("\n")
                hits[0] +%= 1
            }
            pos = le < src.count ? (le +% 1) : src.count
            lineNo +%= 1
        }
    }

    private static fun parseShowArgs(argc: i32, _ argv: Str, paths: inout Span<u64>, flags: inout Span<u32>) {
        var i: i32 = 2
        while i < argc limit 128 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if DriverFS.strEquals(a, "--auto") {
                flags[0] |= 1
            } else if !DriverFS.strEquals(a, "--callers") && !DriverFS.strEquals(a, "--sig") && DriverFS.strLength(a) > 0 && (a as *u8)[0] != '-' {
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
        DriverInspectCli.parseShowArgs(argc: argc, argv, &paths, &flags)
        let sym: Str = paths[0] != 0 ? (paths[0] as Str) : ""
        let target: Str = paths[1] != 0 ? (paths[1] as Str) : ""
        if DriverFS.strLength(sym) == 0 || DriverFS.strLength(target) == 0 {
            DriverFS.printStr("usage: al show [--callers] [--auto] <symbol> <file.al>\n")
            return 2
        }
        var pathPool = Span<u8>(heap: 1_048_576)
        var pathOffs = Span<u32>(heap: 4096)
        var srcPool = Span<u8>(heap: 16_777_216)
        var srcMeta = Span<u32>(heap: 8192)
        var order = Span<u32>(heap: 4096)
        let fc: usize = DriverInspectCli.loadTargetGraph(isAuto: (flags[0] & 1) != 0, target, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        var hits = Span<u32>(stack: 1)
        for idx in 0..fc {
            let fi = order[idx] as usize
            let pStr: Str = pathPool[(pathOffs[fi] as usize)..pathPool.count].ptr
            let so = srcMeta[fi *% 2] as usize
            let sl = srcMeta[fi *% 2 +% 1] as usize
            DriverInspectCli.scanCallersInModule(pStr, srcPool[so..(so +% sl)], sym, &hits)
        }
        DriverFS.printStr("al-show: ")
        DriverFS.printU32(hits[0])
        DriverFS.printStr(" matches for ")
        DriverFS.printStr(sym)
        DriverFS.printStr(" (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        pathPool.deallocate()
        pathOffs.deallocate()
        srcPool.deallocate()
        srcMeta.deallocate()
        order.deallocate()
        0
    }

    private static fun parseSmallUsize(_ s: Str) -> usize {
        let n: usize = DriverFS.strLength(s)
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
        while i < argc limit 128 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if DriverFS.strEquals(a, "--auto") {
                flags[0] |= 1
            } else if DriverFS.strEquals(a, "--budget-tokens") && i +% 1 < argc {
                i +%= 1
                let b: usize = DriverInspectCli.parseSmallUsize(unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) })
                if b > 0 {
                    flags[1] = b as u32
                }
            } else if DriverFS.strLength(a) > 0 && (a as *u8)[0] != '-' {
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
        while pos < src.count && used[0] < budgetBytes limit 65_536 {
            let le: usize = DriverInspectCli.findLineEnd(src, pos0: pos, hi: src.count)
            let lineLen: usize = le -% pos +% 1
            if used[0] +% lineLen > budgetBytes && sawOpen {
                break
            }
            DriverInspectCli.printSlice(src, lo: pos, hi: le)
            DriverFS.printStr("\n")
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
        DriverInspectCli.matchAt(src, at: p, hi: le, b"pub ") || DriverInspectCli.matchAt(src, at: p, hi: le, b"fun ")
            || DriverInspectCli.matchAt(src, at: p, hi: le, b"struct ") || DriverInspectCli.matchAt(src, at: p, hi: le, b"private ")
    }

    private static fun sliceContextInModule(_ src: Span<u8>, _ sym: Str, budgetBytes: usize, used: inout Span<usize>) -> bool {
        let sl: usize = DriverFS.strLength(sym)
        var pos: usize = 0
        var docStart: usize = 0
        var hasDoc = false
        while pos < src.count && used[0] < budgetBytes limit 131_072 {
            let le: usize = DriverInspectCli.findLineEnd(src, pos0: pos, hi: src.count)
            let p: usize = DriverInspectCli.skipHorizWs(src, pos0: pos, hi: le)
            if DriverInspectCli.matchAt(src, at: p, hi: le, b"///") {
                docStart = hasDoc ? docStart : pos
                hasDoc = true
            } else if DriverInspectCli.isDeclHead(src, p: p, le: le) && DriverInspectCli.lineContainsSym(src, pos: p, le: le, sym, sl: sl) {
                let _end: usize = DriverInspectCli.emitDeclSliceAt(src, startPos: hasDoc ? docStart : pos, budgetBytes: budgetBytes, &used)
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
        DriverInspectCli.parseContextArgs(argc: argc, argv, &paths, &flags)
        let sym: Str = paths[0] != 0 ? (paths[0] as Str) : ""
        let target: Str = paths[1] != 0 ? (paths[1] as Str) : ""
        if DriverFS.strLength(sym) == 0 || DriverFS.strLength(target) == 0 {
            DriverFS.printStr("usage: al context <symbol> [--budget-tokens N] [--auto] <file.al>\n")
            return 2
        }
        var pathPool = Span<u8>(heap: 1_048_576)
        var pathOffs = Span<u32>(heap: 4096)
        var srcPool = Span<u8>(heap: 16_777_216)
        var srcMeta = Span<u32>(heap: 8192)
        var order = Span<u32>(heap: 4096)
        let fc: usize = DriverInspectCli.loadTargetGraph(isAuto: (flags[0] & 1) != 0, target, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        let budgetBytes: usize = (flags[1] as usize) *% 4
        var used = Span<usize>(stack: 1)
        DriverFS.printStr("// al-context: symbol=")
        DriverFS.printStr(sym)
        DriverFS.printStr(" budget_tokens=")
        DriverFS.printU32(flags[1])
        DriverFS.printStr("\n")
        for idx in 0..fc {
            let fi = order[idx] as usize
            let so = srcMeta[fi *% 2] as usize
            let sl = srcMeta[fi *% 2 +% 1] as usize
            if DriverInspectCli.sliceContextInModule(srcPool[so..(so +% sl)], sym, budgetBytes: budgetBytes, &used) {
                break
            }
        }
        DriverFS.printStr("// al-context: used_tokens=")
        DriverFS.printU32(((used[0] +% 3) >> 2) as u32)
        DriverFS.printStr(" (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        pathPool.deallocate()
        pathOffs.deallocate()
        srcPool.deallocate()
        srcMeta.deallocate()
        order.deallocate()
        0
    }

    /// Dispatches `al guide`, `al map`, `al show`, and `al context` (`-1` if unmatched).
    pub static fun tryInspect(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if DriverFS.strEquals(cmd, "guide") {
            let topic: Str = argc >= 3 ? unsafe { UnsafeRawBuffer.argvAt(argv, 2) } : "overview"
            return DriverInspectCli.runGuide(topic)
        }
        if DriverFS.strEquals(cmd, "map") {
            return DriverInspectCli.runMap(t0: t0, argc: argc, argv)
        }
        if DriverFS.strEquals(cmd, "show") {
            return DriverInspectCli.runShow(t0: t0, argc: argc, argv)
        }
        if DriverFS.strEquals(cmd, "context") {
            return DriverInspectCli.runContext(t0: t0, argc: argc, argv)
        }
        -1
    }
}

test "DriverInspectCli guide dispatch works across topics" {
    expect(DriverInspectCli.runGuide("list") == 0)
    expect(DriverInspectCli.runGuide("prove") == 0)
    expect(DriverInspectCli.runGuide("caps") == 0)
    expect(DriverInspectCli.runGuide("nonexistent_topic") == 2)
}
