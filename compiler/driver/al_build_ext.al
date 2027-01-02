/// Wave 51 CLI Build Extensions (`compiler/driver/al_build_ext.al`, `t841`):
/// - `al build --fast --target wasm32` (zero-LLVM single-pass `TpdeWasm32Enc`, `< 5 ms`)
/// - `al build --target wasm32-component` (and `build-obj`): Core `.wasm` -> WebAssembly Component Model (`WitComponentEmit`)
/// - `al build --embed-manifest`: 352-byte `ALSM` `SafetyManifest` (`AlCertBundle`) written to `<out>.alcert` + appended trailer
/// - `al build/check/verify --timings`: per-phase wall-clock breakdown (`parse+sema | verify | codegen+link | total`)
/// - `al verify --deep`: deep verification flag plumbing
mod compiler.driver.al_build_ext

use compiler.crypto.sha256
use compiler.driver.al_fs
use compiler.ast.parse_mod
use compiler.emit.msl_emit
use compiler.emit.wit_component
use compiler.pkg.alcert_bundle
use compiler.tpde.driver
use compiler.tpde.wasm32

/// Extended CLI build/verify driver helpers (`--fast --target wasm32`, `--target wasm32-component`, `--embed-manifest`, `--timings`, `--deep`).
pub struct DriverBuildExt {
    pub static fun flagWasmComponent() -> u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static fun flagEmbedManifest() -> u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static fun flagTimings() -> u32 spec { effects no_alloc, no_recursion } { 4 }
    pub static fun flagDeep() -> u32 spec { effects no_alloc, no_recursion } { 8 }
    pub static fun flagFreeze() -> u32 spec { effects no_alloc, no_recursion } { 16 }
    pub static fun flagKeepSeams() -> u32 spec { effects no_alloc, no_recursion } { 32 }
    /// Encodes JIT timeout seconds (`0..65535`) into `extFlags` bits `16..31`, disjoint from `optFlags` (`--emit-bc` bit 27 / `subTgt` bits `24..26`).
    pub static fun withTimeoutSecs(_ curExt: u64, secs: u32) -> u64 spec { effects no_alloc, no_recursion } { (curExt & 0x0000_FFFF) | (((secs & 0xFFFF) as u64) << 16) }
    /// Decodes JIT timeout seconds (`0..65535`) from `fileMeta[32_795]` bits `16..31`.
    pub static fun timeoutSecsFromMeta(_ fileMeta: Span<u32>) -> u32 spec { effects no_alloc, no_recursion } { fileMeta.count > 32_795 ? ((fileMeta[32_795] >> 16) & 0xFFFF) : 0 }
    /// Consumes a `--timeout <ms>` pair into `parsed[7]` (`extFlags` bits `16..31`) without modifying `optFlags`.
    pub static fun consumeTimeoutPair(_ arg: Str, secs: u32, parsed: inout Span<u64>) -> bool {
        if !DriverFS.strEquals(arg, "--timeout") { return false }
        parsed[7] = DriverBuildExt.withTimeoutSecs(parsed[7], secs: secs)
        true
    }

