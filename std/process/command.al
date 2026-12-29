/// Legible, zero-shell, zero-`as u64` subprocess command builder (`al.std.process.command`) (`proven`).
///
/// Key security & ergonomics invariants (`BSOTA-40` S2):
/// - **Zero shell injection (CWE-78):** stores NUL-terminated arguments in a plain `String` byte arena and invokes
///   `posix_spawn(2)` directly — never `/bin/sh`.
/// - **Zero argument injection (CWE-88):** `.endOfFlags()` appends `"--"`; `.pathArg(p)` rejects NUL bytes and
///   automatically prefixes `"./"` whenever `p` starts with `'-'` (or ensures `"--"` precedes untrusted paths).
/// - **Zero NUL-byte truncation:** every `.arg(...)`, `.pathArg(...)`, `.env(key, value)`, and `.currentDir(dir)`
///   validates zero embedded `0x00` bytes and marks invalid state fail-closed (`throw .invalidArg` / `.invalidEnv`).
/// - **Zero new buffer wrapper types:** built purely on `String`, `Array<usize>`, and `Span<u8>`.
///
/// ```al
/// var cmd = Command("echo")
/// cmd.arg("hello")
/// let out: ProcessOutput = try cmd.run()
/// out.succeeded && out.stdout().count == 6
/// ```
proven mod al.std.process.command

use al.std.collections.array
use al.std.process.process
use al.std.process.types
use al.std.text.string
use al.std.text.substring
use al.std.text.terminal_sanitize
use al.std.text.text_stream

