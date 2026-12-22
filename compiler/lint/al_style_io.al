/// `al-style` — Unified Pure-`al` Formatter & Linter CLI (single binary replacing SwiftLint + swift-format).
///
/// Subcommands:
/// - `al-style check [--strict] [--config <path>] <file.al>...`   — lint + verify canonical formatting (CI gate)
/// - `al-style format [-i|--in-place] [--check] [--config <path>] <file.al>...` — format `.al` source(s)
/// - `al-style lint [--strict] [--config <path>] <file.al>...`    — run unified style & complexity lint rules
/// - `al-style fix [--config <path>] <file.al>...` — format in-place, then report remaining lint issues
///
/// 100% pure `al`: zero Swift, zero C glue, zero external dependencies — backed by the FormalSAT-proven
/// `AlFormatter`, `AlStyleLinter`, and `AlStyleConfig` engines in `bootstrap/lint/`.
mod al.compiler.lint.al_style_io

use compiler.lint.format_helpers
use compiler.lint.formatter
use compiler.lint.style_config
use compiler.lint.style_linter

native fun open(_ path: Str, _ oflag: i32, _ mode: i32) -> i32
native fun read(_ fd: i32, _ buf: Str, _ count: usize) -> i64
native fun write(_ fd: i32, _ buf: Str, _ count: usize) -> i64
native fun close(_ fd: i32) -> i32
native fun rename(_ from: Str, _ to: Str) -> i32
native fun unlink(_ path: Str) -> i32
native fun getpid() -> i32

/// Pure-`al` CLI runner for `al-style` (unified formatter + linter).
pub struct AlStyleIO {
    pub static fun strLen(_ s: Str) -> usize {
        var n: usize = 0
        for unsafe { UnsafeRawBuffer.stringByte(s, at: n as u64) } != 0 limit 4096 {
            n = n +% 1
        }
        n
    }

    pub static fun strEq(_ a: Str, _ b: Str) -> bool {
        var i: usize = 0
        for i < 4096 limit 4096 {
            let ba: u8 = unsafe { UnsafeRawBuffer.stringByte(a, at: i as u64) }
            let bb: u8 = unsafe { UnsafeRawBuffer.stringByte(b, at: i as u64) }
            if ba != bb {
                return false
            }
            if ba == 0 {
                return true
            }
            i = i +% 1
        }
        true
    }

    pub static fun print(_ s: Str) {
        let _w: i64 = write(1, s, AlStyleIO.strLen(s))
    }

    pub static fun printU32(_ v: u32) {
        var buf = Span<u8>(stack: 16)
        if v == 0 {
            buf[0] = 48
            let _w: i64 = write(1, buf.ptr, 1)
            return
        }
        var rev = Span<u8>(stack: 16)
        var x: u32 = v
        var n: usize = 0
        for x > 0 && n < 12 limit 12 {
            let q: u32 = x / 10
            rev[n] = (48 +% (x -% q *% 10)) as u8
            x = q
            n = n +% 1
        }
        for i in 0..n {
            if i < 16 && n -% 1 -% i < 16 {
                buf[i] = rev[n -% 1 -% i]
            }
        }
        let _w: i64 = write(1, buf.ptr, n)
    }

    /// Reads `path` without following symlinks (`O_RDONLY | O_NOFOLLOW = 0x100`).
    /// Returns `0xFFFF_FFFF` on open/read error OR if the file exceeds `buf.count` (prevents silent truncation!).
    pub static fun readFile(_ path: Str, buf: inout Span<u8>) -> usize {
        let fd: i32 = open(path, 256, 0)
        if (fd as u32) >= 0x8000_0000 {
            return 0xFFFF_FFFF
        }
        var total: usize = 0
        for total < buf.count limit 65536 {
            let rem: usize = buf.count -% total
            let want: usize = rem > 65536 ? 65536 : rem
            let dst: Span<u8> = buf[total..(total +% want)]
            let n: i64 = read(fd, dst.ptr, dst.count)
            let nu = n as u64
            if nu == 0 {
                break
            }
            if nu >= 0x8000_0000_0000_0000 {
                let _c0: i32 = close(fd)
                return 0xFFFF_FFFF
            }
            total = total +% (nu as usize)
        }
        // Probe 1 extra byte when buffer is full: if more data remains, refuse to truncate!
        if total == buf.count {
            var probe = Span<u8>(stack: 1)
            let extra: i64 = read(fd, probe.ptr, 1)
            if extra != 0 {
                let _c1: i32 = close(fd)
                return 0xFFFF_FFFF
            }
        }
        let _c: i32 = close(fd)
        total
    }

    pub static fun writeAll(fd: i32, _ buf: Span<u8>, len: usize) -> bool {
        var off: usize = 0
        for off < len limit len +% 1 {
            let chunk: Span<u8> = buf[off..len]
            let n: i64 = write(fd, chunk.ptr, chunk.count)
            let nu = n as u64
            if nu == 0 || nu >= 0x8000_0000_0000_0000 {
                return false
            }
            off = off +% (nu as usize)
        }
        true
    }

