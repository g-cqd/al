/// Binary `.almeta` v1 Interface Format & Canonical `CH-10` `ifaceHash` / Early-Cutoff Engine
/// (`proven`, `no_alloc`, `no_recursion`, C11-seed-safe).
///
/// Wire format (little-endian, flat, `mmap`-ready, total = `136 + symCount * 56 + depCount * 32` bytes):
/// - **Header (80 B):** `magic` (`0x414C_4D31` `"ALM1"`), `version` (`1`), `pkgIdHash`, `targetArch`,
///   `symCount`, `depCount`, `flags`, `ifaceHash[4]` (256-bit `CH-10` digest), `privateBodyDigest` (excluded from `ifaceHash`), `totalBytes`.
/// - **Section 1 (`symCount * 56 B`, 7 `u64` words/entry):** Exported `pub` signatures, `SemaLayout` descriptors
///   (ALL `pub` + `private` fields of `pub struct`s), `symHasSecretBit`, `effects`, `Codable` tags & `static let` bindings.
/// - **Section 2 (`32 B`, 4 `u64` words):** `pub` `@inline(always)`, generic, `macro`, and `static let` body digests.
/// - **Section 3 (`depCount * 32 B`, 4 `u64` words/dep):** Transitive dependency 256-bit `depIfaceHash` table.
/// - **Section 4 (`24 B`, 3 `u64` words):** `EffectLattice` summary + `AlCert` receipt digest + 64-bit whole-file integrity tag.
proven mod compiler.pkg.almeta

/// Compact value header parsed from a binary `.almeta` v1 buffer (zero heap).
pub struct AlMetaHeader {
    pub let pkgIdHash: u64
    pub let targetArch: u32
    pub let symCount: u32
    pub let depCount: u32
    pub let effectSummary: u64
    pub let alCertDigest: u64
    pub let privateBodyDigest: u64
    pub let totalBytes: usize
    pub let valid: bool
}

/// Binary `.almeta` v1 serializer/deserializer, `CH-10` canonical `ifaceHash` & early-cutoff engine (`proven`, C11-seed-safe).
pub struct AlMeta {
    pub static fun magic() -> u32 spec { effects no_alloc, no_recursion; ensures result == 0x414C_4D31 } { 0x414C_4D31 }
    pub static fun formatVersion() -> u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static fun headerBytes() -> usize spec { effects no_alloc, no_recursion; ensures result == 80 } { 80 }
    pub static fun symStrideWords() -> usize spec { effects no_alloc, no_recursion; ensures result == 7 } { 7 }
    pub static fun sec2Words() -> usize spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static fun depStrideWords() -> usize spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static fun maxSymbols() -> usize spec { effects no_alloc, no_recursion; ensures result == 4_096 } { 4_096 }
    pub static fun maxDeps() -> usize spec { effects no_alloc, no_recursion; ensures result == 1_024 } { 1_024 }

