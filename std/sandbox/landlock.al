/// Linux Landlock LSM (ABI v1..v5) + Defense-in-Depth `seccomp-bpf` Policy Compiler & Runtime Enforcer
/// (BSOTA-8 `SH-C16`, `proven`, `no_alloc`, `no_recursion`).
///
/// Compiles the EXACT SAME allowlist-only `SandboxPolicy` IR as macOS `Seatbelt` into:
/// 1. **Linux Landlock LSM ABI v1..v5** (`landlock_create_ruleset` = 444, `landlock_add_rule` = 445,
///    `landlock_restrict_self` = 446; `O_PATH | O_CLOEXEC | O_NOFOLLOW` FD hierarchy rules; `LANDLOCK_ACCESS_NET_CONNECT_TCP` on ABI v4+).
/// 2. **Classic `seccomp-bpf` Filter** (`PR_SET_NO_NEW_PRIVS` + `PR_SET_SECCOMP` `SECCOMP_MODE_FILTER`) supporting BOTH
///    `aarch64` (`AUDIT_ARCH_AARCH64`) and `x86_64` (`AUDIT_ARCH_X86_64`): verifies architecture (`KILL_PROCESS` on mismatch),
///    returns `SECCOMP_RET_ERRNO | EPERM` on `socket`/`connect` when `netMode == none` (blocking UDP & TCP on ALL kernels `>= 5.13`!)
///    and blocks `ptrace`/`mount`/`bpf`/`process_vm_readv`/`process_vm_writev`.
/// 3. Includes an **in-process verified classic-BPF simulator** so every jump offset, arch kill, and syscall deny/allow
///    rule is deterministically tested on BOTH macOS and Linux!
proven mod al.std.sandbox.landlock

use al.std.core.endian
use al.std.sandbox.policy

@target(linux)
extern "C" {
    fun syscall(_ nr: i64, _ a1: i64, _ a2: i64, _ a3: i64, _ a4: i64, _ a5: i64) -> i64
}
@target(posix)
extern "C" {
    fun open(_ path: Span<u8>, _ flags: i32, _ mode: u32) -> i32
    fun close(_ fd: i32) -> i32
}

/// Linux Landlock LSM UAPI constants (universal across aarch64 & x86_64, Linux 5.13–6.12+).
pub struct LandlockABI: Sendable {
    pub static let sysCreateRuleset: i64 = 444
    pub static let sysAddRule: i64 = 445
    pub static let sysRestrictSelf: i64 = 446
    pub static let createRulesetVersion: u32 = 1
    pub static let rulePathBeneath: u32 = 1
    pub static let ruleNetPort: u32 = 2
    pub static let rulesetAttrSize: usize = 16
    pub static let pathBeneathAttrSize: usize = 12

    // FS access flags (bits 0..15)
    pub static let fsExecute: u64 = 1
    pub static let fsWriteFile: u64 = 2
    pub static let fsReadFile: u64 = 4
    pub static let fsReadDir: u64 = 8
    pub static let fsRemoveDir: u64 = 16
    pub static let fsRemoveFile: u64 = 32
    pub static let fsMakeChar: u64 = 64
    pub static let fsMakeDir: u64 = 128
    pub static let fsMakeReg: u64 = 256
    pub static let fsMakeSock: u64 = 512
    pub static let fsMakeFifo: u64 = 1024
    pub static let fsMakeBlock: u64 = 2048
    pub static let fsMakeSym: u64 = 4096
    pub static let fsRefer: u64 = 8192       // ABI v2 (Linux >= 5.19)
    pub static let fsTruncate: u64 = 16384   // ABI v3 (Linux >= 6.2)
    pub static let fsIoctlDev: u64 = 32768   // ABI v5 (Linux >= 6.10)

    // Net access flags (ABI v4, Linux >= 6.7)
    pub static let netBindTcp: u64 = 1
    pub static let netConnectTcp: u64 = 2

    /// Returns exact handled filesystem access bitmask for kernel Landlock ABI version `abi` (`1..=5`).
    pub static fun handledFsMask(abi: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        if abi == 0 { return 0 }
        var mask: u64 = 0x1FFF // ABI v1: bits 0..12
        if abi >= 2 { mask |= LandlockABI.fsRefer }
        if abi >= 3 { mask |= LandlockABI.fsTruncate }
        if abi >= 5 { mask |= LandlockABI.fsIoctlDev }
        mask
    }

