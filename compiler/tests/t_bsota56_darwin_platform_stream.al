/// End-to-End Cross-Platform Regression Suite — `BSOTA-56 W95-C` (`t1123`):
/// `TextOutputStreamable` (`TextSpanSink` 0-alloc & owned `String` byte-for-byte parity) on
/// `std/platform/darwin/{sysinfo,sm_service,peer_auth}.al` pure value types (`0` leaks, macOS + Linux + Wasm).
proven mod compiler.tests.t_bsota56_darwin_platform_stream

use al.std.platform.darwin.peer_auth
use al.std.platform.darwin.sm_service
use al.std.platform.darwin.sysinfo
use al.std.text.string
use al.std.text.text_stream

test "t1123 #1: DarwinMemoryStats & DarwinCpuTicks TextOutputStreamable parity (valid & invalid, 0 leaks)" {
    let mem = DarwinMemoryStats(
        totalBytes: 16_000, activeBytes: 4_000, inactiveBytes: 2_000,
        wiredBytes: 3_000, compressedBytes: 1_000, freeBytes: 8_000, pageSize: 16_384, valid: true
    )
    var b1 = Span<u8>(stack: 128)
    var s1 = TextSpanSink(buffer: b1)
    expect(mem.write(to: &s1))
    expect(s1.written == b"DarwinMemoryStats(used=8000, free=8000, total=16000, page=16384)")
    expect(mem.toString().utf8 == s1.written)
    expect(DarwinMemoryStats.empty().toString().utf8 == b"DarwinMemoryStats(invalid)")

    let cpu = DarwinCpuTicks(user: 120, system: 45, idle: 835, nice: 0, cpuCount: 10, valid: true)
    var b2 = Span<u8>(stack: 128)
    var s2 = TextSpanSink(buffer: b2)
    expect(cpu.write(to: &s2))
    expect(s2.written == b"DarwinCpuTicks(cpus=10, user=120, system=45, idle=835)")
    expect(cpu.toString().utf8 == s2.written)
    expect(DarwinCpuTicks.empty().toString().utf8 == b"DarwinCpuTicks(invalid)")
}

test "t1123 #2: SMStatus & SMService TextOutputStreamable parity across TextSpanSink & String (0 leaks)" {
    let st: SMStatus = SMStatus.fromRawStatus(1)
    var b1 = Span<u8>(stack: 32)
    var s1 = TextSpanSink(buffer: b1)
    expect(st.write(to: &s1) && s1.written == b"enabled" && st.toString().utf8 == s1.written)
    expect(SMStatus.requiresApproval.toString().utf8 == b"requiresApproval")

    let svc: SMService = SMService.daemon(plistName: "com.aemi.keystone.plist")
    var b2 = Span<u8>(stack: 64)
    var s2 = TextSpanSink(buffer: b2)
    expect(svc.write(to: &s2))
    expect(s2.written == b"SMService(plist=com.aemi.keystone.plist)" && svc.toString().utf8 == s2.written)
}

test "t1123 #3: PeerIdentity, PeerVerifyResult & PeerAuthError stream safely WITHOUT raw audit token bytes (0 leaks)" {
    let words: Span<u32> = [0xDEAD_BEEF, 501, 20, 501, 20, 4242, 0xCAFE_BABE, 7]
    let tok: AuditToken = AuditToken.fromWords(words)
    let okRes = PeerVerifyResult(
        isValid: true, error: .none, osStatus: 0,
        staticFlags: PeerAuth.requiredHardenedMask,
        dynamicStatus: PeerAuth.requiredHardenedMask | PeerAuth.csValid,
        hasDangerousEntitlement: false
    )
    let id: PeerIdentity = PeerIdentity.from(token: tok, result: okRes)

    var b1 = Span<u8>(stack: 96)
    var s1 = TextSpanSink(buffer: b1)
    expect(id.write(to: &s1))
    expect(s1.written == b"PeerIdentity(pid=4242, euid=501, verified=true)" && id.toString().utf8 == s1.written)

    var b2 = Span<u8>(stack: 128)
    var s2 = TextSpanSink(buffer: b2)
    expect(okRes.write(to: &s2))
    expect(s2.written == b"PeerVerifyResult(valid=true, error=none, flags=0x12300, status=0x12301)")
    expect(okRes.toString().utf8 == s2.written)

    let rej: PeerVerifyResult = PeerVerifyResult.rejected(.missingHardenedFlags, staticFlags: 0x2, dynamicStatus: 0x1)
    expect(rej.toString().utf8 == b"PeerVerifyResult(valid=false, error=missingHardenedFlags, flags=0x2, status=0x1)")
}