    /// Returns `true` when `arg` is a single-token `--emit=llvm|c|obj|bc|msl` flag.
    pub static fun isEmitEqFlag(_ arg: Str) -> bool {
        DriverFS.strEquals(arg, "--emit=llvm") || DriverFS.strEquals(arg, "--emit=c") || DriverFS.strEquals(arg, "--emit=obj") || DriverFS.strEquals(arg, "--emit=bc") || DriverFS.strEquals(arg, "--emit=msl")
    }
    /// Returns `true` when `arg` is a two-token extended CLI option (`--emit <val>` or `--cert <val>`).
    pub static fun isExtValueFlag(_ arg: Str) -> bool { DriverFS.strEquals(arg, "--emit") || DriverFS.strEquals(arg, "--cert") }
    /// Returns `true` when `arg` is an extended inline build/verify flag (`--embed-manifest`, `--timings`, `--deep`, `--freeze`, `--keep-seams`, `--msl-std=3.2`, `--emit=...`).
    pub static fun isExtFlag(_ arg: Str) -> bool {
        DriverFS.strEquals(arg, "--embed-manifest") || DriverFS.strEquals(arg, "--timings") || DriverFS.strEquals(arg, "--deep")
            || DriverFS.strEquals(arg, "--freeze") || DriverFS.strEquals(arg, "--keep-seams") || DriverFS.strEquals(arg, "--msl-std=3.2") || DriverBuildExt.isEmitEqFlag(arg)
    }
    private static fun hasPrefix7(_ arg: Str, _ pfx: Span<u8>) -> bool {
        if DriverFS.strLength(arg) < 7 || pfx.count < 7 { return false }
        let p = arg as *u8
        for k in 0..7 { if p[k] != pfx[k] { return false } }
        true
    }
    private static fun afterPrefix7(_ arg: Str) -> Str { ((arg as u64) +% 7) as Str }
    /// Maps an `--emit` value (`llvm|c|obj|bc|msl`) to internal mode (`4`, `5`, `6`, `106`, `27`), or `99` on unknown value.
    pub static fun parseEmitValue(_ val: Str) -> u32 {
        if DriverFS.strEquals(val, "llvm") { return 4 }
        if DriverFS.strEquals(val, "c") { return 5 }
        if DriverFS.strEquals(val, "msl") { return 27 }
        DriverFS.strEquals(val, "obj") ? 6 : (DriverFS.strEquals(val, "bc") ? 106 : 99)
    }
    /// Resolves `al build --emit=llvm|c|obj|bc` (or `--emit <val>`) into internal mode (`4`/`5`/`6`/`106`, `99` on invalid, or `baseMode`).
    pub static fun resolveBuildEmitMode(argc: i32, _ argv: Str, baseMode: u32) -> u32 {
        if baseMode != 7 { return baseMode }
        let argvPtr = argv as *u64
        let nArgs = argc as usize
        for i in 2..nArgs {
            let arg = argvPtr[i] as Str
            if DriverBuildExt.hasPrefix7(arg, b"--emit=") { return DriverBuildExt.parseEmitValue(DriverBuildExt.afterPrefix7(arg)) }
            if DriverFS.strEquals(arg, "--emit") { return i +% 1 < nArgs ? DriverBuildExt.parseEmitValue(argvPtr[i +% 1] as Str) : 99 }
        }
        baseMode
    }
    /// Maps a `--cert` value (`ct|llvm|asm`) to `1`/`2`/`3`, or `99` on unknown value.
    pub static fun parseCertValue(_ val: Str) -> u32 {
        DriverFS.strEquals(val, "ct") ? 1 : (DriverFS.strEquals(val, "llvm") ? 2 : (DriverFS.strEquals(val, "asm") ? 3 : 99))
    }
    /// Scans `al verify` argv for `--cert=ct|llvm|asm` (or `--cert <val>`), returning `0` if absent, `1..3`, or `99` on invalid.
    pub static fun parseVerifyCertKind(argc: i32, _ argv: Str) -> u32 {
        let argvPtr = argv as *u64
        let nArgs = argc as usize
        for i in 2..nArgs {
            let arg = argvPtr[i] as Str
            if DriverBuildExt.hasPrefix7(arg, b"--cert=") { return DriverBuildExt.parseCertValue(DriverBuildExt.afterPrefix7(arg)) }
            if DriverFS.strEquals(arg, "--cert") { return i +% 1 < nArgs ? DriverBuildExt.parseCertValue(argvPtr[i +% 1] as Str) : 99 }
        }
        0
    }
    /// Returns `1` for `--cert=...` (skip 1 token), `2` for `--cert` (skip 2 tokens), else `0`.
    pub static fun certArgSkip(_ arg: Str) -> usize { DriverBuildExt.hasPrefix7(arg, b"--cert=") ? 1 : (DriverFS.strEquals(arg, "--cert") ? 2 : 0) }
    /// Maps `parseVerifyCertKind` (`1..3`) to the underlying certification subcommand (`cert-ct`, `cert-llvm`, `cert-asm`).
    pub static fun certVerbForKind(_ kind: u32) -> Str { kind == 1 ? "cert-ct" : (kind == 2 ? "cert-llvm" : "cert-asm") }
    /// Consumes a two-token `--emit <val>` pair, setting `--emit-bc` bit when `<val> == "bc"`.
    pub static fun consumeEmitPair(_ arg: Str, _ val: Str, optBox: inout Span<u32>) -> bool {
        if !DriverFS.strEquals(arg, "--emit") { return false }
        if DriverFS.strEquals(val, "bc") { optBox[0] = optBox[0] | 0x0800_0000 }
        true
    }

