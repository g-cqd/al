/// Unified Cross-Platform Allowlist-Only `SandboxPolicy` IR (macOS Seatbelt + Linux Landlock/seccomp-bpf, `proven`, `no_alloc`, `no_recursion`).
///
/// Strictly allowlist-only (per BSOTA-8 `SH-C17 #1`) so every policy compiles losslessly to BOTH:
/// - macOS Seatbelt SBPL (`al.std.sandbox.seatbelt`, `-D P<n>` parameter interning), AND
/// - Linux Landlock LSM ABI v1..v5 + `seccomp-bpf` (`al.std.sandbox.landlock`, `O_PATH` FD hierarchy).
///
/// Flat zero-allocation storage:
/// - `ruleWords` (`4` `u32` words/rule, max `128` rules): `[kind, pathOff, pathLen, flags]`
/// - `pathPool` (`Span<u8>`): NUL-terminated canonical POSIX paths (validated against relative paths, `..`, NUL, and control chars).
///
/// ```al
/// var rules = Span<u32>(stack: 64)
/// var pool = Span<u8>(stack: 512)
/// var p: SandboxPolicy = SandboxPolicy.compileStrict
/// expect(SandboxPolicy.addReadOnly(&p, &rules, &pool, b"/usr/lib") && p.ruleCount == 1)
/// ```
proven mod al.std.sandbox.policy

use al.std.core.ops
use al.std.lisp.sexpr
use al.std.text.string
use al.std.text.text_stream

/// Enforcement mode (`strict` fails closed if OS sandbox unavailable; `auto` warns; `off` disables).
pub struct SandboxMode: Sendable {
    pub static let strict: u32 = 0
    pub static let autoMode: u32 = 1
    pub static let off: u32 = 2
}

/// Portable network policy (`none` = zero sockets; `loopbackOnly` = `127.0.0.1`/`::1` only).
pub struct SandboxNetMode: Sendable {
    pub static let none: u32 = 0
    pub static let loopbackOnly: u32 = 1
}

/// macOS Mach IPC profile (never blanket `(allow mach-lookup)`!).
pub struct SandboxMachProfile: Sendable {
    pub static let hermit: u32 = 0
    pub static let minimalDevTools: u32 = 1
}

/// Allowlist filesystem rule kind.
pub struct SandboxRuleKind: Sendable {
    pub static let readOnly: u32 = 1
    pub static let readWrite: u32 = 2
    pub static let execRoot: u32 = 3
}

/// Value-type header for an allowlist-only cross-platform `SandboxPolicy` (zero heap).
pub struct SandboxPolicy: TextOutputStreamable, Sendable {
    pub static let maxRules: usize = 128
    pub static let ruleStride: usize = 4

    pub let mode: u32
    pub let netMode: u32
    pub let machProfile: u32
    pub let allowJit: bool
    pub let ruleCount: usize
    pub let poolUsed: usize

    /// Preset: `compile-strict` — zero network, zero JIT, hermit Mach IPC, strict fail-closed (for `al build`, `bootstrap`, proc-macros).
    pub static var compileStrict: SandboxPolicy {
        SandboxPolicy(
            mode: SandboxMode.strict,
            netMode: SandboxNetMode.none,
            machProfile: SandboxMachProfile.hermit,
            allowJit: false,
            ruleCount: 0,
            poolUsed: 0
        )
    }

    /// Preset: `test-jit` — zero network, `MAP_JIT` allowed for ORC LLJIT / TPDE, minimal dev Mach IPC, strict fail-closed.
    pub static var testJit: SandboxPolicy {
        SandboxPolicy(
            mode: SandboxMode.strict,
            netMode: SandboxNetMode.none,
            machProfile: SandboxMachProfile.minimalDevTools,
            allowJit: true,
            ruleCount: 0,
            poolUsed: 0
        )
    }

    /// Preset: `test-loopback` — loopback `127.0.0.1`/`::1` ONLY (zero WAN!), `MAP_JIT` allowed, strict fail-closed.
    pub static var testLoopback: SandboxPolicy {
        SandboxPolicy(
            mode: SandboxMode.strict,
            netMode: SandboxNetMode.loopbackOnly,
            machProfile: SandboxMachProfile.minimalDevTools,
            allowJit: true,
            ruleCount: 0,
            poolUsed: 0
        )
    }

    private static fun isDotDotAt(_ path: Span<u8>, at i: usize, len: usize) -> bool
    spec { effects no_alloc, no_recursion; requires i < len && len <= path.count } {
        guard path[i] == '.' && i + 1 < len && path[i + 1] == '.' else { return false }
        let prevSlash: bool = i == 0 || path[i - 1] == '/'
        let nextSlash: bool = (i + 2 == len) || path[i + 2] == '/'
        prevSlash && nextSlash
    }

