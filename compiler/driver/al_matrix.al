/// Canonical Multi-Target Matrix Catalog, Cross-Runner Probe & GitHub Actions JSON Emitter (`BSOTA-16` Phase 3, `t755`).
///
/// Single source of truth for `al`'s 9 execution targets (`arm64-macos`, `x86_64-linux`, `arm64-linux`,
/// `x86-linux`, `riscv64-linux`, `riscv64-rvv-linux`, `wasm32-node`, `wasm32-deno`, `wasm32-bun`):
/// - CSV and group expansion (`native`, `cross`, `wasm`, `all`, or `a,b,c`)
/// - Host cross-linker / emulator availability probing via POSIX `access(..., X_OK)`
/// - Deterministic GitHub Actions `fromJSON(...)` matrix JSON (`{"include":[...]}`)
/// - Multi-target fan-out with graceful local `[SKIP]` or fail-closed `--strict-targets`.
mod compiler.driver.al_matrix

use compiler.driver.al_fs
use compiler.driver.al_llvm_link

extern "C" {
    fun access(_ path: Str, _ mode: i32) -> i32
    fun getenv(_ name: Str) -> Str
}

/// Multi-target matrix expansion, cross-runner probe, and CI matrix JSON emitter.
pub struct DriverMatrix {
    /// Canonical matrix target identifier (`0..8`).
    pub static fun targetName(_ tid: u32) -> Str {
        switch tid {
            case 0 { "arm64-macos" }
            case 1 { "x86_64-linux" }
            case 2 { "arm64-linux" }
            case 3 { "x86-linux" }
            case 4 { "riscv64-linux" }
            case 5 { "riscv64-rvv-linux" }
            case 6 { "wasm32-node" }
            case 7 { "wasm32-deno" }
            default { "wasm32-bun" }
        }
    }

    /// Total number of canonical execution targets in the matrix catalog (`9`).
    pub static var targetCount: usize { 9 }

    /// GitHub Actions runner OS label for target `tid`.
    pub static fun targetOs(_ tid: u32) -> Str {
        switch tid {
            case 0 { "macos-15" }
            case 2 { "ubuntu-24.04-arm" }
            default { "ubuntu-24.04" }
        }
    }

    /// Execution runner tool label for target `tid`.
    pub static fun targetRunner(_ tid: u32) -> Str {
        switch tid {
            case 0, 1, 2 { "native" }
            case 3 { "qemu-i386" }
            case 4 { "qemu-riscv64" }
            case 5 { "qemu-riscv64-rvv" }
            case 6 { "node" }
            case 7 { "deno" }
            default { "bun" }
        }
    }

    /// Execution mode category (`"native"`, `"cross"`, or `"wasm"`) for target `tid`.
    pub static fun targetMode(_ tid: u32) -> Str {
        if tid <= 2 { return "native" }
        tid <= 5 ? "cross" : "wasm"
    }

    /// Compiler `--target <cliName>` flag value for target `tid`.
    pub static fun cliTargetName(_ tid: u32) -> Str {
        switch tid {
            case 0, 2 { "arm64" }
            case 1 { "x86_64" }
            case 3 { "x86" }
            case 4 { "riscv64" }
            case 5 { "riscv64-rvv" }
            default { "wasm32" }
        }
    }

    private static fun pushUniqueId(tid: u32, outIds: inout Span<u32>, cnt: inout usize) {
        for i in 0..cnt { if outIds[i] == tid { return } }
        if cnt < outIds.count {
            outIds[cnt] = tid
            cnt +%= 1
        }
    }

    private static fun pushGroupRange(lo: u32, hi: u32, outIds: inout Span<u32>, cnt: inout usize) {
        var t: u32 = lo
        while t < hi limit 16 {
            DriverMatrix.pushUniqueId(t, &outIds, &cnt)
            t +%= 1
        }
    }

