/// Linker `-l <name>` / `-l<name>`, `-L <dir>` / `-L<dir>`, macOS `-framework <Name>`, and `al.toml` `[link]` validation & collection (`W84-A`..`W100-C`).
///
/// Parses up to `64` extra linker flags safely without shell interpolation (from `al.toml` `[link]`
/// and CLI argv, walking up to `12` ancestor directories with `64 KiB` TOML & `16 KiB` string pools)
/// and passes raw C-string `(flag, value)` pairs straight into `posix_spawn` `argv`.
mod compiler.driver.al_link_args

use compiler.driver.al_fs

/// Validated linker `-l` / `-L` / `-framework` flag collector for `al build`, `al test`, and `al run`.
pub struct DriverLinkArgs {
    /// Returns `true` for two-token linker flags (`-l`, `-L`, or `-framework`).
    pub static fun isValueFlag(_ arg: Str) -> bool {
        DriverFS.strEquals(arg, "-l") || DriverFS.strEquals(arg, "-L") || DriverFS.strEquals(arg, "-framework")
    }

    /// Returns `true` for attached single-token linker flags (`-l<name>` or `-L<dir>`).
    pub static fun isInlineFlag(_ arg: Str) -> bool {
        let p = arg as *u8
        p[0] == 45 && (p[1] == 108 || p[1] == 76) && p[2] != 0
    }

    private static fun isIdentByte(_ b: u8) -> bool {
        (b >= 97 && b <= 122) || (b >= 65 && b <= 90) || (b >= 48 && b <= 57) || b == 95
    }

    private static fun isLibNameByte(_ b: u8) -> bool {
        DriverLinkArgs.isIdentByte(b) || b == 46 || b == 43 || b == 45
    }

    /// Validates a library name for `-l`: non-empty, `<= 256` bytes, no leading `-`, ASCII `[A-Za-z0-9_.+-]`.
    pub static fun isSafeLibName(_ name: Str) -> bool {
        let p = name as *u8
        let len: usize = DriverFS.strLength(name)
        guard len >= 1, len <= 256, p[0] != 45 else { return false }
        for i in 0..len { if !DriverLinkArgs.isLibNameByte(p[i]) { return false } }
        true
    }

    /// Validates a search directory for `-L`: non-empty, `<= 1024` bytes, no leading `-`, printable non-control bytes.
    pub static fun isSafeLibDir(_ dir: Str) -> bool {
        let p = dir as *u8
        let len: usize = DriverFS.strLength(dir)
        guard len >= 1, len <= 1024, p[0] != 45 else { return false }
        for i in 0..len { if p[i] < 32 || p[i] == 127 { return false } }
        true
    }

    /// Validates a macOS framework name for `-framework`: non-empty, `<= 256` bytes, ASCII `[A-Za-z0-9_]+`.
    pub static fun isSafeFrameworkName(_ name: Str) -> bool {
        let p = name as *u8
        let len: usize = DriverFS.strLength(name)
        guard len >= 1, len <= 256 else { return false }
        for i in 0..len { if !DriverLinkArgs.isIdentByte(p[i]) { return false } }
        true
    }

    private static fun mixHash(_ h: u64, kind: u64, _ val: Str) -> u64 {
        var acc: u64 = (h ^ kind) *% 1_099_511_628_211
        let p = val as *u8
        let len: usize = DriverFS.strLength(val)
        for i in 0..len { acc = (acc ^ (p[i] as u64)) *% 1_099_511_628_211 }
        acc
    }

    /// Max argv tokens (`128` = `64` flags for `>= 136`-word buffers; `32` = `16` flags for legacy `36`-word buffers).
    pub static fun maxTokensFor(_ outBuf: Span<u64>) -> usize { outBuf.count >= 136 ? 128 : 32 }

    /// Error status word index (`129` for `136`-word buffers; `33` for legacy `36`-word buffers).
    pub static fun errSlotFor(_ outBuf: Span<u64>) -> usize { outBuf.count >= 136 ? 129 : 33 }

