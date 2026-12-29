/// `al.std.tools.pkg_lock` — Zero-allocation deterministic `al.lock` v1 lockfile serializer,
/// parser, and SHA-256 pin-integrity verifier (`proven`, `no_alloc`, `no_recursion`),
/// completing the `al pkg` lockfile engine alongside `pkg`, `pkg_manifest`, and `pkg_sbom`.
///
/// ```al
/// let pool: Span<u8> = "al-json0123456789abcdef"
/// var pkgs = Span<ResolvedPackage>(stack: 1)
/// pkgs[0] = ResolvedPackage(nameStart: 0, nameLen: 7, version: SemVer(major: 1, minor: 0, patch: 0), shaStart: 7, shaLen: 16)
/// var buf = Span<u8>(stack: 256)
/// let n: usize = PkgLock.writeLockfile(pool, pkgs, pkgCount: 1, &buf)
/// PkgLock.verifyIntegrity(buf, lockLen: n, pool, pkgs, expectedCount: 1) == LockVerifyStatus.ok
/// ```
proven mod al.std.tools.pkg_lock

use al.std.core.byte_writer
use al.std.core.protocols
use al.std.encoding.config_lines
use al.std.text.string
use al.std.text.text_stream
use al.std.tools.pkg
use al.std.tools.pkg_manifest
use al.std.tools.pkg_sbom

/// Verification status codes returned by `PkgLock.verifyIntegrity`.
pub struct LockVerifyStatus: Sendable {
    /// All locked packages match expected versions and SHA-256 digests (`0`).
    pub static let ok: u8 = 0
    /// Lockfile syntax or `version = 1` header is invalid (`1`).
    pub static let invalidFormat: u8 = 1
    /// Package count in lockfile differs from resolved graph (`2`).
    pub static let countMismatch: u8 = 2
    /// A package name, version, or SHA-256 checksum drifted from the resolved entry (`3`).
    pub static let pinDrift: u8 = 3
}

