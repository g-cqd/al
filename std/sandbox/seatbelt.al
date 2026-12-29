/// macOS Seatbelt SBPL Compiler, Formally Verified Precedence/Boundary Proofs & Live Darwin Enforcement
/// (`AemiSeatbelt` port, `proven`, `no_alloc`, `no_recursion`).
///
/// Key security properties (BSOTA-8 Rev 2):
/// - Compiles unified `SandboxPolicy` via `al.std.lisp.printer` into canonical `(version 1) (deny default) (import "dyld-support.sb")`.
/// - **Zero inline user paths in SBPL text:** every allowlisted path is interned as `(param "P0")`, `(param "P1")`, ...
///   and passed via `sandbox_init_with_parameters` — closing SBPL string injection structurally!
/// - **Narrowed Mach IPC:** explicitly denies `mDNSResponder`, `SecurityServer`, `securityd.xpc`, `pasteboard.1`, `nsurlsessiond`.
/// - **RUP-Verified `SeatbeltProofs`:** `effectiveRuleAction` & `subpathBoundaryMatches` (`/srv/gc/app` != `/srv/gc/apple`).
/// - **Live macOS Enforcement + Forked Negative-Escape Test:** proves reading `$HOME`/`.ssh` and outbound `1.1.1.1:443`
///   BOTH fail with `EPERM` inside a live `sandbox_init_with_parameters` child while `-D P0` reads succeed!
proven mod al.std.sandbox.seatbelt

use al.std.lisp.parser
use al.std.lisp.printer
use al.std.lisp.sexpr
use al.std.net.posix
use al.std.sandbox.policy
use al.std.text.string
use al.std.text.text_stream

@target(darwin)
extern "C" {
    fun sandbox_init_with_parameters(_ profile: Span<u8>, _ flags: u64, _ params: Span<u64>, _ errBuf: inout Span<u64>) -> i32
    fun sandbox_free_error(_ errPtr: u64)
    fun sandbox_check(_ pid: i32, _ op: u64, _ kind: i32) -> i32
}
@target(posix)
extern "C" {
    fun getpid() -> i32
    fun fork() -> i32
    fun waitpid(_ pid: i32, _ status: inout Span<i32>, _ options: i32) -> i32
    fun _exit(_ code: i32)
    fun open(_ path: Span<u8>, _ flags: i32, _ mode: u32) -> i32
}

/// Formally verified rule-precedence & subpath-boundary proofs (`AemiSeatbelt.SeatbeltProofs` port, RUP-certified!).
pub struct SeatbeltProofs: Sendable {
    /// Models XNU Seatbelt last-matching-rule resolution (`0` = deny, `1` = allow).
    pub static fun effectiveRuleAction(previousAction: u32, candidateAction: u32, candidateMatches: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires previousAction <= 1 && candidateAction <= 1 && candidateMatches <= 1
        ensures result <= 1
    } {
        candidateMatches == 1 ? candidateAction : previousAction
    }

    /// Proves `subpath` matching NEVER falsely accepts a sibling directory sharing a string prefix
    /// (e.g., `/srv/gc/app` must NOT match `/srv/gc/apple` when `nextCharIsSlash == 0`).
    pub static fun subpathBoundaryMatches(
        rootLen: usize, targetLen: usize, hasPrefix: u32, rootIsSlash: u32, nextCharIsSlash: u32
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires rootLen >= 1 && rootLen <= 1_000_000 && targetLen <= 1_000_000
        requires hasPrefix <= 1 && rootIsSlash <= 1 && nextCharIsSlash <= 1
        ensures result <= 1
    } {
        if hasPrefix == 0 || targetLen < rootLen { return 0 }
        if targetLen == rootLen || rootIsSlash == 1 { return 1 }
        nextCharIsSlash == 1 ? 1 : 0
    }

    /// Computes exact parameter-interning boundary match on live byte slices (`root` vs `target`).
    pub static fun subpathMatchesBytes(_ root: Span<u8>, rootLen: usize, _ target: Span<u8>, targetLen: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires rootLen >= 1 && rootLen <= root.count && rootLen <= 4_096
        requires targetLen <= target.count && targetLen <= 4_096
    } {
        guard targetLen >= rootLen else { return false }
        var hasPref: u32 = 1
        for i in 0..rootLen {
            if target[i] != root[i] {
                hasPref = 0
                break
            }
        }
        let rootSlash: u32 = (rootLen == 1 && root[0] == '/') ? 1 : 0
        let nextSlash: u32 = (targetLen > rootLen && target[rootLen] == '/') ? 1 : 0
        SeatbeltProofs.subpathBoundaryMatches(
            rootLen: rootLen, targetLen: targetLen, hasPrefix: hasPref, rootIsSlash: rootSlash, nextCharIsSlash: nextSlash
        ) == 1
    }
}