    /// Hash word index (`130` for `136`-word buffers; `34` for legacy `36`-word buffers).
    pub static fun hashSlotFor(_ outBuf: Span<u64>) -> usize { outBuf.count >= 136 ? 130 : 34 }

    /// Initializes an empty `outBuf` (`count >= 136` for 64 flags, or legacy `count >= 36`) before pushing link entries.
    pub static fun initBuf(outBuf: inout Span<u64>) {
        outBuf[0] = 0
        outBuf[DriverLinkArgs.errSlotFor(outBuf)] = 0
        outBuf[DriverLinkArgs.hashSlotFor(outBuf)] = 14_695_981_039_346_656_037
    }

    /// Validates and appends one linker entry (`kind`: `0 = -l`, `1 = -L`, `2 = -framework`) into `outBuf`.
    pub static fun pushEntry(kind: u32, _ val: Str, outBuf: inout Span<u64>) -> bool {
        let ok: bool = kind == 0 ? DriverLinkArgs.isSafeLibName(val)
            : (kind == 1 ? DriverLinkArgs.isSafeLibDir(val) : DriverLinkArgs.isSafeFrameworkName(val))
        let n = outBuf[0] as usize
        let maxTok: usize = DriverLinkArgs.maxTokensFor(outBuf)
        let eSlot: usize = DriverLinkArgs.errSlotFor(outBuf)
        let hSlot: usize = DriverLinkArgs.hashSlotFor(outBuf)
        guard ok, n +% 2 <= maxTok else {
            outBuf[eSlot] = 1
            return false
        }
        let flagStr: Str = kind == 0 ? "-l" : (kind == 1 ? "-L" : "-framework")
        let tag: u64 = kind == 0 ? 108 : (kind == 1 ? 76 : 70)
        outBuf[1 +% n] = flagStr as u64
        outBuf[2 +% n] = val as u64
        outBuf[0] = (n +% 2) as u64
        outBuf[hSlot] = DriverLinkArgs.mixHash(outBuf[hSlot], kind: tag, val)
        true
    }

    private static fun valueFlagKind(_ arg: Str) -> u32 {
        let b: u8 = (arg as *u8)[1]
        b == 108 ? 0 : (b == 76 ? 1 : 2)
    }