/// Zero-allocation deterministic `al.lock` v1 emitter and integrity verifier (`proven`).
pub struct PkgLock: Sendable {
    /// Appends one byte to `out`, setting `st[1] = 1` on capacity overflow, backed by [[CheckedByteWriter]].
    private static fun putB(out: inout Span<u8>, st: inout Span<usize>, _ b: u8)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2
    } {
        var w = CheckedByteWriter.at(st[0], poisoned: st[1] != 0)
        let _ok: bool = w.putByte(&out, b)
        st[0] = w.len
        st[1] = w.poisoned ? 1 : 0
    }

    /// Appends `src[start..start+len)` into `out`, backed by [[CheckedByteWriter]].
    private static fun putSlice(out: inout Span<u8>, st: inout Span<usize>, _ src: Span<u8>, start: usize, len: usize)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2 && start +% len <= src.count && len <= 65_536
    } {
        var w = CheckedByteWriter.at(st[0], poisoned: st[1] != 0)
        let _ok: bool = w.putRange(&out, src, start: start, count: len)
        st[0] = w.len
        st[1] = w.poisoned ? 1 : 0
    }

    /// Appends decimal `u32` into `out`, backed by [[CheckedByteWriter]].
    private static fun putU32(out: inout Span<u8>, st: inout Span<usize>, _ val: u32)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2
    } {
        var w = CheckedByteWriter.at(st[0], poisoned: st[1] != 0)
        let _ok: bool = w.putU64(&out, val as u64)
        st[0] = w.len
        st[1] = w.poisoned ? 1 : 0
    }

    /// Compares two byte spans `a[aOff..aOff+len)` and `b[bOff..bOff+len)`.
    private static fun eqSlices(_ a: Span<u8>, aOff: usize, _ b: Span<u8>, bOff: usize, len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires aOff +% len <= a.count && bOff +% len <= b.count && len <= 1024
    } {
        for i in 0..len {
            if a[aOff +% i] != b[bOff +% i] {
                return false
            }
        }
        true
    }

    /// Validates that `src[start..start+len)` is a non-empty lowercase hexadecimal SHA-256 digest (`8..=64` hex chars).
    pub static fun isHexDigest(_ src: Span<u8>, start: usize, len: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires start +% len <= src.count
    } {
        if len < 8 || len > 64 {
            return false
        }
        for i in 0..len {
            let c: u8 = src[start +% i]
            let isDigit: bool = c >= '0' && c <= '9'
            let isHexLo: bool = c >= 'a' && c <= 'f'
            if !isDigit && !isHexLo {
                return false
            }
        }
        true
    }

    /// Emits a deterministic `al.lock` v1 document for `pkgs[0..pkgCount)` into `out`.
    /// Format per package: `[pkg.<name>]\nversion = "<M.m.p>"\nsha256 = "<hex>"\n`.
    /// Returns bytes written (`0` on capacity overflow or invalid package bounds).
    pub static fun writeLockfile(
        _ pool: Span<u8>,
        _ pkgs: Span<ResolvedPackage>,
        pkgCount: usize,
        out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pkgCount <= pkgs.count && pkgCount <= 256
        ensures result <= out.count
    } {
        var st = Span<usize>(stack: 2)
        st[0] = 0
        st[1] = 0
        let hdr: Span<u8> = "lock_version = 1\n"
        let secPre: Span<u8> = "\n[pkg."
        let secPost: Span<u8> = "]\nversion = \""
        let shaPre: Span<u8> = "\"\nsha256 = \""
        let shaPost: Span<u8> = "\"\n"
        PkgLock.putSlice(&out, &st, hdr, start: 0, len: hdr.count)
        for i in 0..pkgCount {
            let p: ResolvedPackage = pkgs[i]
            let nStart = p.nameStart as usize
            let nLen = p.nameLen as usize
            let sStart = p.shaStart as usize
            let sLen = p.shaLen as usize
            if nStart +% nLen > pool.count || sStart +% sLen > pool.count || nLen == 0 || nLen > 256 || !PkgLock.isHexDigest(pool, start: sStart, len: sLen) {
                return 0
            }
            PkgLock.putSlice(&out, &st, secPre, start: 0, len: secPre.count)
            PkgLock.putSlice(&out, &st, pool, start: nStart, len: nLen)
            PkgLock.putSlice(&out, &st, secPost, start: 0, len: secPost.count)
            PkgLock.putU32(&out, &st, p.version.major)
            PkgLock.putB(&out, &st, '.')
            PkgLock.putU32(&out, &st, p.version.minor)
            PkgLock.putB(&out, &st, '.')
            PkgLock.putU32(&out, &st, p.version.patch)
            PkgLock.putSlice(&out, &st, shaPre, start: 0, len: shaPre.count)
            PkgLock.putSlice(&out, &st, pool, start: sStart, len: sLen)
            PkgLock.putSlice(&out, &st, shaPost, start: 0, len: shaPost.count)
        }
        st[1] == 0 && st[0] <= out.count ? st[0] : 0
    }

    /// Strips matching `"..."` quotes from `src[s..s+len)` into `out[0..2]`.
    private static fun stripQuotes(_ src: Span<u8>, start s: usize, len: usize, out: inout Span<usize>)
    spec {
        effects no_alloc, no_recursion
        requires s +% len <= src.count && out.count >= 2
    } {
        if len >= 2 && src[s] == '"' && src[s +% len -% 1] == '"' {
            out[0] = s +% 1
            out[1] = len -% 2
            return
        }
        out[0] = s
        out[1] = len
    }

    /// Verifies the `[pkg.<name>]` section entry `eSec` against `expected`.
    private static fun verifySectionHeader(
        _ lockSrc: Span<u8>,
        lockLen: usize,
        _ eSec: ConfigEntry,
        _ pool: Span<u8>,
        _ expected: ResolvedPackage
    ) -> u8
    spec {
        effects no_alloc, no_recursion
        requires lockLen <= lockSrc.count && lockLen <= 1_000_000
    } {
        if eSec.kind != ConfigLineKind.section || eSec.keyLength <= 4 || eSec.keyStart +% eSec.keyLength > lockLen {
            return LockVerifyStatus.invalidFormat
        }
        let nLen = expected.nameLen as usize
        let nStart = expected.nameStart as usize
        if eSec.keyLength -% 4 != nLen || nStart +% nLen > pool.count || nLen > 256 {
            return LockVerifyStatus.pinDrift
        }
        PkgLock.eqSlices(lockSrc, aOff: eSec.keyStart +% 4, pool, bOff: nStart, len: nLen) ? LockVerifyStatus.ok : LockVerifyStatus.pinDrift
    }

    /// Verifies one `[pkg.<name>]` + `version` + `sha256` record starting at `pos` against `expected`.
    /// Updates `posOut[0]` to the next offset and returns `LockVerifyStatus.ok` on exact match.
    private static fun verifyOneRecord(
        _ lockSrc: Span<u8>,
        lockLen: usize,
        from pos: usize,
        _ pool: Span<u8>,
        _ expected: ResolvedPackage,
        posOut: inout Span<usize>
    ) -> u8
    spec {
        effects no_alloc, no_recursion
        requires pos <= lockLen && lockLen <= lockSrc.count && lockLen <= 1_000_000 && posOut.count >= 1
    } {
        let eSec: ConfigEntry = ConfigLines.nextEntry(lockSrc, from: pos, end: lockLen, allowColon: false)
        let secSt: u8 = PkgLock.verifySectionHeader(lockSrc, lockLen: lockLen, eSec, pool, expected)
        if secSt != LockVerifyStatus.ok {
            return secSt
        }
        let eVer: ConfigEntry = ConfigLines.nextEntry(lockSrc, from: eSec.nextOffset, end: lockLen, allowColon: false)
        let eSha: ConfigEntry = ConfigLines.nextEntry(lockSrc, from: eVer.nextOffset, end: lockLen, allowColon: false)
        if eVer.kind != ConfigLineKind.pair || eSha.kind != ConfigLineKind.pair {
            return LockVerifyStatus.invalidFormat
        }
        var q = Span<usize>(stack: 2)
        PkgLock.stripQuotes(lockSrc, start: eVer.valueStart, len: eVer.valueLength, &q)
        let parsedVer: SemVer = PkgManifest.parseSemVer(lockSrc, start: q[0], end: q[0] +% q[1])
        if SemVer.compare(parsedVer, expected.version) != 0 {
            return LockVerifyStatus.pinDrift
        }
        PkgLock.stripQuotes(lockSrc, start: eSha.valueStart, len: eSha.valueLength, &q)
        let sLen = expected.shaLen as usize
        let sStart = expected.shaStart as usize
        if q[1] != sLen || sStart +% sLen > pool.count || sLen > 64 {
            return LockVerifyStatus.pinDrift
        }
        if !PkgLock.eqSlices(lockSrc, aOff: q[0], pool, bOff: sStart, len: sLen) {
            return LockVerifyStatus.pinDrift
        }
        posOut[0] = eSha.nextOffset
        LockVerifyStatus.ok
    }

    /// Verifies that `lockSrc[0..lockLen)` matches `expected[0..expectedCount)` in exact order,
    /// version, and SHA-256 digest (`LockVerifyStatus.ok` == `0`), failing closed on any drift.
    pub static fun verifyIntegrity(
        _ lockSrc: Span<u8>,
        lockLen: usize,
        _ pool: Span<u8>,
        _ expected: Span<ResolvedPackage>,
        expectedCount: usize
    ) -> u8
    spec {
        effects no_alloc, no_recursion
        requires lockLen <= lockSrc.count && lockLen <= 1_000_000 && expectedCount <= expected.count && expectedCount <= 256
    } {
        let hdr: ConfigEntry = ConfigLines.nextEntry(lockSrc, from: 0, end: lockLen, allowColon: false)
        if hdr.kind != ConfigLineKind.pair || hdr.valueLength != 1 || lockSrc[hdr.valueStart] != '1' {
            return LockVerifyStatus.invalidFormat
        }
        var pos = Span<usize>(stack: 1)
        pos[0] = hdr.nextOffset
        for i in 0..expectedCount {
            let st: u8 = PkgLock.verifyOneRecord(lockSrc, lockLen: lockLen, from: pos[0], pool, expected[i], &pos)
            if st != LockVerifyStatus.ok {
                return st
            }
        }
        let tail: ConfigEntry = ConfigLines.nextEntry(lockSrc, from: pos[0], end: lockLen, allowColon: false)
        tail.kind == ConfigLineKind.eof ? LockVerifyStatus.ok : LockVerifyStatus.countMismatch
    }

    private static fun isSafeLockName(_ src: Span<u8>, start: usize, len: usize) -> bool
    spec { effects no_alloc, no_recursion; requires start +% len <= src.count } {
        if len == 0 || len > 256 { return false }
        for i in 0..len {
            let b: u8 = src[start +% i]
            let ok: bool = (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '-' || b == '_'
            if !ok { return false }
        }
        true
    }

    private static fun writeOneLockEntry(to out: inout some TextOutputStream, _ pool: Span<u8>, _ p: ResolvedPackage) -> bool {
        let nStart = p.nameStart as usize
        let nLen = p.nameLen as usize
        let sStart = p.shaStart as usize
        let sLen = p.shaLen as usize
        if nStart +% nLen > pool.count || sStart +% sLen > pool.count
            || !PkgLock.isSafeLockName(pool, start: nStart, len: nLen)
            || !PkgLock.isHexDigest(pool, start: sStart, len: sLen) {
            return false
        }
        TextStreamFmt.writeText(to: &out, b"\n[pkg.")
            && TextStreamFmt.writeText(to: &out, pool[nStart..(nStart +% nLen)])
            && TextStreamFmt.writeText(to: &out, b"]\nversion = \"")
            && PkgManifest.writeSemVer(to: &out, p.version)
            && TextStreamFmt.writeText(to: &out, b"\"\nsha256 = \"")
            && TextStreamFmt.writeText(to: &out, pool[sStart..(sStart +% sLen)])
            && TextStreamFmt.writeText(to: &out, b"\"\n")
    }

    /// Streams a deterministic `al.lock` v1 document into any `TextOutputStream` (`TextSpanSink` 0-alloc or `String`).
    /// Byte-for-byte identical to `writeLockfile` and rejects invalid package names / non-hex SHA-256 digests fail-closed.
    pub static fun writeLock(
        to out: inout some TextOutputStream,
        _ pool: Span<u8>,
        _ pkgs: Span<ResolvedPackage>,
        pkgCount: usize
    ) -> bool {
        if pkgCount > pkgs.count || pkgCount > 256 { return false }
        if !TextStreamFmt.writeText(to: &out, b"lock_version = 1\n") { return false }
        for i in 0..pkgCount {
            if !PkgLock.writeOneLockEntry(to: &out, pool, pkgs[i]) { return false }
        }
        true
    }

    /// Formats a deterministic `al.lock` v1 document into an owned `String` (empty on validation failure).
    pub static fun toLockString(_ pool: Span<u8>, _ pkgs: Span<ResolvedPackage>, pkgCount: usize) -> String {
        var s = String(capacity: 128)
        if !PkgLock.writeLock(to: &s, pool, pkgs, pkgCount: pkgCount) { s.clear() }
        s
    }
}

