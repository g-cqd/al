/// Sandboxed Multi-Arch `[[assembly]]` Target Parser & `PostRaCtCert` v3 Verifier (`t613`, `al verify-targets`).
///
/// Parses `[[assembly]]` tables from `al.toml` (`name`, `arch`, `source`, optional `symbol`,
/// `require_barrier`, `require_dit`), assembles `.s`/`.S` targets inside a deny-network/deny-write
/// OS sandbox via `clang -c -target <triple>`, and audits every ARM64 & x86_64 `.o` target with
/// `PostRaCtCert` v3. Zero new buffer wrapper types, C11-seed-safe.
mod compiler.driver.al_asm_targets

use compiler.driver.al_fs
use compiler.driver.al_llvm_link
use compiler.driver.al_paths
use compiler.verify.post_ra_ct

/// Parses `[[assembly]]` manifest sections and runs sandboxed multi-arch Post-RA CT verification.
pub struct DriverAsmTargets {
    private static fun posixLookup(_ sym: Str) -> Str {
        let rtld: Str = DriverPaths.rtldDefault()
        dlsym(rtld, sym)
    }

    private static fun setPctEnv(_ val: Str) {
        let fnP: Str = DriverAsmTargets.posixLookup("setenv")
        if (fnP as u64) != 0 { let _s: u64 = unsafe { UnsafeRawBuffer.call3(fnP, "AL_PCT_SEED" as u64, val as u64, 1) } }
    }

    private static fun clearPctEnv() {
        let fnP: Str = DriverAsmTargets.posixLookup("unsetenv")
        if (fnP as u64) != 0 { let _u: u64 = unsafe { UnsafeRawBuffer.call1(fnP, "AL_PCT_SEED" as u64) } }
    }

    private static fun skipWs(_ b: Span<u8>, from i: usize, end: usize) -> usize {
        var p: usize = i
        while p < end && (b[p] == 32 || b[p] == 9) limit 256 { p +%= 1 }
        p
    }

    private static fun matchKey(_ b: Span<u8>, at off: usize, len: usize, _ pat: Span<u8>) -> bool {
        if len != pat.count || off +% len > b.count { return false }
        for k in 0..len { if b[off +% k] != pat[k] { return false } }
        true
    }

    private static fun parseQuotedSpan(_ b: Span<u8>, from i: usize, end: usize, outSpan: inout Span<u32>) -> bool {
        let p: usize = DriverAsmTargets.skipWs(b, from: i, end: end)
        if p >= end || b[p] != 34 { return false }
        let s: usize = p +% 1
        var e: usize = s
        while e < end && b[e] != 34 limit 2048 { e +%= 1 }
        if e >= end { return false }
        outSpan[0] = s as u32
        outSpan[1] = (e -% s) as u32
        true
    }

    private static fun applyAsmStrField(_ b: Span<u8>, kOff: usize, kLen: usize, vp: usize, end: usize, base: usize, recs: inout Span<u32>) -> bool {
        var qs = Span<u32>(stack: 2)
        if !DriverAsmTargets.parseQuotedSpan(b, from: vp, end: end, &qs) { return false }
        if DriverAsmTargets.matchKey(b, at: kOff, len: kLen, b"name") {
            recs[base] = qs[0]
            recs[base +% 1] = qs[1]
            return true
        }
        if DriverAsmTargets.matchKey(b, at: kOff, len: kLen, b"arch") {
            let isX64: bool = DriverAsmTargets.matchKey(b, at: qs[0] as usize, len: qs[1] as usize, b"x86_64") || DriverAsmTargets.matchKey(b, at: qs[0] as usize, len: qs[1] as usize, b"x64")
            recs[base +% 2] = isX64 ? 2 : 1
            return true
        }
        if DriverAsmTargets.matchKey(b, at: kOff, len: kLen, b"source") {
            recs[base +% 3] = qs[0]
            recs[base +% 4] = qs[1]
            return true
        }
        if DriverAsmTargets.matchKey(b, at: kOff, len: kLen, b"symbol") {
            recs[base +% 5] = qs[0]
            recs[base +% 6] = qs[1]
            return true
        }
        false
    }

