/// Live macOS & cross-target verification suite for `al.std.platform.darwin` (`t960`):
///   1. `AuditToken` + `PeerAuth` (`TASK_AUDIT_TOKEN`, `SecCodeCopyGuestWithAttributes`, `SecCodeCheckValidity`,
///      `SecCodeCopySigningInformation`, hardened-flag mask `0x12300` & fail-closed requirement checks).
///   2. Native `libxpc` (`XpcDict` create/set/get/copy/release with zero leaks under `--sanitize=all --check-leaks`,
///      `DarwinGlobalBlock` / `DarwinBlockDescriptor` C ABI & `_NSConcreteGlobalBlock`, `XpcConnection` peer CS req).
///   3. `SMAppService` (`SMService.daemon(plistName:).status()` provenance-verified & crash-free).
proven mod compiler.tests.t_darwin_peer_auth_xpc_sm

use al.std.platform.darwin

test "1. PeerAuth hardened flag policy and AuditToken accessors" {
    var words = Span<u32>(stack: 8)
    words[0] = 501
    words[1] = 503
    words[2] = 20
    words[3] = 503
    words[4] = 20
    words[5] = 12_345
    words[6] = 100_005
    words[7] = 7
    let tok: AuditToken = AuditToken.fromWords(words)
    expect(!tok.isZero && tok.euid == 503 && tok.egid == 20 && tok.ruid == 503 && tok.rgid == 20)
    expect(tok.pid == 12_345 && tok.auditSessionId == 100_005 && tok.pidVersion == 7)
    expect(AuditToken.zero.isZero)

    let reqMask: u32 = PeerAuth.csHard | PeerAuth.csKill | PeerAuth.csRequireLv | PeerAuth.csRuntime
    expect(reqMask == PeerAuth.requiredHardenedMask && reqMask == 0x0001_2300)
    expect(PeerAuth.hasRequiredHardenedFlags(staticFlags: reqMask, dynamicStatus: reqMask | PeerAuth.csValid))
    expect(!PeerAuth.hasRequiredHardenedFlags(staticFlags: reqMask, dynamicStatus: reqMask))
    expect(!PeerAuth.hasRequiredHardenedFlags(staticFlags: reqMask & ~PeerAuth.csRuntime, dynamicStatus: reqMask | PeerAuth.csValid))
}

test "2. Live macOS PeerAuth.selfAuditToken and fail-closed SecCode verification" {
    let zeroRes: PeerVerifyResult = PeerAuth.verifyAuditToken(token: AuditToken.zero, requirement: "", requireHardenedFlags: false)
    expect(!zeroRes.isValid)
    if Target.os == .macOS {
        expect(zeroRes.error == PeerAuthError.invalidToken)
        let selfTok: AuditToken = PeerAuth.selfAuditToken()
        expect(!selfTok.isZero && selfTok.pid > 0)

        // SecCode lookup on self must succeed when no requirement & no hardened-runtime requirement
        let selfRes: PeerVerifyResult = PeerAuth.verifyAuditToken(token: selfTok, requirement: "", requireHardenedFlags: false)
        expect(selfRes.isValid && selfRes.error == PeerAuthError.none && (selfRes.dynamicStatus & PeerAuth.csValid) != 0)

        // Unmatched code-signing requirement MUST fail closed (validityFailed)
        let badReqRes: PeerVerifyResult = PeerAuth.verifyAuditToken(
            token: selfTok,
            requirement: "identifier \"com.keystone.impossible.peer.99999\"",
            requireHardenedFlags: false
        )
        expect(!badReqRes.isValid && badReqRes.error == PeerAuthError.validityFailed)

        // Syntax-invalid requirement MUST fail closed (invalidRequirement)
        let synErrRes: PeerVerifyResult = PeerAuth.verifyAuditToken(
            token: selfTok,
            requirement: "(((not a valid requirement",
            requireHardenedFlags: false
        )
        expect(!synErrRes.isValid && synErrRes.error == PeerAuthError.invalidRequirement)
    } else {
        expect(zeroRes.error == PeerAuthError.unsupportedPlatform)
    }
}

test "3. Live XpcDict create, set/get string, uint64, data, and linear release with zero leaks" {
    let dict = XpcDict.empty()
    if Target.os == .macOS {
        expect(dict.isValid)
        dict.setString(key: "op", value: "pingStatus")
        dict.setUInt64(key: "seq", value: 0x1234_5678_9ABC_DEF0)
        dict.setData(key: "payload", bytes: b"keystone-xpc-ok")

        expect(dict.getUInt64(key: "seq") == 0x1234_5678_9ABC_DEF0)
        expect(dict.getUInt64(key: "missing") == 0)

        var strBuf = Span<u8>(stack: 32)
        let sLen: usize = dict.copyString(key: "op", into: &strBuf)
        expect(sLen == 10 && strBuf[0] == 'p' && strBuf[9] == 's')

        var dataBuf = Span<u8>(stack: 32)
        let dLen: usize = dict.copyData(key: "payload", into: &dataBuf)
        expect(dLen == 15 && dataBuf[0] == 'k' && dataBuf[14] == 'k')
    } else {
        expect(!dict.isValid)
    }
    dict.release()
}

test "4. Live DarwinGlobalBlock C ABI, _NSConcreteGlobalBlock symbol, and XpcConnection peer CS requirement" {
    let desc = DarwinBlockDescriptor.defaultGlobal
    var descBuf = Span<u64>(stack: 2)
    desc.writeCAbi(into: &descBuf)
    let blk = DarwinGlobalBlock(invokePtr: 0xDEAD_BEEF, descriptorPtr: descBuf.rawPtr as u64)
    var blkBuf = Span<u64>(stack: 4)
    blk.writeCAbi(into: &blkBuf)
    expect(descBuf[0] == 0 && descBuf[1] == 32)
    expect(blkBuf[1] == 0x1000_0000 && blkBuf[2] == 0xDEAD_BEEF && blkBuf[3] == (descBuf.rawPtr as u64))

    if Target.os == .macOS {
        expect(blk.isa != 0 && blkBuf[0] == blk.isa)
        var conn = XpcConnection.createMachService(name: "com.keystone.test.nonexistent.mach")
        expect(conn.isValid)
        // Valid macOS 12+ requirement syntax succeeds (0)
        let rcValid: i32 = conn.setPeerCodeSigningRequirement("anchor apple generic")
        expect(rcValid == 0)
        conn.release()
    } else {
        expect(blk.isa == 0)
    }
}

test "5. Live SMService.daemon provenance lookup and status on nonexistent plist" {
    let svc: SMService = SMService.daemon(plistName: "com.keystone.nonexistent.plist")
    let st: SMStatus = svc.status()
    expect(st == SMStatus.notFound || st == SMStatus.notRegistered)
}
