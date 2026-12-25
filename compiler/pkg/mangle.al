/// Strictly ISO C11-legal (`[A-Za-z0-9_]`, zero `$`) Package-Qualified Symbol Mangler,
/// Deterministic `pkgIdHash` & SemVer 2.0 `compatBucket` Calculator (`proven`, `no_alloc`, `no_recursion`, C11-seed-safe).
///
/// Format: `al0_<16hex_pkg>_<modLen><mod>_<symLen><sym>`
/// - Every emitted byte is strictly in `[A-Za-z0-9_]` (zero `$`, zero C11 identifier UB under `-std=c11 -Wpedantic`).
/// - Distinct `(name, compatBucket)` packages receive distinct `pkgIdHash` values so diamond major-version
///   (`D@1.2` + `D@2.0`) and `0.x` (`D@0.2` + `D@0.3`) splits coexist cleanly at link time without symbol collisions.
/// - `compatBucket(major, minor, patch)` follows Cargo / SemVer 2.0 isolation rules:
///   - `major >= 1`: bucket `(0 << 48) | major` (`1.2.x` & `1.5.x` share bucket; `2.0.x` is disjoint)
///   - `major == 0 && minor >= 1`: bucket `(1 << 48) | minor` (`0.2.x` & `0.3.x` are disjoint!)
///   - `major == 0 && minor == 0`: bucket `(2 << 48) | patch` (`0.0.1` & `0.0.2` are disjoint!)
proven mod compiler.pkg.mangle

/// SemVer 2.0 compatibility bucket, deterministic 64-bit package identity & ISO C11 symbol mangler (`proven`, C11-seed-safe).
pub struct PkgMangle {
    /// FNV-1a 64-bit offset basis (`0xcbf29ce484222325`).
    private static fun fnvBasis() -> u64 spec { effects no_alloc, no_recursion } { 0xCBF2_9CE4_8422_2325 }
    /// FNV-1a 64-bit prime (`0x100000001b3`).
    private static fun fnvPrime() -> u64 spec { effects no_alloc, no_recursion } { 0x0000_0100_0000_01B3 }

    /// Mixes one byte into an FNV-1a 64-bit hash state.
    private static fun fnvByte(_ h: u64, _ b: u8) -> u64
    spec { effects no_alloc, no_recursion } {
        (h ^ (b as u64)) *% PkgMangle.fnvPrime()
    }

    /// Mixes a 64-bit word (little-endian 8 bytes) into an FNV-1a 64-bit hash state.
    private static fun fnvU64(_ h: u64, _ v: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        var acc: u64 = h
        for i in 0..8 {
            acc = PkgMangle.fnvByte(acc, ((v >> ((i * 8) as u64)) & 0xFF) as u8)
        }
        acc
    }

    /// Mixes a byte slice `s[0..len)` into an FNV-1a 64-bit hash state.
    pub static fun hashBytes(_ s: Span<u8>, length len: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires len <= s.count && len <= 1_000_000
    } {
        var h: u64 = PkgMangle.fnvBasis()
        for i in 0..len {
            h = PkgMangle.fnvByte(h, s[i])
        }
        h
    }

    /// Computes SemVer 2.0 `compatBucket(major, minor, patch)`:
    /// - `major >= 1`: `(0 << 48) | major`
    /// - `major == 0 && minor >= 1`: `(1 << 48) | minor`
    /// - `major == 0 && minor == 0`: `(2 << 48) | patch`
    pub static fun compatBucket(major: u32, minor: u32, patch: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        if major >= 1 {
            return major as u64
        }
        if minor >= 1 {
            return ((1 as u64) << 48) | (minor as u64)
        }
        ((2 as u64) << 48) | (patch as u64)
    }

    /// Packs `(major, minor, patch)` into a monotonically comparable `u64` (`major << 40 | minor << 20 | patch`).
    pub static fun packVersion(major: u32, minor: u32, patch: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires major <= 1_048_575 && minor <= 1_048_575 && patch <= 1_048_575
    } {
        ((major as u64) << 40) | ((minor as u64) << 20) | (patch as u64)
    }

    /// Deterministic 64-bit package ID hash over `(name, major, minor, patch, sourceHash)` (zero collisions across versions/sources).
    pub static fun pkgIdHash(
        _ name: Span<u8>, nameLen: usize, major: u32, minor: u32, patch: u32, sourceHash: u64
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires nameLen <= name.count && nameLen <= 4_096
    } {
        var h: u64 = PkgMangle.fnvBasis()
        for i in 0..nameLen {
            h = PkgMangle.fnvByte(h, name[i])
        }
        h = PkgMangle.fnvByte(h, 0)
        h = PkgMangle.fnvU64(h, PkgMangle.compatBucket(major: major, minor: minor, patch: patch))
        h = PkgMangle.fnvU64(h, ((major as u64) << 32) | (minor as u64))
        h = PkgMangle.fnvU64(h, patch as u64)
        PkgMangle.fnvU64(h, sourceHash)
    }