    /// Appends `-l`/`-L`/`-framework` flags from `argv[2..argc)` (stopping at `--`) into an initialized `outBuf`.
    pub static fun appendFromArgv(argc: i32, _ argv: Str, outBuf: inout Span<u64>) -> bool {
        let nArgs = argc > 0 ? (argc as usize) : 0
        let eSlot: usize = DriverLinkArgs.errSlotFor(outBuf)
        var i: usize = 2
        while i < nArgs limit nArgs +% 1 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if DriverFS.strEquals(arg, "--") { break }
            if DriverLinkArgs.isValueFlag(arg) {
                guard i +% 1 < nArgs else {
                    outBuf[eSlot] = 1
                    return false
                }
                let val: Str = unsafe { UnsafeRawBuffer.argvAt(argv, (i +% 1) as u64) }
                if !DriverLinkArgs.pushEntry(kind: DriverLinkArgs.valueFlagKind(arg), val, &outBuf) { return false }
                i +%= 2
                continue
            }
            if DriverLinkArgs.isInlineFlag(arg) {
                let val = ((arg as u64) +% 2) as Str
                if !DriverLinkArgs.pushEntry(kind: (arg as *u8)[1] == 108 ? 0 : 1, val, &outBuf) { return false }
            }
            i +%= 1
        }
        true
    }

    /// Initializes `outBuf` and scans `argv[2..argc)` (stopping at `--`) for `-l`/`-L`/`-framework` flags.
    pub static fun collect(argc: i32, _ argv: Str, outBuf: inout Span<u64>) -> bool {
        DriverLinkArgs.initBuf(&outBuf)
        DriverLinkArgs.appendFromArgv(argc: argc, argv, &outBuf)
    }

    /// Collects `al.toml` `[link]` (for `build`/`test`/`run`) merged with CLI `-l`/`-L`/`-framework`, printing errors on failure.
    pub static fun collectWithManifestOrPrintErr(
        argc: i32, _ argv: Str, modeCode: u32, firstPath: Str, outBuf: inout Span<u64>, strPool: inout Span<u8>
    ) -> bool {
        DriverLinkArgs.initBuf(&outBuf)
        if modeCode >= 7 && modeCode <= 9 {
            if !DriverLinkManifest.loadForPath(firstPath, &outBuf, &strPool) {
                DriverFS.printStr("al: invalid [link] entry in al.toml (expected safe libs/lib_dirs/frameworks, max 64)\n")
                return false
            }
        }
        if DriverLinkArgs.appendFromArgv(argc: argc, argv, &outBuf) { return true }
        DriverFS.printStr("al: invalid -l/-L/-framework linker argument (expected safe name/dir, max 64)\n")
        false
    }

    /// Returns `outBuf.rawPtr as u64` when non-empty, else `0`.
    pub static fun ptrIfNonEmpty(_ outBuf: Span<u64>) -> u64 { outBuf[0] != 0 ? (outBuf.rawPtr as u64) : 0 }

    /// Returns `true` iff no extra linker flags or manifest/timings flags block the seal fast-hit cache.
    pub static fun canTrySeal(_ outBuf: Span<u64>, extFlags: u64) -> bool { outBuf[0] == 0 && (extFlags & 6) == 0 }

    /// Stores the `outBuf` raw pointer (`0` when empty) into `fileMeta[32_800..32_801]`.
    pub static fun stampMetaPtr(extraPtr: u64, fileMeta: inout Span<u32>) {
        if fileMeta.count < 32_802 { return }
        fileMeta[32_800] = (extraPtr & 0xFFFF_FFFF) as u32
        fileMeta[32_801] = (extraPtr >> 32) as u32
    }

    /// Reads the `outBuf` pointer from `fileMeta[32_800..32_801]` (`0` when unset).
    pub static fun extraPtrFromMeta(_ fileMeta: Span<u32>) -> u64 {
        fileMeta.count >= 32_802 ? ((fileMeta[32_800] as u64) | ((fileMeta[32_801] as u64) << 32)) : 0
    }

    /// Returns `true` iff at least one `-l`, `-L`, or `-framework` linker flag is active in `fileMeta`.
    pub static fun hasExtra(_ fileMeta: Span<u32>) -> bool {
        let p: u64 = DriverLinkArgs.extraPtrFromMeta(fileMeta)
        if p == 0 { return false }
        let buf: Span<u64> = unsafe { Span(p as *u64, count: 136) }
        buf[0] != 0
    }

    /// Returns the FNV-1a manifest hash of collected linker flags (`0` when unset; requires `136`-word buffer).
    pub static fun manifestHash(extraPtr: u64) -> u64 {
        if extraPtr == 0 { return 0 }
        let buf: Span<u64> = unsafe { Span(extraPtr as *u64, count: 136) }
        buf[0] != 0 ? buf[130] : 0
    }

    /// Appends collected linker argv pairs from `extraPtr` into `args` starting at `idx`.
    /// When `isLinux` is `true`, macOS `-framework <Name>` pairs are skipped cleanly for cross-platform portability.
    pub static fun appendToArgsForTarget(extraPtr: u64, isLinux: bool, args: inout Span<u64>, at idx: usize) -> usize {
        if extraPtr == 0 { return idx }
        let buf: Span<u64> = unsafe { Span(extraPtr as *u64, count: 136) }
        let n = (buf[0] <= 128 ? buf[0] : 128) as usize
        var cur: usize = idx
        var i: usize = 0
        while i +% 1 < n limit 65 {
            let fl = buf[1 +% i] as Str
            if !isLinux || !DriverFS.strEquals(fl, "-framework") {
                if cur +% 2 >= args.count { break }
                args[cur] = buf[1 +% i]
                args[cur +% 1] = buf[2 +% i]
                cur +%= 2
            }
            i +%= 2
        }
        cur
    }

    /// Appends collected linker argv pairs for the current host OS into `args` starting at `idx`.
    pub static fun appendToArgs(extraPtr: u64, args: inout Span<u64>, at idx: usize) -> usize {
        DriverLinkArgs.appendToArgsForTarget(extraPtr, isLinux: Target.os == .linux, &args, at: idx)
    }

    private static fun appendBytes(_ src: Str, out: inout Span<u8>, at pos: usize) -> usize {
        let n: usize = DriverFS.strLength(src)
        let p = src as *u8
        var cur: usize = pos
        for i in 0..n {
            if cur +% 1 >= out.count { break }
            out[cur] = p[i]
            cur +%= 1
        }
        if cur < out.count { out[cur] = 0 }
        cur
    }

    private static fun appendSmallU32(_ v: u32, out: inout Span<u8>, at pos: usize) -> usize {
        var cur: usize = pos
        if v >= 10 && cur +% 1 < out.count { out[cur] = (48 +% (v / 10)) as u8
            cur +%= 1 }
        if cur +% 1 < out.count { out[cur] = (48 +% (v % 10)) as u8
            cur +%= 1 }
        if cur < out.count { out[cur] = 0 }
        cur
    }

    /// Formats collected linker entries from `outBuf` into `out` (zero heap allocs, NUL-terminated) for `al doctor`.
    pub static fun formatSummary(_ outBuf: Span<u64>, out: inout Span<u8>) -> usize {
        if out.count == 0 { return 0 }
        out[0] = 0
        let eSlot: usize = DriverLinkArgs.errSlotFor(outBuf)
        let maxTok: usize = DriverLinkArgs.maxTokensFor(outBuf)
        if outBuf[eSlot] != 0 { return DriverLinkArgs.appendBytes("invalid [link] entry in al.toml", &out, at: 0) }
        let n = (outBuf[0] <= (maxTok as u64) ? outBuf[0] : (maxTok as u64)) as usize
        if n == 0 { return DriverLinkArgs.appendBytes("none", &out, at: 0) }
        var cur: usize = DriverLinkArgs.appendSmallU32((n / 2) as u32, &out, at: 0)
        cur = DriverLinkArgs.appendBytes(" flag(s) from al.toml: ", &out, at: cur)
        var i: usize = 0
        while i +% 1 < n limit 65 {
            if i > 0 { cur = DriverLinkArgs.appendBytes(", ", &out, at: cur) }
            cur = DriverLinkArgs.appendBytes(outBuf[1 +% i] as Str, &out, at: cur)
            cur = DriverLinkArgs.appendBytes(" ", &out, at: cur)
            cur = DriverLinkArgs.appendBytes(outBuf[2 +% i] as Str, &out, at: cur)
            i +%= 2
        }
        cur
    }
}

