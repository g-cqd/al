/// Unified Cross-Platform OS Sandbox Umbrella (`al.std.sandbox`: `SandboxPolicy` + macOS `Seatbelt` + Linux `Landlock` + `seccomp-bpf`).
///
/// ```al
/// let pol: SandboxPolicy = SandboxPolicy.compileStrict
/// expect(pol.mode == SandboxMode.strict && !pol.allowNetwork)
/// ```
proven mod al.std.sandbox

use al.std.sandbox.landlock
use al.std.sandbox.policy
use al.std.sandbox.seatbelt

/// Cross-platform OS sandbox entry point dispatching identically to macOS Seatbelt or Linux Landlock+seccomp.
pub struct Sandbox: Sendable {
    /// Applies `policy` to the current process via the host OS kernel sandbox (`Seatbelt` on macOS, `Landlock+seccomp` on Linux).
    pub static fun apply(
        policy: SandboxPolicy,
        _ ruleWords: Span<u32>,
        _ pathPool: Span<u8>
    ) -> i32
    spec {
        effects no_alloc, no_recursion
        requires policy.ruleCount <= 128 && policy.ruleCount * 4 <= ruleWords.count && pathPool.count <= 65_536
    } {
        if Target.os == .macOS {
            return Seatbelt.applyInProcess(policy: policy, ruleWords, pathPool)
        }
        if Target.os == .linux {
            return Landlock.applyInProcess(policy: policy, ruleWords, pathPool)
        }
        policy.mode == SandboxMode.strict ? -95 : 0
    }
}

test "Unified Sandbox compiles identical SandboxPolicy cleanly to BOTH macOS SBPL and Linux Landlock+seccomp" {
    var rules = Span<u32>(stack: 64)
    var pool = Span<u8>(stack: 1024)
    var pol: SandboxPolicy = SandboxPolicy.compileStrict
    expect(SandboxPolicy.addReadOnly(&pol, &rules, &pool, b"/usr/lib"))
    expect(SandboxPolicy.addReadWrite(&pol, &rules, &pool, b"/tmp"))
    var sbpl = Span<u8>(stack: 8_192)
    expect(Seatbelt.compileSBPL(policy: pol, rules, &sbpl) > 100)
    var bpf = Span<u8>(stack: 128)
    let n: usize = SeccompBPF.compileFilter(policy: pol, isAarch64: true, &bpf)
    expect(n == 13 && SeccompBPF.evalFilter(bpf, insnCount: n, arch: SeccompBPF.auditArchAarch64, nr: 198) == SeccompBPF.retErrnoEperm)
}
