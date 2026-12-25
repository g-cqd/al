/// Deterministic `al.lock` v1 Formatter/Parser & `AL-SEC-36` Supply-Chain Capability-Grant Validator (`proven`, C11-seed-safe).
///
/// Format (`al.lock` v1): `version = 1` followed by deterministic `[[package]]` blocks (`name`, `version`, `bucket`, `tree_sha256`, `max_caps`).
/// `AL-SEC-36` pins every `[capabilities.grants]` ceiling to `(nameHash, compatBucket, treeHash)` and computes the
/// greatest-fixpoint transitive intersection `eff[v] = grant[v] & ⋂_{u->v} eff[u]` (rejecting escalation with `436`).
proven mod compiler.pkg.lockfile

use compiler.pkg.mangle

/// One parsed or emitted `al.lock` v1 package record (zero heap, fixed-width value type).
pub struct LockEntry {
    pub let nameHash: u64
    pub let compatBucket: u64
    pub let major: u32
    pub let minor: u32
    pub let patch: u32
    pub let treeHash: u64
    pub let maxCaps: u64
}

/// Deterministic `al.lock` v1 parser/formatter & `AL-SEC-36` capability-grant validator (`proven`, C11-seed-safe).
pub struct PkgLockfile {
    pub static fun formatVersion() -> u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static fun diagOk() -> u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    pub static fun diagInvalidLock() -> u32 spec { effects no_alloc, no_recursion; ensures result == 403 } { 403 }
    pub static fun diagPrivilegeEscalation() -> u32 spec { effects no_alloc, no_recursion; ensures result == 436 } { 436 }
    pub static fun diagGrantPinMismatch() -> u32 spec { effects no_alloc, no_recursion; ensures result == 437 } { 437 }