/// High-capacity `al.toml` `[link]`/`[link.macos]`/`[link.linux]` section parser (`64` flags, `64 KiB` TOML, `12` ancestor levels).
pub struct DriverLinkManifest {
    private static fun isSpace(_ b: u8) -> bool { b == 32 || b == 9 }

    private static fun skipLine(_ data: Span<u8>, from pos: usize) -> usize {
        var i: usize = pos
        while i < data.count && data[i] != 10 limit data.count +% 1 { i +%= 1 }
        i < data.count ? (i +% 1) : i
    }

    private static fun skipSpaceAndComments(_ data: Span<u8>, from pos: usize) -> usize {
        var i: usize = pos
        while i < data.count limit data.count +% 1 {
            let b: u8 = data[i]
            if b == 32 || b == 9 || b == 10 || b == 13 || b == 44 { i +%= 1 }
            else if b == 35 { i = DriverLinkManifest.skipLine(data, from: i) }
            else { break }
        }
        i
    }

    private static fun sliceEq(_ data: Span<u8>, start: usize, end: usize, _ lit: Span<u8>) -> bool {
        guard end >= start, end -% start == lit.count else { return false }
        for k in 0..lit.count { if data[start +% k] != lit[k] { return false } }
        true
    }

    private static fun parseQuotedInto(
        _ data: Span<u8>, from pos: usize, strPool: inout Span<u8>, poolPos: inout Span<usize>
    ) -> usize {
        let q: u8 = data[pos]
        var i: usize = pos +% 1
        var p: usize = poolPos[0]
        while i < data.count limit data.count +% 1 {
            let b: u8 = data[i]
            if b == q {
                guard p < strPool.count else { return 0xFFFF_FFFF }
                strPool[p] = 0
                poolPos[0] = p +% 1
                return i +% 1
            }
            if b == 10 || b == 13 { return 0xFFFF_FFFF }
            var ch: u8 = b
            if q == 34 && b == 92 {
                guard i +% 1 < data.count else { return 0xFFFF_FFFF }
                i +%= 1
                ch = data[i]
            }
            guard p +% 1 < strPool.count else { return 0xFFFF_FFFF }
            strPool[p] = ch
            p +%= 1
            i +%= 1
        }
        0xFFFF_FFFF
    }