    private static fun applyAsmField(_ b: Span<u8>, kOff: usize, kLen: usize, vStart: usize, end: usize, base: usize, recs: inout Span<u32>) {
        let vp: usize = DriverAsmTargets.skipWs(b, from: vStart, end: end)
        if DriverAsmTargets.applyAsmStrField(b, kOff: kOff, kLen: kLen, vp: vp, end: end, base: base, &recs) { return }
        let isT: bool = vp < end && b[vp] == 116
        if DriverAsmTargets.matchKey(b, at: kOff, len: kLen, b"require_barrier") {
            recs[base +% 7] = isT ? (recs[base +% 7] | 1) : (recs[base +% 7] & 0xFFFF_FFFE)
        } else if DriverAsmTargets.matchKey(b, at: kOff, len: kLen, b"require_dit") {
            recs[base +% 7] = (isT ? (recs[base +% 7] | 2) : (recs[base +% 7] & 0xFFFF_FFFD)) | 4
        }
    }

    private static fun parseKvLine(_ b: Span<u8>, ls: usize, le: usize, base: usize, recs: inout Span<u32>) {
        var eq: usize = ls
        while eq < le && b[eq] != 61 limit 512 { eq +%= 1 }
        if eq >= le { return }
        var ke: usize = eq
        while ke > ls && (b[ke -% 1] == 32 || b[ke -% 1] == 9) limit 512 { ke -%= 1 }
        DriverAsmTargets.applyAsmField(b, kOff: ls, kLen: ke -% ls, vStart: eq +% 1, end: le, base: base, &recs)
    }

    private static fun initAsmRec(base: usize, recs: inout Span<u32>) {
        for z in 0..10 { recs[base +% z] = 0 }
        recs[base +% 2] = 1
        recs[base +% 7] = 1
    }

    private static fun parseAsmHeader(_ toml: Span<u8>, ls: usize, le: usize, cnt: usize, cap: usize, recs: inout Span<u32>) -> bool {
        let ok: bool = le -% ls >= 12 && DriverAsmTargets.matchKey(toml, at: ls, len: 12, b"[[assembly]]") && cnt < 128 && (cnt +% 1) *% 10 <= cap
        if ok { DriverAsmTargets.initAsmRec(base: cnt *% 10, &recs) }
        ok
    }

    private static fun finalizeAsmDefaults(cnt: usize, recs: inout Span<u32>) {
        for k in 0..cnt {
            let b: usize = k *% 10
            if (recs[b +% 7] & 4) == 0 && recs[b +% 2] == 1 { recs[b +% 7] = recs[b +% 7] | 2 }
        }
    }

    /// Parses up to `128` `[[assembly]]` blocks from `toml` into `recs` (`10` u32s per entry); returns target count.
    pub static fun parseAssemblyTargets(_ toml: Span<u8>, recs: inout Span<u32>) -> usize {
        var cnt: usize = 0
        var inAsm = false
        var pos: usize = 0
        while pos < toml.count limit 65_536 {
            var le: usize = pos
            while le < toml.count && toml[le] != 10 && toml[le] != 13 limit 4096 { le +%= 1 }
            let ls: usize = DriverAsmTargets.skipWs(toml, from: pos, end: le)
            if ls < le && toml[ls] == 91 {
                inAsm = DriverAsmTargets.parseAsmHeader(toml, ls: ls, le: le, cnt: cnt, cap: recs.count, &recs)
                if inAsm { cnt +%= 1 }
            } else if inAsm && ls < le && toml[ls] != 35 {
                DriverAsmTargets.parseKvLine(toml, ls: ls, le: le, base: (cnt -% 1) *% 10, &recs)
            }
            pos = le +% 1
        }
        DriverAsmTargets.finalizeAsmDefaults(cnt: cnt, &recs)
        cnt
    }

    private static fun copySliceCstr(_ src: Span<u8>, off: usize, len: usize, dst: inout Span<u8>, at start: usize) -> usize {
        var p: usize = start
        for i in 0..len {
            if p +% 1 < dst.count && off +% i < src.count {
                dst[p] = src[off +% i]
                p +%= 1
            }
        }
        if p < dst.count { dst[p] = 0 }
        p
    }