    // Capability bit flags (aligned with `SemEffectCheck`)
    pub static fun capUnsafe() -> u64 spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }
    pub static fun capIoFs() -> u64 spec { effects no_alloc, no_recursion; ensures result == 256 } { 256 }
    pub static fun capIoNet() -> u64 spec { effects no_alloc, no_recursion; ensures result == 512 } { 512 }

    private static fun unpackLit(buf: inout Span<u8>, w0: u64, w1: u64, w2: u64, length n: usize) -> usize
    spec { effects no_alloc, no_recursion; requires buf.count >= 24 && n <= 24; ensures result == n } {
        for i in 0..8 {
            let sh = (i * 8) as u64
            buf[i] = ((w0 >> sh) & 0xFF) as u8
            buf[i + 8] = ((w1 >> sh) & 0xFF) as u8
            buf[i + 16] = ((w2 >> sh) & 0xFF) as u8
        }
        n
    }

    /// Single-source-of-truth `al.lock` v1 keywords (C11-seed-safe, little-endian ASCII words).
    /// Tags: `0`=`version = 1\n`, `1`=`[[package]]\nname = "`, `2`=`"\nversion = "`, `3`=`"\nbucket = `, `4`=`\ntree_sha256 = "`, `5`=`"\nmax_caps = `.
    private static fun fillLockLit(tag: u32, buf: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires buf.count >= 24; ensures result <= 24 } {
        if tag == 0 { return PkgLockfile.unpackLit(&buf, w0: 0x206E_6F69_7372_6576, w1: 0x0000_0000_0A31_203D, w2: 0, length: 12) }
        if tag == 1 { return PkgLockfile.unpackLit(&buf, w0: 0x6761_6B63_6170_5B5B, w1: 0x656D_616E_0A5D_5D65, w2: 0x0000_0000_2220_3D20, length: 20) }
        if tag == 2 { return PkgLockfile.unpackLit(&buf, w0: 0x6F69_7372_6576_0A22, w1: 0x0000_0022_203D_206E, w2: 0, length: 13) }
        if tag == 3 { return PkgLockfile.unpackLit(&buf, w0: 0x7465_6B63_7562_0A22, w1: 0x0000_0000_0020_3D20, w2: 0, length: 11) }
        if tag == 4 { return PkgLockfile.unpackLit(&buf, w0: 0x6873_5F65_6572_740A, w1: 0x2220_3D20_3635_3261, w2: 0, length: 16) }
        PkgLockfile.unpackLit(&buf, w0: 0x6163_5F78_616D_0A22, w1: 0x0000_0020_3D20_7370, w2: 0, length: 13)
    }

    private static fun putLit(out: inout Span<u8>, at pos: usize, tag: u32) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= out.count && out.count <= 1_000_000; ensures result <= out.count +% 1 } {
        var tmp = Span<u8>(stack: 24)
        let n: usize = PkgLockfile.fillLockLit(tag: tag, &tmp)
        if n > out.count -% pos { return out.count +% 1 }
        for i in 0..n { out[pos +% i] = tmp[i] }
        pos +% n
    }

    private static fun putU64Dec(out: inout Span<u8>, at pos: usize, _ val: u64) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= out.count && out.count <= 1_000_000; ensures result <= out.count +% 1 } {
        var tmp = Span<u8>(stack: 24)
        var n: usize = 0
        var v: u64 = val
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
        for i in 0..n { out[pos +% i] = tmp[n -% 1 -% i] }
        pos +% n
    }

    private static fun putHex64(out: inout Span<u8>, at pos: usize, _ val: u64) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= out.count && out.count <= 1_000_000; ensures result <= out.count +% 1 } {
        if 16 > out.count -% pos { return out.count +% 1 }
        for i in 0..16 {
            let nib = ((val >> (((15 -% i) * 4) as u64)) & 0xF) as u8
            out[pos +% i] = nib < 10 ? ('0' +% nib) : ('a' +% (nib -% 10))
        }
        pos +% 16
    }

    /// Formats the deterministic `al.lock` v1 header (`version = 1\n`).
    pub static fun writeHeader(out: inout Span<u8>, at pos: usize) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= out.count && out.count <= 1_000_000; ensures result <= out.count +% 1 } {
        PkgLockfile.putLit(&out, at: pos, tag: 0)
    }

    private static fun putVersionTriple(out: inout Span<u8>, at pos: usize, major: u32, minor: u32, patch: u32) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= out.count && out.count <= 1_000_000; ensures result <= out.count +% 1 } {
        var p: usize = PkgLockfile.putU64Dec(&out, at: pos, major as u64)
        if p >= out.count { return out.count +% 1 }
        out[p] = '.'
        p = PkgLockfile.putU64Dec(&out, at: p +% 1, minor as u64)
        if p >= out.count { return out.count +% 1 }
        out[p] = '.'
        PkgLockfile.putU64Dec(&out, at: p +% 1, patch as u64)
    }

    private static fun putEntryTail(out: inout Span<u8>, at pos: usize, _ entry: LockEntry) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= out.count && out.count <= 1_000_000; ensures result <= out.count +% 1 } {
        var p: usize = PkgLockfile.putLit(&out, at: pos, tag: 3)
        if p > out.count { return out.count +% 1 }
        p = PkgLockfile.putU64Dec(&out, at: p, entry.compatBucket)
        if p > out.count { return out.count +% 1 }
        p = PkgLockfile.putLit(&out, at: p, tag: 4)
        if p > out.count { return out.count +% 1 }
        p = PkgLockfile.putHex64(&out, at: p, entry.treeHash)
        if p > out.count { return out.count +% 1 }
        p = PkgLockfile.putLit(&out, at: p, tag: 5)
        if p > out.count { return out.count +% 1 }
        p = PkgLockfile.putU64Dec(&out, at: p, entry.maxCaps)
        if p >= out.count { return out.count +% 1 }
        out[p] = '\n'
        p +% 1
    }

    /// Formats one deterministic `[[package]]` entry into `out[pos..)`; returns next cursor or `out.count +% 1` on overflow.
    pub static fun writeEntry(out: inout Span<u8>, at pos: usize, _ name: Span<u8>, nameLen: usize, _ entry: LockEntry) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= out.count && out.count <= 1_000_000 && nameLen <= name.count && nameLen <= 4_096; ensures result <= out.count +% 1 } {
        if pos >= out.count { return out.count +% 1 }
        out[pos] = '\n'
        var p: usize = PkgLockfile.putLit(&out, at: pos +% 1, tag: 1)
        if p > out.count || nameLen > out.count -% p { return out.count +% 1 }
        for i in 0..nameLen { out[p +% i] = name[i] }
        p = PkgLockfile.putLit(&out, at: p +% nameLen, tag: 2)
        if p > out.count { return out.count +% 1 }
        p = PkgLockfile.putVersionTriple(&out, at: p, major: entry.major, minor: entry.minor, patch: entry.patch)
        p > out.count ? (out.count +% 1) : PkgLockfile.putEntryTail(&out, at: p, entry)
    }

    private static fun parseU64(_ src: Span<u8>, at pos: usize, end limit: usize, valOut: inout Span<u64>) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= limit && limit <= src.count && valOut.count >= 1; ensures result <= limit } {
        var p: usize = pos
        var acc: u64 = 0
        for p < limit && src[p] >= '0' && src[p] <= '9' invariant p >= pos && p <= limit limit (limit -% p) +% 1 {
            acc = (acc *% 10) +% ((src[p] -% '0') as u64)
            p +%= 1
        }
        valOut[0] = acc
        p
    }

    private static fun parseHex64(_ src: Span<u8>, at pos: usize, end limit: usize, valOut: inout Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires pos <= limit && limit <= src.count && valOut.count >= 1 } {
        if limit -% pos < 16 { return false }
        var acc: u64 = 0
        for i in 0..16 {
            let c: u8 = src[pos +% i]
            var d: u64 = 16
            if c >= '0' && c <= '9' { d = (c -% '0') as u64 }
            else if c >= 'a' && c <= 'f' { d = (10 +% (c -% 'a')) as u64 }
            else if c >= 'A' && c <= 'F' { d = (10 +% (c -% 'A')) as u64 }
            if d >= 16 { return false }
            acc = (acc << 4) | d
        }
        valOut[0] = acc
        true
    }

    private static fun matchLit(_ src: Span<u8>, at pos: usize, end limit: usize, tag: u32) -> bool
    spec { effects no_alloc, no_recursion; requires pos <= limit && limit <= src.count } {
        var tmp = Span<u8>(stack: 24)
        let n: usize = PkgLockfile.fillLockLit(tag: tag, &tmp)
        if n > limit -% pos { return false }
        for i in 0..n {
            if src[pos +% i] != tmp[i] { return false }
        }
        true
    }

    private static fun parseVersionFields(
        _ src: Span<u8>, at pos: usize, end limit: usize, outFields: inout Span<u64>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= limit && limit <= src.count && outFields.count >= 7 } {
        var tmp = Span<u64>(stack: 1)
        let pMaj: usize = PkgLockfile.parseU64(src, at: pos, end: limit, &tmp)
        if pMaj == pos || pMaj >= limit || src[pMaj] != '.' { return 0 }
        outFields[2] = tmp[0]
        let pMin: usize = PkgLockfile.parseU64(src, at: pMaj +% 1, end: limit, &tmp)
        if pMin == pMaj +% 1 || pMin >= limit || src[pMin] != '.' { return 0 }
        outFields[3] = tmp[0]
        let pPat: usize = PkgLockfile.parseU64(src, at: pMin +% 1, end: limit, &tmp)
        if pPat == pMin +% 1 { return 0 }
        outFields[4] = tmp[0]
        pPat
    }

    private static fun parseTailFields(
        _ src: Span<u8>, at pos: usize, end limit: usize, outFields: inout Span<u64>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= limit && limit <= src.count && outFields.count >= 7 } {
        if !PkgLockfile.matchLit(src, at: pos, end: limit, tag: 3) { return 0 }
        var tmp = Span<u64>(stack: 1)
        let pB: usize = PkgLockfile.parseU64(src, at: pos +% 11, end: limit, &tmp)
        if pB == pos +% 11 || !PkgLockfile.matchLit(src, at: pB, end: limit, tag: 4) { return 0 }
        outFields[1] = tmp[0]
        if !PkgLockfile.parseHex64(src, at: pB +% 16, end: limit, &tmp) { return 0 }
        outFields[5] = tmp[0]
        let afterHex: usize = pB +% 32
        if !PkgLockfile.matchLit(src, at: afterHex, end: limit, tag: 5) { return 0 }
        let pCap: usize = PkgLockfile.parseU64(src, at: afterHex +% 13, end: limit, &tmp)
        if pCap == afterHex +% 13 || pCap >= limit || src[pCap] != '\n' { return 0 }
        outFields[6] = tmp[0]
        pCap +% 1
    }

    private static fun skipLockWS(_ src: Span<u8>, at startPos: usize, end limit: usize) -> usize
    spec { effects no_alloc, no_recursion; requires startPos <= limit && limit <= src.count; ensures result >= startPos && result <= limit } {
        var p: usize = startPos
        for p < limit && (src[p] == '\n' || src[p] == '\r' || src[p] == ' ') invariant p >= startPos && p <= limit limit (limit -% p) +% 1 {
            p +%= 1
        }
        p
    }

    /// Parses one `[[package]]` block starting at `pos` (`src[pos..limit)`) into `outFields[0..7)`. Returns next offset, or `0` on error.
    pub static fun parseEntryFields(
        _ src: Span<u8>, at startPos: usize, end limit: usize, outFields: inout Span<u64>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires startPos <= limit && limit <= src.count && limit <= 1_000_000 && outFields.count >= 7
    } {
        var p: usize = PkgLockfile.skipLockWS(src, at: startPos, end: limit)
        if !PkgLockfile.matchLit(src, at: p, end: limit, tag: 1) { return 0 }
        p +%= 20
        let nStart: usize = p
        for p < limit && src[p] != '"' invariant p >= nStart && p <= limit limit (limit -% p) +% 1 { p +%= 1 }
        if p >= limit || p == nStart { return 0 }
        outFields[0] = PkgMangle.hashBytes(src[nStart..p], length: p -% nStart)
        if !PkgLockfile.matchLit(src, at: p, end: limit, tag: 2) { return 0 }
        let pPat: usize = PkgLockfile.parseVersionFields(src, at: p +% 13, end: limit, &outFields)
        pPat == 0 ? 0 : PkgLockfile.parseTailFields(src, at: pPat, end: limit, &outFields)
    }

    /// Looks up a pinned `[capabilities.grants]` ceiling for exact `(nameHash, compatBucket, treeHash)`.
    /// `grantWords` layout (4 `u64` words/grant): `[nameHash, compatBucket, treeHash, grantedCaps]`.
    /// Returns `0` (pure, zero privilege) if no exact triple matches — preventing cross-major or tampered-tree grant inheritance!
    pub static fun lookupPinnedGrant(
        _ grantWords: Span<u64>, grantCount: usize, nameHash: u64, compatBucket: u64, treeHash: u64
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires grantCount <= 1_024 && grantCount * 4 <= grantWords.count
    } {
        for i in 0..grantCount {
            let b: usize = i * 4
            if grantWords[b] == nameHash && grantWords[b + 1] == compatBucket && grantWords[b + 2] == treeHash {
                return grantWords[b + 3]
            }
        }
        0
    }

    private static fun attenuatePass(
        pkgCount: usize, _ rowPtr: Span<u32>, _ colIdx: Span<u32>, effCeiling: inout Span<u64>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pkgCount >= 1 && pkgCount <= 1_024 && pkgCount <= effCeiling.count } {
        var changed = false
        for u in 0..pkgCount {
            if u + 1 >= rowPtr.count { continue }
            let start = rowPtr[u] as usize
            let end = rowPtr[u + 1] as usize
            if start > end || end > colIdx.count { continue }
            for e in start..end {
                let v = colIdx[e] as usize
                if v > 0 && v < pkgCount {
                    let atten: u64 = effCeiling[v] & effCeiling[u]
                    if atten != effCeiling[v] {
                        effCeiling[v] = atten
                        changed = true
                    }
                }
            }
        }
        changed
    }

    /// Runs **`AL-SEC-36` Greatest-Fixpoint Transitive Capability Attenuation** over a package CSR graph (`rowPtr`, `colIdx`).
    /// Fails closed with `(diagPrivilegeEscalation = 436, offendingPkgIdx)` in `diagOut[0..2]` on any escalation.
    pub static fun validateCapabilityGrants(
        pkgCount: usize, _ rowPtr: Span<u32>, _ colIdx: Span<u32>,
        _ pkgTriples: Span<u64>, _ requestedCaps: Span<u64>,
        _ grantWords: Span<u64>, grantCount: usize, rootCaps: u64,
        effCeiling: inout Span<u64>, diagOut: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires pkgCount >= 1 && pkgCount <= 1_024 && pkgCount * 3 <= pkgTriples.count
        requires pkgCount <= requestedCaps.count && pkgCount <= effCeiling.count
        requires grantCount <= 1_024 && grantCount * 4 <= grantWords.count && diagOut.count >= 2
    } {
        diagOut[0] = 0
        diagOut[1] = 0
        effCeiling[0] = rootCaps
        for v in 1..pkgCount {
            effCeiling[v] = PkgLockfile.lookupPinnedGrant(
                grantWords, grantCount: grantCount,
                nameHash: pkgTriples[v * 3], compatBucket: pkgTriples[v * 3 + 1], treeHash: pkgTriples[v * 3 + 2]
            )
        }
        for _pass in 0..pkgCount {
            if !PkgLockfile.attenuatePass(pkgCount: pkgCount, rowPtr, colIdx, &effCeiling) { break }
        }
        for u in 0..pkgCount {
            if (requestedCaps[u] & (~effCeiling[u])) != 0 {
                diagOut[0] = PkgLockfile.diagPrivilegeEscalation()
                diagOut[1] = u as u32
                return PkgLockfile.diagPrivilegeEscalation()
            }
        }
        0
    }
    /// Writes one `(nameHash, compatBucket, treeHash)` identity triple into `pkgTriples[idx*3 .. idx*3+3)`.
    pub static fun setPkgTriple(pkgTriples: inout Span<u64>, idx: usize, nameHash: u64, bucket: u64, treeHash: u64)
    spec { effects no_alloc, no_recursion; requires idx * 3 + 3 <= pkgTriples.count } {
        pkgTriples[idx * 3] = nameHash
        pkgTriples[idx * 3 + 1] = bucket
        pkgTriples[idx * 3 + 2] = treeHash
    }

    /// Writes one pinned capability grant `(nameHash, compatBucket, treeHash, caps)` into `grantWords[idx*4 .. idx*4+4)`.
    pub static fun setGrant(grantWords: inout Span<u64>, idx: usize, nameHash: u64, bucket: u64, treeHash: u64, caps: u64)
    spec { effects no_alloc, no_recursion; requires idx * 4 + 4 <= grantWords.count } {
        grantWords[idx * 4] = nameHash
        grantWords[idx * 4 + 1] = bucket
        grantWords[idx * 4 + 2] = treeHash
        grantWords[idx * 4 + 3] = caps
    }
}

