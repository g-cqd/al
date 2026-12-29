/// Kernel-authenticated Darwin peer code-signing verification (`al.std.platform.darwin.peer_auth`).
///
/// Authenticates local IPC peers strictly via immutable 32-byte kernel `audit_token_t` (`AuditToken`)
/// using dynamically-loaded `Security.framework` and `CoreFoundation.framework` (`SecCodeCopyGuestWithAttributes`
/// with `kSecGuestAttributeAudit`, `SecCodeCheckValidity`, and `SecCodeCopySigningInformation` with
/// `kSecCSDynamicInformation`). Eliminates PID-reuse (`CVE-2019-13013`, `CVE-2019-20057`, `CWE-367`)
/// and rejects peers lacking `CS_HARD | CS_KILL | CS_REQUIRE_LV | CS_RUNTIME` or carrying dangerous
/// injection entitlements (`allow-dyld-environment-variables`, `disable-library-validation`, `get-task-allow`).
///
/// ```al
/// let ok: bool = PeerAuth.hasRequiredHardenedFlags(staticFlags: 0x0001_2300, dynamicStatus: 0x0001_2301)
/// let bad: bool = PeerAuth.hasRequiredHardenedFlags(staticFlags: 0x0000_0002, dynamicStatus: 0x0000_0001)
/// expect(ok && !bad)
/// ```
proven mod al.std.platform.darwin.peer_auth

use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

@target(darwin)
extern "C" {
    fun dlopen(_ path: Str, _ mode: i32) -> u64
    fun dlsym(_ handle: u64, _ symbol: u64) -> u64
    fun task_info(_ targetTask: u32, _ flavor: u32, _ taskInfoOut: u64, _ countInOut: u64) -> i32
}

/// Immutable 32-byte Darwin kernel `audit_token_t` (`8 × u32`) identifying a peer process without PID reuse.
pub struct AuditToken: Sendable {
    pub let val0: u32
    pub let val1: u32
    pub let val2: u32
    pub let val3: u32
    pub let val4: u32
    pub let val5: u32
    pub let val6: u32
    pub let val7: u32

    /// Zeroed invalid `AuditToken`.
    pub static var zero: AuditToken {
        AuditToken(val0: 0, val1: 0, val2: 0, val3: 0, val4: 0, val5: 0, val6: 0, val7: 0)
    }

    /// Constructs an `AuditToken` from an 8-word `u32` kernel buffer (`audit_token_t.val[0..8]`).
    pub static fun fromWords(_ words: Span<u32>) -> AuditToken
    spec {
        effects no_alloc, no_recursion
        requires words.count >= 8
    } {
        AuditToken(
            val0: words[0], val1: words[1], val2: words[2], val3: words[3],
            val4: words[4], val5: words[5], val6: words[6], val7: words[7]
        )
    }

    /// Effective user ID (`euid`, word 1 of Darwin `audit_token_t`).
    pub var euid: u32 { self.val1 }
    /// Effective group ID (`egid`, word 2 of Darwin `audit_token_t`).
    pub var egid: u32 { self.val2 }
    /// Real user ID (`ruid`, word 3 of Darwin `audit_token_t`).
    pub var ruid: u32 { self.val3 }
    /// Real group ID (`rgid`, word 4 of Darwin `audit_token_t`).
    pub var rgid: u32 { self.val4 }
    /// Process ID (`pid`, word 5 of Darwin `audit_token_t`, for diagnostics only — never auth).
    pub var pid: i32 { self.val5 as i32 }
    /// Audit session ID (`asid`, word 6 of Darwin `audit_token_t`).
    pub var auditSessionId: u32 { self.val6 }
    /// Kernel PID incarnation version (`pidversion`, word 7 of Darwin `audit_token_t`).
    pub var pidVersion: u32 { self.val7 }

    /// Returns `true` when all 8 words are zero (unpopulated / invalid token).
    pub var isZero: bool {
        (self.val0 | self.val1 | self.val2 | self.val3 | self.val4 | self.val5 | self.val6 | self.val7) == 0
    }