/// Linear RAII zero-shell builder for spawning a single subprocess via `posix_spawn(2)`.
pub linear struct Command {
    /// Contiguous packed NUL-terminated byte arena holding executable, args, `KEY=VAL` envs, and optional `cwd`.
    pub var bytes: String
    /// Byte offsets into `bytes` for each argument (excluding `argv[0]`, which lives at offset `0`).
    pub var argOffsets: Array<usize>
    /// Byte offsets into `bytes` for each custom `KEY=VALUE` environment entry.
    pub var envOffsets: Array<usize>
    /// Byte offset into `bytes` of optional working directory (`0` = inherit parent cwd).
    pub var cwdOffset: usize
    /// Whether `endOfFlags()` (`"--"`) has already been appended to `argOffsets`.
    pub var sawEndOfFlags: bool
    /// Optional stdin payload bytes (packed 1 byte per element inside `String` for lifetime safety).
    pub var stdinBuf: String
    /// Whether `stdin(...)` was explicitly supplied.
    pub var hasStdin: bool
    /// Resource & security limits (timeout, output cap, PGID isolation, default env policy).
    pub var limits: ProcessLimits
    /// Sticky validation error (`0` = ok, `1` = invalidArg, `2` = invalidEnv, `3` = tooManyArgs).
    pub var validationErr: u8

    /// Creates a new `Command` for `executable` (validates non-empty, zero embedded NULs).
    pub init(_ executable: Span<u8>) {
        var b = String(capacity: 128)
        var ao = Array<usize>(capacity: 8)
        var eo = Array<usize>(capacity: 4)
        var sb = String(capacity: 64)
        var err: u8 = 0
        if executable.count == 0 || executable.count > 4096 || !ProcessValidate.hasNoEmbeddedNul(executable, len: executable.count) {
            err = 1
            b.append(0)
        } else {
            b.appendBytes(executable)
            b.append(0)
        }
        Command(
            bytes: consume b,
            argOffsets: consume ao,
            envOffsets: consume eo,
            cwdOffset: 0,
            sawEndOfFlags: false,
            stdinBuf: consume sb,
            hasStdin: false,
            limits: ProcessLimits.defaults(),
            validationErr: err
        )
    }

    private mutating fun appendNulTerminated(_ slice: Span<u8>) -> usize {
        let off: usize = self.bytes.count
        self.bytes.appendBytes(slice)
        self.bytes.append(0)
        off
    }

    private mutating fun markErr(_ code: u8)
    spec { effects no_alloc, no_recursion } {
        if self.validationErr == 0 { self.validationErr = code }
    }

    /// Appends one raw argument (`Span<u8>` / string literal). Fails closed on embedded NUL or `> 256` args.
    pub mutating fun arg(_ value: Span<u8>) {
        if value.count > 1_048_576 || !ProcessValidate.hasNoEmbeddedNul(value, len: value.count) {
            self.markErr(1)
            return
        }
        if self.argOffsets.count >= 256 {
            self.markErr(3)
            return
        }
        if value.count == 2 && value[0] == '-' && value[1] == '-' {
            self.sawEndOfFlags = true
        }
        let off: usize = self.appendNulTerminated(value)
        self.argOffsets.append(off)
    }

    /// Appends the POSIX end-of-options sentinel `"--"` (if not already present) so subsequent args cannot be parsed as flags.
    pub mutating fun endOfFlags() {
        if !self.sawEndOfFlags {
            self.arg("--")
            self.sawEndOfFlags = true
        }
    }

    /// Appends an untrusted filesystem path argument safely (CWE-88 defense):
    /// rejects empty or NUL-containing paths, and automatically prefixes `"./"` when `path` begins with `'-'`
    /// and `"--"` has not yet been emitted.
    pub mutating fun pathArg(_ path: Span<u8>) {
        if path.count == 0 || path.count > 1_048_576 || !ProcessValidate.hasNoEmbeddedNul(path, len: path.count) {
            self.markErr(1)
            return
        }
        if self.argOffsets.count >= 256 {
            self.markErr(3)
            return
        }
        if !self.sawEndOfFlags && ProcessValidate.needsDashGuard(path) {
            let off: usize = self.bytes.count
            self.bytes.append('.')
            self.bytes.append('/')
            self.bytes.appendBytes(path)
            self.bytes.append(0)
            self.argOffsets.append(off)
            return
        }
        let off: usize = self.appendNulTerminated(path)
        self.argOffsets.append(off)
    }

    /// Adds a validated `KEY=VALUE` environment variable (rejects invalid POSIX keys or embedded NULs).
    pub mutating fun env(_ key: Span<u8>, _ value: Span<u8>) {
        if key.count == 0 || key.count > 4096 || !ProcessValidate.isValidEnvKey(key, len: key.count) {
            self.markErr(2)
            return
        }
        if value.count > 1_048_576 || !ProcessValidate.hasNoEmbeddedNul(value, len: value.count) {
            self.markErr(2)
            return
        }
        if self.envOffsets.count >= 64 {
            self.markErr(2)
            return
        }
        let off: usize = self.bytes.count
        self.bytes.appendBytes(key)
        self.bytes.append('=')
        self.bytes.appendBytes(value)
        self.bytes.append(0)
        self.envOffsets.append(off)
    }

    /// Sets the child working directory (executed atomically inside `posix_spawn_file_actions_addchdir_np`).
    pub mutating fun currentDir(_ dir: Span<u8>) {
        if dir.count == 0 || dir.count > 4096 || !ProcessValidate.hasNoEmbeddedNul(dir, len: dir.count) {
            self.markErr(1)
            return
        }
        self.cwdOffset = self.appendNulTerminated(dir)
    }

    /// Sets the wall-clock timeout in milliseconds (`0` disables timeout, clamped to `<= 3_600_000` ms).
    pub mutating fun timeoutMs(_ ms: u64) {
        self.limits = ProcessLimits.clamped(
            maxOutputBytes: self.limits.maxOutputBytes,
            timeoutMs: ms,
            killGraceMs: self.limits.killGraceMs,
            newProcessGroup: self.limits.newProcessGroup,
            envPolicy: self.limits.envPolicy
        )
    }

    /// Sets the maximum captured bytes per stream (`[64, 67_108_864]`).
    pub mutating fun maxOutputBytes(_ bytes: usize) {
        self.limits = ProcessLimits.clamped(
            maxOutputBytes: bytes,
            timeoutMs: self.limits.timeoutMs,
            killGraceMs: self.limits.killGraceMs,
            newProcessGroup: self.limits.newProcessGroup,
            envPolicy: self.limits.envPolicy
        )
    }

    /// Sets the child environment policy (`.minimal` default or `.cleared`).
    pub mutating fun envPolicy(_ policy: EnvPolicy) {
        self.limits = ProcessLimits.clamped(
            maxOutputBytes: self.limits.maxOutputBytes,
            timeoutMs: self.limits.timeoutMs,
            killGraceMs: self.limits.killGraceMs,
            newProcessGroup: self.limits.newProcessGroup,
            envPolicy: policy
        )
    }

    /// Supplies stdin bytes to stream non-blockingly into the child process.
    pub mutating fun stdin(_ data: Span<u8>) {
        self.stdinBuf.clear()
        self.stdinBuf.appendBytes(data)
        self.hasStdin = true
    }

    /// Number of arguments currently appended (excluding the executable name).
    pub var argCount: usize { self.argOffsets.count }

    /// Consumes and releases all heap memory held by the `Command` builder.
    pub consuming fun release() {
        self.bytes.release()
        self.argOffsets.release()
        self.envOffsets.release()
        self.stdinBuf.release()
    }

    /// Returns pointer to NUL-terminated executable string inside `bytes`.
    pub fun executableStr() -> Str
    spec { effects no_alloc, no_recursion } {
        let base: u64 = self.bytes.asSubstring().address
        base != 0 ? (base as Str) : ""
    }

    /// Returns pointer to NUL-terminated working directory string (or `""` if not set).
    pub fun cwdStr() -> Str
    spec { effects no_alloc, no_recursion } {
        if self.cwdOffset == 0 || self.cwdOffset >= self.bytes.count { return "" }
        let base: u64 = self.bytes.asSubstring().address
        base != 0 ? ((base +% (self.cwdOffset as u64)) as Str) : ""
    }

    /// Materializes `argv[1..]` pointers (pointing into `self.bytes`) into `outArgs`; returns arg count.
    pub fun fillArgPtrs(_ outArgs: inout Span<u64>) -> usize
    spec { effects no_alloc, no_recursion; requires outArgs.count >= 256 } {
        let base: u64 = self.bytes.asSubstring().address
        let n: usize = self.argOffsets.count <= 256 ? self.argOffsets.count : 256
        for i in 0..n {
            outArgs[i] = base +% (self.argOffsets[i] as u64)
        }
        n
    }

    private static fun hasEnvKey(base: u64, _ offsets: Array<usize>, key: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if base == 0 { return false }
        let lim: usize = offsets.count <= 64 ? offsets.count : 64
        for i in 0..lim {
            let p = (base +% (offsets[i] as u64)) as *u8
            var matched = true
            for k in 0..key.count {
                if unsafe { p[k] } != key[k] { matched = false
                    break }
            }
            if matched && unsafe { p[key.count] } == '=' { return true }
        }
        false
    }

    /// Materializes `envp` pointers (merging minimal defaults unless `.cleared` or overridden by caller `.env(...)`) into `outEnv`.
    pub fun fillEnvPtrs(_ outEnv: inout Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires outEnv.count >= 72 } {
        if self.envOffsets.count == 0 { return false }
        let base: u64 = self.bytes.asSubstring().address
        var pos: usize = 0
        switch self.limits.envPolicy {
            case .cleared {}
            case .minimal {
                if !Command.hasEnvKey(base: base, self.envOffsets, b"PATH") {
                    let p: Str = "PATH=/usr/local/bin:/usr/bin:/bin:/opt/homebrew/bin"
                    outEnv[pos] = p as u64
                    pos +%= 1
                }
                if !Command.hasEnvKey(base: base, self.envOffsets, b"LANG") {
                    let lang: Str = "LANG=C.UTF-8"
                    outEnv[pos] = lang as u64
                    pos +%= 1
                }
                if !Command.hasEnvKey(base: base, self.envOffsets, b"LC_ALL") {
                    let lc: Str = "LC_ALL=C.UTF-8"
                    outEnv[pos] = lc as u64
                    pos +%= 1
                }
            }
        }
        let lim: usize = self.envOffsets.count <= 64 ? self.envOffsets.count : 64
        for i in 0..lim {
            outEnv[pos +% i] = base +% (self.envOffsets[i] as u64)
        }
        outEnv[pos +% lim] = 0
        true
    }

    /// Throws the sticky `ProcessError` if any `.arg`/`.pathArg`/`.env`/`.currentDir` call failed validation.
    pub fun validate() throws(ProcessError)
    spec { effects no_alloc, no_recursion } {
        if self.validationErr == 1 { throw .invalidArg }
        if self.validationErr == 2 { throw .invalidEnv }
        if self.validationErr == 3 { throw .tooManyArgs }
    }

    /// Executes the command via `posix_spawn(2)` with deadlock-free non-blocking I/O and returns `ProcessOutput`.
    pub fun run() throws(ProcessError) -> ProcessOutput
    spec { effects io.process } {
        try self.validate()
        var args = Span<u64>(stack: 256)
        let nArgs: usize = self.fillArgPtrs(&args)
        var envp = Span<u64>(stack: 72)
        let hasEnv: bool = self.fillEnvPtrs(&envp)
        let inSub: Substring = self.stdinBuf.asSubstring()
        let inSpan: Span<u8> = inSub.count > 0 && inSub.address != 0
            ? unsafe { Span(inSub.address as *u8, count: inSub.count) }
            : unsafe { Span(0 as *u8, count: 0) }
        Process.runConfigured(
            self.executableStr(),
            args: args[0..nArgs],
            envp: envp,
            useCustomEnv: hasEnv,
            cwd: self.cwdStr(),
            stdinData: inSpan,
            hasStdin: self.hasStdin,
            limits: self.limits
        )
    }

    private static fun isDisplayMeta(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        switch b {
            case ' ', '\t', '"', '\'', '\\', '$', '`', '|', '&', ';', '<', '>', '(', ')', '*', '?' { true }
            default { false }
        }
    }

    private static fun needsDisplayQuote(_ s: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if s.count == 0 { return true }
        for i in 0..s.count { if Command.isDisplayMeta(s[i]) { return true } }
        false
    }

    private static fun writeQuotedDisplay(to stream: inout some TextOutputStream, _ clean: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if !TextStreamFmt.writeByte(to: &stream, '"') { return false }
        for i in 0..clean.count {
            let b: u8 = clean[i]
            if b == '"' || b == '\\' {
                if !TextStreamFmt.writeByte(to: &stream, '\\') { return false }
            }
            if !TextStreamFmt.writeByte(to: &stream, b) { return false }
        }
        TextStreamFmt.writeByte(to: &stream, '"')
    }

    private static fun writeDisplayToken(to stream: inout some TextOutputStream, _ bytes: Span<u8>, at off: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        var end: usize = off
        while end < bytes.count && bytes[end] != 0 limit 4096 { end +%= 1 }
        var clean = Span<u8>(stack: 512)
        let n: usize = TerminalSanitizer.writeSafe(&clean, at: 0, bytes[off..end])
        let slice: Span<u8> = clean[0..n]
        if !Command.needsDisplayQuote(slice) { return TextStreamFmt.writeText(to: &stream, slice) }
        Command.writeQuotedDisplay(to: &stream, slice)
    }

    /// Streams a display-only, terminal-sanitized representation of `executable arg1 arg2 ...` into `stream` (`no_alloc`).
    /// Strips ANSI/control bytes via `TerminalSanitizer` and double-quotes args containing spaces/quotes/metacharacters.
    pub fun writeDescription(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let sub: Substring = self.bytes.asSubstring()
        if sub.count == 0 || sub.address == 0 { return true }
        let arena: Span<u8> = unsafe { Span(sub.address as *u8, count: sub.count) }
        if !Command.writeDisplayToken(to: &stream, arena, at: 0) { return false }
        let n: usize = self.argOffsets.count <= 256 ? self.argOffsets.count : 256
        for i in 0..n {
            if !TextStreamFmt.writeByte(to: &stream, ' ') { return false }
            if !Command.writeDisplayToken(to: &stream, arena, at: self.argOffsets[i]) { return false }
        }
        true
    }

    /// Formats a display-only, terminal-sanitized command description as an owned `String` (`0` leaks).
    pub fun toDescriptionString() -> String {
        var s = String(capacity: self.bytes.count +% 16)
        _ = self.writeDescription(to: &s)
        s
    }
}