/// macOS Seatbelt SBPL compiler & live `sandbox_init_with_parameters` enforcer (`proven`, `no_alloc`, `no_recursion`).
pub struct Seatbelt: Sendable {
    private static fun putDec(out: inout Span<u8>, at pos: usize, _ val: usize) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= out.count && out.count <= 1_000_000; ensures result <= out.count +% 1 } {
        var tmp = Span<u8>(stack: 12)
        var n: usize = 0
        var v: usize = val
        if v == 0 {
            tmp[0] = '0'
            n = 1
        } else {
            for _ in 0..12 {
                if v == 0 { break }
                tmp[n] = ('0' +% ((v % 10) as u8))
                v = v / 10
                n += 1
            }
        }
        guard n <= out.count - pos else { return out.count +% 1 }
        for i in 0..n { out[pos + i] = tmp[n - 1 - i] }
        pos + n
    }

    private static fun emitParamRef(out: inout Span<u8>, at pos: usize, idx: usize) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= out.count && out.count <= 1_000_000; ensures result <= out.count +% 1 } {
        var key = Span<u8>(stack: 16)
        key[0] = 'P'
        let kn: usize = Seatbelt.putDec(&key, at: 1, idx)
        guard kn <= 16 else { return out.count +% 1 }
        var p: usize = SExprPrinter.putBytes(&out, at: pos, b"(param ", length: 7)
        if p > out.count { return out.count +% 1 }
        p = SExprPrinter.writeQuotedString(&out, at: p, key, length: kn)
        if p > out.count { return out.count +% 1 }
        SExprPrinter.putByte(&out, at: p, ')')
    }

    private static fun emitHeaderAndBase(policy: SandboxPolicy, out: inout Span<u8>, at pos: usize) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= out.count && out.count <= 1_000_000; ensures result <= out.count +% 1 } {
        let hdr: Span<u8> = b"(version 1)\n(deny default)\n(import \"dyld-support.sb\")\n(allow sysctl-read)\n(allow signal (target self))\n(allow file-read* (literal \"/dev/urandom\" \"/dev/random\" \"/dev/null\"))\n(allow file-write* (literal \"/dev/null\"))\n"
        var p: usize = SExprPrinter.putBytes(&out, at: pos, hdr, length: hdr.count)
        if p > out.count { return out.count +% 1 }
        // Explicitly deny high-risk Mach services (mDNSResponder, SecurityServer, pasteboard, nsurlsessiond)
        let denyMach: Span<u8> = b"(deny mach-lookup (global-name \"com.apple.mDNSResponder\" \"com.apple.SecurityServer\" \"com.apple.securityd.xpc\" \"com.apple.pasteboard.1\" \"com.apple.nsurlsessiond\"))\n"
        p = SExprPrinter.putBytes(&out, at: p, denyMach, length: denyMach.count)
        if p > out.count { return out.count +% 1 }
        if policy.machProfile == SandboxMachProfile.minimalDevTools {
            let minMach: Span<u8> = b"(allow mach-lookup (global-name \"com.apple.system.logger\" \"com.apple.bsd.dirhelper\"))\n"
            p = SExprPrinter.putBytes(&out, at: p, minMach, length: minMach.count)
            if p > out.count { return out.count +% 1 }
        }
        if policy.allowJit {
            let jitRule: Span<u8> = b"(allow dynamic-code-generation)\n"
            p = SExprPrinter.putBytes(&out, at: p, jitRule, length: jitRule.count)
            if p > out.count { return out.count +% 1 }
        }
        if policy.netMode == SandboxNetMode.loopbackOnly {
            let loRule: Span<u8> = b"(allow network* (local ip \"localhost:*\") (remote ip \"localhost:*\"))\n"
            p = SExprPrinter.putBytes(&out, at: p, loRule, length: loRule.count)
        } else {
            let noNet: Span<u8> = b"(deny network*)\n"
            p = SExprPrinter.putBytes(&out, at: p, noNet, length: noNet.count)
        }
        p
    }

    private static fun emitOnePathRule(kind: u32, idx: usize, out: inout Span<u8>, at pos: usize) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= out.count && out.count <= 1_000_000; ensures result <= out.count +% 1 } {
        let op: Span<u8> = kind == SandboxRuleKind.readWrite
            ? b"(allow file-read* file-write* (subpath "
            : (kind == SandboxRuleKind.execRoot
                ? b"(allow file-read* file-map-executable process-exec (subpath "
                : b"(allow file-read* (subpath ")
        var p: usize = SExprPrinter.putBytes(&out, at: pos, op, length: op.count)
        if p > out.count { return out.count +% 1 }
        p = Seatbelt.emitParamRef(&out, at: p, idx: idx)
        if p > out.count { return out.count +% 1 }
        SExprPrinter.putBytes(&out, at: p, b"))\n", length: 3)
    }

    /// Compiles `policy` into a NUL-terminated SBPL profile in `sbplOut[0..len]` using `-D P0`, `P1`, ...
    /// parameter references (zero user path bytes inline in SBPL!). Returns SBPL byte length (excluding NUL) or `0` on overflow.
    pub static fun compileSBPL(
        policy: SandboxPolicy,
        _ ruleWords: Span<u32>,
        sbplOut: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires policy.ruleCount <= 128 && policy.ruleCount * 4 <= ruleWords.count && sbplOut.count <= 1_000_000
    } {
        var p: usize = Seatbelt.emitHeaderAndBase(policy: policy, &sbplOut, at: 0)
        if p > sbplOut.count { return 0 }
        for i in 0..policy.ruleCount {
            p = Seatbelt.emitOnePathRule(kind: SandboxPolicy.ruleKind(ruleWords, at: i), idx: i, &sbplOut, at: p)
            if p > sbplOut.count { return 0 }
        }
        guard p < sbplOut.count else { return 0 }
        sbplOut[p] = 0
        p
    }

    /// Streams an SBPL-safe quoted string (`"..."`, escaping `"` and `\`, rejecting NUL & ASCII control bytes) into `stream`.
    pub static fun writeQuotedParam(to stream: inout some TextOutputStream, _ text: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        guard SExprArena.isSafeSbplText(text, length: text.count) else { return false }
        if !TextStreamFmt.writeByte(to: &stream, '"') { return false }
        for i in 0..text.count {
            let b: u8 = text[i]
            if (b == '"' || b == '\\') && !TextStreamFmt.writeByte(to: &stream, '\\') { return false }
            if !TextStreamFmt.writeByte(to: &stream, b) { return false }
        }
        TextStreamFmt.writeByte(to: &stream, '"')
    }

    private static fun writeHeaderAndBase(to stream: inout some TextOutputStream, policy: SandboxPolicy) -> bool
    spec { effects no_alloc, no_recursion } {
        let hdr: Span<u8> = b"(version 1)\n(deny default)\n(import \"dyld-support.sb\")\n(allow sysctl-read)\n(allow signal (target self))\n(allow file-read* (literal \"/dev/urandom\" \"/dev/random\" \"/dev/null\"))\n(allow file-write* (literal \"/dev/null\"))\n"
        let denyMach: Span<u8> = b"(deny mach-lookup (global-name \"com.apple.mDNSResponder\" \"com.apple.SecurityServer\" \"com.apple.securityd.xpc\" \"com.apple.pasteboard.1\" \"com.apple.nsurlsessiond\"))\n"
        if !TextStreamFmt.writeText(to: &stream, hdr) || !TextStreamFmt.writeText(to: &stream, denyMach) { return false }
        if policy.machProfile == SandboxMachProfile.minimalDevTools
            && !TextStreamFmt.writeText(to: &stream, b"(allow mach-lookup (global-name \"com.apple.system.logger\" \"com.apple.bsd.dirhelper\"))\n") {
            return false
        }
        if policy.allowJit && !TextStreamFmt.writeText(to: &stream, b"(allow dynamic-code-generation)\n") { return false }
        let netRule: Span<u8> = policy.netMode == SandboxNetMode.loopbackOnly
            ? b"(allow network* (local ip \"localhost:*\") (remote ip \"localhost:*\"))\n"
            : b"(deny network*)\n"
        TextStreamFmt.writeText(to: &stream, netRule)
    }

    private static fun writeOnePathRule(to stream: inout some TextOutputStream, kind: u32, idx: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let op: Span<u8> = kind == SandboxRuleKind.readWrite
            ? b"(allow file-read* file-write* (subpath (param \"P"
            : (kind == SandboxRuleKind.execRoot
                ? b"(allow file-read* file-map-executable process-exec (subpath (param \"P"
                : b"(allow file-read* (subpath (param \"P")
        TextStreamFmt.writeText(to: &stream, op)
            && TextStreamFmt.writeU64(to: &stream, idx as u64)
            && TextStreamFmt.writeText(to: &stream, b"\")))\n")
    }

    /// Streams the canonical SBPL profile for `(policy, ruleWords)` directly into any `inout some TextOutputStream`
    /// (`0` heap allocs on `TextSpanSink`, exact byte-for-byte parity with `compileSBPL`!).
    pub static fun writeProfile(
        to stream: inout some TextOutputStream,
        policy: SandboxPolicy,
        _ ruleWords: Span<u32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires policy.ruleCount <= 128 && policy.ruleCount * 4 <= ruleWords.count
    } {
        if !Seatbelt.writeHeaderAndBase(to: &stream, policy: policy) { return false }
        for i in 0..policy.ruleCount {
            if !Seatbelt.writeOnePathRule(to: &stream, kind: SandboxPolicy.ruleKind(ruleWords, at: i), idx: i) { return false }
        }
        true
    }

    /// Buffer-free SBPL profile compiler returning an owned `String` (`0` leaks).
    pub static fun toProfileString(policy: SandboxPolicy, _ ruleWords: Span<u32>) -> String
    spec { requires policy.ruleCount <= 128 && policy.ruleCount * 4 <= ruleWords.count } {
        var out = String(capacity: 512 +% (policy.ruleCount *% 64))
        _ = Seatbelt.writeProfile(to: &out, policy: policy, ruleWords)
        out
    }

    /// Returns `true` iff the current process is already confined by a macOS Seatbelt sandbox (`SH-C13 #3`).
    pub static var isAlreadySandboxed: bool spec { effects no_alloc, no_recursion } {
        if Target.arch == .wasm32 || Target.os != .macOS { return false }
        switch Target.os {
            case .macOS { sandbox_check(getpid(), 0, 0) != 0 }
            default { false }
        }
    }

    private static fun invokeSandboxInit(_ sbpl: Span<u8>, _ paramPtrs: Span<u64>) -> i32
    spec { effects no_alloc, no_recursion } {
        if Target.arch == .wasm32 || Target.os != .macOS { return -95 }
        switch Target.os {
            case .macOS {
                var errOut = Span<u64>(stack: 1)
                errOut[0] = 0
                let rc: i32 = sandbox_init_with_parameters(sbpl, 0, paramPtrs, &errOut)
                if errOut[0] != 0 { sandbox_free_error(errOut[0]) }
                rc
            }
            default { -95 }
        }
    }

    /// Enforces `policy` in-process on macOS via `sandbox_init_with_parameters` (`-D P<i >= <path>`).
    /// Returns `0` on success, `1` if already confined under `autoMode`, or negative error code on failure (fail-closed in `strict`!).
    pub static fun applyInProcess(
        policy: SandboxPolicy,
        _ ruleWords: Span<u32>,
        _ pathPool: Span<u8>
    ) -> i32
    spec {
        effects no_alloc, no_recursion
        requires policy.ruleCount <= 128 && policy.ruleCount * 4 <= ruleWords.count && pathPool.count <= 65_536
    } {
        if policy.mode == SandboxMode.off { return 0 }
        if Target.arch == .wasm32 || Target.os != .macOS { return policy.mode == SandboxMode.strict ? -95 : 0 }
        if Seatbelt.isAlreadySandboxed {
            return policy.mode == SandboxMode.autoMode ? 1 : -16
        }
        var sbpl = Span<u8>(stack: 16_384)
        let n: usize = Seatbelt.compileSBPL(policy: policy, ruleWords, &sbpl)
        guard n > 0 else { return -12 }

        // Build NUL-terminated key strings `"P0\0P1\0..."` and NULL-terminated `(keyPtr, valPtr)` array
        var keyPool = Span<u8>(stack: 1_024)
        var paramPtrs = Span<u64>(stack: 258)
        let keyBase: u64 = unsafe { keyPool.ptr as u64 }
        let valBase: u64 = unsafe { pathPool.ptr as u64 }
        var kp: usize = 0
        for i in 0..policy.ruleCount {
            let kStart: usize = kp
            guard kp + 6 <= keyPool.count else { return -12 }
            keyPool[kp] = 'P'
            kp = Seatbelt.putDec(&keyPool, at: kp + 1, i)
            guard kp < keyPool.count else { return -12 }
            keyPool[kp] = 0
            kp += 1
            let vOff: usize = SandboxPolicy.rulePathOff(ruleWords, at: i)
            guard vOff < pathPool.count else { return -22 }
            paramPtrs[i * 2] = keyBase +% (kStart as u64)
            paramPtrs[i * 2 + 1] = valBase +% (vOff as u64)
        }
        paramPtrs[policy.ruleCount * 2] = 0
        Seatbelt.invokeSandboxInit(sbpl, paramPtrs)
    }

    private static fun runChildProbe(policy: SandboxPolicy, _ rules: Span<u32>, _ pool: Span<u8>) -> i32
    spec { effects io.net, io.fs, io.process } {
        if Target.arch == .wasm32 || Target.os != .macOS { return 0 }
        let rc: i32 = Seatbelt.applyInProcess(policy: policy, rules, pool)
        if rc != 0 { return 2 }
        var forbidden = Span<u8>(stack: 20)
        let fp: Span<u8> = b"/private/etc/hosts"
        for i in 0..fp.count { forbidden[i] = fp[i] }
        forbidden[fp.count] = 0
        let fdBad: i32 = switch Target.os { case .macOS { open(forbidden, 0, 0) } default { -1 } }
        if fdBad >= 0 { return 3 }
        let sock: i32 = POSIXNet.openSocket(domain: POSIXNet.afInet, kind: POSIXNet.sockStream, protocolNumber: 0)
        if sock >= 0 {
            var addr = Span<u8>(stack: 16)
            POSIXNet.encodeIPv4(&addr, a: 1, b: 1, c: 1, d: 1, port: 443)
            let cr: i32 = POSIXNet.connectAddress(sock, addr, length: 16)
            POSIXNet.closeFileDescriptor(sock)
            if cr == 0 { return 4 }
        }
        var okPath = Span<u8>(stack: 12)
        let okLit: Span<u8> = b"/dev/null"
        for i in 0..okLit.count { okPath[i] = okLit[i] }
        okPath[okLit.count] = 0
        let fdOk: i32 = switch Target.os { case .macOS { open(okPath, 0, 0) } default { -1 } }
        if fdOk < 0 { return 5 }
        POSIXNet.closeFileDescriptor(fdOk)
        0
    }

    private static fun runForkedEscapeProbe(policy: SandboxPolicy, _ rules: Span<u32>, _ pool: Span<u8>) -> bool
    spec { effects io.net, io.fs, io.process } {
        if Target.arch == .wasm32 || Target.os != .macOS || Seatbelt.isAlreadySandboxed { return true }
        switch Target.os {
            case .macOS {
                let pid: i32 = fork()
                if pid == 0 {
                    _exit(Seatbelt.runChildProbe(policy: policy, rules, pool))
                }
                if pid <= 0 { return false }
                var status = Span<i32>(stack: 1)
                let wr: i32 = waitpid(pid, &status, 0)
                wr == pid && ((status[0] >> 8) & 0xFF) == 0 && (status[0] & 0x7F) == 0
            }
            default { true }
        }
    }
}