    pub static fun buildTempPath(_ path: Str, dst: inout Span<u8>) -> bool {
        let pLen: usize = AlStyleIO.strLen(path)
        let suffix: Span<u8> = ".al-style.tmp."
        if pLen +% suffix.count +% 16 >= dst.count {
            return false
        }
        var p: usize = 0
        for i in 0..pLen {
            dst[p] = unsafe { UnsafeRawBuffer.stringByte(path, at: i as u64) }
            p = p +% 1
        }
        for j in 0..suffix.count {
            dst[p] = suffix[j]
            p = p +% 1
        }
        var pid = getpid() as u32
        var rev = Span<u8>(stack: 12)
        var n: usize = 0
        if pid == 0 {
            rev[0] = 48
            n = 1
        }
        for pid > 0 && n < 10 limit 10 {
            let q: u32 = pid / 10
            rev[n] = (48 +% (pid -% q *% 10)) as u8
            pid = q
            n = n +% 1
        }
        for k in 0..n {
            dst[p] = rev[n -% 1 -% k]
            p = p +% 1
        }
        dst[p] = 0
        true
    }

    /// Atomically writes `buf[0..len)` to `path` via an exclusive `O_CREAT|O_EXCL|O_NOFOLLOW` temp file
    /// + `rename`, refusing to follow or overwrite symlinks (verified via `O_RDONLY|O_NOFOLLOW`).
    pub static fun writeFile(_ path: Str, _ buf: Span<u8>, len: usize) -> bool {
        let chkFd: i32 = open(path, 256, 0)
        if (chkFd as u32) >= 0x8000_0000 {
            return false
        }
        let _cc: i32 = close(chkFd)
        var tmpBuf = Span<u8>(stack: 4096)
        if !AlStyleIO.buildTempPath(path, &tmpBuf) {
            return false
        }
        let fd: i32 = open(tmpBuf.ptr, 2817, 420)
        if (fd as u32) >= 0x8000_0000 {
            return false
        }
        let ok: bool = AlStyleIO.writeAll(fd: fd, buf, len: len)
        let _c: i32 = close(fd)
        if !ok {
            let _u0: i32 = unlink(tmpBuf.ptr)
            return false
        }
        if rename(tmpBuf.ptr, path) != 0 {
            let _u1: i32 = unlink(tmpBuf.ptr)
            return false
        }
        true
    }

    pub static fun buffersEqual(_ a: Span<u8>, lenA: usize, _ b: Span<u8>, lenB: usize) -> bool {
        if lenA != lenB {
            return false
        }
        for i in 0..lenA {
            if i >= a.count || i >= b.count {
                return false
            }
            if a[i] != b[i] {
                return false
            }
        }
        true
    }

    pub static fun ruleNameLow(_ code: u32) -> Str {
        switch code {
            case 1 { "line_length" }
            case 2 { "file_length" }
            case 3 { "function_body_length" }
            case 4 { "type_body_length" }
            case 5 { "cyclomatic_complexity" }
            case 6 { "nesting" }
            default { "trailing_whitespace" }
        }
    }

    pub static fun ruleNameHigh(_ code: u32) -> Str {
        switch code {
            case 8 { "trailing_newline" }
            case 9 { "vertical_whitespace" }
            case 10 { "redundant_semicolon" }
            case 11 { "redundant_void_return" }
            case 12 { "unsorted_imports" }
            case 13 { "indentation" }
            case 14 { "trailing_comma" }
            case 15 { "todo_comment" }
            case 16 { "directive_missing_reason" }
            case 17 { "missing_doc_comment" }
            default { "style" }
        }
    }

    pub static fun ruleName(_ code: u32) -> Str {
        code >= 1 && code <= 7 ? AlStyleIO.ruleNameLow(code) : AlStyleIO.ruleNameHigh(code)
    }

    pub static fun printDiag(_ path: Str, line: u32, code: u32) {
        AlStyleIO.print(path)
        AlStyleIO.print(":")
        AlStyleIO.printU32(line)
        AlStyleIO.print(": [")
        AlStyleIO.print(AlStyleIO.ruleName(code))
        AlStyleIO.print("]\n")
    }
}

test "AlStyleIO string utilities and atomic temp-path builder behave accurately" {
    expect(AlStyleIO.strLen("hello") == 5 && AlStyleIO.strLen("") == 0)
    expect(AlStyleIO.strEq("al", "al") && !AlStyleIO.strEq("al", "a"))
    var dst = Span<u8>(stack: 64)
    expect(AlStyleIO.buildTempPath("/tmp/a.al", &dst))
    expect(dst[0] == 47 && dst[8] == 108)
}
