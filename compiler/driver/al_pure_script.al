/// Instant ORC LLJIT Scripting DX (`al -e`, `al script.al`, `#!/usr/bin/env al`, `al repl` — Stage 8A).
///
/// Wraps top-level statements & expressions into a minimal `mod _script` module with implicit `al.std.io.stdio`
/// prelude when no explicit `mod ` / `fun main` is present, and executes directly via in-process LLVM 23 ORC LLJIT.
mod compiler.driver.al_pure_script

use compiler.driver.al_pure_fs
use compiler.driver.al_pure_llvm_link

native fun getpid() -> i32
native fun read(_ fd: i32, _ buf: Str, _ count: usize) -> i64
native fun unlink(_ path: Str) -> i32

pub struct PureScript {
    private static fun putStr(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let next: usize = PureFS.copyStr(s, &out, at: pos[0])
        if next > 0 {
            pos[0] = next -% 1
        }
    }

    private static fun putSlice(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lo
        for i < hi && i < src.count && pos[0] < out.count limit 65_536 {
            out[pos[0]] = src[i]
            pos[0] +%= 1
            i +%= 1
        }
    }

    private static fun putU32(_ val: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        var tmp = Span<u8>(stack: 12)
        var n: usize = 0
        var v: u32 = val
        if v == 0 {
            tmp[0] = '0'
            n = 1
        } else {
            for v > 0 && n < 12 limit 12 {
                tmp[n] = ('0' as u8) +% ((v % 10) as u8)
                v = v / 10
                n +%= 1
            }
        }
        var k: usize = n
        for k > 0 && pos[0] < out.count limit 12 {
            k -%= 1
            out[pos[0]] = tmp[k]
            pos[0] +%= 1
        }
    }

    /// Returns `true` when `arg` is a `.al` file path (enabling `al script.al` & `#!/usr/bin/env al`).
    pub static fun isAlFilePath(_ arg: Str) -> bool {
        let n: usize = PureFS.strLength(arg)
        if n < 4 {
            return false
        }
        unsafe {
            UnsafeRawBuffer.stringByte(arg, at: (n -% 3) as u64) == '.'
                && UnsafeRawBuffer.stringByte(arg, at: (n -% 2) as u64) == 'a'
                && UnsafeRawBuffer.stringByte(arg, at: (n -% 1) as u64) == 'l'
        }
    }

    private static fun hasSubstr(_ buf: Span<u8>, len: usize, _ pat: Str, plen: usize) -> bool {
        if plen == 0 || plen > len || len > buf.count {
            return false
        }
        let lim: usize = len -% plen +% 1
        for i in 0..lim {
            var ok = true
            for j in 0..plen {
                if buf[i +% j] != unsafe { UnsafeRawBuffer.stringByte(pat, at: j as u64) } {
                    ok = false
                    break
                }
            }
            if ok {
                return true
            }
        }
        false
    }

    /// Returns `true` when source already contains an explicit `fun main` declaration.
    pub static fun hasExplicitMain(_ src: Span<u8>, len: usize) -> bool {
        PureScript.hasSubstr(src, len: len, "fun main", plen: 8)
    }

    private static fun isUseLine(_ src: Span<u8>, lo: usize, hi: usize) -> bool {
        hi -% lo >= 4 && src[lo] == 'u' && src[lo +% 1] == 's' && src[lo +% 2] == 'e' && src[lo +% 3] == ' '
    }

    private static fun readReplLine(line: inout Span<u8>, eofOut: inout Span<u8>) -> usize {
        var n: usize = 0
        eofOut[0] = 0
        for n < 4095 limit 4096 {
            var ch = Span<u8>(stack: 1)
            if (read(0, ch.ptr, 1) as u64) != 1 {
                eofOut[0] = 1
                break
            }
            if ch[0] == '\n' {
                break
            }
            if ch[0] != '\r' {
                line[n] = ch[0]
                n +%= 1
            }
        }
        n
    }

    private static fun isQuitLine(_ line: Span<u8>, n: usize) -> bool {
        (n == 2 && line[0] == ':' && line[1] == 'q')
            || (n == 4 && line[0] == 'e' && line[1] == 'x' && line[2] == 'i' && line[3] == 't')
    }

    private static fun emitScriptLines(
        _ src: Span<u8>, start: usize, len: usize, wantUse: bool, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        var cur: usize = start
        for cur < len limit 2048 {
            var eol: usize = cur
            for eol < len && src[eol] != '\n' limit 4096 {
                eol = eol +% 1
            }
            let isUse: bool = PureScript.isUseLine(src, lo: cur, hi: eol)
            if isUse == wantUse {
                if !wantUse {
                    PureScript.putStr("    ", &out, &pos)
                }
                PureScript.putSlice(src, lo: cur, hi: eol, &out, &pos)
                PureScript.putStr("\n", &out, &pos)
            }
            cur = eol < len ? (eol +% 1) : len
        }
    }

    /// Wraps a script body (skipping optional `#!` shebang, hoisting `use ` lines) into a runnable `mod _script` file.
    pub static fun wrapScriptBody(_ src: Span<u8>, len: usize, out: inout Span<u8>) -> usize {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        var start: usize = 0
        if len >= 2 && src[0] == '#' && src[1] == '!' {
            start = 2
            for start < len && src[start] != '\n' limit 1024 {
                start = start +% 1
            }
            if start < len {
                start = start +% 1
            }
        }
        PureScript.putStr("mod _al_script\nuse al.std.io.stdio\n", &out, &pos)
        PureScript.emitScriptLines(src, start: start, len: len, wantUse: true, &out, &pos)
        PureScript.putStr("pub fun main() -> i32 {\n", &out, &pos)
        PureScript.emitScriptLines(src, start: start, len: len, wantUse: false, &out, &pos)
        PureScript.putStr("    0\n}\n", &out, &pos)
        pos[0]
    }