    private static fun parseNativeOrX86Id(_ tok: Str) -> u32 {
        if DriverFS.strEquals(tok, "arm64-macos") { return 0 }
        if DriverFS.strEquals(tok, "arm64-linux") { return 2 }
        if DriverFS.strEquals(tok, "arm64") { return Target.os == .linux ? 2 : 0 }
        if DriverFS.strEquals(tok, "x86_64-linux") || DriverFS.strEquals(tok, "x86_64") || DriverFS.strEquals(tok, "x64") { return 1 }
        (DriverFS.strEquals(tok, "x86-linux") || DriverFS.strEquals(tok, "x86") || DriverFS.strEquals(tok, "i686")) ? 3 : 0xFFFF_FFFF
    }

    private static fun parseSingleTargetId(_ tok: Str) -> u32 {
        let lo: u32 = DriverMatrix.parseNativeOrX86Id(tok)
        if lo != 0xFFFF_FFFF { return lo }
        if DriverFS.strEquals(tok, "riscv64-linux") || DriverFS.strEquals(tok, "riscv64") { return 4 }
        if DriverFS.strEquals(tok, "riscv64-rvv-linux") || DriverFS.strEquals(tok, "riscv64-rvv") { return 5 }
        if DriverFS.strEquals(tok, "wasm32-node") || DriverFS.strEquals(tok, "wasm32") { return 6 }
        if DriverFS.strEquals(tok, "wasm32-deno") { return 7 }
        DriverFS.strEquals(tok, "wasm32-bun") ? 8 : 0xFFFF_FFFF
    }

    private static fun addTokenOrGroup(_ tok: Str, outIds: inout Span<u32>, cnt: inout usize) -> bool {
        if DriverFS.strEquals(tok, "all") { DriverMatrix.pushGroupRange(lo: 0, hi: 9, &outIds, &cnt)
            return true }
        if DriverFS.strEquals(tok, "native") { DriverMatrix.pushGroupRange(lo: 0, hi: 3, &outIds, &cnt)
            return true }
        if DriverFS.strEquals(tok, "cross") { DriverMatrix.pushGroupRange(lo: 3, hi: 6, &outIds, &cnt)
            return true }
        if DriverFS.strEquals(tok, "wasm") { DriverMatrix.pushGroupRange(lo: 6, hi: 9, &outIds, &cnt)
            return true }
        let tid: u32 = DriverMatrix.parseSingleTargetId(tok)
        if tid == 0xFFFF_FFFF { return false }
        DriverMatrix.pushUniqueId(tid, &outIds, &cnt)
        true
    }

    private static fun extractTrimmedToken(_ p: *u8, lo0: usize, hi0: usize, tokBuf: inout Span<u8>) -> bool {
        var lo: usize = lo0
        var hi: usize = hi0
        while lo < hi && p[lo] == ' ' limit 32 { lo +%= 1 }
        while hi > lo && p[hi -% 1] == ' ' limit 32 { hi -%= 1 }
        if lo == hi || hi -% lo >= tokBuf.count { return false }
        for k in 0..(hi -% lo) { tokBuf[k] = p[lo +% k] }
        tokBuf[hi -% lo] = 0
        true
    }

    /// Expands a CSV or group target specification (`"all"`, `"native"`, `"cross"`, `"wasm"`, `"arm64,x86_64"`, etc.)
    /// into deduplicated canonical target IDs in `outIds`, returning count (`0` on invalid token).
    pub static fun expandTargetList(_ spec: Str, outIds: inout Span<u32>) -> usize {
        let len: usize = DriverFS.strLength(spec)
        if len == 0 { return 0 }
        let p = spec as *u8
        var tokBuf = Span<u8>(stack: 64)
        var cnt: usize = 0
        var pos: usize = 0
        while pos <= len limit 64 {
            var end: usize = pos
            while end < len && p[end] != ',' limit 64 { end +%= 1 }
            if !DriverMatrix.extractTrimmedToken(p, lo0: pos, hi0: end, &tokBuf) { return 0 }
            if !DriverMatrix.addTokenOrGroup(tokBuf.ptr, &outIds, &cnt) { return 0 }
            if end >= len { break }
            pos = end +% 1
        }
        cnt
    }