    private static fun failBuf(outBuf: inout Span<u64>) -> usize {
        outBuf[DriverLinkArgs.errSlotFor(outBuf)] = 1
        0xFFFF_FFFF
    }

    private static fun parseArrayItems(
        _ data: Span<u8>, from pos: usize, kind: u32,
        outBuf: inout Span<u64>, strPool: inout Span<u8>, poolPos: inout Span<usize>
    ) -> usize {
        var i: usize = pos
        while i < data.count limit data.count +% 1 {
            i = DriverLinkManifest.skipSpaceAndComments(data, from: i)
            guard i < data.count else { return DriverLinkManifest.failBuf(&outBuf) }
            if data[i] == 93 { return i +% 1 }
            guard data[i] == 34 || data[i] == 39 else { return DriverLinkManifest.failBuf(&outBuf) }
            let strStart: usize = poolPos[0]
            let nextI: usize = DriverLinkManifest.parseQuotedInto(data, from: i, &strPool, &poolPos)
            guard nextI != 0xFFFF_FFFF else { return DriverLinkManifest.failBuf(&outBuf) }
            let val = ((strPool.rawPtr as u64) +% (strStart as u64)) as Str
            if !DriverLinkArgs.pushEntry(kind: kind, val, &outBuf) { return 0xFFFF_FFFF }
            i = nextI
        }
        DriverLinkManifest.failBuf(&outBuf)
    }

    private static fun keyKind(_ data: Span<u8>, start: usize, end: usize) -> i32 {
        if DriverLinkManifest.sliceEq(data, start: start, end: end, b"libs") { return 0 }
        if DriverLinkManifest.sliceEq(data, start: start, end: end, b"lib_dirs") { return 1 }
        DriverLinkManifest.sliceEq(data, start: start, end: end, b"frameworks") ? 2 : -1
    }

    private static fun isActiveLinkHeader(_ data: Span<u8>, from pos: usize, isLinux: bool) -> bool {
        var s: usize = pos +% 1
        while s < data.count && DriverLinkManifest.isSpace(data[s]) limit data.count +% 1 { s +%= 1 }
        var e: usize = s
        while e < data.count && data[e] != 93 && data[e] != 10 && data[e] != 13 limit data.count +% 1 { e +%= 1 }
        guard e < data.count, data[e] == 93 else { return false }
        while e > s && DriverLinkManifest.isSpace(data[e -% 1]) limit data.count +% 1 { e -%= 1 }
        if DriverLinkManifest.sliceEq(data, start: s, end: e, b"link") { return true }
        isLinux ? DriverLinkManifest.sliceEq(data, start: s, end: e, b"link.linux") : DriverLinkManifest.sliceEq(data, start: s, end: e, b"link.macos")
    }

