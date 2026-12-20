// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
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
mod al.bootstrap.lint.al_style

use bootstrap.lint.format_helpers
use bootstrap.lint.formatter
use bootstrap.lint.style_config
use bootstrap.lint.style_linter

native fun open(_ path: Str, _ oflag: i32, _ mode: i32) -> i32
native fun read(_ fd: i32, _ buf: Str, _ count: usize) -> i64
native fun write(_ fd: i32, _ buf: Str, _ count: usize) -> i64
native fun close(_ fd: i32) -> i32
native fun rename(_ from: Str, _ to: Str) -> i32
native fun unlink(_ path: Str) -> i32
native fun getpid() -> i32

/// Pure-`al` CLI runner for `al-style` (unified formatter + linter).
pub struct AlStyleCLI {
    private static fun strLen(_ s: Str) -> usize {
        var n: usize = 0
        for unsafe { UnsafeRawBuffer.stringByte(s, at: n as u64) } != 0 limit 4096 {
            n = n +% 1
        }
        n
    }

    private static fun strEq(_ a: Str, _ b: Str) -> bool {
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

    private static fun print(_ s: Str) {
        let _w: i64 = write(1, s, AlStyleCLI.strLen(s))
    }

    private static fun printU32(_ v: u32) {
        var buf: Span<u8> = Span<u8>(stack: 16)
        if v == 0 {
            buf[0] = 48
            let _w: i64 = write(1, buf.ptr, 1)
            return
        }
        var rev: Span<u8> = Span<u8>(stack: 16)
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
    private static fun readFile(_ path: Str, buf: inout Span<u8>) -> usize {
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
            let nu: u64 = n as u64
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
            var probe: Span<u8> = Span<u8>(stack: 1)
            let extra: i64 = read(fd, probe.ptr, 1)
            if extra != 0 {
                let _c1: i32 = close(fd)
                return 0xFFFF_FFFF
            }
        }
        let _c: i32 = close(fd)
        total
    }

    private static fun writeAll(fd: i32, _ buf: Span<u8>, len: usize) -> bool {
        var off: usize = 0
        for off < len limit len +% 1 {
            let chunk: Span<u8> = buf[off..len]
            let n: i64 = write(fd, chunk.ptr, chunk.count)
            let nu: u64 = n as u64
            if nu == 0 || nu >= 0x8000_0000_0000_0000 {
                return false
            }
            off = off +% (nu as usize)
        }
        true
    }

    private static fun buildTempPath(_ path: Str, dst: inout Span<u8>) -> bool {
        let pLen: usize = AlStyleCLI.strLen(path)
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
        var pid: u32 = getpid() as u32
        var rev: Span<u8> = Span<u8>(stack: 12)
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
    private static fun writeFile(_ path: Str, _ buf: Span<u8>, len: usize) -> bool {
        let chkFd: i32 = open(path, 256, 0)
        if (chkFd as u32) >= 0x8000_0000 {
            return false
        }
        let _cc: i32 = close(chkFd)
        var tmpBuf: Span<u8> = Span<u8>(stack: 4096)
        if !AlStyleCLI.buildTempPath(path, inout tmpBuf) {
            return false
        }
        let fd: i32 = open(tmpBuf.ptr, 2817, 420)
        if (fd as u32) >= 0x8000_0000 {
            return false
        }
        let ok: bool = AlStyleCLI.writeAll(fd: fd, buf, len: len)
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

    private static fun buffersEqual(_ a: Span<u8>, lenA: usize, _ b: Span<u8>, lenB: usize) -> bool {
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

    private static fun ruleNameLow(_ code: u32) -> Str {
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

    private static fun ruleNameHigh(_ code: u32) -> Str {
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

    private static fun ruleName(_ code: u32) -> Str {
        code >= 1 && code <= 7 ? AlStyleCLI.ruleNameLow(code) : AlStyleCLI.ruleNameHigh(code)
    }

    private static fun printDiag(_ path: Str, line: u32, code: u32) {
        AlStyleCLI.print(path)
        AlStyleCLI.print(":")
        AlStyleCLI.printU32(line)
        AlStyleCLI.print(": [")
        AlStyleCLI.print(AlStyleCLI.ruleName(code))
        AlStyleCLI.print("]\n")
    }

    private static fun printUsage() {
        AlStyleCLI.print("al-style — unified pure-al formatter & linter (replaces swiftlint + swift-format)\n")
        AlStyleCLI.print("Usage:\n")
        AlStyleCLI.print("  al-style check  [--strict] [--config <file>] <file.al>...\n")
        AlStyleCLI.print("  al-style format [-i|--in-place] [--check] [--config <file>] <file.al>...\n")
        AlStyleCLI.print("  al-style lint   [--strict] [--config <file>] <file.al>...\n")
        AlStyleCLI.print("  al-style fix    [--config <file>] <file.al>...\n")
    }

    private static fun loadConfigIfPresent(_ path: Str, cfg: inout Span<u32>, tmp: inout Span<u8>) {
        let n: usize = AlStyleCLI.readFile(path, inout tmp)
        if n != 0xFFFF_FFFF && n <= tmp.count {
            AlStyleConfig.parseToml(tmp[0..n], inout cfg)
        }
    }

    private static fun runLintPass(
        _ path: Str,
        _ src: Span<u8>,
        _ cfg: Span<u32>,
        dLines: inout Span<u32>,
        dCodes: inout Span<u32>
    ) -> usize {
        let cnt: usize = AlStyleLinter.lintSource(src, cfg, inout dLines, inout dCodes)
        let shown: usize = cnt < dLines.count ? cnt : dLines.count
        for i in 0..shown {
            AlStyleCLI.printDiag(path, line: dLines[i], code: dCodes[i])
        }
        cnt
    }

    private static fun runFormatOrFix(
        isFix: bool,
        inPlace: bool,
        checkFmt: bool,
        _ path: Str,
        _ src: Span<u8>,
        _ cfg: Span<u32>,
        outLen: usize,
        outBuf: inout Span<u8>,
        dLines: inout Span<u32>,
        dCodes: inout Span<u32>
    ) -> i32 {
        let changed: bool = !AlStyleCLI.buffersEqual(src, lenA: src.count, outBuf, lenB: outLen)
        if isFix {
            if changed && !AlStyleCLI.writeFile(path, outBuf, len: outLen) {
                return 2
            }
            let rem: usize = AlStyleCLI.runLintPass(path, outBuf[0..outLen], cfg, inout dLines, inout dCodes)
            return rem > 0 ? 1 : 0
        }
        if checkFmt {
            if changed {
                AlStyleCLI.print(path)
                AlStyleCLI.print(": needs formatting [format]\n")
                return 1
            }
            return 0
        }
        if inPlace {
            if changed && !AlStyleCLI.writeFile(path, outBuf, len: outLen) {
                return 2
            }
            return 0
        }
        let _ok: bool = AlStyleCLI.writeAll(fd: 1, outBuf, len: outLen)
        0
    }

    private static fun runFile(
        mode: u32,
        inPlace: bool,
        checkFmt: bool,
        _ path: Str,
        _ cfg: Span<u32>,
        inBuf: inout Span<u8>,
        outBuf: inout Span<u8>,
        dLines: inout Span<u32>,
        dCodes: inout Span<u32>
    ) -> i32 {
        let n: usize = AlStyleCLI.readFile(path, inout inBuf)
        if n == 0xFFFF_FFFF || n > inBuf.count {
            AlStyleCLI.print("al-style: cannot read '")
            AlStyleCLI.print(path)
            AlStyleCLI.print("'\n")
            return 2
        }
        let src: Span<u8> = inBuf[0..n]
        let fLen: usize = AlFormatter.formatSource(src, inout outBuf, cfg)
        if fLen > outBuf.count {
            AlStyleCLI.print("al-style: output buffer too small for '")
            AlStyleCLI.print(path)
            AlStyleCLI.print("'\n")
            return 2
        }
        if mode == 1 || mode == 3 {
            return AlStyleCLI.runFormatOrFix(
                isFix: mode == 3,
                inPlace: inPlace,
                checkFmt: checkFmt,
                path,
                src,
                cfg,
                outLen: fLen,
                inout outBuf,
                inout dLines,
                inout dCodes
            )
        }
        if mode == 2 {
            let cnt: usize = AlStyleCLI.runLintPass(path, src, cfg, inout dLines, inout dCodes)
            return cnt > 0 ? 1 : 0
        }
        var issues: usize = 0
        if !AlStyleCLI.buffersEqual(src, lenA: n, outBuf, lenB: fLen) {
            AlStyleCLI.print(path)
            AlStyleCLI.print(": needs formatting [format]\n")
            issues = issues +% 1
        }
        issues = issues +% AlStyleCLI.runLintPass(path, src, cfg, inout dLines, inout dCodes)
        issues > 0 ? 1 : 0
    }

    private static fun parseMode(_ arg: Str) -> u32 {
        if AlStyleCLI.strEq(arg, "check") {
            return 0
        }
        if AlStyleCLI.strEq(arg, "format") || AlStyleCLI.strEq(arg, "fmt") {
            return 1
        }
        if AlStyleCLI.strEq(arg, "lint") {
            return 2
        }
        if AlStyleCLI.strEq(arg, "fix") {
            return 3
        }
        99
    }

    private static fun copyCfg(_ src: Span<u32>, dst: inout Span<u32>) {
        for i in 0..16 {
            if i < src.count && i < dst.count {
                dst[i] = src[i]
            }
        }
    }

    private static fun buildCfgPath(_ filePath: Str, slashPos: usize, dst: inout Span<u8>) -> bool {
        let name: Span<u8> = ".al-style.toml"
        let prefixLen: usize = slashPos +% 1
        if prefixLen +% name.count +% 1 >= dst.count {
            return false
        }
        for i in 0..prefixLen {
            dst[i] = unsafe { UnsafeRawBuffer.stringByte(filePath, at: i as u64) }
        }
        for j in 0..name.count {
            dst[prefixLen +% j] = name[j]
        }
        dst[prefixLen +% name.count] = 0
        true
    }

    private static fun matchPathLit(_ s: Str, len: usize, _ pat: Str) -> bool {
        for i in 0..len {
            if unsafe { UnsafeRawBuffer.stringByte(s, at: i as u64) } != unsafe { UnsafeRawBuffer.stringByte(pat, at: i as u64) } {
                return false
            }
        }
        true
    }

    private static fun isUnsafeConfigPrefix(_ filePath: Str, slashPos: usize) -> bool {
        if slashPos == 0 {
            return true
        }
        if slashPos == 4 && AlStyleCLI.matchPathLit(filePath, len: 4, "/tmp") {
            return true
        }
        slashPos == 12 && AlStyleCLI.matchPathLit(filePath, len: 12, "/private/tmp")
    }

    /// Overlays `.al-style.toml` files found in up to 3 nearest parent directories of `filePath`
    /// (outermost to innermost so the closest directory config wins, preserving `--strict` from CLI).
    private static fun overlayDirConfigs(_ filePath: Str, cfg: inout Span<u32>, tmpBuf: inout Span<u8>) {
        let n: usize = AlStyleCLI.strLen(filePath)
        var slashes: Span<usize> = Span<u64>(stack: 32)
        var sCnt: usize = 0
        for i in 0..n {
            if unsafe { UnsafeRawBuffer.stringByte(filePath, at: i as u64) } == 47 && sCnt < 32 {
                slashes[sCnt] = i
                sCnt = sCnt +% 1
            }
        }
        var pathBuf: Span<u8> = Span<u8>(stack: 4096)
        let savedStrict: u32 = cfg[10]
        let startK: usize = sCnt > 3 ? sCnt -% 3 : 0
        for k in startK..sCnt {
            let sp: usize = slashes[k]
            if !AlStyleCLI.isUnsafeConfigPrefix(filePath, slashPos: sp)
                && AlStyleCLI.buildCfgPath(filePath, slashPos: sp, inout pathBuf)
            {
                AlStyleCLI.loadConfigIfPresent(pathBuf.ptr, inout cfg, inout tmpBuf)
            }
        }
        if savedStrict != 0 {
            cfg[10] = 1
        }
    }

    private static fun runOneTarget(
        mode: u32,
        inPlace: bool,
        checkFmt: bool,
        explicitCfg: bool,
        _ arg: Str,
        _ baseCfg: Span<u32>,
        fileCfg: inout Span<u32>,
        inBuf: inout Span<u8>,
        outBuf: inout Span<u8>,
        dLines: inout Span<u32>,
        dCodes: inout Span<u32>
    ) -> i32 {
        AlStyleCLI.copyCfg(baseCfg, inout fileCfg)
        if !explicitCfg {
            AlStyleCLI.overlayDirConfigs(arg, inout fileCfg, inout inBuf)
        }
        AlStyleCLI.runFile(
            mode: mode,
            inPlace: inPlace,
            checkFmt: checkFmt,
            arg,
            fileCfg,
            inout inBuf,
            inout outBuf,
            inout dLines,
            inout dCodes
        )
    }

    /// Runs `al-style` with `(argc, argv)`. Returns `0` on clean pass, `1` on findings, `2` on usage/IO error.
    pub static fun run(argc: i32, argv: Str) -> i32 {
        if argc < 3 {
            AlStyleCLI.printUsage()
            return 2
        }
        let cmd: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: 1) }
        let mode: u32 = AlStyleCLI.parseMode(cmd)
        if mode == 99 {
            AlStyleCLI.printUsage()
            return 2
        }
        var cfg: Span<u32> = Span<u32>(stack: 16)
        var fileCfg: Span<u32> = Span<u32>(stack: 16)
        AlStyleLinter.fillDefaultConfig(inout cfg)
        var inBuf: Span<u8> = Span<u8>.allocate(count: 2_097_152)
        defer {
            inBuf.deallocate()
        }
        var outBuf: Span<u8> = Span<u8>.allocate(count: 4_194_304)
        defer {
            outBuf.deallocate()
        }
        var dLines: Span<u32> = Span<u32>(stack: 512)
        var dCodes: Span<u32> = Span<u32>(stack: 512)
        AlStyleCLI.loadConfigIfPresent(".al-style.toml", inout cfg, inout inBuf)
        var inPlace: bool = false
        var checkFmt: bool = false
        var explicitCfg: bool = false
        var fileCount: usize = 0
        var rc: i32 = 0
        var i: i32 = 2
        for i < argc limit 4096 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: i as u64) }
            if AlStyleCLI.strEq(arg, "-i") || AlStyleCLI.strEq(arg, "--in-place") {
                inPlace = true
                i = i +% 1
            } else if AlStyleCLI.strEq(arg, "--check") {
                checkFmt = true
                i = i +% 1
            } else if AlStyleCLI.strEq(arg, "--strict") {
                cfg[10] = 1
                i = i +% 1
            } else if AlStyleCLI.strEq(arg, "--config") && i +% 1 < argc {
                AlStyleCLI.loadConfigIfPresent(unsafe { UnsafeRawBuffer.argvAt(argv, at: (i +% 1) as u64) }, inout cfg, inout inBuf)
                explicitCfg = true
                i = i +% 2
            } else {
                let r: i32 = AlStyleCLI.runOneTarget(
                    mode: mode,
                    inPlace: inPlace,
                    checkFmt: checkFmt,
                    explicitCfg: explicitCfg,
                    arg,
                    cfg,
                    inout fileCfg,
                    inout inBuf,
                    inout outBuf,
                    inout dLines,
                    inout dCodes
                )
                if r > rc {
                    rc = r
                }
                fileCount = fileCount +% 1
                i = i +% 1
            }
        }
        if fileCount == 0 {
            AlStyleCLI.printUsage()
            return 2
        }
        rc
    }
}

/// Standalone `al-style` CLI entry point.
pub fun main(argc: i32, argv: Str) -> i32 {
    AlStyleCLI.run(argc: argc, argv: argv)
}
