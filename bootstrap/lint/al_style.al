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

use al.bootstrap.lint.al_style_io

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
    private static fun printUsage() {
        AlStyleIO.print("al-style — unified pure-al formatter & linter (replaces swiftlint + swift-format)\n")
        AlStyleIO.print("Usage:\n")
        AlStyleIO.print("  al-style check  [--strict] [--config <file>] <file.al>...\n")
        AlStyleIO.print("  al-style format [-i|--in-place] [--check] [--config <file>] <file.al>...\n")
        AlStyleIO.print("  al-style lint   [--strict] [--config <file>] <file.al>...\n")
        AlStyleIO.print("  al-style fix    [--config <file>] <file.al>...\n")
    }

    private static fun loadConfigIfPresent(_ path: Str, cfg: inout Span<u32>, tmp: inout Span<u8>) {
        let n: usize = AlStyleIO.readFile(path, &tmp)
        if n != 0xFFFF_FFFF && n <= tmp.count {
            AlStyleConfig.parseToml(tmp[0..n], &cfg)
        }
    }

    private static fun runLintPass(
        _ path: Str,
        _ src: Span<u8>,
        _ cfg: Span<u32>,
        dLines: inout Span<u32>,
        dCodes: inout Span<u32>
    ) -> usize {
        let cnt: usize = AlStyleLinter.lintSource(src, cfg, &dLines, &dCodes)
        let shown: usize = cnt < dLines.count ? cnt : dLines.count
        for i in 0..shown {
            AlStyleIO.printDiag(path, line: dLines[i], code: dCodes[i])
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
        let changed: bool = !AlStyleIO.buffersEqual(src, lenA: src.count, outBuf, lenB: outLen)
        if isFix {
            if changed && !AlStyleIO.writeFile(path, outBuf, len: outLen) {
                return 2
            }
            let rem: usize = AlStyleCLI.runLintPass(path, outBuf[0..outLen], cfg, &dLines, &dCodes)
            return rem > 0 ? 1 : 0
        }
        if checkFmt {
            if changed {
                AlStyleIO.print(path)
                AlStyleIO.print(": needs formatting [format]\n")
                return 1
            }
            return 0
        }
        if inPlace {
            if changed && !AlStyleIO.writeFile(path, outBuf, len: outLen) {
                return 2
            }
            return 0
        }
        let _ok: bool = AlStyleIO.writeAll(fd: 1, outBuf, len: outLen)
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
        let n: usize = AlStyleIO.readFile(path, &inBuf)
        if n == 0xFFFF_FFFF || n > inBuf.count {
            AlStyleIO.print("al-style: cannot read '")
            AlStyleIO.print(path)
            AlStyleIO.print("'\n")
            return 2
        }
        let src: Span<u8> = inBuf[0..n]
        let fLen: usize = AlFormatter.formatSource(src, &outBuf, cfg)
        if fLen > outBuf.count {
            AlStyleIO.print("al-style: output buffer too small for '")
            AlStyleIO.print(path)
            AlStyleIO.print("'\n")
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
                &outBuf,
                &dLines,
                &dCodes
            )
        }
        if mode == 2 {
            let cnt: usize = AlStyleCLI.runLintPass(path, src, cfg, &dLines, &dCodes)
            return cnt > 0 ? 1 : 0
        }
        var issues: usize = 0
        if !AlStyleIO.buffersEqual(src, lenA: n, outBuf, lenB: fLen) {
            AlStyleIO.print(path)
            AlStyleIO.print(": needs formatting [format]\n")
            issues = issues +% 1
        }
        issues = issues +% AlStyleCLI.runLintPass(path, src, cfg, &dLines, &dCodes)
        issues > 0 ? 1 : 0
    }

    private static fun parseMode(_ arg: Str) -> u32 {
        if AlStyleIO.strEq(arg, "check") {
            return 0
        }
        if AlStyleIO.strEq(arg, "format") || AlStyleIO.strEq(arg, "fmt") {
            return 1
        }
        if AlStyleIO.strEq(arg, "lint") {
            return 2
        }
        if AlStyleIO.strEq(arg, "fix") {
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
        let n: usize = AlStyleIO.strLen(filePath)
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
                && AlStyleCLI.buildCfgPath(filePath, slashPos: sp, &pathBuf)
            {
                AlStyleCLI.loadConfigIfPresent(pathBuf.ptr, &cfg, &tmpBuf)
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
        AlStyleCLI.copyCfg(baseCfg, &fileCfg)
        if !explicitCfg {
            AlStyleCLI.overlayDirConfigs(arg, &fileCfg, &inBuf)
        }
        AlStyleCLI.runFile(
            mode: mode,
            inPlace: inPlace,
            checkFmt: checkFmt,
            arg,
            fileCfg,
            &inBuf,
            &outBuf,
            &dLines,
            &dCodes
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
        AlStyleLinter.fillDefaultConfig(&cfg)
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
        AlStyleCLI.loadConfigIfPresent(".al-style.toml", &cfg, &inBuf)
        var inPlace: bool = false
        var checkFmt: bool = false
        var explicitCfg: bool = false
        var fileCount: usize = 0
        var rc: i32 = 0
        var i: i32 = 2
        for i < argc limit 4096 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: i as u64) }
            if AlStyleIO.strEq(arg, "-i") || AlStyleIO.strEq(arg, "--in-place") {
                inPlace = true
                i = i +% 1
            } else if AlStyleIO.strEq(arg, "--check") {
                checkFmt = true
                i = i +% 1
            } else if AlStyleIO.strEq(arg, "--strict") {
                cfg[10] = 1
                i = i +% 1
            } else if AlStyleIO.strEq(arg, "--config") && i +% 1 < argc {
                AlStyleCLI.loadConfigIfPresent(unsafe { UnsafeRawBuffer.argvAt(argv, at: (i +% 1) as u64) }, &cfg, &inBuf)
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
                    &fileCfg,
                    &inBuf,
                    &outBuf,
                    &dLines,
                    &dCodes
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