    /// Returns `true` iff `spec` is a multi-target CSV (contains `,`) or target group (`all`, `native`, `cross`, `wasm`).
    pub static fun isMatrixTargetSpec(_ spec: Str) -> bool {
        if DriverFS.strEquals(spec, "all") || DriverFS.strEquals(spec, "native")
            || DriverFS.strEquals(spec, "cross") || DriverFS.strEquals(spec, "wasm") { return true }
        let len: usize = DriverFS.strLength(spec)
        let p = spec as *u8
        for i in 0..len { if p[i] == ',' { return true } }
        false
    }

    private static fun checkToolInDir(_ dir: Span<u8>, _ tool: Str) -> bool {
        if dir.count == 0 { return false }
        var buf = Span<u8>(stack: 512)
        let tLen: usize = DriverFS.strLength(tool)
        if dir.count +% tLen +% 2 >= buf.count { return false }
        for i in 0..dir.count { buf[i] = dir[i] }
        var p: usize = dir.count
        if buf[p -% 1] != '/' { buf[p] = '/'
            p +%= 1 }
        let _e: usize = DriverFS.copyStr(tool, &buf, at: p)
        access(buf.ptr, 1) == 0
    }

    private static fun checkToolInStdDirs(_ tool: Str) -> bool {
        if DriverMatrix.checkToolInDir(b"/opt/homebrew/bin", tool) { return true }
        if DriverMatrix.checkToolInDir(b"/opt/homebrew/opt/llvm/bin", tool) { return true }
        if DriverMatrix.checkToolInDir(b"/usr/local/bin", tool) { return true }
        DriverMatrix.checkToolInDir(b"/usr/bin", tool) || DriverMatrix.checkToolInDir(b"/bin", tool)
    }

    /// Returns `true` iff executable `tool` is found with `X_OK` in `$PATH` or standard system directories.
    pub static fun hasExecTool(_ tool: Str) -> bool {
        let len: usize = DriverFS.strLength(tool)
        if len == 0 { return false }
        if (tool as *u8)[0] == '/' { return access(tool, 1) == 0 }
        let pathEnv: Str = getenv("PATH")
        if (pathEnv as u64) != 0 {
            let pLen: usize = DriverFS.strLength(pathEnv)
            let pSpan: Span<u8> = unsafe { Span(pathEnv as *u8, count: pLen) }
            var lo: usize = 0
            while lo < pLen limit 64 {
                var hi: usize = lo
                while hi < pLen && pSpan[hi] != ':' limit 512 { hi +%= 1 }
                if hi > lo && DriverMatrix.checkToolInDir(pSpan[lo..hi], tool) { return true }
                lo = hi +% 1
            }
        }
        DriverMatrix.checkToolInStdDirs(tool)
    }

    private static fun probeNativeRunner(_ tid: u32) -> bool {
        if tid == 0 { return Target.os == .macOS && Target.arch == .arm64 }
        if tid == 1 { return Target.os == .linux && Target.arch == .x86_64 }
        Target.os == .linux && Target.arch == .arm64
    }

    private static fun probeWasmRunner(_ tid: u32) -> bool {
        if !DriverMatrix.hasExecTool("wasm-ld") { return false }
        if tid == 6 { return DriverMatrix.hasExecTool("node") || DriverMatrix.hasExecTool("wasmtime") }
        tid == 7 ? DriverMatrix.hasExecTool("deno") : (tid == 8 && DriverMatrix.hasExecTool("bun"))
    }

    /// Probes whether the current host can natively execute or cross-link+run target `tid`.
    pub static fun probeRunnerForTarget(_ tid: u32) -> bool {
        if tid <= 2 { return DriverMatrix.probeNativeRunner(tid) }
        if tid == 3 { return DriverMatrix.hasExecTool("i686-linux-gnu-gcc") && DriverMatrix.hasExecTool("qemu-i386") }
        if tid == 4 || tid == 5 { return DriverMatrix.hasExecTool("riscv64-linux-gnu-gcc") && DriverMatrix.hasExecTool("qemu-riscv64") }
        tid >= 6 && tid <= 8 && DriverMatrix.probeWasmRunner(tid)
    }