    /// Copies the 8 little-endian `u32` words into `out[0..8]` for passing to `CFDataCreate`.
    pub fun writeWords(into out: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires out.count >= 8
    } {
        out[0] = self.val0
        out[1] = self.val1
        out[2] = self.val2
        out[3] = self.val3
        out[4] = self.val4
        out[5] = self.val5
        out[6] = self.val6
        out[7] = self.val7
    }
}

/// Failure reasons returned by `PeerAuth.verifyAuditToken`.
pub enum PeerAuthError: u32, Error, TextOutputStreamable {
    case none = 0
    case unsupportedPlatform = 1
    case frameworkLoadFailed = 2
    case invalidToken = 3
    case invalidRequirement = 4
    case codeLookupFailed = 5
    case validityFailed = 6
    case signingInfoFailed = 7
    case missingHardenedFlags = 8
    case dangerousEntitlement = 9

    /// Numeric error code implementing `Error`.
    pub fun errorCode() -> i32 { self.rawValue as i32 }

    /// Human-readable error description implementing `Error`.
    pub fun description() -> Str {
        switch self {
            case .none { "peer code signature verified" }
            case .unsupportedPlatform { "Darwin Security.framework peer auth requires macOS" }
            case .frameworkLoadFailed { "failed to load Security.framework or CoreFoundation.framework" }
            case .invalidToken { "audit_token_t is zero or invalid" }
            case .invalidRequirement { "malformed SecRequirement string" }
            case .codeLookupFailed { "SecCodeCopyGuestWithAttributes failed" }
            case .validityFailed { "SecCodeCheckValidity rejected peer requirement" }
            case .signingInfoFailed { "SecCodeCopySigningInformation failed" }
            case .missingHardenedFlags { "peer lacks CS_HARD|CS_KILL|CS_REQUIRE_LV|CS_RUNTIME or CS_VALID" }
            case .dangerousEntitlement { "peer carries forbidden injection or debugging entitlement" }
        }
    }

    /// `TextOutputStreamable`: streams the canonical variant name (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        switch self {
            case .none { TextStreamFmt.writeText(to: &out, b"none") }
            case .unsupportedPlatform { TextStreamFmt.writeText(to: &out, b"unsupportedPlatform") }
            case .frameworkLoadFailed { TextStreamFmt.writeText(to: &out, b"frameworkLoadFailed") }
            case .invalidToken { TextStreamFmt.writeText(to: &out, b"invalidToken") }
            case .invalidRequirement { TextStreamFmt.writeText(to: &out, b"invalidRequirement") }
            case .codeLookupFailed { TextStreamFmt.writeText(to: &out, b"codeLookupFailed") }
            case .validityFailed { TextStreamFmt.writeText(to: &out, b"validityFailed") }
            case .signingInfoFailed { TextStreamFmt.writeText(to: &out, b"signingInfoFailed") }
            case .missingHardenedFlags { TextStreamFmt.writeText(to: &out, b"missingHardenedFlags") }
            case .dangerousEntitlement { TextStreamFmt.writeText(to: &out, b"dangerousEntitlement") }
        }
    }

    /// Formats this error variant into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 32)
        _ = self.write(to: &s)
        s
    }
}

/// Public non-secret peer identity summary (strictly PID, EUID & verified verdict — NEVER raw audit token bytes).
pub struct PeerIdentity: Equatable, TextOutputStreamable, Sendable {
    /// Public process ID for diagnostics only (never used for authorization).
    pub let pid: i32
    /// Effective user ID of the peer process.
    pub let euid: u32
    /// `true` iff code-signing verification succeeded with required hardened flags.
    pub let verified: bool

    /// Projects non-secret public diagnostic fields from `(token, result)` without exposing raw audit token words.
    pub static fun from(token: AuditToken, result: PeerVerifyResult) -> PeerIdentity
    spec { effects no_alloc, no_recursion } {
        PeerIdentity(pid: token.pid, euid: token.euid, verified: result.isValid)
    }