    /// Returns exact handled network access bitmask for kernel Landlock ABI version `abi` (`>= 4` -> TCP bind/connect).
    pub static fun handledNetMask(abi: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        abi >= 4 ? (LandlockABI.netBindTcp | LandlockABI.netConnectTcp) : 0
    }

    /// Returns exact allowed filesystem bitmask for one `SandboxRuleKind.*` clamped to `abi`.
    pub static fun ruleAllowedAccess(kind: u32, abi: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        let baseRead: u64 = LandlockABI.fsReadFile | LandlockABI.fsReadDir
        let raw: u64 = kind == SandboxRuleKind.readWrite
            ? (baseRead | LandlockABI.fsWriteFile | LandlockABI.fsRemoveDir | LandlockABI.fsRemoveFile
                | LandlockABI.fsMakeDir | LandlockABI.fsMakeReg | LandlockABI.fsTruncate | LandlockABI.fsRefer)
            : (kind == SandboxRuleKind.execRoot ? (baseRead | LandlockABI.fsExecute) : baseRead)
        raw & LandlockABI.handledFsMask(abi: abi)
    }

    /// Encodes `struct landlock_ruleset_attr` (16 bytes LE: `handled_access_fs`, `handled_access_net`).
    pub static fun encodeRulesetAttr(abi: u32, netMode: u32, out16: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires out16.count >= 16 } {
        let _w0: usize = Endian.storeLE64(&out16, at: 0, LandlockABI.handledFsMask(abi: abi))
        let netMask: u64 = netMode == SandboxNetMode.none ? LandlockABI.handledNetMask(abi: abi) : 0
        let _w1: usize = Endian.storeLE64(&out16, at: 8, netMask)
    }

    /// Encodes `struct landlock_path_beneath_attr` (12 bytes LE: `allowed_access: u64`, `parent_fd: i32`).
    pub static fun encodePathBeneathAttr(allowedAccess: u64, parentFd: i32, out12: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires out12.count >= 12 } {
        let _w0: usize = Endian.storeLE64(&out12, at: 0, allowedAccess)
        let _w1: usize = Endian.storeLE32(&out12, at: 8, parentFd as u32)
    }
}

/// Classic Linux `seccomp-bpf` (`struct sock_filter` 8B) compiler & in-process verifier (`aarch64` + `x86_64`).
pub struct SeccompBPF: Sendable {
    pub static let auditArchAarch64: u32 = 0xC000_00B7
    pub static let auditArchAmd64: u32 = 0xC000_003E
    pub static let retKillProcess: u32 = 0x8000_0000
    pub static let retErrnoEperm: u32 = 0x0005_0001 // SECCOMP_RET_ERRNO | EPERM(1)
    pub static let retAllow: u32 = 0x7FFF_0000

    // Classic BPF opcodes (`linux/filter.h`)
    pub static let bpfLdW: u16 = 0x20    // BPF_LD | BPF_W | BPF_ABS
    pub static let bpfJmpJeqK: u16 = 0x15
    pub static let bpfRetK: u16 = 0x06

    // Offsets into `struct seccomp_data`
    pub static let offNr: u32 = 0
    pub static let offArch: u32 = 4

    /// Appends one 8-byte `struct sock_filter` (`code: u16, jt: u8, jf: u8, k: u32`) at instruction index `idx`.
    pub static fun putInsn(out: inout Span<u8>, at idx: usize, code: u16, jt: u8, jf: u8, k: u32)
    spec { effects no_alloc, no_recursion; requires idx * 8 + 8 <= out.count } {
        let b: usize = idx * 8
        let _w0: usize = Endian.storeLE16(&out, at: b, code)
        out[b + 2] = jt
        out[b + 3] = jf
        let _w1: usize = Endian.storeLE32(&out, at: b + 4, k)
    }

    private static fun deniedSyscallCount(netMode: u32) -> usize
    spec { effects no_alloc, no_recursion; ensures result == 5 || result == 7 } {
        netMode == SandboxNetMode.none ? 7 : 5
    }

    private static fun deniedSyscallNr(isAarch64: bool, slot: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if isAarch64 {
            switch slot {
                case 0 { 117 } // ptrace
                case 1 { 40 }  // mount
                case 2 { 280 } // bpf
                case 3 { 270 } // process_vm_readv
                case 4 { 271 } // process_vm_writev
                case 5 { 198 } // socket
                default { 203 } // connect
            }
        } else {
            switch slot {
                case 0 { 101 } // ptrace
                case 1 { 165 } // mount
                case 2 { 321 } // bpf
                case 3 { 310 } // process_vm_readv
                case 4 { 311 } // process_vm_writev
                case 5 { 41 }  // socket
                default { 42 } // connect
            }
        }
    }