    private static fun putStr(_ s: Str, out: inout Span<u8>, pos: inout usize) {
        let n: usize = DriverFS.strLength(s)
        for i in 0..n {
            if pos +% 1 < out.count {
                out[pos] = (s as *u8)[i]
                pos +%= 1
            }
        }
        if pos < out.count { out[pos] = 0 }
    }

    /// Formats deterministic GitHub Actions `fromJSON(...)`-compatible matrix JSON into `out`, returning byte length (`0` on invalid spec).
    pub static fun emitCiMatrixJson(_ spec: Str, out: inout Span<u8>) -> usize {
        var ids = Span<u32>(stack: 16)
        let effSpec: Str = DriverFS.strLength(spec) > 0 ? spec : "all"
        let cnt: usize = DriverMatrix.expandTargetList(effSpec, &ids)
        if cnt == 0 { return 0 }
        var pos: usize = 0
        DriverMatrix.putStr("{\"include\":[", &out, &pos)
        for i in 0..cnt {
            let tid: u32 = ids[i]
            if i > 0 { DriverMatrix.putStr(",", &out, &pos) }
            DriverMatrix.putStr("{\"target\":\"", &out, &pos)
            DriverMatrix.putStr(DriverMatrix.targetName(tid), &out, &pos)
            DriverMatrix.putStr("\",\"os\":\"", &out, &pos)
            DriverMatrix.putStr(DriverMatrix.targetOs(tid), &out, &pos)
            DriverMatrix.putStr("\",\"runner\":\"", &out, &pos)
            DriverMatrix.putStr(DriverMatrix.targetRunner(tid), &out, &pos)
            DriverMatrix.putStr("\",\"mode\":\"", &out, &pos)
            DriverMatrix.putStr(DriverMatrix.targetMode(tid), &out, &pos)
            DriverMatrix.putStr("\"}", &out, &pos)
        }
        DriverMatrix.putStr("]}", &out, &pos)
        pos
    }

    /// Prints deterministic GitHub Actions `fromJSON(...)` JSON matrix to stdout (`0` = ok, `2` = invalid target spec).
    pub static fun printCiMatrixJson(_ spec: Str) -> i32 {
        var buf = Span<u8>(stack: 4096)
        let n: usize = DriverMatrix.emitCiMatrixJson(spec, &buf)
        if n == 0 {
            DriverFS.printStr("al ci --emit-matrix: invalid --target specification\n")
            return 2
        }
        DriverFS.printStr(buf.ptr)
        DriverFS.printStr("\n")
        0
    }

    private static fun parseMatrixCliFlags(argc: i32, _ argv: Str, meta: inout Span<u64>) {
        let argvPtr = argv as *u64
        meta[0] = 0
        meta[1] = 0
        meta[2] = 0
        var i: usize = 2
        let nArgs = argc as usize
        while i < nArgs limit 1024 {
            let arg = argvPtr[i] as Str
            if DriverFS.strEquals(arg, "--emit-matrix") { meta[0] = 1
                i +%= 1 }
            else if DriverFS.strEquals(arg, "--strict-targets") { meta[2] = 1
                i +%= 1 }
            else if DriverFS.strEquals(arg, "--target") && i +% 1 < nArgs { meta[1] = argvPtr[i +% 1]
                i +%= 2 }
            else { i +%= 1 }
        }
    }

    /// Handles `--emit-matrix [--target <group|csv>]`, returning `-1` when `--emit-matrix` is absent.
    pub static fun tryRunEmitMatrix(argc: i32, _ argv: Str) -> i32 {
        var meta = Span<u64>(stack: 4)
        DriverMatrix.parseMatrixCliFlags(argc: argc, argv, &meta)
        if meta[0] == 0 { return -1 }
        let spec: Str = meta[1] != 0 ? (meta[1] as Str) : "all"
        DriverMatrix.printCiMatrixJson(spec)
    }