    /// `TextOutputStreamable`: streams `"PeerIdentity(pid=<p>, euid=<u>, verified=<true|false>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"PeerIdentity(pid=")
            && TextStreamFmt.writeI64(to: &out, self.pid as i64)
            && TextStreamFmt.writeText(to: &out, b", euid=")
            && TextStreamFmt.writeU64(to: &out, self.euid as u64)
            && TextStreamFmt.writeText(to: &out, self.verified ? b", verified=true)" : b", verified=false)")
    }

    /// Formats this public peer identity into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// Structured outcome of `PeerAuth.verifyAuditToken`.
pub struct PeerVerifyResult: Equatable, TextOutputStreamable, Sendable {
    pub let isValid: bool
    pub let error: PeerAuthError
    pub let osStatus: i32
    pub let staticFlags: u32
    pub let dynamicStatus: u32
    pub let hasDangerousEntitlement: bool

    /// Constructs a rejected `PeerVerifyResult` preserving diagnostic status and flags.
    pub static fun rejected(
        _ err: PeerAuthError,
        osStatus: i32 = 0,
        staticFlags: u32 = 0,
        dynamicStatus: u32 = 0,
        hasDangerousEntitlement: bool = false
    ) -> PeerVerifyResult {
        PeerVerifyResult(
            isValid: false, error: err, osStatus: osStatus,
            staticFlags: staticFlags, dynamicStatus: dynamicStatus,
            hasDangerousEntitlement: hasDangerousEntitlement
        )
    }

    /// `TextOutputStreamable`: streams `"PeerVerifyResult(valid=<b?>, error=<e>, flags=0x<hex>, status=0x<hex>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, self.isValid ? b"PeerVerifyResult(valid=true, error=" : b"PeerVerifyResult(valid=false, error=")
            && self.error.write(to: &out)
            && TextStreamFmt.writeText(to: &out, b", flags=0x")
            && TextStreamFmt.writeHex(to: &out, self.staticFlags as u64)
            && TextStreamFmt.writeText(to: &out, b", status=0x")
            && TextStreamFmt.writeHex(to: &out, self.dynamicStatus as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this verification verdict into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }
}

/// Kernel `audit_token_t` + `Security.framework` code-signing verifier.
pub struct PeerAuth: Sendable {
    /// Dynamic valid code signature flag (`CS_VALID = 0x1`).
    pub static var csValid: u32 { 0x0000_0001 }
    /// Refuses invalid pages (`CS_HARD = 0x100`).
    pub static var csHard: u32 { 0x0000_0100 }
    /// Terminates process on code-signing violation (`CS_KILL = 0x200`).
    pub static var csKill: u32 { 0x0000_0200 }
    /// Enforces Apple Library Validation (`CS_REQUIRE_LV = 0x2000`).
    pub static var csRequireLv: u32 { 0x0000_2000 }
    /// Enforces macOS Hardened Runtime (`CS_RUNTIME = 0x10000`).
    pub static var csRuntime: u32 { 0x0001_0000 }
    /// Combined mandatory hardened mask: `CS_HARD | CS_KILL | CS_REQUIRE_LV | CS_RUNTIME` (`0x12300`).
    pub static var requiredHardenedMask: u32 { 0x0001_2300 }