    // Section 1 descriptor flag bits (packed into low 16 bits of word 3: `(fieldOffset << 16) | flags`)
    pub static fun flagPubField() -> u64 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static fun flagPrivateField() -> u64 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static fun flagSymHasSecret() -> u64 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static fun flagPubFn() -> u64 spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }

    // Target architecture identifiers mixed into CH-10 `ifaceHash`
    pub static fun archArm64() -> u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static fun archAmd64() -> u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static fun archWasm32() -> u32 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }

    /// Computes exact serialized byte length for a `.almeta` v1 image with `symCount` symbols and `depCount` transitive deps.
    pub static fun encodedSize(symCount: usize, depCount: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires symCount <= 4_096 && depCount <= 1_024
        ensures result == 136 + symCount * 56 + depCount * 32
    } {
        136 + symCount * 56 + depCount * 32
    }

    /// Packs one Section 1 symbol/layout descriptor into `symWords[idx * 7 .. idx * 7 + 7)`.
    pub static fun setSymbolDesc(
        symWords: inout Span<u64>, idx: usize,
        nameHash: u64, sigOrTypeHash: u64,
        sizeBytes: u32, alignBytes: u32,
        fieldOffset: u32, flags: u64,
        effectsMask: u64, codableTag: u64, staticLetValHash: u64
    )
    spec { effects no_alloc, no_recursion; requires idx * 7 + 7 <= symWords.count } {
        let b: usize = idx * 7
        symWords[b] = nameHash
        symWords[b + 1] = sigOrTypeHash
        symWords[b + 2] = ((sizeBytes as u64) << 32) | (alignBytes as u64)
        symWords[b + 3] = ((fieldOffset as u64) << 16) | (flags & 0xFFFF)
        symWords[b + 4] = effectsMask
        symWords[b + 5] = codableTag
        symWords[b + 6] = staticLetValHash
    }

    /// Writes a 32-bit little-endian integer into `buf[pos..pos+4)`.
    private static fun putU32LE(buf: inout Span<u8>, at pos: usize, _ v: u32)
    spec { effects no_alloc, no_recursion; requires pos + 4 <= buf.count } {
        buf[pos] = (v & 0xFF) as u8
        buf[pos + 1] = ((v >> 8) & 0xFF) as u8
        buf[pos + 2] = ((v >> 16) & 0xFF) as u8
        buf[pos + 3] = ((v >> 24) & 0xFF) as u8
    }

    /// Writes a 64-bit little-endian integer into `buf[pos..pos+8)`.
    private static fun putU64LE(buf: inout Span<u8>, at pos: usize, _ v: u64)
    spec { effects no_alloc, no_recursion; requires pos + 8 <= buf.count } {
        for i in 0..8 {
            buf[pos + i] = ((v >> ((i * 8) as u64)) & 0xFF) as u8
        }
    }

    /// Reads a 32-bit little-endian integer from `buf[pos..pos+4)`.
    private static fun getU32LE(_ buf: Span<u8>, at pos: usize) -> u32
    spec { effects no_alloc, no_recursion; requires pos + 4 <= buf.count } {
        (buf[pos] as u32) | ((buf[pos + 1] as u32) << 8) | ((buf[pos + 2] as u32) << 16) | ((buf[pos + 3] as u32) << 24)
    }

    /// Reads a 64-bit little-endian integer from `buf[pos..pos+8)`.
    private static fun getU64LE(_ buf: Span<u8>, at pos: usize) -> u64
    spec { effects no_alloc, no_recursion; requires pos + 8 <= buf.count } {
        var v: u64 = 0
        for i in 0..8 {
            v = v | ((buf[pos + i] as u64) << ((i * 8) as u64))
        }
        v
    }

    /// SplitMix64 bijective finalizer for strong avalanche across 64-bit hash lanes.
    private static fun mix64(_ x: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        var z: u64 = x +% 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) *% 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) *% 0x94D0_49BB_1331_11EB
        z ^ (z >> 31)
    }

    /// Absorbs one 64-bit word into 4 domain-separated 256-bit sponge lanes `st[0..4)`.
    private static fun absorbWord(st: inout Span<u64>, _ w: u64)
    spec { effects no_alloc, no_recursion; requires st.count >= 4 } {
        let m0: u64 = AlMeta.mix64(st[0] ^ w)
        let m1: u64 = AlMeta.mix64(st[1] ^ (w +% 0x517C_C1B7_2722_0A95))
        let m2: u64 = AlMeta.mix64(st[2] ^ (w *% 0x0000_0100_0000_01B3))
        let m3: u64 = AlMeta.mix64(st[3] ^ ((w << 13) | (w >> 51)))
        st[0] = m0 ^ m1
        st[1] = m1 ^ m2
        st[2] = m2 ^ m3
        st[3] = m3 ^ m0
    }

    /// Computes whole-file 64-bit integrity checksum over `buf[0..payloadLen)`.
    pub static fun computeIntegrityHash(_ buf: Span<u8>, length payloadLen: usize) -> u64
    spec { effects no_alloc, no_recursion; requires payloadLen <= buf.count && payloadLen <= 1_000_000 } {
        var h: u64 = 0xCBF2_9CE4_8422_2325
        for i in 0..payloadLen {
            h = (h ^ (buf[i] as u64)) *% 0x0000_0100_0000_01B3
        }
        AlMeta.mix64(h ^ (payloadLen as u64))
    }

    /// Computes the canonical 256-bit **`CH-10` `ifaceHash[0..4)`** over:
    /// - `(pkgIdHash, targetArch)`,
    /// - Section 1: all `pub` signatures, ALL `pub`+`private` fields & `SemaLayout` of `pub struct`s, `symHasSecretBit`, `effects`, `Codable` tags, `static let`,
    /// - Section 2: `pub` `@inline(always)` / generic / `macro` / `static let` body digests (`sec2Words[0..4)`),
    /// - Section 3: transitive `depIfaceHash` table (`depHashes[0..depCount*4)`),
    /// - Section 4: `effectSummary` & `alCertDigest`.
    /// Note: non-inline private function bodies (`privateBodyDigest`) are deliberately EXCLUDED to enable sound early cutoff!
    pub static fun computeIfaceHash(
        pkgIdHash: u64, targetArch: u32,
        _ symWords: Span<u64>, symCount: usize,
        _ sec2Words: Span<u64>,
        _ depHashes: Span<u64>, depCount: usize,
        effectSummary: u64, alCertDigest: u64,
        outHash: inout Span<u64>
    )
    spec {
        effects no_alloc, no_recursion
        requires symCount <= 4_096 && symCount * 7 <= symWords.count
        requires sec2Words.count >= 4 && depCount <= 1_024 && depCount * 4 <= depHashes.count && outHash.count >= 4
    } {
        outHash[0] = 0x243F_6A88_85A3_08D3
        outHash[1] = 0x1319_8A2E_0370_7344
        outHash[2] = 0xA409_3822_299F_31D0
        outHash[3] = 0x082E_FA98_EC4E_6C89
        AlMeta.absorbWord(&outHash, pkgIdHash)
        AlMeta.absorbWord(&outHash, ((targetArch as u64) << 32) | (symCount as u64))
        AlMeta.absorbWord(&outHash, depCount as u64)
        for i in 0..(symCount * 7) {
            AlMeta.absorbWord(&outHash, symWords[i])
        }
        AlMeta.absorbWord(&outHash, 0x5345_4332_0000_0002)
        for i in 0..4 {
            AlMeta.absorbWord(&outHash, sec2Words[i])
        }
        AlMeta.absorbWord(&outHash, 0x5345_4333_0000_0003)
        for i in 0..(depCount * 4) {
            AlMeta.absorbWord(&outHash, depHashes[i])
        }
        AlMeta.absorbWord(&outHash, 0x5345_4334_0000_0004)
        AlMeta.absorbWord(&outHash, effectSummary)
        AlMeta.absorbWord(&outHash, alCertDigest)
    }

    /// Serializes a complete 4-section binary `.almeta` v1 image into `out[0..needed)`.
    /// Computes canonical `CH-10` `ifaceHash` and trailing 64-bit integrity hash automatically.
    /// Returns total bytes written, or `0` on buffer overflow.
    pub static fun serialize(
        pkgIdHash: u64, targetArch: u32, privateBodyDigest: u64,
        _ symWords: Span<u64>, symCount: usize,
        _ sec2Words: Span<u64>,
        _ depHashes: Span<u64>, depCount: usize,
        effectSummary: u64, alCertDigest: u64,
        out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires symCount <= 4_096 && symCount * 7 <= symWords.count
        requires sec2Words.count >= 4 && depCount <= 1_024 && depCount * 4 <= depHashes.count && out.count <= 1_000_000
    } {
        let needed: usize = AlMeta.encodedSize(symCount: symCount, depCount: depCount)
        if needed > out.count { return 0 }
        var ih = Span<u64>(stack: 4)
        AlMeta.computeIfaceHash(
            pkgIdHash: pkgIdHash, targetArch: targetArch,
            symWords, symCount: symCount, sec2Words,
            depHashes, depCount: depCount,
            effectSummary: effectSummary, alCertDigest: alCertDigest, &ih
        )
        AlMeta.putU32LE(&out, at: 0, AlMeta.magic())
        AlMeta.putU32LE(&out, at: 4, AlMeta.formatVersion())
        AlMeta.putU64LE(&out, at: 8, pkgIdHash)
        AlMeta.putU32LE(&out, at: 16, targetArch)
        AlMeta.putU32LE(&out, at: 20, symCount as u32)
        AlMeta.putU32LE(&out, at: 24, depCount as u32)
        AlMeta.putU32LE(&out, at: 28, 0)
        for i in 0..4 { AlMeta.putU64LE(&out, at: 32 + i * 8, ih[i]) }
        AlMeta.putU64LE(&out, at: 64, privateBodyDigest)
        AlMeta.putU64LE(&out, at: 72, needed as u64)
        var p: usize = 80
        for i in 0..(symCount * 7) {
            AlMeta.putU64LE(&out, at: p, symWords[i])
            p += 8
        }
        for i in 0..4 {
            AlMeta.putU64LE(&out, at: p, sec2Words[i])
            p += 8
        }
        for i in 0..(depCount * 4) {
            AlMeta.putU64LE(&out, at: p, depHashes[i])
            p += 8
        }
        AlMeta.putU64LE(&out, at: p, effectSummary)
        AlMeta.putU64LE(&out, at: p + 8, alCertDigest)
        let tag: u64 = AlMeta.computeIntegrityHash(out, length: needed -% 8)
        AlMeta.putU64LE(&out, at: p + 16, tag)
        needed
    }

    /// Verifies `.almeta` v1 magic, version, structural section bounds, and whole-file 64-bit integrity checksum.
    pub static fun verifyIntegrity(_ buf: Span<u8>, length len: usize) -> bool
    spec { effects no_alloc, no_recursion; requires len <= buf.count && len <= 1_000_000 } {
        if len < 136 { return false }
        if AlMeta.getU32LE(buf, at: 0) != AlMeta.magic() { return false }
        if AlMeta.getU32LE(buf, at: 4) != AlMeta.formatVersion() { return false }
        let symCount = AlMeta.getU32LE(buf, at: 20) as usize
        let depCount = AlMeta.getU32LE(buf, at: 24) as usize
        if symCount > AlMeta.maxSymbols() || depCount > AlMeta.maxDeps() { return false }
        let expected: usize = AlMeta.encodedSize(symCount: symCount, depCount: depCount)
        if expected != len || (AlMeta.getU64LE(buf, at: 72) as usize) != len { return false }
        let stored: u64 = AlMeta.getU64LE(buf, at: len -% 8)
        stored == AlMeta.computeIntegrityHash(buf, length: len -% 8)
    }

    /// Parses and integrity-verifies a `.almeta` v1 header + Section 4 summary (returns `valid == false` on any corruption).
    pub static fun deserializeHeader(_ buf: Span<u8>, length len: usize, outIfaceHash: inout Span<u64>) -> AlMetaHeader
    spec { effects no_alloc, no_recursion; requires len <= buf.count && len <= 1_000_000 && outIfaceHash.count >= 4 } {
        if !AlMeta.verifyIntegrity(buf, length: len) {
            return AlMetaHeader(pkgIdHash: 0, targetArch: 0, symCount: 0, depCount: 0, effectSummary: 0, alCertDigest: 0, privateBodyDigest: 0, totalBytes: 0, valid: false)
        }
        for i in 0..4 { outIfaceHash[i] = AlMeta.getU64LE(buf, at: 32 + i * 8) }
        let sec4Off: usize = len -% 24
        AlMetaHeader(
            pkgIdHash: AlMeta.getU64LE(buf, at: 8),
            targetArch: AlMeta.getU32LE(buf, at: 16),
            symCount: AlMeta.getU32LE(buf, at: 20),
            depCount: AlMeta.getU32LE(buf, at: 24),
            effectSummary: AlMeta.getU64LE(buf, at: sec4Off),
            alCertDigest: AlMeta.getU64LE(buf, at: sec4Off + 8),
            privateBodyDigest: AlMeta.getU64LE(buf, at: 64),
            totalBytes: len,
            valid: true
        )
    }

    /// Extracts Section 1 descriptor `idx` (7 `u64` words) from a verified `.almeta` buffer into `outDesc[0..7)`.
    pub static fun readSymbolDesc(_ buf: Span<u8>, length len: usize, idx: usize, outDesc: inout Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires len <= buf.count && len <= 1_000_000 && outDesc.count >= 7 } {
        if !AlMeta.verifyIntegrity(buf, length: len) { return false }
        let symCount = AlMeta.getU32LE(buf, at: 20) as usize
        if idx >= symCount { return false }
        let off: usize = 80 + idx * 56
        if off + 56 > len { return false }
        for w in 0..7 { outDesc[w] = AlMeta.getU64LE(buf, at: off + w * 8) }
        true
    }

    /// **`CH-10` Early-Cutoff Decision:** returns `true` iff BOTH `.almeta` images pass integrity verification
    /// AND match on `pkgIdHash`, `targetArch`, and all 4 lanes of the canonical 256-bit `ifaceHash`.
    /// Private non-inline body edits (`privateBodyDigest` changes) return `true` -> downstream packages skip recompilation!
    pub static fun earlyCutoffMatch(
        _ oldMeta: Span<u8>, oldLen: usize,
        _ newMeta: Span<u8>, newLen: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires oldLen <= oldMeta.count && oldLen <= 1_000_000
        requires newLen <= newMeta.count && newLen <= 1_000_000
    } {
        if !AlMeta.verifyIntegrity(oldMeta, length: oldLen) || !AlMeta.verifyIntegrity(newMeta, length: newLen) {
            return false
        }
        if AlMeta.getU64LE(oldMeta, at: 8) != AlMeta.getU64LE(newMeta, at: 8) { return false }
        if AlMeta.getU32LE(oldMeta, at: 16) != AlMeta.getU32LE(newMeta, at: 16) { return false }
        for i in 0..4 {
            if AlMeta.getU64LE(oldMeta, at: 32 + i * 8) != AlMeta.getU64LE(newMeta, at: 32 + i * 8) {
                return false
            }
        }
        true
    }
}