    /// Compiles a deterministic `seccomp-bpf` bytecode program for `policy` on `isAarch64` (`true` = aarch64, `false` = x86_64)
    /// into `bpfOut` (`>= 128` bytes = `16` instructions). Returns instruction count (`<= 16`).
    pub static fun compileFilter(policy: SandboxPolicy, isAarch64: bool, bpfOut: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires bpfOut.count >= 128; ensures result <= 16 } {
        let arch: u32 = isAarch64 ? SeccompBPF.auditArchAarch64 : SeccompBPF.auditArchAmd64
        let denyCnt: usize = SeccompBPF.deniedSyscallCount(netMode: policy.netMode)
        SeccompBPF.putInsn(&bpfOut, at: 0, code: SeccompBPF.bpfLdW, jt: 0, jf: 0, k: SeccompBPF.offArch)
        SeccompBPF.putInsn(&bpfOut, at: 1, code: SeccompBPF.bpfJmpJeqK, jt: 1, jf: 0, k: arch)
        SeccompBPF.putInsn(&bpfOut, at: 2, code: SeccompBPF.bpfRetK, jt: 0, jf: 0, k: SeccompBPF.retKillProcess)
        SeccompBPF.putInsn(&bpfOut, at: 3, code: SeccompBPF.bpfLdW, jt: 0, jf: 0, k: SeccompBPF.offNr)
        for s in 0..denyCnt {
            let jt = (denyCnt - s) as u8
            let nr: u32 = SeccompBPF.deniedSyscallNr(isAarch64: isAarch64, slot: s)
            SeccompBPF.putInsn(&bpfOut, at: 4 + s, code: SeccompBPF.bpfJmpJeqK, jt: jt, jf: 0, k: nr)
        }
        SeccompBPF.putInsn(&bpfOut, at: 4 + denyCnt, code: SeccompBPF.bpfRetK, jt: 0, jf: 0, k: SeccompBPF.retAllow)
        SeccompBPF.putInsn(&bpfOut, at: 5 + denyCnt, code: SeccompBPF.bpfRetK, jt: 0, jf: 0, k: SeccompBPF.retErrnoEperm)
        6 + denyCnt
    }

    /// Executes compiled classic-BPF bytecode `bpf[0..insnCount*8)` on synthetic `(arch, nr)` — verifying every jump offset!
    pub static fun evalFilter(_ bpf: Span<u8>, insnCount: usize, arch: u32, nr: u32) -> u32
    spec { effects no_alloc, no_recursion; requires insnCount <= 32 && insnCount * 8 <= bpf.count } {
        var pc: usize = 0
        var acc: u32 = 0
        for _ in 0..64 {
            guard pc < insnCount else { return SeccompBPF.retKillProcess }
            let b: usize = pc * 8
            let code: u16 = Endian.loadLE16(bpf, at: b)
            let jt = bpf[b + 2] as usize
            let jf = bpf[b + 3] as usize
            let k: u32 = Endian.loadLE32(bpf, at: b + 4)
            if code == SeccompBPF.bpfLdW {
                acc = k == SeccompBPF.offArch ? arch : nr
                pc += 1
            } else if code == SeccompBPF.bpfJmpJeqK {
                pc = pc + 1 + (acc == k ? jt : jf)
            } else if code == SeccompBPF.bpfRetK {
                return k
            } else {
                return SeccompBPF.retKillProcess
            }
        }
        SeccompBPF.retKillProcess
    }
}

/// Linux Landlock + `seccomp-bpf` runtime enforcer (`Target.os == .linux` syscall guarded, macOS-safe).
pub struct Landlock: Sendable {
    private static fun sysPrctl() -> i64
    spec { effects no_alloc, no_recursion } {
        Target.arch == .arm64 ? 167 : 157
    }

    private static fun openPathFlags() -> i32
    spec { effects no_alloc, no_recursion } {
        Target.arch == .arm64 ? 0x0028_8000 : 0x002A_0000
    }

    private static fun rawSyscall(_ nr: i64, _ a1: i64, _ a2: i64, _ a3: i64, _ a4: i64, _ a5: i64) -> i64
    spec { effects no_alloc, no_recursion } {
        if Target.arch == .wasm32 || Target.os != .linux { return -95 }
        switch Target.os {
            case .linux { syscall(nr, a1, a2, a3, a4, a5) }
            default { -95 }
        }
    }

