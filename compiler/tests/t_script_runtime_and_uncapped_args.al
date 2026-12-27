/// Regression tests for Wave 57 (`BSOTA-39`, `t874` uncapped CLI arg acceptance & `t879` compiled script runtime + PEP-723 + sandbox + cache).
mod compiler.tests.t_script_runtime_and_uncapped_args

use compiler.driver.al_cli_aux
use compiler.driver.al_discover
use compiler.driver.al_fs
use compiler.driver.al_script
use compiler.driver.al_script_cache

private fun containsBytes(_ hay: Span<u8>, len: usize, _ needle: Str, nlen: usize) -> bool {
    if nlen == 0 || nlen > len || len > hay.count { return false }
    for i in 0..(len -% nlen +% 1) {
        var ok = true
        for j in 0..nlen {
            if hay[i +% j] != (needle as *u8)[j] { ok = false
                break }
        }
        if ok { return true }
    }
    false
}

test "t874: prepareCleanArgv, parseCliArgs & buildRunArgv accept 5000+ positional arguments without cap" {
    let total: usize = 5120
    var rawArgv = Span<u64>.allocate(count: total +% 4)
    var cleanArgv = Span<u64>.allocate(count: total +% 8)
    var sbCfg = Span<u32>(stack: 4)
    defer { rawArgv.deallocate() }
    defer { cleanArgv.deallocate() }
    rawArgv[0] = "al" as u64
    rawArgv[1] = "run" as u64
    rawArgv[2] = "app.al" as u64
    rawArgv[3] = "--" as u64
    for i in 4..total { rawArgv[i] = "arg_val" as u64 }
    rawArgv[total] = 0
    let cArgc: i32 = DriverDiscover.prepareCleanArgv(argc: total as i32, rawArgv.ptr, &cleanArgv, &sbCfg)
    expect(sbCfg[2] == 0)
    expect(cArgc == (total as i32))
    var parsed = Span<u64>(stack: 8)
    DriverCliAux.parseCliArgs(argc: cArgc, cleanArgv.ptr, modeCode: 9, &parsed)
    expect(DriverFS.strEquals(parsed[4] as Str, "app.al"))
    var runArgv = Span<u64>.allocate(count: total +% 4)
    var runCount = Span<u32>(stack: 1)
    defer { runArgv.deallocate() }
    DriverCliAux.buildRunArgv(argc: cArgc, cleanArgv.ptr, "app.al", &runArgv, &runCount)
    expect(runCount[0] == ((total -% 3) as u32))
    expect(DriverFS.strEquals(runArgv[0] as Str, "app.al"))
    expect(DriverFS.strEquals(runArgv[5116] as Str, "arg_val"))
}

test "t874: strLength & strEquals handle > 16 KiB strings without 4 KiB truncation" {
    let bigLen: usize = 20_000
    var a = Span<u8>.allocate(count: bigLen +% 2)
    var b = Span<u8>.allocate(count: bigLen +% 2)
    defer { a.deallocate() }
    defer { b.deallocate() }
    for i in 0..bigLen {
        a[i] = 'a'
        b[i] = 'a'
    }
    a[bigLen] = 0
    b[bigLen] = 0
    expect(DriverFS.strLength(a.ptr) == bigLen)
    expect(DriverFS.strEquals(a.ptr, b.ptr))
    b[18_000] = 'z'
    expect(!DriverFS.strEquals(a.ptr, b.ptr))
}

test "t879: wrapScriptSource defaults to proven mod, hoists use/fun, guards try & auto-prints bare -e expr" {
    let src: Span<u8> = b"#!/usr/bin/env al\nuse al.std.io.path\nfun sq(_ x: i64) -> i64 { x *% x }\nlet r = sq(7)\nr +% 1\n"
    var out = Span<u8>.allocate(count: 4096)
    var meta = Span<u32>(stack: 4)
    defer { out.deallocate() }
    let wLen: usize = DriverScript.wrapScriptSource(src, len: src.count, isEval: true, defaultOpt: 1, &out, &meta)
    expect(meta[0] == 1 && meta[1] == 1 && meta[3] == 0)
    expect(containsBytes(out, len: wLen, "proven mod _al_script", nlen: 21))
    expect(containsBytes(out, len: wLen, "fun sq(_ x: i64)", nlen: 16))
    expect(containsBytes(out, len: wLen, "let __al_eval_val = (r +% 1)", nlen: 28))

    let trySrc: Span<u8> = b"let txt = try File.readText(\"x\")\nIO.println(txt)\n"
    let tLen: usize = DriverScript.wrapScriptSource(trySrc, len: trySrc.count, isEval: false, defaultOpt: 2, &out, &meta)
    expect(containsBytes(out, len: tLen, "private fun __al_script_body(_ argc: i32, _ argv: Str) throws", nlen: 61))
    expect(containsBytes(out, len: tLen, "catch _", nlen: 7))
}

test "t879: PEP-723 // /// script metadata parses opt, lax, caps & deny-by-default deps flag" {
    let hdr: Span<u8> = b"// /// script\n// opt = 3\n// mode = \"lax\"\n// caps = [\"io.stdio\", \"io.fs\"]\n// deps = [\"csv@1.0\"]\n// ///\nIO.println(\"ok\")\n"
    var meta = Span<u32>(stack: 4)
    DriverScriptCache.parseScriptMeta(hdr, len: hdr.count, defaultOpt: 2, &meta)
    expect(meta[0] == 3)
    expect(meta[1] == 0)
    expect((meta[2] & 3) == 3)
    expect(meta[3] == 1)
}

test "t879: content-addressed script cache key is deterministic, 64 hex chars & sensitive to source/sandbox" {
    let bodyA: Span<u8> = b"proven mod _al_script\npub fun main() -> i32 { 0 }\n"
    let bodyB: Span<u8> = b"proven mod _al_script\npub fun main() -> i32 { 1 }\n"
    var meta = Span<u32>(stack: 4)
    meta[0] = 2
    meta[1] = 1
    meta[2] = 31
    var keyA1 = Span<u8>(stack: 80)
    var keyA2 = Span<u8>(stack: 80)
    var keyB = Span<u8>(stack: 80)
    var keySb = Span<u8>(stack: 80)
    DriverScriptCache.computeScriptKeyHex("/bin/sh", bodyA, wLen: bodyA.count, meta, sbMode: 0, &keyA1)
    DriverScriptCache.computeScriptKeyHex("/bin/sh", bodyA, wLen: bodyA.count, meta, sbMode: 0, &keyA2)
    DriverScriptCache.computeScriptKeyHex("/bin/sh", bodyB, wLen: bodyB.count, meta, sbMode: 0, &keyB)
    DriverScriptCache.computeScriptKeyHex("/bin/sh", bodyA, wLen: bodyA.count, meta, sbMode: 2, &keySb)
    expect(DriverFS.strLength(keyA1.ptr) == 64)
    expect(DriverFS.strEquals(keyA1.ptr, keyA2.ptr))
    expect(!DriverFS.strEquals(keyA1.ptr, keyB.ptr))
    expect(!DriverFS.strEquals(keyA1.ptr, keySb.ptr))
}

pub fun main() -> i32 { 0 }