    private static fun parseLinkKeyLine(
        _ data: Span<u8>, from pos: usize,
        outBuf: inout Span<u64>, strPool: inout Span<u8>, poolPos: inout Span<usize>
    ) -> usize {
        let ks: usize = pos
        var ke: usize = pos
        while ke < data.count && data[ke] != 61 && data[ke] != 10 && data[ke] != 13 limit data.count +% 1 { ke +%= 1 }
        guard ke < data.count, data[ke] == 61 else { return DriverLinkManifest.skipLine(data, from: pos) }
        var kTrim: usize = ke
        while kTrim > ks && DriverLinkManifest.isSpace(data[kTrim -% 1]) limit data.count +% 1 { kTrim -%= 1 }
        let kind: i32 = DriverLinkManifest.keyKind(data, start: ks, end: kTrim)
        if kind < 0 { return DriverLinkManifest.skipLine(data, from: pos) }
        var vi: usize = ke +% 1
        while vi < data.count && DriverLinkManifest.isSpace(data[vi]) limit data.count +% 1 { vi +%= 1 }
        guard vi < data.count, data[vi] == 91 else { return DriverLinkManifest.failBuf(&outBuf) }
        DriverLinkManifest.parseArrayItems(data, from: vi +% 1, kind: kind as u32, &outBuf, &strPool, &poolPos)
    }

    /// Parses `[link]` plus OS-scoped `[link.macos]` (`isLinux == false`) or `[link.linux]` (`isLinux == true`).
    pub static fun parseTomlForTarget(_ data: Span<u8>, isLinux: bool, outBuf: inout Span<u64>, strPool: inout Span<u8>) -> bool {
        var poolPos = Span<usize>(stack: 1)
        poolPos[0] = 0
        var inLink = false
        var i: usize = 0
        while i < data.count limit data.count +% 1 {
            while i < data.count && (DriverLinkManifest.isSpace(data[i]) || data[i] == 13 || data[i] == 10) limit data.count +% 1 { i +%= 1 }
            if i >= data.count { break }
            if data[i] == 35 { i = DriverLinkManifest.skipLine(data, from: i)
                continue }
            if data[i] == 91 {
                inLink = DriverLinkManifest.isActiveLinkHeader(data, from: i, isLinux: isLinux)
                i = DriverLinkManifest.skipLine(data, from: i)
                continue
            }
            if !inLink { i = DriverLinkManifest.skipLine(data, from: i)
                continue }
            let nxt: usize = DriverLinkManifest.parseLinkKeyLine(data, from: i, &outBuf, &strPool, &poolPos)
            if nxt == 0xFFFF_FFFF { return false }
            i = nxt
        }
        true
    }

    /// Parses an `al.toml` buffer's `[link]` + host OS-scoped `[link.macos]`/`[link.linux]` sections into `outBuf` + `strPool`.
    pub static fun parseToml(_ data: Span<u8>, outBuf: inout Span<u64>, strPool: inout Span<u8>) -> bool {
        DriverLinkManifest.parseTomlForTarget(data, isLinux: Target.os == .linux, &outBuf, &strPool)
    }

    private static fun readAncestorToml(_ firstPath: Str, levelsUp: usize, outBuf: inout Span<u8>) -> usize {
        let n: usize = DriverFS.strLength(firstPath)
        let p = firstPath as *u8
        var cut: usize = n
        for _step in 0..(levelsUp +% 1) {
            var slash: usize = 0xFFFF_FFFF
            for i in 0..cut { if p[i] == 47 { slash = i } }
            if slash == 0xFFFF_FFFF { return 0xFFFF_FFFF }
            cut = slash
        }
        var pathBuf = Span<u8>(stack: 1024)
        guard cut +% 10 < pathBuf.count else { return 0xFFFF_FFFF }
        var cur: usize = 0
        for i in 0..cut { pathBuf[cur] = p[i]
            cur +%= 1 }
        if cut > 0 { pathBuf[cur] = 47
            cur +%= 1 }
        let _c: usize = DriverFS.copyStr("al.toml", &pathBuf, at: cur)
        DriverFS.readFileInto(pathBuf.ptr, &outBuf, at: 0)
    }