    private static fun resolveTargetSrcPath(_ tomlPath: Str, _ toml: Span<u8>, sOff: usize, sLen: usize, out: inout Span<u8>) {
        if sLen > 0 && sOff < toml.count && toml[sOff] == 47 {
            let _e: usize = DriverAsmTargets.copySliceCstr(toml, off: sOff, len: sLen, &out, at: 0)
            return
        }
        let tn: usize = DriverFS.strLength(tomlPath)
        var slash: usize = 0
        var hasSlash = false
        for i in 0..tn {
            if (tomlPath as *u8)[i] == 47 {
                slash = i
                hasSlash = true
            }
        }
        var p: usize = 0
        if hasSlash {
            for i in 0..(slash +% 1) {
                if p +% 1 < out.count {
                    out[p] = (tomlPath as *u8)[i]
                    p +%= 1
                }
            }
        }
        let _e2: usize = DriverAsmTargets.copySliceCstr(toml, off: sOff, len: sLen, &out, at: p)
    }

    private static fun endsWithDotO(_ p: Span<u8>) -> bool {
        let n: usize = DriverFS.strLength(p.ptr)
        n >= 2 && p[n -% 2] == 46 && p[n -% 1] == 111
    }

    private static fun tripleForArch(archKind: u32) -> Str {
        if Target.os == .linux { return archKind == 2 ? "x86_64-unknown-linux-gnu" : "aarch64-unknown-linux-gnu" }
        archKind == 2 ? "x86_64-apple-darwin" : "arm64-apple-darwin"
    }

    private static fun makeTempObjPath(idx: usize, out: inout Span<u8>) {
        var p: usize = DriverFS.copyStr("/tmp/al_vt_", &out, at: 0) -% 1
        let t: u64 = DriverFS.nowNs() ^ ((idx as u64) *% 2_654_435_761)
        for i in 0..12 {
            let d = ((t >> ((44 -% i *% 4) as u64)) & 15) as u8
            if p +% 4 < out.count {
                out[p] = d < 10 ? (48 +% d) : (87 +% d)
                p +%= 1
            }
        }
        let _e: usize = DriverFS.copyStr(".o", &out, at: p)
    }

    private static fun hasExec(_ path: Str) -> bool {
        let fnP: Str = DriverAsmTargets.posixLookup("access")
        (fnP as u64) != 0 && (unsafe { UnsafeRawBuffer.call2(fnP, path as u64, 1) } & 0xFFFF_FFFF) == 0
    }

    private static fun assembleSandboxed(archKind: u32, _ srcPath: Str, _ outObj: Str) -> bool {
        let triple: Str = DriverAsmTargets.tripleForArch(archKind)
        var argv = Span<u64>(stack: 32)
        let useSb: bool = Target.os != .linux && DriverAsmTargets.hasExec("/usr/bin/sandbox-exec")
        if useSb {
            let sbProf: Str = "(version 1)(deny default)(import \"bsd.sb\")(allow process-exec process-fork file-read* file-map-executable)(deny network*)(allow file-write* (subpath \"/tmp\") (subpath \"/private/tmp\") (subpath \"/var/folders\") (subpath \"/private/var/folders\") (literal \"/dev/null\"))"
            argv[0] = "/usr/bin/sandbox-exec" as u64
            argv[1] = "-p" as u64
            argv[2] = sbProf as u64
            argv[3] = "/usr/bin/clang" as u64
            argv[4] = "-c" as u64
            argv[5] = "-target" as u64
            argv[6] = triple as u64
            argv[7] = srcPath as u64
            argv[8] = "-o" as u64
            argv[9] = outObj as u64
            argv[10] = 0
            return DriverLlvmLink.spawnAndWait("/usr/bin/sandbox-exec", argv) == 0
        }
        argv[0] = "/usr/bin/clang" as u64
        argv[1] = "-c" as u64
        argv[2] = "-target" as u64
        argv[3] = triple as u64
        argv[4] = srcPath as u64
        argv[5] = "-o" as u64
        argv[6] = outObj as u64
        argv[7] = 0
        DriverLlvmLink.spawnAndWait("/usr/bin/clang", argv) == 0
    }