test "PkgLockfile v1 round-trips deterministically & AL-SEC-36 blocks cross-major and transitive privilege escalation" {
    let name: Span<u8> = "codec"
    let b1: u64 = PkgMangle.compatBucket(major: 1, minor: 4, patch: 0)
    let b2: u64 = PkgMangle.compatBucket(major: 2, minor: 0, patch: 0)
    let net: u64 = PkgLockfile.capIoNet()
    let entry = LockEntry(
        nameHash: PkgMangle.hashBytes(name, length: 5), compatBucket: b1,
        major: 1, minor: 4, patch: 0, treeHash: 0x0123_4567_89AB_CDEF, maxCaps: net
    )
    var buf = Span<u8>(stack: 256)
    let p0: usize = PkgLockfile.writeHeader(&buf, at: 0)
    let p1: usize = PkgLockfile.writeEntry(&buf, at: p0, name, nameLen: 5, entry)
    expect(p1 > p0 && p1 <= buf.count)
    var fields = Span<u64>(stack: 7)
    let nextP: usize = PkgLockfile.parseEntryFields(buf, at: p0, end: p1, &fields)
    expect(nextP == p1 && fields[0] == entry.nameHash && fields[1] == b1 && fields[2] == 1 && fields[3] == 4 && fields[4] == 0 && fields[5] == 0x0123_4567_89AB_CDEF && fields[6] == net)

    // AL-SEC-36: App(0) -> Mid(1, pure) -> Leaf(2, pinned io.net grant). Mid=0 attenuates Leaf to 0 -> rejected (436)!
    var rp = Span<u32>(stack: 4)
    rp[0] = 0
    rp[1] = 1
    rp[2] = 2
    rp[3] = 2
    var ci = Span<u32>(stack: 2)
    ci[0] = 1
    ci[1] = 2
    var triples = Span<u64>(stack: 9)
    PkgLockfile.setPkgTriple(&triples, idx: 0, nameHash: 10, bucket: b1, treeHash: 0xAAAA)
    PkgLockfile.setPkgTriple(&triples, idx: 1, nameHash: 20, bucket: b1, treeHash: 0xBBBB)
    PkgLockfile.setPkgTriple(&triples, idx: 2, nameHash: entry.nameHash, bucket: b1, treeHash: 0xCCCC)
    var req = Span<u64>(stack: 3)
    req[0] = net
    req[1] = 0
    req[2] = net
    var grants = Span<u64>(stack: 8)
    PkgLockfile.setGrant(&grants, idx: 0, nameHash: entry.nameHash, bucket: b1, treeHash: 0xCCCC, caps: net)
    var eff = Span<u64>(stack: 3)
    var diag = Span<u32>(stack: 2)
    let esc: u32 = PkgLockfile.validateCapabilityGrants(pkgCount: 3, rp, ci, triples, req, grants, grantCount: 1, rootCaps: net, &eff, &diag)
    expect(esc == PkgLockfile.diagPrivilegeEscalation() && diag[1] == 2)

    // Granting Mid(1) io.net passes (0); bumping Leaf(2) to major bucket b2 OR changing treeHash revokes grant (436)!
    PkgLockfile.setGrant(&grants, idx: 1, nameHash: 20, bucket: b1, treeHash: 0xBBBB, caps: net)
    expect(PkgLockfile.validateCapabilityGrants(pkgCount: 3, rp, ci, triples, req, grants, grantCount: 2, rootCaps: net, &eff, &diag) == 0)
    triples[7] = b2
    expect(PkgLockfile.validateCapabilityGrants(pkgCount: 3, rp, ci, triples, req, grants, grantCount: 2, rootCaps: net, &eff, &diag) == PkgLockfile.diagPrivilegeEscalation())
    triples[7] = b1
    triples[8] = 0xDEAD
    expect(PkgLockfile.validateCapabilityGrants(pkgCount: 3, rp, ci, triples, req, grants, grantCount: 2, rootCaps: net, &eff, &diag) == PkgLockfile.diagPrivilegeEscalation())
}