    private static fun rawOpen(_ path: Span<u8>, _ flags: i32) -> i32
    spec { effects no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return -1 }
        switch Target.os { case .macOS, .iOS, .linux { open(path, flags, 0) } }
    }

    private static fun rawClose(_ fd: i32)
    spec { effects no_alloc, no_recursion } {
        if Target.arch == .wasm32 { return }
        let _c: i32 = switch Target.os { case .macOS, .iOS, .linux { close(fd) } }
    }

    /// Probes host Linux kernel Landlock ABI version (`0` on macOS or unsupported kernel; `1..=5` on Linux >= 5.13).
    pub static fun probeAbiVersion() -> u32
    spec { effects no_alloc, no_recursion } {
        if Target.arch == .wasm32 || Target.os != .linux { return 0 }
        let v: i64 = Landlock.rawSyscall(LandlockABI.sysCreateRuleset, 0, 0, LandlockABI.createRulesetVersion as i64, 0, 0)
        v > 0 ? (v as u32) : 0
    }

    private static fun attachPathRules(
        rsFd: i64, abi: u32, policy: SandboxPolicy, _ ruleWords: Span<u32>, _ pathPool: Span<u8>
    ) -> i32
    spec {
        effects no_alloc, no_recursion
        requires policy.ruleCount <= 128 && policy.ruleCount * 4 <= ruleWords.count && pathPool.count <= 65_536
    } {
        let oFlags: i32 = Landlock.openPathFlags()
        var pbAttr = Span<u8>(stack: 12)
        for i in 0..policy.ruleCount {
            let pOff: usize = SandboxPolicy.rulePathOff(ruleWords, at: i)
            let pLen: usize = SandboxPolicy.rulePathLen(ruleWords, at: i)
            guard pOff < pathPool.count && pOff + pLen < pathPool.count else { return -22 }
            let fd: i32 = Landlock.rawOpen(pathPool[pOff..(pOff + pLen + 1)], oFlags)
            if fd < 0 {
                if policy.mode == SandboxMode.strict { return -2 }
                continue
            }
            let acc: u64 = LandlockABI.ruleAllowedAccess(kind: SandboxPolicy.ruleKind(ruleWords, at: i), abi: abi)
            LandlockABI.encodePathBeneathAttr(allowedAccess: acc, parentFd: fd, &pbAttr)
            let ar: i64 = Landlock.rawSyscall(LandlockABI.sysAddRule, rsFd, LandlockABI.rulePathBeneath as i64, unsafe { pbAttr.ptr as i64 }, 0, 0)
            Landlock.rawClose(fd)
            if ar < 0 { return ar as i32 }
        }
        0
    }

    private static fun installSeccomp(policy: SandboxPolicy) -> i32
    spec { effects no_alloc, no_recursion } {
        var bpf = Span<u8>(stack: 128)
        let nInsns: usize = SeccompBPF.compileFilter(policy: policy, isAarch64: Target.arch == .arm64, &bpf)
        var fprog = Span<u8>(stack: 16)
        let _w0: usize = Endian.storeLE16(&fprog, at: 0, nInsns as u16)
        let _w1: usize = Endian.storeLE64(&fprog, at: 8, unsafe { bpf.ptr as u64 })
        let sr: i64 = Landlock.rawSyscall(Landlock.sysPrctl(), 22, 2, unsafe { fprog.ptr as i64 }, 0, 0)
        sr < 0 ? (sr as i32) : 0
    }

    /// Enforces `policy` on Linux via Landlock LSM (ABI v1..v5) + `PR_SET_NO_NEW_PRIVS` + `seccomp-bpf`.
    /// Returns `0` on success, or negative error code (fail-closed in `SandboxMode.strict`!).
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
        if Target.arch == .wasm32 || Target.os != .linux { return policy.mode == SandboxMode.strict ? -95 : 0 }
        let abi: u32 = Landlock.probeAbiVersion()
        if abi == 0 { return policy.mode == SandboxMode.strict ? -38 : 0 }

        var attr = Span<u8>(stack: 16)
        LandlockABI.encodeRulesetAttr(abi: abi, netMode: policy.netMode, &attr)
        let rsFd: i64 = Landlock.rawSyscall(LandlockABI.sysCreateRuleset, unsafe { attr.ptr as i64 }, 16, 0, 0, 0)
        if rsFd < 0 { return rsFd as i32 }
        let addRc: i32 = Landlock.attachPathRules(rsFd: rsFd, abi: abi, policy: policy, ruleWords, pathPool)
        if addRc < 0 {
            Landlock.rawClose(rsFd as i32)
            return addRc
        }
        let nnp: i64 = Landlock.rawSyscall(Landlock.sysPrctl(), 38, 1, 0, 0, 0)
        if nnp < 0 {
            Landlock.rawClose(rsFd as i32)
            return nnp as i32
        }
        let rr: i64 = Landlock.rawSyscall(LandlockABI.sysRestrictSelf, rsFd, 0, 0, 0, 0)
        Landlock.rawClose(rsFd as i32)
        if rr < 0 { return rr as i32 }
        Landlock.installSeccomp(policy: policy)
    }
}