    private static fun makeTempScriptPath(seq: u32, pathOut: inout Span<u8>) {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        PureScript.putStr("/tmp/al_script_", &pathOut, &pos)
        PureScript.putU32(getpid() as u32, &pathOut, &pos)
        PureScript.putStr("_", &pathOut, &pos)
        PureScript.putU32(seq, &pathOut, &pos)
        PureScript.putStr(".al", &pathOut, &pos)
        if pos[0] < pathOut.count {
            pathOut[pos[0]] = 0
        }
    }

    private static fun execViaSelfRun(_ selfBin: Str, _ path: Str) -> i32 {
        var args = Span<u64>(stack: 6)
        args[0] = unsafe { UnsafeRawBuffer.pointerToU64(selfBin) }
        args[1] = unsafe { UnsafeRawBuffer.pointerToU64("run") }
        args[2] = unsafe { UnsafeRawBuffer.pointerToU64("--auto") }
        args[3] = unsafe { UnsafeRawBuffer.pointerToU64(path) }
        args[4] = 0
        PureLlvmLink.spawnAndWait(selfBin, args)
    }

    /// Runs `al -e "<code/expr>"` via instant ORC LLJIT.
    pub static fun runEval(_ selfBin: Str, _ code: Str) -> i32 {
        let n: usize = PureFS.strLength(code)
        var raw = Span<u8>(stack: 8192)
        let lim: usize = n <= raw.count ? n : raw.count
        for i in 0..lim {
            raw[i] = unsafe { UnsafeRawBuffer.stringByte(code, at: i as u64) }
        }
        var wrapped = Span<u8>(stack: 16_384)
        let wLen: usize = PureScript.wrapScriptBody(raw, len: lim, &wrapped)
        var tmpPath = Span<u8>(stack: 64)
        PureScript.makeTempScriptPath(seq: 0, &tmpPath)
        if !PureFS.writeFile(tmpPath.ptr, wrapped, byteCount: wLen) {
            return 1
        }
        let rc: i32 = PureScript.execViaSelfRun(selfBin, tmpPath.ptr)
        let _u: i32 = unlink(tmpPath.ptr)
        rc < 0 ? 1 : rc
    }

    /// Runs `al script.al` (or `#!/usr/bin/env al` shebang script), auto-wrapping script mode if no `fun main`.
    pub static fun runDirectScript(_ selfBin: Str, _ scriptPath: Str) -> i32 {
        var raw = Span<u8>(heap: 131_072)
        let rLen: usize = PureFS.readFileInto(scriptPath, &raw, at: 0)
        if rLen == 0xFFFF_FFFF {
            PureFS.printStr("al: cannot read script\n")
            return 1
        }
        if PureScript.hasExplicitMain(raw, len: rLen) {
            let rc0: i32 = PureScript.execViaSelfRun(selfBin, scriptPath)
            return rc0 < 0 ? 1 : rc0
        }
        var wrapped = Span<u8>(heap: 163_840)
        let wLen: usize = PureScript.wrapScriptBody(raw, len: rLen, &wrapped)
        var tmpPath = Span<u8>(stack: 64)
        PureScript.makeTempScriptPath(seq: 1, &tmpPath)
        if !PureFS.writeFile(tmpPath.ptr, wrapped, byteCount: wLen) {
            return 1
        }
        let rc: i32 = PureScript.execViaSelfRun(selfBin, tmpPath.ptr)
        let _u: i32 = unlink(tmpPath.ptr)
        rc < 0 ? 1 : rc
    }

    /// Interactive `al repl` reading lines from stdin and evaluating each via ORC LLJIT (`:q` / `exit` / EOF quits).
    pub static fun runRepl(_ selfBin: Str) -> i32 {
        PureFS.printStr("al repl (ORC LLJIT — type :q or Ctrl-D to exit)\n")
        var line = Span<u8>(stack: 4096)
        var wrapped = Span<u8>(stack: 8192)
        var tmpPath = Span<u8>(stack: 64)
        var eofBuf = Span<u8>(stack: 1)
        for seq in 0..10_000 {
            PureFS.printStr("al> ")
            let n: usize = PureScript.readReplLine(&line, &eofBuf)
            if eofBuf[0] != 0 && n == 0 {
                return 0
            }
            if n == 0 {
                continue
            }
            if PureScript.isQuitLine(line, n: n) {
                return 0
            }
            let wLen: usize = PureScript.wrapScriptBody(line, len: n, &wrapped)
            PureScript.makeTempScriptPath(seq: (seq +% 10) as u32, &tmpPath)
            if PureFS.writeFile(tmpPath.ptr, wrapped, byteCount: wLen) {
                let _rc: i32 = PureScript.execViaSelfRun(selfBin, tmpPath.ptr)
                let _u: i32 = unlink(tmpPath.ptr)
            }
        }
        0
    }
}

test "PureScript detects .al paths and wraps shebang + use + body into runnable script module" {
    expect(PureScript.isAlFilePath("hello.al") && !PureScript.isAlFilePath("build"))
    let src: Span<u8> = b"#!/usr/bin/env al\nuse al.std.io.path\nConsole.println(\"hi\")\n"
    expect(!PureScript.hasExplicitMain(src, len: src.count))
    var out = Span<u8>(stack: 512)
    let n: usize = PureScript.wrapScriptBody(src, len: src.count, &out)
    expect(n > 60 && PureScript.hasExplicitMain(out, len: n))
}
