/// End-to-End Regression Suite — `BSOTA-56 W89-C` (`t1092`):
/// `TextOutputStream` Streaming (`TextSpanSink` 0-alloc & owned `String` parity + escaping + fail-closed checks)
/// on `std/tools/{pkg_manifest,pkg_lock,pkg_sbom}.al` (`0` leaks).
proven mod compiler.tests.t_bsota56_tools_pkg_stream

use al.std.encoding.json.json
use al.std.text.string
use al.std.text.text_stream
use al.std.tools.pkg
use al.std.tools.pkg_lock
use al.std.tools.pkg_manifest
use al.std.tools.pkg_sbom

test "t1092 #1: PkgManifest writeToml / writeSummary parity across TextSpanSink & String + TOML escaping (0 leaks)" {
    let ver = SemVer(major: 2, minor: 5, patch: 1)
    var tomlBuf = Span<u8>(stack: 128)
    var tomlSink = TextSpanSink(buffer: tomlBuf)
    expect(PkgManifest.writeToml(to: &tomlSink, name: b"my-app", version: ver))
    let tomlStr: String = PkgManifest.toTomlString(name: b"my-app", version: ver)
    expect(tomlSink.written == b"[package]\nname = \"my-app\"\nversion = \"2.5.1\"\n")
    expect(tomlStr.utf8 == tomlSink.written)

    // Round-trip emitted TOML back through PkgManifest.parseSummary + stream summary
    let parsed: PackageManifestSummary = PkgManifest.parseSummary(tomlSink.written, length: tomlSink.written.count)
    expect(parsed.valid && parsed.version.major == 2 && parsed.version.minor == 5 && parsed.version.patch == 1)
    var sumBuf = Span<u8>(stack: 64)
    var sumSink = TextSpanSink(buffer: sumBuf)
    expect(PkgManifest.writeSummary(to: &sumSink, tomlSink.written, parsed))
    let sumStr: String = PkgManifest.summaryToString(tomlSink.written, parsed)
    expect(sumSink.written == b"my-app@2.5.1 (deps=0)" && sumStr.utf8 == sumSink.written)

    // Escaping quotes & backslashes in TOML strings
    var escBuf = Span<u8>(stack: 128)
    var escSink = TextSpanSink(buffer: escBuf)
    expect(PkgManifest.writeToml(to: &escSink, name: b"a\"b\\c", version: ver))
    expect(escSink.written == b"[package]\nname = \"a\\\"b\\\\c\"\nversion = \"2.5.1\"\n")
}

test "t1092 #2: PkgLock writeLock byte-for-byte parity with writeLockfile, String & verifyIntegrity (0 leaks)" {
    let pool: Span<u8> = b"al-json0123456789abcdefal-httpfedcba9876543210"
    var pkgs = Span<ResolvedPackage>(stack: 2)
    pkgs[0] = ResolvedPackage(nameStart: 0, nameLen: 7, version: SemVer(major: 1, minor: 2, patch: 3), shaStart: 7, shaLen: 16)
    pkgs[1] = ResolvedPackage(nameStart: 23, nameLen: 7, version: SemVer(major: 0, minor: 9, patch: 1), shaStart: 30, shaLen: 16)

    var refBuf = Span<u8>(stack: 512)
    let refLen: usize = PkgLock.writeLockfile(pool, pkgs, pkgCount: 2, &refBuf)
    var sinkBuf = Span<u8>(stack: 512)
    var sink = TextSpanSink(buffer: sinkBuf)
    expect(PkgLock.writeLock(to: &sink, pool, pkgs, pkgCount: 2))
    let lockStr: String = PkgLock.toLockString(pool, pkgs, pkgCount: 2)

    expect(sink.written.count == refLen && sink.written == refBuf[0..refLen])
    expect(lockStr.utf8 == sink.written)
    expect(PkgLock.verifyIntegrity(sink.written, lockLen: sink.written.count, pool, pkgs, expectedCount: 2) == LockVerifyStatus.ok)

    // Injection / bad package name fails closed
    let badPool: Span<u8> = b"bad]name0123456789abcdef"
    var badPkgs = Span<ResolvedPackage>(stack: 1)
    badPkgs[0] = ResolvedPackage(nameStart: 0, nameLen: 8, version: SemVer(major: 1, minor: 0, patch: 0), shaStart: 8, shaLen: 16)
    var failBuf = Span<u8>(stack: 128)
    var failSink = TextSpanSink(buffer: failBuf)
    expect(!PkgLock.writeLock(to: &failSink, badPool, badPkgs, pkgCount: 1))
}

test "t1092 #3: PackageSBOM writeSbom byte-for-byte parity with writeCycloneDX, JSON escaping & valid JSON (0 leaks)" {
    let pool: Span<u8> = b"al-jsondeadbeefal-net"
    var pkgs = Span<ResolvedPackage>(stack: 2)
    pkgs[0] = ResolvedPackage(nameStart: 0, nameLen: 7, version: SemVer(major: 1, minor: 2, patch: 3), shaStart: 7, shaLen: 8)
    pkgs[1] = ResolvedPackage(nameStart: 15, nameLen: 6, version: SemVer(major: 0, minor: 4, patch: 0), shaStart: 0, shaLen: 0)

    var refBuf = Span<u8>(stack: 512)
    let refLen: usize = PackageSBOM.writeCycloneDX(pool, pkgs, pkgCount: 2, &refBuf)
    var sinkBuf = Span<u8>(stack: 512)
    var sink = TextSpanSink(buffer: sinkBuf)
    expect(PackageSBOM.writeSbom(to: &sink, pool, pkgs, pkgCount: 2))
    let sbomStr: String = PackageSBOM.toSbomString(pool, pkgs, pkgCount: 2)

    expect(sink.written.count == refLen && sink.written == refBuf[0..refLen])
    expect(sbomStr.utf8 == sink.written)
    var tape = Span<u64>(stack: 128)
    var stack = Span<u32>(stack: 32)
    expect(JSONTape.parse(sink.written, &tape, &stack) != 0xFFFF_FFFF_FFFF_FFFF)
    expect(JSONTape.member(sink.written, tape, object: 0, key: b"bomFormat") != 0xFFFF_FFFF_FFFF_FFFF)

    // JSON escaping for quotes/backslashes/newlines produces strictly valid JSON!
    let escPool: Span<u8> = b"pkg\"x\\y\nz01234567"
    var escPkgs = Span<ResolvedPackage>(stack: 1)
    escPkgs[0] = ResolvedPackage(nameStart: 0, nameLen: 9, version: SemVer(major: 1, minor: 0, patch: 0), shaStart: 9, shaLen: 8)
    var escBuf = Span<u8>(stack: 512)
    var escSink = TextSpanSink(buffer: escBuf)
    expect(PackageSBOM.writeSbom(to: &escSink, escPool, escPkgs, pkgCount: 1))
    expect(JSONTape.parse(escSink.written, &tape, &stack) != 0xFFFF_FFFF_FFFF_FFFF)
}