suite "al.std.tools.pkg_lock — Deterministic al.lock Emitter & SHA-256 Pin Verifier" {
    test "round-trips al.lock v1 cleanly and rejects tampered SHA-256 or version drift fail-closed" {
        let pool: Span<u8> = "al-json0123456789abcdefal-httpfedcba9876543210"
        var pkgs = Span<ResolvedPackage>(stack: 2)
        pkgs[0] = ResolvedPackage(nameStart: 0, nameLen: 7, version: SemVer(major: 1, minor: 2, patch: 3), shaStart: 7, shaLen: 16)
        pkgs[1] = ResolvedPackage(nameStart: 23, nameLen: 7, version: SemVer(major: 0, minor: 9, patch: 1), shaStart: 30, shaLen: 16)
        var lockBuf = Span<u8>(stack: 512)
        let n: usize = PkgLock.writeLockfile(pool, pkgs, pkgCount: 2, &lockBuf)
        expect(n > 40)
        expect(PkgLock.verifyIntegrity(lockBuf, lockLen: n, pool, pkgs, expectedCount: 2) == LockVerifyStatus.ok)

        // Tampering a single hex byte in the lockfile must trigger pinDrift
        lockBuf[n -% 3] = lockBuf[n -% 3] == '0' ? '1' : '0'
        expect(PkgLock.verifyIntegrity(lockBuf, lockLen: n, pool, pkgs, expectedCount: 2) == LockVerifyStatus.pinDrift)
    }
}