    /// Returns `true` iff `path[0..len)` is a canonical absolute POSIX path with zero `..` traversal,
    /// zero NUL bytes, and zero ASCII control characters (`SH-C16`).
    pub static fun isValidCanonicalPath(_ path: Span<u8>, length len: usize) -> bool
    spec { effects no_alloc, no_recursion; requires len <= path.count && len <= 4_096 } {
        guard len >= 1 && len <= 4_096 && path[0] == '/' else { return false }
        guard SExprArena.isSafeSbplText(path, length: len) else { return false }
        for i in 0..len {
            if SandboxPolicy.isDotDotAt(path, at: i, len: len) { return false }
            if path[i] == '/' && i + 1 < len && path[i + 1] == '/' { return false }
        }
        true
    }

    private static fun hasPrefix(_ path: Span<u8>, len: usize, _ pref: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires len <= path.count } {
        guard len >= pref.count else { return false }
        for i in 0..pref.count {
            if path[i] != pref[i] { return false }
        }
        len == pref.count || path[pref.count] == '/'
    }

    /// Canonicalizes Darwin symlinked root prefixes (`/tmp`, `/var`, `/etc` -> `/private/tmp`, `/private/var`, `/private/etc`)
    /// into `out[0..)`, stripping trailing slash (unless `/`). Returns canonical byte length or `0` on invalid/overflow.
    pub static fun canonicalizeDarwinPath(_ path: Span<u8>, length rawLen: usize, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires rawLen <= path.count && rawLen <= 4_096 && out.count <= 65_536 } {
        var len: usize = rawLen
        if len > 1 && path[len - 1] == '/' { len -= 1 }
        guard SandboxPolicy.isValidCanonicalPath(path, length: len) else { return 0 }
        let needsPrivate: bool = SandboxPolicy.hasPrefix(path, len: len, b"/tmp")
            || SandboxPolicy.hasPrefix(path, len: len, b"/var")
            || SandboxPolicy.hasPrefix(path, len: len, b"/etc")
        let prefixLen: usize = needsPrivate ? 8 : 0
        guard prefixLen + len <= out.count else { return 0 }
        if needsPrivate {
            let priv: Span<u8> = b"/private"
            for i in 0..8 { out[i] = priv[i] }
        }
        for i in 0..len { out[prefixLen + i] = path[i] }
        prefixLen + len
    }

    /// Appends one validated allowlist path rule (`kind`) to `(policy, ruleWords, pathPool)` with NUL terminator.
    /// Automatically strips trailing `/` (unless `/`) and canonicalizes Darwin `/tmp`/`/var`/`/etc` when `darwinCanon == true`.
    pub static fun addRule(
        policy: inout SandboxPolicy,
        ruleWords: inout Span<u32>,
        pathPool: inout Span<u8>,
        kind: u32,
        _ rawPath: Span<u8>,
        darwinCanon: bool
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires rawPath.count <= 4_096 && pathPool.count <= 65_536
    } {
        guard policy.ruleCount < SandboxPolicy.maxRules else { return false }
        guard (policy.ruleCount + 1) * 4 <= ruleWords.count else { return false }
        var canon = Span<u8>(stack: 4_096)
        var cLen: usize = 0
        if darwinCanon {
            cLen = SandboxPolicy.canonicalizeDarwinPath(rawPath, length: rawPath.count, &canon)
        } else {
            var n: usize = rawPath.count
            if n > 1 && rawPath[n - 1] == '/' { n -= 1 }
            guard SandboxPolicy.isValidCanonicalPath(rawPath, length: n) else { return false }
            for i in 0..n { canon[i] = rawPath[i] }
            cLen = n
        }
        guard cLen > 0 && policy.poolUsed <= pathPool.count && cLen + 1 <= pathPool.count - policy.poolUsed else {
            return false
        }
        let off: usize = policy.poolUsed
        for i in 0..cLen { pathPool[off + i] = canon[i] }
        pathPool[off + cLen] = 0
        let rb: usize = policy.ruleCount * 4
        ruleWords[rb] = kind
        ruleWords[rb + 1] = off as u32
        ruleWords[rb + 2] = cLen as u32
        ruleWords[rb + 3] = 0
        policy = SandboxPolicy(
            mode: policy.mode,
            netMode: policy.netMode,
            machProfile: policy.machProfile,
            allowJit: policy.allowJit,
            ruleCount: policy.ruleCount + 1,
            poolUsed: off + cLen + 1
        )
        true
    }

    /// Adds a read-only allowlist path (canonicalized on Darwin).
    pub static fun addReadOnly(
        policy: inout SandboxPolicy, ruleWords: inout Span<u32>, pathPool: inout Span<u8>, _ path: Span<u8>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires path.count <= 4_096 && pathPool.count <= 65_536 } {
        SandboxPolicy.addRule(&policy, &ruleWords, &pathPool, kind: SandboxRuleKind.readOnly, path, darwinCanon: Target.os == .macOS)
    }

    /// Adds a read-write allowlist directory (canonicalized on Darwin).
    pub static fun addReadWrite(
        policy: inout SandboxPolicy, ruleWords: inout Span<u32>, pathPool: inout Span<u8>, _ path: Span<u8>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires path.count <= 4_096 && pathPool.count <= 65_536 } {
        SandboxPolicy.addRule(&policy, &ruleWords, &pathPool, kind: SandboxRuleKind.readWrite, path, darwinCanon: Target.os == .macOS)
    }

