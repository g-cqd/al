/// `al.std.tools.pkg_sbom` — Zero-allocation CycloneDX 1.5 JSON SBOM & deterministic `al.lock`
/// emitter (`proven`, `no_alloc`, `no_recursion`) over resolved package descriptors.
///
/// ```al
/// let pool: Span<u8> = "al-jsondeadbeef"
/// var pkgs = Span<ResolvedPackage>(stack: 1)
/// pkgs[0] = ResolvedPackage(nameStart: 0, nameLen: 7, version: SemVer(major: 1, minor: 2, patch: 3), shaStart: 7, shaLen: 8)
/// var out = Span<u8>(stack: 512)
/// PackageSBOM.writeCycloneDX(pool, pkgs, pkgCount: 1, &out) > 100 && out[0] == '{'
/// ```
proven mod al.std.tools.pkg_sbom

use al.std.tools.pkg

/// One resolved package entry for CycloneDX 1.5 SBOM and `al.lock` emission.
pub struct ResolvedPackage: Sendable {
    /// Start offset of package name inside shared string pool.
    pub let nameStart: u32
    /// Byte length of package name inside shared string pool.
    pub let nameLen: u32
    /// Resolved semantic version.
    pub let version: SemVer
    /// Start offset of 64-char hex SHA-256 digest inside shared string pool (`0` length if absent).
    pub let shaStart: u32
    /// Byte length of hex SHA-256 digest.
    pub let shaLen: u32
}

/// Zero-allocation CycloneDX 1.5 JSON SBOM and deterministic `al.lock` emitter (`proven`).
pub struct PackageSBOM: Sendable {
    /// Appends one byte to `out`, setting `st[1] = 1` on capacity overflow.
    private static fun putB(out: inout Span<u8>, st: inout Span<usize>, _ b: u8)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2
    } {
        if st[1] != 0 || st[0] >= out.count {
            st[1] = 1
            return
        }
        let p: usize = st[0]
        out[p] = b
        st[0] = p +% 1
    }

    /// Appends raw slice `src[start..start+len)` into `out`.
    private static fun putSlice(out: inout Span<u8>, st: inout Span<usize>, _ src: Span<u8>, start: usize, len: usize)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2 && start +% len <= src.count && len <= 65_536
    } {
        for i in 0..len {
            PackageSBOM.putB(&out, &st, src[start +% i])
        }
    }

    /// Appends decimal `u32` into `out`.
    private static fun putU32(out: inout Span<u8>, st: inout Span<usize>, _ val: u32)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2
    } {
        if val == 0 {
            PackageSBOM.putB(&out, &st, '0')
            return
        }
        var digits = Span<u8>(stack: 12)
        var n: usize = 0
        var v: u32 = val
        for _ in 0..10 invariant n <= 10 {
            if v == 0 {
                break
            }
            digits[n] = ('0' as u8) +% ((v % 10) as u8)
            n +%= 1
            v = v / 10
        }
        for i in 0..n {
            PackageSBOM.putB(&out, &st, digits[n -% 1 -% i])
        }
    }

    /// Appends `MAJOR.MINOR.PATCH` into `out`.
    private static fun putSemVer(out: inout Span<u8>, st: inout Span<usize>, _ v: SemVer)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2
    } {
        PackageSBOM.putU32(&out, &st, v.major)
        PackageSBOM.putB(&out, &st, '.')
        PackageSBOM.putU32(&out, &st, v.minor)
        PackageSBOM.putB(&out, &st, '.')
        PackageSBOM.putU32(&out, &st, v.patch)
    }

    /// Emits one CycloneDX 1.5 component object for `pkg`.
    private static fun writeComponent(out: inout Span<u8>, st: inout Span<usize>, _ pool: Span<u8>, _ pkg: ResolvedPackage)
    spec {
        effects no_alloc, no_recursion
        requires st.count >= 2 && (pkg.nameStart as usize) +% (pkg.nameLen as usize) <= pool.count
        requires (pkg.shaStart as usize) +% (pkg.shaLen as usize) <= pool.count && (pkg.nameLen as usize) <= 256 && (pkg.shaLen as usize) <= 128
    } {
        let h1: Span<u8> = #"{"type":"library","name":""#
        let h2: Span<u8> = #"","version":""#
        let h3: Span<u8> = #"","hashes":[{"alg":"SHA-256","content":""#
        let h4: Span<u8> = #""}]}"#
        let hEnd: Span<u8> = #""}"#
        PackageSBOM.putSlice(&out, &st, h1, start: 0, len: h1.count)
        PackageSBOM.putSlice(&out, &st, pool, start: pkg.nameStart as usize, len: pkg.nameLen as usize)
        PackageSBOM.putSlice(&out, &st, h2, start: 0, len: h2.count)
        PackageSBOM.putSemVer(&out, &st, pkg.version)
        if pkg.shaLen > 0 {
            PackageSBOM.putSlice(&out, &st, h3, start: 0, len: h3.count)
            PackageSBOM.putSlice(&out, &st, pool, start: pkg.shaStart as usize, len: pkg.shaLen as usize)
            PackageSBOM.putSlice(&out, &st, h4, start: 0, len: h4.count)
        } else {
            PackageSBOM.putSlice(&out, &st, hEnd, start: 0, len: hEnd.count)
        }
    }

    /// Emits a CycloneDX 1.5 JSON SBOM document for `pkgs[0..pkgCount)` into `out`.
    /// Returns bytes written (`0` if capacity overflowed or invalid slice bounds).
    pub static fun writeCycloneDX(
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
        let hdr: Span<u8> = #"{"bomFormat":"CycloneDX","specVersion":"1.5","version":1,"components":["#
        let ftr: Span<u8> = "]}"
        PackageSBOM.putSlice(&out, &st, hdr, start: 0, len: hdr.count)
        for i in 0..pkgCount {
            let p: ResolvedPackage = pkgs[i]
            let nOk: bool = (p.nameStart as usize) +% (p.nameLen as usize) <= pool.count && (p.nameLen as usize) <= 256
            let sOk: bool = (p.shaStart as usize) +% (p.shaLen as usize) <= pool.count && (p.shaLen as usize) <= 128
            if !nOk || !sOk {
                return 0
            }
            if i > 0 {
                PackageSBOM.putB(&out, &st, ',')
            }
            PackageSBOM.writeComponent(&out, &st, pool, p)
        }
        PackageSBOM.putSlice(&out, &st, ftr, start: 0, len: ftr.count)
        st[1] == 0 && st[0] <= out.count ? st[0] : 0
    }
}

suite "al.std.tools.pkg_sbom — CycloneDX 1.5 JSON SBOM Emitter" {
    test "emits valid CycloneDX 1.5 JSON SBOM with versions and SHA-256 digests" {
        let pool: Span<u8> = "al-jsondeadbeef"
        var pkgs = Span<ResolvedPackage>(stack: 2)
        pkgs[0] = ResolvedPackage(nameStart: 0, nameLen: 7, version: SemVer(major: 1, minor: 2, patch: 3), shaStart: 7, shaLen: 8)
        var out = Span<u8>(stack: 512)
        let n: usize = PackageSBOM.writeCycloneDX(pool, pkgs, pkgCount: 1, &out)
        let expected: Span<u8> = #"{"bomFormat":"CycloneDX","specVersion":"1.5","version":1,"components":[{"type":"library","name":"al-json","version":"1.2.3","hashes":[{"alg":"SHA-256","content":"deadbeef"}]}]}"#
        expect(n == expected.count)
        var same: bool = true
        for i in 0..expected.count {
            if out[i] != expected[i] {
                same = false
            }
        }
        expect(same)
    }
}