test "Landlock ABI v1..v5 ruleset structs & seccomp-bpf aarch64/x86_64 bytecode verifier" {
    // 1. Verify Landlock ABI v1..v5 progressive masks & UAPI struct layouts
    expect(LandlockABI.handledFsMask(abi: 1) == 0x1FFF && LandlockABI.handledNetMask(abi: 3) == 0)
    expect((LandlockABI.handledFsMask(abi: 2) & LandlockABI.fsRefer) != 0)
    expect((LandlockABI.handledFsMask(abi: 3) & LandlockABI.fsTruncate) != 0)
    expect(LandlockABI.handledNetMask(abi: 4) == (LandlockABI.netBindTcp | LandlockABI.netConnectTcp))
    expect((LandlockABI.handledFsMask(abi: 5) & LandlockABI.fsIoctlDev) != 0)
    var attr = Span<u8>(stack: 16)
    LandlockABI.encodeRulesetAttr(abi: 4, netMode: SandboxNetMode.none, &attr)
    expect(Endian.loadLE64(attr, at: 0) == LandlockABI.handledFsMask(abi: 4) && Endian.loadLE64(attr, at: 8) == 3)
    var pb = Span<u8>(stack: 12)
    LandlockABI.encodePathBeneathAttr(allowedAccess: LandlockABI.fsReadFile | LandlockABI.fsReadDir, parentFd: 7, &pb)
    expect(Endian.loadLE64(pb, at: 0) == 12 && Endian.loadLE32(pb, at: 8) == 7)

    // 2. Verify seccomp-bpf bytecode on BOTH aarch64 & x86_64 via in-process BPF VM!
    let strictPol: SandboxPolicy = SandboxPolicy.compileStrict
    var bpfArm = Span<u8>(stack: 128)
    let nArm: usize = SeccompBPF.compileFilter(policy: strictPol, isAarch64: true, &bpfArm)
    expect(nArm == 13)
    // Wrong arch MUST return KILL_PROCESS; socket(198)/connect(203)/ptrace(117) MUST return EPERM; read(63) MUST ALLOW!
    expect(SeccompBPF.evalFilter(bpfArm, insnCount: nArm, arch: SeccompBPF.auditArchAmd64, nr: 63) == SeccompBPF.retKillProcess)
    expect(SeccompBPF.evalFilter(bpfArm, insnCount: nArm, arch: SeccompBPF.auditArchAarch64, nr: 198) == SeccompBPF.retErrnoEperm)
    expect(SeccompBPF.evalFilter(bpfArm, insnCount: nArm, arch: SeccompBPF.auditArchAarch64, nr: 203) == SeccompBPF.retErrnoEperm)
    expect(SeccompBPF.evalFilter(bpfArm, insnCount: nArm, arch: SeccompBPF.auditArchAarch64, nr: 117) == SeccompBPF.retErrnoEperm)
    expect(SeccompBPF.evalFilter(bpfArm, insnCount: nArm, arch: SeccompBPF.auditArchAarch64, nr: 63) == SeccompBPF.retAllow)

    // x86_64 loopbackOnly allows socket(41)/connect(42) while still blocking ptrace(101)/bpf(321)!
    let loPol: SandboxPolicy = SandboxPolicy.testLoopback
    var bpfX64 = Span<u8>(stack: 128)
    let nX64: usize = SeccompBPF.compileFilter(policy: loPol, isAarch64: false, &bpfX64)
    expect(nX64 == 11)
    expect(SeccompBPF.evalFilter(bpfX64, insnCount: nX64, arch: SeccompBPF.auditArchAmd64, nr: 41) == SeccompBPF.retAllow)
    expect(SeccompBPF.evalFilter(bpfX64, insnCount: nX64, arch: SeccompBPF.auditArchAmd64, nr: 101) == SeccompBPF.retErrnoEperm)
    expect(SeccompBPF.evalFilter(bpfX64, insnCount: nX64, arch: SeccompBPF.auditArchAmd64, nr: 321) == SeccompBPF.retErrnoEperm)
}