    /// Pure policy predicate verifying dynamic validity (`CS_VALID`) and all 4 hardened flags on both static and dynamic status words.
    pub static fun hasRequiredHardenedFlags(staticFlags: u32, dynamicStatus: u32) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        let mask: u32 = PeerAuth.requiredHardenedMask
        (dynamicStatus & PeerAuth.csValid) != 0 && (staticFlags & mask) == mask && (dynamicStatus & mask) == mask
    }

    private static fun sym(_ handle: u64, _ name: Str) -> u64 spec { effects unsafe } {
        switch Target.os {
            case .macOS { dlsym(handle, name as u64) }
            default { 0 }
        }
    }

    /// Queries the kernel `TASK_AUDIT_TOKEN` (`15`) for the current process (`AuditToken.zero` on non-macOS).
    pub static fun selfAuditToken() -> AuditToken {
        switch Target.os {
            case .macOS {
                let portAddr: u64 = unsafe { PeerAuth.sym(0xFFFF_FFFF_FFFF_FFFE, "mach_task_self_") }
                if portAddr == 0 { return AuditToken.zero }
                let taskPort: u32 = unsafe { (portAddr as *u32)[0] }
                var words = Span<u32>(stack: 8)
                var count = Span<u32>(stack: 1)
                count[0] = 8
                let rc: i32 = unsafe { task_info(taskPort, 15, words.rawPtr as u64, count.rawPtr as u64) }
                if rc != 0 || count[0] < 8 { return AuditToken.zero }
                AuditToken.fromWords(words)
            }
            default { AuditToken.zero }
        }
    }

    private static fun loadSymbols(syms: inout Span<u64>) -> bool spec { effects unsafe } {
        switch Target.os {
            case .macOS {
                let sec: u64 = dlopen("/System/Library/Frameworks/Security.framework/Security", 5)
                let cf: u64 = dlopen("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation", 5)
                if sec == 0 || cf == 0 { return false }
                syms[0] = PeerAuth.sym(sec, "SecCodeCopyGuestWithAttributes")
                syms[1] = PeerAuth.sym(sec, "SecCodeCopySigningInformation")
                syms[2] = PeerAuth.sym(sec, "SecCodeCheckValidity")
                syms[3] = PeerAuth.sym(sec, "SecRequirementCreateWithString")
                let kAuditP: u64 = PeerAuth.sym(sec, "kSecGuestAttributeAudit")
                let kFlagsP: u64 = PeerAuth.sym(sec, "kSecCodeInfoFlags")
                let kStatP: u64 = PeerAuth.sym(sec, "kSecCodeInfoStatus")
                let kEntP: u64 = PeerAuth.sym(sec, "kSecCodeInfoEntitlementsDict")
                if kAuditP == 0 || kFlagsP == 0 || kStatP == 0 || kEntP == 0 { return false }
                syms[4] = (kAuditP as *u64)[0]
                syms[5] = (kFlagsP as *u64)[0]
                syms[6] = (kStatP as *u64)[0]
                syms[7] = (kEntP as *u64)[0]
                syms[8] = PeerAuth.sym(cf, "CFDataCreate")
                syms[9] = PeerAuth.sym(cf, "CFStringCreateWithCString")
                syms[10] = PeerAuth.sym(cf, "CFDictionaryCreate")
                syms[11] = PeerAuth.sym(cf, "CFDictionaryGetValue")
                syms[12] = PeerAuth.sym(cf, "CFNumberGetValue")
                syms[13] = PeerAuth.sym(cf, "CFBooleanGetValue")
                syms[14] = PeerAuth.sym(cf, "CFBooleanGetTypeID")
                syms[15] = PeerAuth.sym(cf, "CFGetTypeID")
                syms[16] = PeerAuth.sym(cf, "CFRelease")
                syms[17] = PeerAuth.sym(cf, "kCFTypeDictionaryKeyCallBacks")
                syms[18] = PeerAuth.sym(cf, "kCFTypeDictionaryValueCallBacks")
                for i in 0..19 {
                    if syms[i] == 0 { return false }
                }
                true
            }
            default { false }
        }
    }

    private static fun cfReleaseIfNonNull(_ syms: Span<u64>, _ ref: u64) spec { effects unsafe } {
        if ref != 0 {
            let _r: u64 = UnsafeRawBuffer.call1(syms[16] as Str, ref)
        }
    }

    private static fun readDictU32(_ syms: Span<u64>, dict: u64, key: u64) -> u32 spec { effects unsafe } {
        let numRef: u64 = UnsafeRawBuffer.call2(syms[11] as Str, dict, key)
        if numRef == 0 { return 0 }
        var val = Span<i64>(stack: 1)
        val[0] = 0
        // kCFNumberSInt64Type = 4
        let ok: u64 = UnsafeRawBuffer.call3(syms[12] as Str, numRef, 4, val.rawPtr as u64)
        (ok & 0xFF) != 0 ? (val[0] as u32) : 0
    }

    private static fun hasTrueEntitlement(_ syms: Span<u64>, entDict: u64, keyName: Str) -> bool spec { effects unsafe } {
        if entDict == 0 { return false }
        // kCFStringEncodingUTF8 = 0x0800_0100
        let kStr: u64 = UnsafeRawBuffer.call3(syms[9] as Str, 0, keyName as u64, 0x0800_0100)
        if kStr == 0 { return false }
        let valRef: u64 = UnsafeRawBuffer.call2(syms[11] as Str, entDict, kStr)
        PeerAuth.cfReleaseIfNonNull(syms, kStr)
        if valRef == 0 { return false }
        let boolTy: u64 = UnsafeRawBuffer.call0(syms[14] as Str)
        let valTy: u64 = UnsafeRawBuffer.call1(syms[15] as Str, valRef)
        if valTy != boolTy { return false }
        (UnsafeRawBuffer.call1(syms[13] as Str, valRef) & 0xFF) != 0
    }

    private static fun checkDangerousEntitlements(_ syms: Span<u64>, infoDict: u64) -> bool spec { effects unsafe } {
        let entDict: u64 = UnsafeRawBuffer.call2(syms[11] as Str, infoDict, syms[7])
        if entDict == 0 { return false }
        PeerAuth.hasTrueEntitlement(syms, entDict: entDict, keyName: "com.apple.security.cs.allow-dyld-environment-variables")
            || PeerAuth.hasTrueEntitlement(syms, entDict: entDict, keyName: "com.apple.security.cs.disable-library-validation")
            || PeerAuth.hasTrueEntitlement(syms, entDict: entDict, keyName: "com.apple.security.get-task-allow")
            || PeerAuth.hasTrueEntitlement(syms, entDict: entDict, keyName: "get-task-allow")
    }

    private static fun checkRequirement(_ syms: Span<u64>, codeRef: u64, requirement: Str, outStatus: inout Span<i32>) -> PeerAuthError
    spec { effects unsafe } {
        if (requirement as *u8)[0] == 0 { return .none }
        let reqStr: u64 = UnsafeRawBuffer.call3(syms[9] as Str, 0, requirement as u64, 0x0800_0100)
        if reqStr == 0 { return .invalidRequirement }
        var reqOut = Span<u64>(stack: 1)
        reqOut[0] = 0
        let stCreate = (UnsafeRawBuffer.call3(syms[3] as Str, reqStr, 0, reqOut.rawPtr as u64) & 0xFFFF_FFFF) as i32
        PeerAuth.cfReleaseIfNonNull(syms, reqStr)
        if stCreate != 0 || reqOut[0] == 0 {
            outStatus[0] = stCreate
            return .invalidRequirement
        }
        let stValid = (UnsafeRawBuffer.call3(syms[2] as Str, codeRef, 0, reqOut[0]) & 0xFFFF_FFFF) as i32
        PeerAuth.cfReleaseIfNonNull(syms, reqOut[0])
        if stValid != 0 {
            outStatus[0] = stValid
            return .validityFailed
        }
        .none
    }

    private static fun copyGuestCode(_ syms: Span<u64>, token: AuditToken, outCode: inout Span<u64>) -> i32
    spec { effects unsafe } {
        var words = Span<u32>(stack: 8)
        token.writeWords(into: &words)
        let tokData: u64 = UnsafeRawBuffer.call3(syms[8] as Str, 0, words.rawPtr as u64, 32)
        if tokData == 0 { return -1 }
        var keys = Span<u64>(stack: 1)
        var vals = Span<u64>(stack: 1)
        keys[0] = syms[4]
        vals[0] = tokData
        let attrs: u64 = UnsafeRawBuffer.call6(syms[10] as Str, 0, keys.rawPtr as u64, vals.rawPtr as u64, 1, syms[17], syms[18])
        if attrs == 0 {
            PeerAuth.cfReleaseIfNonNull(syms, tokData)
            return -1
        }
        outCode[0] = 0
        let st = (UnsafeRawBuffer.call4(syms[0] as Str, 0, attrs, 0, outCode.rawPtr as u64) & 0xFFFF_FFFF) as i32
        PeerAuth.cfReleaseIfNonNull(syms, attrs)
        PeerAuth.cfReleaseIfNonNull(syms, tokData)
        st
    }

    private static fun verifyMacOS(token: AuditToken, requirement: Str, requireHardenedFlags: bool) -> PeerVerifyResult
    spec { effects unsafe } {
        var syms = Span<u64>(stack: 19)
        if !PeerAuth.loadSymbols(&syms) { return PeerVerifyResult.rejected(.frameworkLoadFailed) }
        var codeOut = Span<u64>(stack: 1)
        let stGuest: i32 = PeerAuth.copyGuestCode(syms, token: token, outCode: &codeOut)
        if stGuest != 0 || codeOut[0] == 0 {
            return PeerVerifyResult.rejected(.codeLookupFailed, osStatus: stGuest)
        }
        var reqSt = Span<i32>(stack: 1)
        reqSt[0] = 0
        let reqErr: PeerAuthError = PeerAuth.checkRequirement(syms, codeRef: codeOut[0], requirement: requirement, outStatus: &reqSt)
        if reqErr != .none {
            PeerAuth.cfReleaseIfNonNull(syms, codeOut[0])
            return PeerVerifyResult.rejected(reqErr, osStatus: reqSt[0])
        }
        // kSecCSSigningInformation (2) | kSecCSDynamicInformation (8) = 10
        var infoOut = Span<u64>(stack: 1)
        infoOut[0] = 0
        let stInfo = (UnsafeRawBuffer.call3(syms[1] as Str, codeOut[0], 10, infoOut.rawPtr as u64) & 0xFFFF_FFFF) as i32
        PeerAuth.cfReleaseIfNonNull(syms, codeOut[0])
        if stInfo != 0 || infoOut[0] == 0 {
            return PeerVerifyResult.rejected(.signingInfoFailed, osStatus: stInfo)
        }
        let sFlags: u32 = PeerAuth.readDictU32(syms, dict: infoOut[0], key: syms[5])
        let dStat: u32 = PeerAuth.readDictU32(syms, dict: infoOut[0], key: syms[6])
        let badEnt: bool = PeerAuth.checkDangerousEntitlements(syms, infoDict: infoOut[0])
        PeerAuth.cfReleaseIfNonNull(syms, infoOut[0])
        if requireHardenedFlags && !PeerAuth.hasRequiredHardenedFlags(staticFlags: sFlags, dynamicStatus: dStat) {
            return PeerVerifyResult.rejected(.missingHardenedFlags, staticFlags: sFlags, dynamicStatus: dStat, hasDangerousEntitlement: badEnt)
        }
        if requireHardenedFlags && badEnt {
            return PeerVerifyResult.rejected(.dangerousEntitlement, staticFlags: sFlags, dynamicStatus: dStat, hasDangerousEntitlement: true)
        }
        PeerVerifyResult(isValid: true, error: .none, osStatus: 0, staticFlags: sFlags, dynamicStatus: dStat, hasDangerousEntitlement: badEnt)
    }

    /// Verifies a peer's immutable kernel `AuditToken` against an optional `SecRequirement` string and hardened runtime flags.
    pub static fun verifyAuditToken(
        token: AuditToken,
        requirement: Str,
        requireHardenedFlags: bool = true
    ) -> PeerVerifyResult {
        switch Target.os {
            case .macOS {
                if token.isZero { return PeerVerifyResult.rejected(.invalidToken) }
                unsafe { PeerAuth.verifyMacOS(token: token, requirement: requirement, requireHardenedFlags: requireHardenedFlags) }
            }
            default { PeerVerifyResult.rejected(.unsupportedPlatform) }
        }
    }
}

suite "PeerAuth AuditToken & hardened-flag policy" {
    test "hasRequiredHardenedFlags enforces CS_VALID and CS_HARD|CS_KILL|CS_REQUIRE_LV|CS_RUNTIME" {
        let full: u32 = PeerAuth.requiredHardenedMask
        expect(full == 0x0001_2300)
        expect(PeerAuth.hasRequiredHardenedFlags(staticFlags: full, dynamicStatus: full | 1))
        expect(!PeerAuth.hasRequiredHardenedFlags(staticFlags: full, dynamicStatus: full))
        expect(!PeerAuth.hasRequiredHardenedFlags(staticFlags: full & ~PeerAuth.csHard, dynamicStatus: full | 1))
        expect(!PeerAuth.hasRequiredHardenedFlags(staticFlags: full, dynamicStatus: (full & ~PeerAuth.csRequireLv) | 1))
    }
}