    /// Returns `true` when `--target` value selects WebAssembly Component Model output (`wasm32-component`).
    pub static fun isWasmComponentTarget(_ val: Str) -> bool { DriverFS.strEquals(val, "wasm32-component") }
    /// Sets `flagWasmComponent` (`1`) on `curExt` when `val` targets `wasm32-component`.
    pub static fun applyTargetExtFlag(_ val: Str, curExt: u64) -> u64 { DriverBuildExt.isWasmComponentTarget(val) ? (curExt | 1) : curExt }
    /// Returns `true` when `--target` value selects WebAssembly (`wasm32` or `wasm32-component`).
    pub static fun isAnyWasmTarget(_ val: Str) -> bool { DriverFS.strEquals(val, "wasm32") || DriverBuildExt.isWasmComponentTarget(val) }

    /// Computes packed `bcur[10]` target metadata word from CLI `optFlags`.
    pub static fun packTargetMeta(_ optFlags: u32) -> u32 spec { effects no_alloc, no_recursion } {
        let base: u32 = (((optFlags & 96) >> 5) & 3) | ((optFlags & 7) == 0 ? 256 : 0) | ((optFlags & 256) != 0 ? 512 : 0) | ((optFlags & 1024) != 0 ? 1024 : 0)
        let sub: u32 = (optFlags & 96) != 0 ? (((optFlags >> 24) & 7) << 12) : (((optFlags >> 30) & 3) == 3 ? 4096 : 0)
        base | sub
    }
    /// Resolves effective LLVM monolithic kind (`1` when `build-obj --target wasm32-component` so `wasm-ld` links core `.wasm` first).
    pub static fun effectiveLlvmKind(modeCode: u32, defaultKind: u32, _ fileMeta: Span<u32>) -> u32 spec { effects no_alloc, no_recursion } { (modeCode == 6 && fileMeta.count > 32_795 && (fileMeta[32_795] & 1) != 0) ? 1 : defaultKind }
    /// Tries `--fast` TPDE zero-LLVM paths (`wasm32`/`wasm32-component` first, then single-file ARM64/x86_64/RISC-V).
    pub static fun tryAnyFastPath(t0: u64, modeCode: u32, optFlags: u32, outPath: Str, fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>, _ binPool: Span<u64>, _ binMeta: Span<u32>) -> i32 {
        let fwRc: i32 = DriverBuildExt.tryFastWasmBuild(t0: t0, modeCode: modeCode, optFlags: optFlags, outPath: outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta)
        fwRc >= 0 ? fwRc : DriverTpde.tryFastSingleFile(t0: t0, modeCode: modeCode, optFlags: optFlags, outPath: outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta)
    }