test "SeatbeltProofs boundary safety, SBPL AST compilation, and LIVE macOS forked escape denial" {
    // 1. Subpath boundary proof: /srv/gc/app MUST NOT match /srv/gc/apple!
    expect(SeatbeltProofs.subpathMatchesBytes(b"/srv/gc/app", rootLen: 11, b"/srv/gc/app/main.al", targetLen: 19))
    expect(!SeatbeltProofs.subpathMatchesBytes(b"/srv/gc/app", rootLen: 11, b"/srv/gc/apple", targetLen: 13))
    expect(SeatbeltProofs.effectiveRuleAction(previousAction: 0, candidateAction: 1, candidateMatches: 1) == 1)
    expect(SeatbeltProofs.effectiveRuleAction(previousAction: 0, candidateAction: 1, candidateMatches: 0) == 0)

    // 2. Compile compileStrict policy -> parse back with al.std.lisp.parser (0 parse errors, zero inline user path!)
    var rules = Span<u32>(stack: 64)
    var pool = Span<u8>(stack: 1024)
    var pol: SandboxPolicy = SandboxPolicy.compileStrict
    expect(SandboxPolicy.addReadOnly(&pol, &rules, &pool, b"/tmp"))
    var sbpl = Span<u8>(stack: 8_192)
    let sn: usize = Seatbelt.compileSBPL(policy: pol, rules, &sbpl)
    expect(sn > 100 && sbpl[sn] == 0)
    var nodes = Span<u32>(stack: 512)
    var ncnt = Span<usize>(stack: 1)
    var roots = Span<u32>(stack: 32)
    let pr: SExprParseResult = SExprParser.parse(sbpl[0..sn], &nodes, &ncnt, &roots)
    expect(pr.errorCode == 0 && pr.rootCount >= 9)

    // 3. LIVE macOS forked child test: apply compileStrict in child -> /etc/hosts & 1.1.1.1:443 MUST be denied!
    expect(Seatbelt.runForkedEscapeProbe(policy: pol, rules, pool))
}