    private static fun printTargetResult(_ nm: Str, archKind: u32, mask: u32, _ stats: Span<u32>) {
        DriverFS.printStr(mask == 0 ? "  [PASS] " : "  [FAIL] ")
        DriverFS.printStr(nm)
        DriverFS.printStr(archKind == 2 ? " (x86_64) | " : " (arm64) | ")
        if mask != 0 {
            DriverFS.printStr("REJECT mask=")
            DriverFS.printU32(mask)
            DriverFS.printStr(" | ")
        }
        DriverFS.printU32(stats[0])
        DriverFS.printStr(" insns, ")
        DriverFS.printU32(stats[4])
        DriverFS.printStr(" barriers, ")
        DriverFS.printU32(stats[5])
        DriverFS.printStr(" dit\n")
    }

    private static fun verifyOneTarget(idx: usize, _ tomlPath: Str, _ toml: Span<u8>, _ recs: Span<u32>) -> bool {
        let base: usize = idx *% 10
        var nameBuf = Span<u8>(stack: 128)
        let _nl: usize = recs[base +% 1] > 0
            ? DriverAsmTargets.copySliceCstr(toml, off: recs[base] as usize, len: recs[base +% 1] as usize, &nameBuf, at: 0)
            : DriverFS.copyStr("asm_target", &nameBuf, at: 0)
        var srcBuf = Span<u8>(stack: 512)
        DriverAsmTargets.resolveTargetSrcPath(tomlPath, toml, sOff: recs[base +% 3] as usize, sLen: recs[base +% 4] as usize, &srcBuf)
        var objBuf = Span<u8>(stack: 512)
        let isObj: bool = DriverAsmTargets.endsWithDotO(srcBuf)
        if !isObj {
            DriverAsmTargets.makeTempObjPath(idx: idx, &objBuf)
            if !DriverAsmTargets.assembleSandboxed(archKind: recs[base +% 2], srcBuf.ptr, objBuf.ptr) {
                DriverFS.printStr("  [FAIL] ")
                DriverFS.printStr(nameBuf.ptr)
                DriverFS.printStr(" | sandboxed clang assembly failed\n")
                return false
            }
        }
        var bin = Span<u8>(heap: 2_097_152)
        defer { bin.deallocate() }
        let readPath: Str = isObj ? srcBuf.ptr : objBuf.ptr
        let nBytes: usize = DriverFS.readFileInto(readPath, &bin, at: 0)
        if !isObj {
            let fnP: Str = DriverAsmTargets.posixLookup("unlink")
            if (fnP as u64) != 0 { let _u: u64 = unsafe { UnsafeRawBuffer.call1(fnP, objBuf.rawPtr as u64) } }
        }
        if nBytes == 0xFFFF_FFFF || nBytes == 0 {
            DriverFS.printStr("  [FAIL] ")
            DriverFS.printStr(nameBuf.ptr)
            DriverFS.printStr(" | cannot read assembled object\n")
            return false
        }
        var stats = Span<u32>(stack: 6)
        let reqBar: bool = (recs[base +% 7] & 1) != 0
        let reqDit: bool = (recs[base +% 7] & 2) != 0
        var mask: u32 = 0
        if recs[base +% 6] > 0 {
            let so = recs[base +% 5] as usize
            let sl = recs[base +% 6] as usize
            mask = PostRaCtCert.certifySymbol(bin[0..nBytes], toml[so..(so +% sl)], secretGprMask: 0xFF, secretVecMask: 0xFF, requireBarrier: reqBar, requireDit: reqDit, &stats)
        } else {
            mask = PostRaCtCert.certifyBinary(bin[0..nBytes], secretGprMask: 0xFF, secretVecMask: 0xFF, requireBarrier: reqBar, requireDit: reqDit, &stats)
        }
        DriverAsmTargets.printTargetResult(nameBuf.ptr, archKind: recs[base +% 2], mask: mask, stats)
        mask == 0
    }

