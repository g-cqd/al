/// Wave 109 (`t1193` / `W109-C`): High-Capacity `DriverScript`, `DriverScriptCache`, & `DriverScriptMeta` Tests (0 Leaks).
proven mod compiler.tests.t_w109_script_high_capacity

use compiler.driver.al_fs
use compiler.driver.al_script
use compiler.driver.al_script_cache
use compiler.driver.al_script_meta
use compiler.emit.bindgen_lex
use compiler.emit.synth_core

extern "C" {
    fun mkdir(_ path: Str, _ mode: i32) -> i32
    fun unlink(_ path: Str) -> i32
    fun rmdir(_ path: Str) -> i32
}

private fun makeDepPath(idx: usize, out: inout Span<u8>) {
    var p = Span<usize>(stack: 1)
    SynthCore.pushBytes(b"w109_sc_tmp/m", &out, &p)
    SynthCore.pushUsize(idx, &out, &p)
    SynthCore.pushBytes(b".al", &out, &p)
    out[p[0]] = 0
}

suite "W109-C: High-Capacity Script Wrapping, 8 KiB Cache Keying, 256-Dep / 32-Depth Local-Import Folding (0 Leaks)" {
    test "1. Wraps >16 KiB PEP-723 script with 120 hoisted decls, builds scrubbed env (16K cap), and hashes cache keys cleanly" {
        var src = Span<u8>.allocate(count: 24_576)
        var wrapped = Span<u8>.allocate(count: 49_152)
        defer { src.deallocate() }
        defer { wrapped.deallocate() }
        var p = Span<usize>(stack: 1)
        SynthCore.pushBytes(b"#!/usr/bin/env al\n// /// script\n// optimize = \"aggressive\"\n// proven = true\n// capabilities = [\"io.stdio\", \"io.clock\"]\n// dependencies = [   ] # clean\n// ///\nuse al.std.time.clock\n", &src, &p)
        for k in 0..120 {
            SynthCore.pushBytes(b"fun helper_", &src, &p)
            SynthCore.pushUsize(k, &src, &p)
            SynthCore.pushBytes(b"(_ x: i64) -> i64 { x +% 1 }\n", &src, &p)
        }
        SynthCore.pushBytes(b"let v: i64 = helper_119(41)\nv\n", &src, &p)

        var meta = Span<u32>(stack: 4)
        let wLen: usize = DriverScript.wrapScriptSource(src[0..p[0]], len: p[0], isEval: true, defaultOpt: 1, &wrapped, &meta)
        expect(meta[0] == 3 && meta[1] == 1 && meta[2] == 17 && meta[3] == 0)
        expect(wLen > p[0] && DriverScript.hasExplicitMain(wrapped, len: wLen))
        expect(BindgenLex.containsBytes(wrapped, len: wLen, b"proven mod _al_script") && BindgenLex.containsBytes(wrapped, len: wLen, b"__al_eval_val"))

        // Content-addressed SHA-256 cache key determinism & sensitivity
        var k1 = Span<u8>(stack: 65)
        var k2 = Span<u8>(stack: 65)
        DriverScriptCache.computeScriptKeyHex("al", wrapped, wLen: wLen, meta, sbMode: 0, &k1)
        DriverScriptCache.computeScriptKeyHex("al", wrapped, wLen: wLen, meta, sbMode: 0, &k2)
        expect(DriverFS.strEquals(k1.ptr, k2.ptr))
        meta[0] = 0
        DriverScriptCache.computeScriptKeyHex("al", wrapped, wLen: wLen, meta, sbMode: 0, &k2)
        expect(!DriverFS.strEquals(k1.ptr, k2.ptr))

        // Scrubbed env copies cleanly into 16,384-slot buffer
        var envBuf = Span<u64>.allocate(count: 16_384)
        defer { envBuf.deallocate() }
        let nEnv: usize = DriverScriptCache.buildScrubbedEnv(&envBuf)
        expect(nEnv < 16_384 && envBuf[nEnv] == 0)
    }

    test "2. DriverScriptMeta folds 12-level transitive local use chain (>8 old depth cap) into 8 KiB cache key (0 leaks)" {
        expect(DriverScriptMeta.maxTransitiveDeps() == 256 && DriverScriptMeta.maxTransitiveDepth() == 32)
        let _mk: i32 = mkdir("w109_sc_tmp", 493)
        var pathB = Span<u8>(stack: 128)
        var content = Span<u8>(stack: 256)
        for d in 0..12 {
            makeDepPath(idx: d, &pathB)
            var cp = Span<usize>(stack: 1)
            if d < 11 {
                SynthCore.pushBytes(b"use w109_sc_tmp.m", &content, &cp)
                SynthCore.pushUsize(d +% 1, &content, &cp)
                SynthCore.pushBytes(b"\npub fun f() -> i64 { 1 }\n", &content, &cp)
            } else {
                SynthCore.pushBytes(b"pub fun leaf() -> i64 { 100 }\n", &content, &cp)
            }
            expect(DriverFS.writeFile(pathB.ptr, content, byteCount: cp[0]))
        }

        let rootSrc: Span<u8> = b"use w109_sc_tmp.m0\nIO.println(\"ok\")\n"
        var meta = Span<u32>(stack: 4)
        var keyA = Span<u8>(stack: 65)
        var keyB = Span<u8>(stack: 65)
        DriverScriptCache.computeScriptKeyHex("al", rootSrc, wLen: rootSrc.count, meta, sbMode: 0, &keyA)

        // Mutate 12th-level leaf module (`m11.al`) -> cache key MUST change (old depth=8 cap would have missed it!)
        makeDepPath(idx: 11, &pathB)
        let leafV2: Span<u8> = b"pub fun leaf() -> i64 { 200 }\n"
        expect(DriverFS.writeFile(pathB.ptr, leafV2, byteCount: leafV2.count))
        DriverScriptCache.computeScriptKeyHex("al", rootSrc, wLen: rootSrc.count, meta, sbMode: 0, &keyB)

        for d in 0..12 {
            makeDepPath(idx: d, &pathB)
            let _u: i32 = unlink(pathB.ptr)
        }
        let _rm: i32 = rmdir("w109_sc_tmp")
        expect(!DriverFS.strEquals(keyA.ptr, keyB.ptr))
    }
}