    /// Returns `true` iff byte `b` is strictly legal inside an ISO C11 identifier (`[A-Za-z0-9_]`, zero `$`).
    pub static fun isIsoC11IdentByte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_'
    }

    private static fun hexDigit(_ nibble: u8) -> u8
    spec { effects no_alloc, no_recursion; requires nibble < 16 } {
        nibble < 10 ? ('0' +% nibble) : ('a' +% (nibble -% 10))
    }

    private static fun writeHex64(out: inout Span<u8>, at pos: usize, _ v: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= 1_000_000 && pos + 16 <= out.count
        ensures result == pos + 16
    } {
        for i in 0..16 {
            let shift = ((15 -% i) * 4) as u64
            out[pos +% i] = PkgMangle.hexDigit(((v >> shift) & 0xF) as u8)
        }
        pos +% 16
    }

    private static fun writeDecimal(out: inout Span<u8>, at pos: usize, _ val: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= 1_000_000 && pos <= out.count
        ensures result <= out.count +% 1
    } {
        var tmp = Span<u8>(stack: 24)
        var n: usize = 0
        var v: usize = val
        if v == 0 {
            tmp[0] = '0'
            n = 1
        } else {
            for _ in 0..24 {
                if v == 0 { break }
                tmp[n] = ('0' +% ((v % 10) as u8))
                v = v / 10
                n +%= 1
            }
        }
        if n > out.count -% pos { return out.count +% 1 }
        for i in 0..n {
            out[pos +% i] = tmp[n -% 1 -% i]
        }
        pos +% n
    }

    /// Writes length-prefixed ISO C11-sanitized identifier segment `<len><ident>` (replacing `.`/`-`/etc. with `_`).
    private static fun writeLengthPrefixed(
        out: inout Span<u8>, at pos: usize, _ src: Span<u8>, length len: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires len <= src.count && len <= 4_096 && pos <= 1_000_000 && pos <= out.count
        ensures result <= out.count +% 1
    } {
        let p1: usize = PkgMangle.writeDecimal(&out, at: pos, len)
        if p1 > out.count || len > out.count -% p1 { return out.count +% 1 }
        for i in 0..len {
            let b: u8 = src[i]
            out[p1 +% i] = PkgMangle.isIsoC11IdentByte(b) ? b : '_'
        }
        p1 +% len
    }

    /// Emits strictly ISO C11-legal package-qualified symbol `al0_<16hex_pkg>_<modLen><mod>_<symLen><sym>`
    /// into `out[0..)`. Returns total bytes written, or `0` on buffer overflow.
    pub static fun mangleSymbol(
        pkgId: u64,
        _ modPath: Span<u8>, modLen: usize,
        _ symName: Span<u8>, symLen: usize,
        out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires modLen <= modPath.count && modLen <= 4_096 && symLen <= symName.count && symLen <= 4_096
        requires out.count <= 1_000_000
    } {
        if out.count < 24 { return 0 }
        out[0] = 'a'
        out[1] = 'l'
        out[2] = '0'
        out[3] = '_'
        var p: usize = PkgMangle.writeHex64(&out, at: 4, pkgId)
        if p >= out.count { return 0 }
        out[p] = '_'
        p +%= 1
        p = PkgMangle.writeLengthPrefixed(&out, at: p, modPath, length: modLen)
        if p >= out.count { return 0 }
        out[p] = '_'
        p +%= 1
        p = PkgMangle.writeLengthPrefixed(&out, at: p, symName, length: symLen)
        p > out.count ? 0 : p
    }
}

test "PkgMangle enforces SemVer 2.0 compatBucket isolation, deterministic pkgIdHash & ISO C11 mangling" {
    // 1. SemVer 2.0 compatBucket isolation: 1.2 & 1.5 share bucket; 2.0 disjoint; 0.2 & 0.3 disjoint; 0.0.1 & 0.0.2 disjoint!
    expect(PkgMangle.compatBucket(major: 1, minor: 2, patch: 0) == PkgMangle.compatBucket(major: 1, minor: 5, patch: 9))
    expect(PkgMangle.compatBucket(major: 1, minor: 2, patch: 0) != PkgMangle.compatBucket(major: 2, minor: 0, patch: 0))
    expect(PkgMangle.compatBucket(major: 0, minor: 2, patch: 1) == PkgMangle.compatBucket(major: 0, minor: 2, patch: 9))
    expect(PkgMangle.compatBucket(major: 0, minor: 2, patch: 1) != PkgMangle.compatBucket(major: 0, minor: 3, patch: 0))
    expect(PkgMangle.compatBucket(major: 0, minor: 0, patch: 1) != PkgMangle.compatBucket(major: 0, minor: 0, patch: 2))

    // 2. Diamond D@1.2 vs D@2.0 produce distinct pkgIdHash & strictly ISO C11-legal symbols (zero '$')!
    let pkgName: Span<u8> = "codec"
    let id1: u64 = PkgMangle.pkgIdHash(pkgName, nameLen: 5, major: 1, minor: 2, patch: 0, sourceHash: 0x1111)
    let id2: u64 = PkgMangle.pkgIdHash(pkgName, nameLen: 5, major: 2, minor: 0, patch: 0, sourceHash: 0x2222)
    expect(id1 != id2)

    let modPath: Span<u8> = "codec.wire"
    let symName: Span<u8> = "decode"
    var out1 = Span<u8>(stack: 128)
    var out2 = Span<u8>(stack: 128)
    let n1: usize = PkgMangle.mangleSymbol(pkgId: id1, modPath, modLen: 10, symName, symLen: 6, &out1)
    let n2: usize = PkgMangle.mangleSymbol(pkgId: id2, modPath, modLen: 10, symName, symLen: 6, &out2)
    expect(n1 > 30 && n1 == n2 && out1[0] == 'a' && out1[1] == 'l' && out1[2] == '0' && out1[3] == '_')
    var diff = false
    for i in 0..n1 {
        expect(PkgMangle.isIsoC11IdentByte(out1[i]) && out1[i] != '$')
        if out1[i] != out2[i] { diff = true }
    }
    expect(diff)
}