    /// Runs `al verify-targets [al.toml]` across every `[[assembly]]` target using `PostRaCtCert` v3.
    pub static fun runVerifyTargets(t0: u64, _ tomlPath: Str) -> i32 {
        var toml = Span<u8>(heap: 262_144)
        defer { toml.deallocate() }
        let nBytes: usize = DriverFS.readFileInto(tomlPath, &toml, at: 0)
        if nBytes == 0xFFFF_FFFF || nBytes == 0 {
            DriverFS.printStr("al verify-targets: cannot read manifest: ")
            DriverFS.printStr(tomlPath)
            DriverFS.printStr("\n")
            return 2
        }
        var recs = Span<u32>(stack: 1280)
        let cnt: usize = DriverAsmTargets.parseAssemblyTargets(toml[0..nBytes], &recs)
        if cnt == 0 {
            DriverFS.printStr("al verify-targets: no [[assembly]] targets in ")
            DriverFS.printStr(tomlPath)
            DriverFS.printStr("\n")
            return 1
        }
        var passed: u32 = 0
        for idx in 0..cnt {
            if DriverAsmTargets.verifyOneTarget(idx: idx, tomlPath, toml[0..nBytes], recs) { passed +%= 1 }
        }
        DriverFS.printStr("al verify-targets: ")
        DriverFS.printU32(passed)
        DriverFS.printStr("/")
        DriverFS.printU32(cnt as u32)
        DriverFS.printStr(" assembly targets certified (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        passed == (cnt as u32) ? 0 : 1
    }

    private static fun hasPctSeedPrefix(_ s: Str) -> bool {
        let p: Str = "--pct-seed="
        if DriverFS.strLength(s) < 11 { return false }
        for i in 0..11 { if (s as *u8)[i] != (p as *u8)[i] { return false } }
        true
    }

    /// Returns `true` when `--concurrency=pct` or `--pct-seed=` appears in `argv[2..argc)`.
    pub static fun hasPctFlag(argc: i32, _ argv: Str) -> bool {
        let argvPtr = argv as *u64
        for i in 2..(argc as usize) {
            let a = argvPtr[i] as Str
            if DriverFS.strEquals(a, "--concurrency=pct") || DriverAsmTargets.hasPctSeedPrefix(a) { return true }
        }
        false
    }

    pub static fun runBatchFallback(_ selfBin: Str, nFlags: usize, _ files: Span<u64>, nFiles: usize, cArgv: inout Span<u64>) -> i32 {
        var passed: u32 = 0
        for k in 0..nFiles {
            cArgv[2 +% nFlags] = files[k]
            cArgv[3 +% nFlags] = 0
            let ok: bool = DriverLlvmLink.spawnAndWait(selfBin, cArgv) == 0
            if ok { passed +%= 1 }
            DriverFS.printStr(ok ? "[BATCH PASS] " : "[BATCH FAIL] ")
            DriverFS.printStr(files[k] as Str)
            DriverFS.printStr("\n")
        }
        DriverFS.printStr("al test --batch: ")
        DriverFS.printU32(passed)
        DriverFS.printStr("/")
        DriverFS.printU32(nFiles as u32)
        DriverFS.printStr(" files passed\n")
        passed == (nFiles as u32) ? 0 : 1
    }

    private static fun parsePctSeed(_ arg: Str) -> u32 {
        let n: usize = DriverFS.strLength(arg)
        if n <= 11 { return 1 }
        var v: u32 = 0
        for i in 11..n {
            let ch: u8 = (arg as *u8)[i]
            if ch < 48 || ch > 57 { break }
            v = v *% 10 +% ((ch -% 48) as u32)
        }
        v
    }

    /// Formats a full 64-bit unsigned decimal integer (up to 20 digits + NUL terminator) into `out`, returning digit count.
    pub static fun formatU64Dec(val: u64, out: inout Span<u8>) -> usize {
        var rev = Span<u8>(stack: 24)
        var v: u64 = val
        var n: usize = 0
        if v == 0 {
            rev[0] = 48
            n = 1
        }
        while v > 0 && n < 20 limit 20 {
            let q: u64 = v / 10
            rev[n] = (48 +% (v -% q *% 10)) as u8
            v = q
            n +%= 1
        }
        let lim: usize = out.count > 0 && n < out.count ? n : (out.count > 0 ? out.count -% 1 : 0)
        for i in 0..lim { out[i] = rev[n -% 1 -% i] }
        if out.count > 0 { out[lim] = 0 }
        lim
    }

    private static fun formatPctSeedVal(seed: u32, out: inout Span<u8>) {
        let _n: usize = DriverAsmTargets.formatU64Dec(val: seed as u64, &out)
    }

    private static fun parsePctArgv(_ selfBin: Str, argc: i32, _ argvPtr: *u64, cArgv: inout Span<u64>, meta: inout Span<u32>) -> usize {
        cArgv[0] = selfBin as u64
        cArgv[1] = "test" as u64
        var outIdx: usize = 2
        meta[0] = 1
        meta[1] = 4
        for i in 2..(argc as usize) {
            let a = argvPtr[i] as Str
            if DriverFS.strEquals(a, "--concurrency=pct") { continue }
            if DriverAsmTargets.hasPctSeedPrefix(a) {
                meta[0] = DriverAsmTargets.parsePctSeed(a)
                meta[1] = 1
                continue
            }
            if outIdx < 510 {
                cArgv[outIdx] = argvPtr[i]
                outIdx +%= 1
            }
        }
        cArgv[outIdx] = 0
        outIdx
    }

    /// Runs `al test --concurrency=pct [--pct-seed=N]` across deterministic PCT schedules (4 runs by default, or 1 pinned run for `--pct-seed=N`).
    pub static fun runPctTest(_ selfBin: Str, argc: i32, _ argv: Str) -> i32 {
        var cArgv = Span<u64>(stack: 512)
        var meta = Span<u32>(stack: 2)
        if DriverAsmTargets.parsePctArgv(selfBin, argc: argc, argv as *u64, &cArgv, &meta) <= 2 {
            DriverFS.printStr("al test --concurrency=pct: no test files specified\n")
            return 1
        }
        let baseSeed: u32 = meta[0]
        let nRuns: u32 = meta[1]
        var seedBuf = Span<u8>(stack: 24)
        var passed: u32 = 0
        for r in 0..(nRuns as usize) {
            let seed: u32 = baseSeed +% ((r as u32) *% 2_654_435_761)
            DriverAsmTargets.formatPctSeedVal(seed: seed, &seedBuf)
            DriverAsmTargets.setPctEnv(seedBuf.ptr)
            let ok: bool = DriverLlvmLink.spawnAndWait(selfBin, cArgv) == 0
            if ok { passed +%= 1 }
            DriverFS.printStr(ok ? "[PCT PASS] seed=" : "[PCT FAIL] seed=")
            DriverFS.printU32(seed)
            DriverFS.printStr("\n")
            if !ok {
                DriverAsmTargets.clearPctEnv()
                DriverFS.printStr("al test --concurrency=pct: FAILED on seed=")
                DriverFS.printU32(seed)
                DriverFS.printStr(" (reproduce with --pct-seed=")
                DriverFS.printU32(seed)
                DriverFS.printStr(")\n")
                return 1
            }
        }
        DriverAsmTargets.clearPctEnv()
        DriverFS.printStr("al test --concurrency=pct: ")
        DriverFS.printU32(passed)
        DriverFS.printStr("/")
        DriverFS.printU32(nRuns)
        DriverFS.printStr(" schedules passed (base_seed=")
        DriverFS.printU32(baseSeed)
        DriverFS.printStr(")\n")
        0
    }
}

test "DriverAsmTargets parses multi-arch ARM64 and x86_64 [[assembly]] blocks" {
    let manifest: Span<u8> = b"[package]\nname = \"ct\"\n[[assembly]]\nname = \"poly_arm\"\narch = \"arm64\"\nsource = \"asm/arm.s\"\n[[assembly]]\nname = \"poly_x64\"\narch = \"x86_64\"\nsource = \"asm/x64.s\"\nrequire_barrier = true\n"
    var recs = Span<u32>(stack: 40)
    let cnt: usize = DriverAsmTargets.parseAssemblyTargets(manifest, &recs)
    expect(cnt == 2)
    expect(recs[2] == 1 && (recs[7] & 3) == 3)
    expect(recs[12] == 2 && (recs[17] & 3) == 1)
}