    /// Encodes extended inline flags (`--embed-manifest`, `--timings`, `--deep`, `--freeze`, `--keep-seams`, `--msl-std=3.2`) into `parsed[7]` (`extFlags`).
    pub static fun parseExtFlag(_ arg: Str, curExt: u64) -> u64 {
        if DriverFS.strEquals(arg, "--embed-manifest") { return curExt | 2 }
        if DriverFS.strEquals(arg, "--timings") { return curExt | 4 }
        if DriverFS.strEquals(arg, "--deep") { return curExt | 8 }
        if DriverFS.strEquals(arg, "--freeze") { return (curExt & 0xFFFF_FFDF) | 16 }
        if DriverFS.strEquals(arg, "--keep-seams") { return (curExt & 0xFFFF_FFEF) | 32 }
        DriverFS.strEquals(arg, "--msl-std=3.2") ? (curExt | 64) : curExt
    }
    /// Emits canonical MSL 4.0 (or MSL 3.2 when `(fileMeta[32_795] & 64) != 0`) `.metal` file from token pool (`0` leaks).
    pub static fun runEmitMsl(t0: u64, outPath: Str, fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>) -> i32 {
        var ast = Span<u32>.allocate(count: 262_144)
        var extra = Span<u32>.allocate(count: 262_144)
        var mslBuf = Span<u8>.allocate(count: 262_144)
        defer { ast.deallocate()
            extra.deallocate()
            mslBuf.deallocate() }
        var cur = Span<u32>(stack: 4)
        var st = Span<u32>(stack: 16)
        let msl32: bool = fileMeta.count > 32_795 && (fileMeta[32_795] & 64) != 0
        MslEmitter.emitPrelude(msl32: msl32, &mslBuf, &cur)
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[idx *% 8] as usize
            let fSrc: Span<u8> = srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))]
            let fToks: Span<u64> = tokPool[tO..(tO +% (fileMeta[idx *% 8 +% 1] as usize))]
            let root: u32 = AstModParser.parseModule(fSrc, fToks, &ast, &extra, &st)
            if root != 0 && st[3] == 0 {
                let rc: u32 = MslEmitter.emitModule(fSrc, fToks, ast, extra, moduleRoot: root, &mslBuf, &cur)
                if rc != MslError.ok { DriverFS.printStr(rc == MslError.float3UniformBanned ? "al build --emit=msl: ERROR banned unpadded float3/half3/Simd3 in @repr(C) GPU uniform\n" : "al build --emit=msl: ERROR unsupported @repr(C) uniform field layout\n")
                    return 2 }
            }
        }
        let targetPath: Str = DriverFS.strEquals(outPath, "out.ll") ? "out.metal" : outPath
        if !DriverFS.writeFile(targetPath, mslBuf, byteCount: cur[0] as usize) { DriverFS.printStr("al build --emit=msl: write failed\n")
            return 2 }
        DriverFS.printStr("al emit-msl: ")
        DriverFS.printU32(cur[0])
        DriverFS.printStr(msl32 ? " B MSL 3.2 -> " : " B MSL 4.0 -> ")
        DriverFS.printStr(targetPath)
        DriverFS.printStr(" (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }

    /// Returns `true` when `optFlags` targets `wasm32` (not `riscv64` or `all`).
    pub static fun isWasm32OptFlags(_ optFlags: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        ((optFlags >> 5) & 3) == 2 && ((optFlags >> 24) & 7) == 0
    }

    /// Suppresses `dlopen(libLLVM)` preload on `--fast --target wasm32` (and `wasm32-component`) in addition to `DriverTpde.preloadModeFor`.
    pub static fun preloadModeFor(modeCode: u32, optFlags: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        if (optFlags & 262_144) != 0 && (modeCode == 6 || modeCode == 7) && DriverBuildExt.isWasm32OptFlags(optFlags) {
            return 0
        }
        DriverTpde.preloadModeFor(modeCode: modeCode, optFlags: optFlags)
    }

    /// Prints per-phase wall-clock breakdown when `--timings` (`extFlags & 4`) is active.
    pub static fun printTimings(t0: u64, tParse: u64, tVerify: u64, tEnd: u64, extFlags: u32) {
        if (extFlags & 4) == 0 { return }
        let parseNs: u64 = tParse >= t0 ? (tParse -% t0) : 0
        let verifyNs: u64 = tVerify >= tParse ? (tVerify -% tParse) : 0
        let cgNs: u64 = tEnd >= tVerify ? (tEnd -% tVerify) : 0
        let totNs: u64 = tEnd >= t0 ? (tEnd -% t0) : 0
        DriverFS.printStr("[timings] parse+sema: ")
        DriverFS.printMs(parseNs)
        DriverFS.printStr(" | verify: ")
        DriverFS.printMs(verifyNs)
        DriverFS.printStr(" | codegen+link: ")
        DriverFS.printMs(cgNs)
        DriverFS.printStr(" | total: ")
        DriverFS.printMs(totNs)
        DriverFS.printStr("\n")
    }

    private static fun readUleb(_ buf: Span<u8>, at: inout Span<usize>, lim: usize) -> u64
    spec { effects no_alloc, no_recursion; requires at.count >= 1 } {
        var res: u64 = 0
        var shift: u64 = 0
        for _ in 0..8 {
            if at[0] >= lim || at[0] >= buf.count { break }
            let b: u8 = buf[at[0]]
            at[0] +%= 1
            res |= ((b & 0x7F) as u64) << shift
            if (b & 0x80) == 0 { break }
            shift +%= 7
        }
        res
    }

    private static fun pushUleb(_ val: u64, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        var v: u64 = val
        for _ in 0..8 {
            var b = (v & 0x7F) as u8
            v = v >> 7
            if v != 0 { b |= 0x80 }
            if pos[0] < out.count { out[pos[0]] = b
                pos[0] +%= 1 }
            if v == 0 { break }
        }
    }

    private static fun copyBytes(_ src: Span<u8>, from: usize, len: usize, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        for i in 0..len {
            if from +% i >= src.count || pos[0] >= out.count { break }
            out[pos[0]] = src[from +% i]
            pos[0] +%= 1
        }
    }

    private static fun filterExportSection(_ core: Span<u8>, off: usize, sEnd: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var at = Span<usize>(stack: 1)
        at[0] = off
        let n = DriverBuildExt.readUleb(core, &at, lim: sEnd) as usize
        var body = Span<u8>(stack: 4096)
        var bp = Span<usize>(stack: 1)
        var kept: u64 = 0
        for _ in 0..n {
            let entryStart: usize = at[0]
            let nl = DriverBuildExt.readUleb(core, &at, lim: sEnd) as usize
            let nOff: usize = at[0]
            at[0] +%= nl
            if at[0] >= sEnd { break }
            let kind: u8 = core[at[0]]
            at[0] +%= 1
            let _idx: u64 = DriverBuildExt.readUleb(core, &at, lim: sEnd)
            let isInternalFn: bool = kind == 0 && nl > 0 && nOff < core.count && core[nOff] == 95
            if !isInternalFn {
                DriverBuildExt.copyBytes(core, from: entryStart, len: at[0] -% entryStart, &body, &bp)
                kept +%= 1
            }
        }
        var sec = Span<u8>(stack: 4112)
        var sp = Span<usize>(stack: 1)
        DriverBuildExt.pushUleb(kept, &sec, &sp)
        DriverBuildExt.copyBytes(body, from: 0, len: bp[0], &sec, &sp)
        if pos[0] < out.count { out[pos[0]] = 7
            pos[0] +%= 1 }
        DriverBuildExt.pushUleb(sp[0] as u64, &out, &pos)
        DriverBuildExt.copyBytes(sec, from: 0, len: sp[0], &out, &pos)
    }

    /// Strips internal leading-underscore core function exports (e.g. `__al_bench_alloc_stat`) so
    /// LLVM+`wasm-ld` Core `.wasm` modules lift cleanly to WIT kebab-case Component Model exports.
    pub static fun stripInternalWasmExports(_ core: Span<u8>, outClean: inout Span<u8>) -> usize {
        if core.count < 8 || core[0] != 0 || core[1] != 0x61 || core[2] != 0x73 || core[3] != 0x6D || core[4] != 1 {
            return 0
        }
        var pos = Span<usize>(stack: 1)
        DriverBuildExt.copyBytes(core, from: 0, len: 8, &outClean, &pos)
        var at = Span<usize>(stack: 1)
        at[0] = 8
        for at[0] < core.count limit 64 {
            let secStart: usize = at[0]
            let sid: u8 = core[at[0]]
            at[0] +%= 1
            let sLen = DriverBuildExt.readUleb(core, &at, lim: core.count) as usize
            let sEnd: usize = at[0] +% sLen
            if sEnd > core.count { break }
            if sid == 7 { DriverBuildExt.filterExportSection(core, off: at[0], sEnd: sEnd, &outClean, &pos) }
            else { DriverBuildExt.copyBytes(core, from: secStart, len: sEnd -% secStart, &outClean, &pos) }
            at[0] = sEnd
        }
        pos[0]
    }

    /// Wraps a Core `.wasm` binary at `outPath` into a spec-compliant WebAssembly Component Model binary
    /// when `--target wasm32-component` (`extFlags & 1`) is active.
    pub static fun maybeWrapWasmComponent(_ outPath: Str, extFlags: u32) -> i32 {
        if (extFlags & 1) == 0 { return 0 }
        var raw = Span<u8>.allocate(count: 4_194_304)
        defer { raw.deallocate() }
        let n: usize = DriverFS.readFileInto(outPath, &raw, at: 0)
        if n == 0xFFFF_FFFF || n < 8 {
            DriverFS.printStr("al build: failed to read core .wasm for wasm32-component wrapping\n")
            return 4
        }
        var clean = Span<u8>.allocate(count: n +% 256)
        defer { clean.deallocate() }
        let cn: usize = DriverBuildExt.stripInternalWasmExports(raw[0..n], &clean)
        var comp = Span<u8>.allocate(count: (cn > 0 ? cn : n) +% 65_536)
        defer { comp.deallocate() }
        let compLen: usize = WitComponentEmit.wrapCoreWasmAsComponent(cn > 0 ? clean[0..cn] : raw[0..n], &comp)
        if compLen == 0 || !DriverFS.writeFile(outPath, comp, byteCount: compLen) {
            DriverFS.printStr("al build: failed to wrap wasm32-component binary\n")
            return 4
        }
        0
    }

    private static fun appendBytes(_ path: Str, _ data: Span<u8>, byteCount: usize) -> bool {
        let fd: i32 = open(path, Target.os == .macOS ? 9 : 1025, 0)
        if fd < 0 { return false }
        let ok: bool = DriverFS.writeAll(fd: fd, data, byteCount: byteCount)
        let _c: i32 = close(fd)
        ok
    }
    private static fun buildSidecarPath(_ outPath: Str, outBuf: inout Span<u8>) -> Str {
        let n: usize = DriverFS.copyStr(outPath, &outBuf, at: 0)
        let _e: usize = DriverFS.copyStr(".alcert", &outBuf, at: n > 0 ? (n -% 1) : 0)
        outBuf.ptr
    }
    private static fun isWasmMagic(_ buf: Span<u8>, len: usize) -> bool spec { effects no_alloc, no_recursion } { len >= 8 && buf[0] == 0 && buf[1] == 0x61 && buf[2] == 0x73 && buf[3] == 0x6D }
    private static fun appendManifestTrailer(_ outPath: Str, isWasm: bool, _ manifest: Span<u8>) -> bool {
        if !isWasm { return DriverBuildExt.appendBytes(outPath, manifest, byteCount: 352) }
        var sec = Span<u8>(stack: 360)
        sec[0] = 0x00
        sec[1] = 0xE5
        sec[2] = 0x02
        sec[3] = 0x04
        sec[4] = 0x41
        sec[5] = 0x4C
        sec[6] = 0x53
        sec[7] = 0x4D
        for i in 0..352 { sec[8 +% i] = manifest[i] }
        DriverBuildExt.appendBytes(outPath, sec, byteCount: 360)
    }
    private static fun buildPolicyFlags(_ optFlags: u32) -> u32 spec { effects no_alloc, no_recursion } {
        AlCertBundle.flagZeroUnsafe | ((optFlags & 262_144) != 0 ? AlCertBundle.flagTpdeCert : 0) | ((optFlags & 16_384) != 0 ? AlCertBundle.flagPostRaCt : 0)
    }

    /// Computes FIPS 180-4 SHA-256 over the built artifact `outPath`, encodes a 352-byte `ALSM` `SafetyManifest`
    /// via `AlCertBundle.encodeEmbeddedManifest`, self-verifies it fail-closed, writes `<outPath>.alcert`, and
    /// appends the verifiable 352-byte `ALSM` trailer (or valid `"ALSM"` custom section on `.wasm`) to `outPath`.
    pub static fun maybeEmbedSafetyManifest(_ outPath: Str, optFlags: u32, _ fileMeta: Span<u32>) -> i32 {
        let extFlags: u32 = fileMeta.count > 32_795 ? fileMeta[32_795] : 0
        if (extFlags & 2) == 0 { return 0 }
        var bin = Span<u8>.allocate(count: 16_777_216)
        defer { bin.deallocate() }
        let binLen: usize = DriverFS.readFileInto(outPath, &bin, at: 0)
        if binLen == 0xFFFF_FFFF || binLen == 0 {
            DriverFS.printStr("al build --embed-manifest: failed to read built artifact\n")
            return 4
        }
        var binSha = Span<u8>(stack: 32)
        sha256Bytes(bin, totalLen: binLen, &binSha)
        let policyFlags: u32 = DriverBuildExt.buildPolicyFlags(optFlags)
        let tgtMask: u32 = fileMeta.count > 32_794 ? fileMeta[32_794] : ((optFlags >> 5) & 3)
        let proofCnt: u32 = fileMeta.count > 32_796 ? fileMeta[32_796] : 0
        var zeroPk = Span<u8>(stack: 32)
        var zeroSig = Span<u8>(stack: 64)
        var manifest = Span<u8>(stack: 352)
        let mLen: usize = AlCertBundle.encodeEmbeddedManifest(
            policyFlags: policyFlags, targetMask: tgtMask, effectMask: 0, proofCount: proofCnt,
            binSha, zeroPk, zeroSig, &manifest
        )
        if mLen != 352 || AlCertBundle.verifyEmbeddedManifest(manifest, requiredPolicyFlags: policyFlags, requireSigned: false, zeroPk) != AlCertBundle.ok() {
            DriverFS.printStr("al build --embed-manifest: internal ALSM manifest verification failed\n")
            return 4
        }
        var certPathBuf = Span<u8>(stack: 1024)
        let certPath: Str = DriverBuildExt.buildSidecarPath(outPath, &certPathBuf)
        if !DriverFS.writeFile(certPath, manifest, byteCount: 352)
            || !DriverBuildExt.appendManifestTrailer(outPath, isWasm: DriverBuildExt.isWasmMagic(bin, len: binLen), manifest) {
            DriverFS.printStr("al build --embed-manifest: failed to write .alcert or embed ALSM trailer\n")
            return 4
        }
        DriverFS.printStr("al manifest: embedded 352 B ALSM SafetyManifest -> ")
        DriverFS.printStr(certPath)
        DriverFS.printStr(" + ")
        DriverFS.printStr(outPath)
        DriverFS.printStr("\n")
        0
    }

    /// Zero-LLVM single-pass `al build --fast --target wasm32` (and `wasm32-component`) fast path (`< 5 ms`).
    /// Returns `>= 0` when handled (0 on success, >0 on error), or `-1` to fall back cleanly to LLVM.
    pub static fun tryFastWasmBuild(
        t0: u64, modeCode: u32, optFlags: u32, outPath: Str, fileCount: usize,
        _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ fileMeta: Span<u32>, _ binPool: Span<u64>, _ binMeta: Span<u32>
    ) -> i32 {
        if (optFlags & 262_144) == 0 || (modeCode != 6 && modeCode != 7) || fileCount != 1 || !DriverBuildExt.isWasm32OptFlags(optFlags) {
            return -1
        }
        let fi0 = order[0] as usize
        let sOff = srcMeta[fi0 *% 2] as usize
        let sLen = srcMeta[fi0 *% 2 +% 1] as usize
        let tOff = fileMeta[0] as usize
        let tLen = fileMeta[1] as usize
        let wCnt = binMeta[1] as usize
        var wasmBuf = Span<u8>.allocate(count: 262_144)
        defer { wasmBuf.deallocate() }
        let wasmLen: usize = TpdeWasm32Enc.emitBinStream(
            srcPool[sOff..(sOff +% sLen)], tokPool[tOff..(tOff +% tLen)], binPool, wCnt: wCnt, &wasmBuf
        )
        if wasmLen == 0 { return -1 }
        let extFlags: u32 = fileMeta.count > 32_795 ? fileMeta[32_795] : 0
        var finalLen: usize = wasmLen
        var wrote: bool = false
        if (extFlags & 1) != 0 {
            var compBuf = Span<u8>.allocate(count: wasmLen +% 65_536)
            defer { compBuf.deallocate() }
            finalLen = WitComponentEmit.wrapCoreWasmAsComponent(wasmBuf[0..wasmLen], &compBuf)
            if finalLen == 0 { return -1 }
            wrote = DriverFS.writeFile(outPath, compBuf, byteCount: finalLen)
        } else {
            wrote = DriverFS.writeFile(outPath, wasmBuf, byteCount: wasmLen)
        }
        if !wrote {
            DriverFS.printStr("al build: failed to write wasm output\n")
            return 4
        }
        DriverFS.printStr((extFlags & 1) != 0 ? "al build (TPDE --fast zero-LLVM wasm32-component): 1 files -> " : "al build (TPDE --fast zero-LLVM wasm32): 1 files -> ")
        DriverFS.printStr(outPath)
        DriverFS.printStr(" (")
        DriverFS.printU32(finalLen as u32)
        DriverFS.printStr(" B, ")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        DriverBuildExt.maybeEmbedSafetyManifest(outPath, optFlags: optFlags, fileMeta)
    }

    /// Stamps pipeline metadata slots `fileMeta[32_770..32_795]` (including Wave 51 `extFlags`).
    pub static fun stampPipelineMeta(cacheDir: Str, symsPtr: u64, symCnt: u32, optFlags: u32, linkFlags: u32, srcCap: u32, _ preMeta: Span<u64>, fileMeta: inout Span<u32>) {
        let cAddr: u64 = cacheDir
        fileMeta[32_770] = (cAddr & 0xFFFF_FFFF) as u32
        fileMeta[32_771] = (cAddr >> 32) as u32
        fileMeta[32_772] = (symsPtr & 0xFFFF_FFFF) as u32
        fileMeta[32_773] = (symsPtr >> 32) as u32
        fileMeta[32_775] = symCnt
        fileMeta[32_776] = optFlags
        fileMeta[32_777] = linkFlags
        fileMeta[32_778] = (preMeta[1] & 0xFFFF_FFFF) as u32
        fileMeta[32_779] = (preMeta[1] >> 32) as u32
        fileMeta[32_780] = (preMeta[0] & 0xFFFF_FFFF) as u32
        fileMeta[32_781] = (preMeta[0] >> 32) as u32
        fileMeta[32_784] = preMeta[2] as u32
        fileMeta[32_791] = srcCap
        fileMeta[32_792] = (preMeta[3] & 0xFFFF_FFFF) as u32
        fileMeta[32_793] = (preMeta[3] >> 32) as u32
        fileMeta[32_794] = preMeta[4] as u32
        fileMeta[32_795] = preMeta[5] as u32
    }

    /// Runs post-build extensions (`wasm32-component` wrapping + `--embed-manifest` 352 B `ALSM`) after LLVM builds.
    pub static fun finishBuildExt(modeCode: u32, optFlags: u32, outPath: Str, _ fileMeta: Span<u32>) -> i32 {
        if modeCode != 6 && modeCode != 7 { return 0 }
        let wrc: i32 = DriverBuildExt.maybeWrapWasmComponent(outPath, extFlags: fileMeta.count > 32_795 ? fileMeta[32_795] : 0)
        wrc != 0 ? wrc : DriverBuildExt.maybeEmbedSafetyManifest(outPath, optFlags: optFlags, fileMeta)
    }
}
test "DriverBuildExt flag parsing, export filtering, and TPDE wasm32 -> component round-trip" {
    expect(DriverBuildExt.isExtFlag("--embed-manifest") && DriverBuildExt.isExtFlag("--timings") && DriverBuildExt.isExtFlag("--deep"))
    expect(!DriverBuildExt.isExtFlag("--unknown"))
    expect(DriverBuildExt.isWasmComponentTarget("wasm32-component") && !DriverBuildExt.isWasmComponentTarget("wasm-component"))
    expect(DriverBuildExt.isAnyWasmTarget("wasm32") && !DriverBuildExt.isAnyWasmTarget("wasm"))
    expect(DriverBuildExt.parseExtFlag("--embed-manifest", curExt: 0) == 2)
    expect(DriverBuildExt.parseExtFlag("--timings", curExt: 2) == 6)
    expect(DriverBuildExt.parseExtFlag("--deep", curExt: 6) == 14)
    expect(DriverBuildExt.preloadModeFor(modeCode: 7, optFlags: 262_144 | 64) == 0)
    expect(DriverBuildExt.preloadModeFor(modeCode: 7, optFlags: 64) == 7)
    let src: Span<u8> = b"proven mod ext_demo\npub fun addPair(_ a: i64, _ b: i64) -> i64 { a +% b }\n"
    var core = Span<u8>(stack: 2048)
    let cLen: usize = DriverTpde.compileModuleToWasm(src, &core)
    expect(cLen > 40 && core[0] == 0 && core[1] == 0x61 && core[4] == 1)
    var clean = Span<u8>(stack: 2048)
    let clLen: usize = DriverBuildExt.stripInternalWasmExports(core[0..cLen], &clean)
    expect(clLen == cLen)
    var comp = Span<u8>(stack: 4096)
    let compLen: usize = WitComponentEmit.wrapCoreWasmAsComponent(clean[0..clLen], &comp)
    expect(compLen > cLen && comp[0] == 0 && comp[4] == 0x0D && comp[6] == 0x01)
}