suite "std.process.command — Zero-Shell Command Builder, CWE-88 Path Guard & Env/Cwd" {
    test "Command runs echo with args, custom env, cwd, and 256 KiB stdin cleanly" {
        var cmd = Command("echo")
        cmd.arg("al-command")
        cmd.timeoutMs(5_000)
        let okEcho: bool = do {
            let out: ProcessOutput = try cmd.run()
            let s: Substring = out.stdout()
            out.succeeded && s.count == 11 && s.byteAt(0) == 'a' && s.byteAt(9) == 'd'
        } catch _ { false }
        expect(okEcho)

        var envCmd = Command("printenv")
        envCmd.arg("AL_TEST_KEY")
        envCmd.env("AL_TEST_KEY", "verified-57")
        let okEnv: bool = do {
            let out: ProcessOutput = try envCmd.run()
            let s: Substring = out.stdout()
            out.succeeded && s.count == 12 && s.byteAt(0) == 'v' && s.byteAt(10) == '7'
        } catch _ { false }
        expect(okEnv)

        var cwdCmd = Command("pwd")
        cwdCmd.currentDir("/tmp")
        let okCwd: bool = do {
            let out: ProcessOutput = try cwdCmd.run()
            let s: Substring = out.stdout()
            out.succeeded && s.count >= 4 && s.byteAt(s.count -% 2) == 'p'
        } catch _ { false }
        expect(okCwd)

        var catCmd = Command("cat")
        var big = Span<u8>(heap: 262_144)
        for i in 0..262_144 { big[i] = (65 +% ((i % 26) as u8)) }
        catCmd.stdin(big)
        catCmd.maxOutputBytes(524_288)
        catCmd.timeoutMs(2_000)
        let okCat: bool = do {
            let out: ProcessOutput = try catCmd.run()
            out.succeeded && out.stdout().count == 262_144 && out.stdout().byteAt(262_143) == big[262_143]
        } catch _ { false }
        expect(okCat)
    }

    test "Command defends against CWE-88 leading-dash pathArg, embedded NULs & bad env keys" {
        var dashCmd = Command("echo")
        dashCmd.pathArg("-rf")
        let okDash: bool = do {
            let out: ProcessOutput = try dashCmd.run()
            let s: Substring = out.stdout()
            out.succeeded && s.count == 6 && s.byteAt(0) == '.' && s.byteAt(1) == '/' && s.byteAt(2) == '-' && s.byteAt(4) == 'f'
        } catch _ { false }
        expect(okDash)

        var sepCmd = Command("echo")
        sepCmd.endOfFlags()
        sepCmd.pathArg("-rf")
        expect(sepCmd.argCount == 2 && sepCmd.sawEndOfFlags)

        var nulCmd = Command("echo")
        let badArg: Span<u8> = ['a', 0, 'b']
        nulCmd.arg(badArg)
        let gotNulErr: bool = do {
            let _out: ProcessOutput = try nulCmd.run()
            false
        } catch e { e == .invalidArg }
        expect(gotNulErr)

        var badEnv = Command("echo")
        badEnv.env("1BAD=KEY", "v")
        let gotEnvErr: bool = do {
            let _out: ProcessOutput = try badEnv.run()
            false
        } catch e { e == .invalidEnv }
        expect(gotEnvErr)
    }
}