    /// Loads `[link]` from the nearest ancestor `al.toml` of `firstPath` (up to `12` directories up, `64 KiB` max) or CWD `al.toml`.
    pub static fun loadForPath(_ firstPath: Str, outBuf: inout Span<u64>, strPool: inout Span<u8>) -> bool {
        var tomlBuf = Span<u8>.allocate(count: 65_536)
        defer { tomlBuf.deallocate() }
        var n: usize = 0xFFFF_FFFF
        if (firstPath as u64) != 0 {
            for up in 0..12 {
                n = DriverLinkManifest.readAncestorToml(firstPath, levelsUp: up, &tomlBuf)
                if n != 0xFFFF_FFFF { break }
            }
        }
        if n == 0xFFFF_FFFF { n = DriverFS.readFileInto("al.toml", &tomlBuf, at: 0) }
        if n == 0xFFFF_FFFF || n == 0 { return true }
        DriverLinkManifest.parseToml(tomlBuf[0..n], &outBuf, &strPool)
    }

    /// Inspects CWD `al.toml` `[link]`/`[link.macos]`/`[link.linux]` for `al doctor`, writing a NUL-terminated summary into `out`.
    pub static fun inspectCwd(out: inout Span<u8>) -> i32 {
        var tomlBuf = Span<u8>.allocate(count: 65_536)
        defer { tomlBuf.deallocate() }
        var strPool = Span<u8>.allocate(count: 16_384)
        defer { strPool.deallocate() }
        let n: usize = DriverFS.readFileInto("al.toml", &tomlBuf, at: 0)
        var linkBuf = Span<u64>(stack: 136)
        DriverLinkArgs.initBuf(&linkBuf)
        if n == 0xFFFF_FFFF || n == 0 {
            let _z: usize = DriverLinkArgs.formatSummary(linkBuf, &out)
            return 0
        }
        let ok: bool = DriverLinkManifest.parseToml(tomlBuf[0..n], &linkBuf, &strPool)
        let _s: usize = DriverLinkArgs.formatSummary(linkBuf, &out)
        !ok ? -1 : (linkBuf[0] > 0 ? 1 : 0)
    }
}

test "DriverLinkArgs & DriverLinkManifest parse CLI flags and al.toml [link]/[link.macos]/[link.linux] safely" {
    expect(DriverLinkArgs.isValueFlag("-l") && DriverLinkArgs.isValueFlag("-L") && DriverLinkArgs.isValueFlag("-framework"))
    expect(DriverLinkArgs.isSafeFrameworkName("CoreFoundation") && !DriverLinkArgs.isSafeFrameworkName("../bad"))

    let toml: Span<u8> = b"[package]\nname = \"demo\"\n[link]\nlibs = [\"z\"]\n[link.macos]\nframeworks = [\"CoreFoundation\"]\n[link.linux]\nlibs = [\"dl\"]\n"
    var macOut = Span<u64>(stack: 136)
    var linOut = Span<u64>(stack: 136)
    var pool = Span<u8>(stack: 512)
    DriverLinkArgs.initBuf(&macOut)
    expect(DriverLinkManifest.parseTomlForTarget(toml, isLinux: false, &macOut, &pool) && macOut[0] == 4 && macOut[129] == 0)
    expect(DriverFS.strEquals(macOut[1] as Str, "-l") && DriverFS.strEquals(macOut[2] as Str, "z"))
    expect(DriverFS.strEquals(macOut[3] as Str, "-framework") && DriverFS.strEquals(macOut[4] as Str, "CoreFoundation"))

    DriverLinkArgs.initBuf(&linOut)
    expect(DriverLinkManifest.parseTomlForTarget(toml, isLinux: true, &linOut, &pool) && linOut[0] == 4 && linOut[129] == 0)
    expect(DriverFS.strEquals(linOut[1] as Str, "-l") && DriverFS.strEquals(linOut[2] as Str, "z"))
    expect(DriverFS.strEquals(linOut[3] as Str, "-l") && DriverFS.strEquals(linOut[4] as Str, "dl"))
}