    /// Adds an allowed executable root directory (canonicalized on Darwin).
    pub static fun addExecRoot(
        policy: inout SandboxPolicy, ruleWords: inout Span<u32>, pathPool: inout Span<u8>, _ path: Span<u8>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires path.count <= 4_096 && pathPool.count <= 65_536 } {
        SandboxPolicy.addRule(&policy, &ruleWords, &pathPool, kind: SandboxRuleKind.execRoot, path, darwinCanon: Target.os == .macOS)
    }

    /// Returns rule kind (`SandboxRuleKind.*`) at `index`.
    pub static fun ruleKind(_ ruleWords: Span<u32>, at index: usize) -> u32
    spec { effects no_alloc, no_recursion; requires index * 4 + 4 <= ruleWords.count } {
        ruleWords[index * 4]
    }

    /// Returns path byte offset in `pathPool` for rule `index`.
    pub static fun rulePathOff(_ ruleWords: Span<u32>, at index: usize) -> usize
    spec { effects no_alloc, no_recursion; requires index * 4 + 4 <= ruleWords.count } {
        ruleWords[index * 4 + 1] as usize
    }

    /// Returns path byte length (excluding NUL) in `pathPool` for rule `index`.
    pub static fun rulePathLen(_ ruleWords: Span<u32>, at index: usize) -> usize
    spec { effects no_alloc, no_recursion; requires index * 4 + 4 <= ruleWords.count } {
        ruleWords[index * 4 + 2] as usize
    }

    private static fun modeName(_ mode: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        if mode == SandboxMode.strict { return b"strict" }
        mode == SandboxMode.autoMode ? b"auto" : b"off"
    }

    private static fun netName(_ net: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        net == SandboxNetMode.loopbackOnly ? b"loopback" : b"none"
    }

    private static fun machName(_ mach: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        mach == SandboxMachProfile.minimalDevTools ? b"minimal-devtools" : b"hermit"
    }

    /// `TextOutputStreamable`: writes a deterministic capability summary directly into `stream` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let okHead: bool = TextStreamFmt.writeText(to: &stream, b"SandboxPolicy(mode=")
            && TextStreamFmt.writeText(to: &stream, SandboxPolicy.modeName(self.mode))
            && TextStreamFmt.writeText(to: &stream, b", net=")
            && TextStreamFmt.writeText(to: &stream, SandboxPolicy.netName(self.netMode))
        if !okHead { return false }
        TextStreamFmt.writeText(to: &stream, b", mach=")
            && TextStreamFmt.writeText(to: &stream, SandboxPolicy.machName(self.machProfile))
            && TextStreamFmt.writeText(to: &stream, self.allowJit ? b", jit=true, rules=" : b", jit=false, rules=")
            && TextStreamFmt.writeU64(to: &stream, self.ruleCount as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats a deterministic capability summary into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 80)
        _ = self.write(to: &s)
        s
    }
}

test "SandboxPolicy presets, path validation, traversal rejection, and Darwin /tmp -> /private/tmp canonicalization" {
    var rules = Span<u32>(stack: 64)
    var pool = Span<u8>(stack: 1024)
    var p: SandboxPolicy = SandboxPolicy.compileStrict
    expect(p.mode == SandboxMode.strict && p.netMode == SandboxNetMode.none && !p.allowJit)
    expect(SandboxPolicy.testJit.allowJit && SandboxPolicy.testJit.netMode == SandboxNetMode.none)
    expect(SandboxPolicy.testLoopback.netMode == SandboxNetMode.loopbackOnly)

    // Darwin canonicalization: /tmp/work/ -> /private/tmp/work
    var out = Span<u8>(stack: 64)
    let cn: usize = SandboxPolicy.canonicalizeDarwinPath(b"/tmp/work/", length: 10, &out)
    expect(cn == 17 && SExprArena.spanEquals(out, start: 0, end: cn, b"/private/tmp/work"))

    // Reject relative path, path traversal `..`, double slash `//`, and control bytes!
    expect(!SandboxPolicy.isValidCanonicalPath(b"relative/path", length: 13))
    expect(!SandboxPolicy.isValidCanonicalPath(b"/tmp/../etc/passwd", length: 18))
    expect(!SandboxPolicy.isValidCanonicalPath(b"/tmp//double", length: 12))
    expect(!SandboxPolicy.addRule(&p, &rules, &pool, kind: SandboxRuleKind.readOnly, b"/tmp/../etc", darwinCanon: true))
    expect(p.ruleCount == 0)
    expect(SandboxPolicy.addRule(&p, &rules, &pool, kind: SandboxRuleKind.readOnly, b"/tmp/work", darwinCanon: true))
    expect(p.ruleCount == 1 && SandboxPolicy.rulePathLen(rules, at: 0) == 17)
}