    private static fun spawnOneMatrixTarget(_ selfBin: Str, argc: i32, _ argv: Str, _ cliTarget: Str) -> i32 {
        let argvPtr = argv as *u64
        var cArgv = Span<u64>(stack: 64)
        cArgv[0] = selfBin as u64
        cArgv[1] = "test" as u64
        cArgv[2] = "--auto" as u64
        var o: usize = 3
        var i: usize = 2
        let nArgs = argc as usize
        while i < nArgs limit 1024 {
            let arg = argvPtr[i] as Str
            if DriverFS.strEquals(arg, "--auto") { i +%= 1 }
            else if DriverFS.strEquals(arg, "--target") && i +% 1 < nArgs {
                if o +% 2 < cArgv.count {
                    cArgv[o] = "--target" as u64
                    cArgv[o +% 1] = cliTarget as u64
                    o +%= 2
                }
                i +%= 2
            } else {
                if o +% 1 < cArgv.count {
                    cArgv[o] = argvPtr[i]
                    o +%= 1
                }
                i +%= 1
            }
        }
        cArgv[o] = 0
        DriverLlvmLink.spawnAndWait(selfBin, cArgv)
    }

    private static fun printTargetStatus(_ prefix: Str, _ tName: Str, _ suffix: Str) {
        DriverFS.printStr(prefix)
        DriverFS.printStr(tName)
        DriverFS.printStr(suffix)
    }

    /// Fans out `al test --target <csv|group>` across expanded targets, skipping unavailable runners unless `--strict-targets`.
    pub static fun tryRunMultiTargetFanOut(_ selfBin: Str, argc: i32, _ argv: Str) -> i32 {
        var meta = Span<u64>(stack: 4)
        DriverMatrix.parseMatrixCliFlags(argc: argc, argv, &meta)
        if meta[1] == 0 { return -1 }
        let spec = meta[1] as Str
        if !DriverMatrix.isMatrixTargetSpec(spec) { return -1 }
        var ids = Span<u32>(stack: 16)
        let cnt: usize = DriverMatrix.expandTargetList(spec, &ids)
        if cnt == 0 {
            DriverFS.printStr("al test: invalid --target matrix specification\n")
            return 2
        }
        let strict: bool = meta[2] != 0
        var failed: u32 = 0
        for i in 0..cnt {
            let tid: u32 = ids[i]
            let tName: Str = DriverMatrix.targetName(tid)
            if !DriverMatrix.probeRunnerForTarget(tid) {
                if strict {
                    DriverMatrix.printTargetStatus("[FAIL] ", tName, ": cross-runner unavailable (--strict-targets)\n")
                    return 2
                }
                DriverMatrix.printTargetStatus("[SKIP] ", tName, ": cross-runner not installed on host\n")
                continue
            }
            if DriverMatrix.spawnOneMatrixTarget(selfBin, argc: argc, argv, DriverMatrix.cliTargetName(tid)) != 0 {
                failed +%= 1
            }
        }
        failed == 0 ? 0 : 4
    }
}

test "DriverMatrix expands groups & CSV, probes host runner, and emits valid CI JSON" {
    var ids = Span<u32>(stack: 16)
    expect(DriverMatrix.expandTargetList("all", &ids) == 9)
    expect(DriverMatrix.expandTargetList("wasm", &ids) == 3 && ids[0] == 6 && ids[1] == 7 && ids[2] == 8)
    expect(DriverMatrix.expandTargetList("arm64,x86_64", &ids) == 2 && ids[1] == 1)
    expect(DriverMatrix.expandTargetList("invalid_tgt", &ids) == 0)
    expect(DriverMatrix.hasExecTool("sh") && !DriverMatrix.hasExecTool("__al_no_such_tool_9999__"))
    var json = Span<u8>(stack: 2048)
    let jn: usize = DriverMatrix.emitCiMatrixJson("native", &json)
    expect(jn > 60 && json[0] == '{' && json[jn -% 1] == '}')
}