test "AlMeta v1 round-trip, CH-10 early cutoff on private body edit, and rejection on private field / secret / arch / 1-byte tamper" {
    var syms = Span<u64>(stack: 14)
    // Sym 0: pub fn encrypt; Sym 1: private field of pub struct KeyState (size=32, align=8, offset=16)
    AlMeta.setSymbolDesc(&syms, idx: 0, nameHash: 0x1111, sigOrTypeHash: 0x2222, sizeBytes: 0, alignBytes: 0, fieldOffset: 0, flags: AlMeta.flagPubFn(), effectsMask: 3, codableTag: 0, staticLetValHash: 0)
    AlMeta.setSymbolDesc(&syms, idx: 1, nameHash: 0x3333, sigOrTypeHash: 0x4444, sizeBytes: 32, alignBytes: 8, fieldOffset: 16, flags: AlMeta.flagPrivateField(), effectsMask: 0, codableTag: 7, staticLetValHash: 0)
    var sec2 = Span<u64>(stack: 4)
    sec2[0] = 0xAA01
    sec2[1] = 0xBB02
    sec2[2] = 0xCC03
    sec2[3] = 0xDD04
    var deps = Span<u64>(stack: 4)
    deps[0] = 0x1010
    deps[1] = 0x2020
    deps[2] = 0x3030
    deps[3] = 0x4040

    var mBase = Span<u8>(stack: 512)
    let nBase: usize = AlMeta.serialize(pkgIdHash: 0xCAFE_BABE, targetArch: AlMeta.archArm64(), privateBodyDigest: 0x1000, syms, symCount: 2, sec2, deps, depCount: 1, effectSummary: 0x05, alCertDigest: 0x9999, &mBase)
    expect(nBase == AlMeta.encodedSize(symCount: 2, depCount: 1) && AlMeta.verifyIntegrity(mBase, length: nBase))

    // Round-trip header & Section 1 readback
    var hOut = Span<u64>(stack: 4)
    let hdr: AlMetaHeader = AlMeta.deserializeHeader(mBase, length: nBase, &hOut)
    expect(hdr.valid && hdr.pkgIdHash == 0xCAFE_BABE && hdr.targetArch == AlMeta.archArm64() && hdr.symCount == 2 && hdr.depCount == 1 && hdr.effectSummary == 0x05 && hdr.alCertDigest == 0x9999)
    var d1 = Span<u64>(stack: 7)
    expect(AlMeta.readSymbolDesc(mBase, length: nBase, idx: 1, &d1) && d1[0] == 0x3333 && d1[5] == 7)

    // 1. Private-body-only edit (privateBodyDigest changes 0x1000 -> 0x9999) => earlyCutoffMatch MUST be TRUE!
    var mPrivEdit = Span<u8>(stack: 512)
    let nPriv: usize = AlMeta.serialize(pkgIdHash: 0xCAFE_BABE, targetArch: AlMeta.archArm64(), privateBodyDigest: 0x9999_8888, syms, symCount: 2, sec2, deps, depCount: 1, effectSummary: 0x05, alCertDigest: 0x9999, &mPrivEdit)
    expect(AlMeta.earlyCutoffMatch(mBase, oldLen: nBase, mPrivEdit, newLen: nPriv))

    // 2. Editing a PRIVATE field of a pub struct (offset 16 -> 24) => earlyCutoffMatch MUST be FALSE!
    var mOther = Span<u8>(stack: 512)
    AlMeta.setSymbolDesc(&syms, idx: 1, nameHash: 0x3333, sigOrTypeHash: 0x4444, sizeBytes: 32, alignBytes: 8, fieldOffset: 24, flags: AlMeta.flagPrivateField(), effectsMask: 0, codableTag: 7, staticLetValHash: 0)
    let nField: usize = AlMeta.serialize(pkgIdHash: 0xCAFE_BABE, targetArch: AlMeta.archArm64(), privateBodyDigest: 0x1000, syms, symCount: 2, sec2, deps, depCount: 1, effectSummary: 0x05, alCertDigest: 0x9999, &mOther)
    expect(!AlMeta.earlyCutoffMatch(mBase, oldLen: nBase, mOther, newLen: nField))

    // 3. Flipping symHasSecretBit on sym 1 => earlyCutoffMatch MUST be FALSE!
    AlMeta.setSymbolDesc(&syms, idx: 1, nameHash: 0x3333, sigOrTypeHash: 0x4444, sizeBytes: 32, alignBytes: 8, fieldOffset: 16, flags: AlMeta.flagPrivateField() | AlMeta.flagSymHasSecret(), effectsMask: 0, codableTag: 7, staticLetValHash: 0)
    let nSec: usize = AlMeta.serialize(pkgIdHash: 0xCAFE_BABE, targetArch: AlMeta.archArm64(), privateBodyDigest: 0x1000, syms, symCount: 2, sec2, deps, depCount: 1, effectSummary: 0x05, alCertDigest: 0x9999, &mOther)
    expect(!AlMeta.earlyCutoffMatch(mBase, oldLen: nBase, mOther, newLen: nSec))

    // 4. Changing Target.arch (arm64 -> x86_64) => earlyCutoffMatch MUST be FALSE!
    AlMeta.setSymbolDesc(&syms, idx: 1, nameHash: 0x3333, sigOrTypeHash: 0x4444, sizeBytes: 32, alignBytes: 8, fieldOffset: 16, flags: AlMeta.flagPrivateField(), effectsMask: 0, codableTag: 7, staticLetValHash: 0)
    let nArch: usize = AlMeta.serialize(pkgIdHash: 0xCAFE_BABE, targetArch: AlMeta.archAmd64(), privateBodyDigest: 0x1000, syms, symCount: 2, sec2, deps, depCount: 1, effectSummary: 0x05, alCertDigest: 0x9999, &mOther)
    expect(!AlMeta.earlyCutoffMatch(mBase, oldLen: nBase, mOther, newLen: nArch))

    // 5. Changing Section 2 (@inline(always)/generic/macro/static let) OR transitive depIfaceHash => earlyCutoffMatch MUST be FALSE!
    sec2[0] = 0xAA02
    let nInl: usize = AlMeta.serialize(pkgIdHash: 0xCAFE_BABE, targetArch: AlMeta.archArm64(), privateBodyDigest: 0x1000, syms, symCount: 2, sec2, deps, depCount: 1, effectSummary: 0x05, alCertDigest: 0x9999, &mOther)
    expect(!AlMeta.earlyCutoffMatch(mBase, oldLen: nBase, mOther, newLen: nInl))
    sec2[0] = 0xAA01
    deps[2] = 0x3031
    let nDep: usize = AlMeta.serialize(pkgIdHash: 0xCAFE_BABE, targetArch: AlMeta.archArm64(), privateBodyDigest: 0x1000, syms, symCount: 2, sec2, deps, depCount: 1, effectSummary: 0x05, alCertDigest: 0x9999, &mOther)
    expect(!AlMeta.earlyCutoffMatch(mBase, oldLen: nBase, mOther, newLen: nDep))

    // 6. Mutating 1 single byte in .almeta => verifyIntegrity AND earlyCutoffMatch MUST BOTH FAIL!
    mPrivEdit[90] = mPrivEdit[90] ^ 0x01
    expect(!AlMeta.verifyIntegrity(mPrivEdit, length: nPriv))
    expect(!AlMeta.earlyCutoffMatch(mBase, oldLen: nBase, mPrivEdit, newLen: nPriv))
}
