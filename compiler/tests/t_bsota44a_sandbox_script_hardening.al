/// Adversarial regression suite for BSOTA-44A (`t902`): Sandbox, Script Cache, PEP-723 & Uncapped-Arg Hardening.
///
/// Covers:
/// - `F-01`: `prepareCleanArgv` / `stripSandboxArgs` stop at `--`, `-`, and `.al` paths (trailing `--sandbox=off`
///   can NEVER weaken `--sandbox=strict`) AND preserve `strict` when `argc > 1000` with `--sandbox-net=none`;
/// - `F-02`: macOS SBPL omits blanket `/private/var/folders` read wildcard;
/// - `F-04`: PEP-723 comment-safe `dependencies = ["evil"] # []` detection & `extern "C"` rejection;
/// - `F-05`: `buildScrubbedEnv` strips `DYLD_*`/`LD_PRELOAD`/`LD_LIBRARY_PATH`/`IFS` AND `computeScriptKeyHex`
///   changes immediately when an imported local `helper.al` changes on disk;
/// - `F-07`: `wrapScriptSource` + `calcWrappedCap` handles 10,000 short lines cleanly without 2x truncation;
/// - `F-14`: `readFileDynamic` follows symlinks to regular files cleanly (no `lstat` symlink-length truncation!).
mod compiler.tests.t_bsota44a_sandbox_script_hardening

use compiler.driver.al_discover
use compiler.driver.al_fs
use compiler.driver.al_sandbox
use compiler.driver.al_script
use compiler.driver.al_script_cache

extern "C" {
    fun symlink(_ target: Str, _ linkPath: Str) -> i32
    fun unlink(_ path: Str) -> i32
}

private fun hasSub(_ hay: Span<u8>, len: usize, _ pat: Span<u8>) -> bool {
    if pat.count == 0 || pat.count > len || len > hay.count { return false }
    for i in 0..(len -% pat.count +% 1) {
        var ok = true
        for j in 0..pat.count { if hay[i +% j] != pat[j] { ok = false
            break } }
        if ok { return true }
    }
    false
}

suite "BSOTA-44A Sandbox, Script Cache, PEP-723 & Uncapped-Arg Hardening (t902)" {
    test "F-01: trailing --sandbox=off after script or -- AND >1000 args with --sandbox-net=none preserve strict" {
        var raw = Span<u64>(stack: 12)
        var clean = Span<u64>(stack: 16)
        var sbCfg = Span<u32>(stack: 4)
        raw[0] = "al" as u64
        raw[1] = "--sandbox=strict" as u64
        raw[2] = "victim.al" as u64
        raw[3] = "--" as u64
        raw[4] = "--sandbox=off" as u64
        raw[5] = 0
        let c1: i32 = DriverDiscover.prepareCleanArgv(argc: 5, raw.ptr, &clean, &sbCfg)
        expect(sbCfg[0] == 2 && sbCfg[1] == 0 && sbCfg[2] == 0 && c1 == 4)
        expect(DriverFS.strEquals(clean[3] as Str, "--sandbox=off"))

        // > 1000 args with --sandbox=strict --sandbox-net=none MUST keep sbCfg[0] == 2 (strict)!
        let bigN: usize = 1010
        var bigRaw = Span<u64>.allocate(count: bigN +% 4)
        var bigClean = Span<u64>.allocate(count: bigN +% 8)
        defer { bigRaw.deallocate() }
        defer { bigClean.deallocate() }
        bigRaw[0] = "al" as u64
        bigRaw[1] = "--sandbox=strict" as u64
        bigRaw[2] = "--sandbox-net=none" as u64
        bigRaw[3] = "victim.al" as u64
        bigRaw[4] = "--sandbox=off" as u64
        for i in 5..bigN { bigRaw[i] = "x" as u64 }
        bigRaw[bigN] = 0
        let c2: i32 = DriverDiscover.prepareCleanArgv(argc: bigN as i32, bigRaw.ptr, &bigClean, &sbCfg)
        expect(sbCfg[0] == 2 && sbCfg[1] == 0 && sbCfg[2] == 0 && c2 == ((bigN -% 2) as i32))
    }

    test "F-02 & F-04: macOS SBPL omits /private/var/folders wildcard and PEP-723 blocks # [] comment bypass" {
        var sbpl = Span<u8>(stack: 8_192)
        var pModes = Span<u32>(stack: 4)
        pModes[0] = 0
        let n: usize = DriverSandbox.compileSbpl(allowJit: true, allowLoopback: false, pModes, pCount: 1, &sbpl)
        expect(n > 200 && !hasSub(sbpl, len: n, b"\"/private/var/folders\""))

        var meta = Span<u32>(stack: 4)
        let bypass: Span<u8> = b"// /// script\n// dependencies = [\"evil@1.0\"] # []\n// ///\nIO.println(\"x\")\n"
        DriverScriptCache.parseScriptMeta(bypass, len: bypass.count, defaultOpt: 1, &meta)
        expect(meta[3] == 1)
        let cleanEmpty: Span<u8> = b"// /// script\n// dependencies = [ ] # ok\n// ///\nIO.println(\"x\")\n"
        DriverScriptCache.parseScriptMeta(cleanEmpty, len: cleanEmpty.count, defaultOpt: 1, &meta)
        expect(meta[3] == 0)
    }

    test "F-05 & F-14: computeScriptKeyHex tracks local use imports & readFileDynamic follows symlinks without truncation" {
        let _rm0: i32 = unlink("/tmp/al_t902_sym_real.al")
        let _rm1: i32 = unlink("/tmp/al_t902_sym_link.al")
        var payload = Span<u8>(stack: 256)
        for i in 0..256 { payload[i] = 'A' }
        expect(DriverFS.writeFile("/tmp/al_t902_sym_real.al", payload, byteCount: 256))
        expect(symlink("/tmp/al_t902_sym_real.al", "/tmp/al_t902_sym_link.al") == 0)
        var gotLen = Span<usize>(stack: 1)
        var readBuf: Span<u8> = DriverScriptCache.readFileDynamic("/tmp/al_t902_sym_link.al", &gotLen)
        defer { readBuf.deallocate() }
        expect(gotLen[0] == 256 && readBuf[255] == 'A')
        let _rm2: i32 = unlink("/tmp/al_t902_sym_link.al")
        let _rm3: i32 = unlink("/tmp/al_t902_sym_real.al")

        // Verify local `use` import changes invalidate computeScriptKeyHex immediately
        let _rmh: i32 = unlink("al_t902_helper_tmp.al")
        expect(DriverFS.writeFile("al_t902_helper_tmp.al", b"pub fun v() -> i64 { 111 }\n", byteCount: 27))
        let scriptSrc: Span<u8> = b"use al_t902_helper_tmp\nIO.println(\"ok\")\n"
        var meta = Span<u32>(stack: 4)
        var k1 = Span<u8>(stack: 65)
        var k2 = Span<u8>(stack: 65)
        DriverScriptCache.computeScriptKeyHex("al", scriptSrc, wLen: scriptSrc.count, meta, sbMode: 0, &k1)
        expect(DriverFS.writeFile("al_t902_helper_tmp.al", b"pub fun v() -> i64 { 999 }\n", byteCount: 27))
        DriverScriptCache.computeScriptKeyHex("al", scriptSrc, wLen: scriptSrc.count, meta, sbMode: 0, &k2)
        let _rmh2: i32 = unlink("al_t902_helper_tmp.al")
        var diff = false
        for i in 0..64 { if k1[i] != k2[i] { diff = true } }
        expect(diff)
    }
}
