/// Wave 108 (`t1186` — `W108-B`) Verification Suite: Monorepo-Scale `compiler/pkg/` (`4,096` Pkgs / `262,144` Files / 4x Lockfile, AlMeta & AlCertBundle).
///
/// Proves every raised `compiler/pkg/` ceiling past its legacy Wave 104 cap with 0 leaks (`--sanitize=all --check-leaks`):
/// 1. `PkgResolver.resolve`: resolves 1,500 distinct packages (> legacy 1,024 cap) & checks `checkDirectImport` at idx 1499;
/// 2. `HierSeal`: seals & verifies 1,500 packages (> 1,024) and 70,000 files (> legacy 65,536 cap) with O(1) CAS & tamper catch;
/// 3. `PkgLockfile`: round-trips 1,500 `al.lock` v1 entries & runs `AL-SEC-36` capability attenuation on 1,500 packages (> 1,024);
/// 4. `AlMeta`: serializes, integrity-verifies & `CH-10` early-cutoffs 5,000 symbols & 1,500 deps (> legacy 4,096 / 1,024 caps);
/// 5. `AlCertBundle`: emits, RFC 8032 Ed25519-signs & replays a 648-word embedded `AlCertKernel` EUF proof (> legacy 512 cap).
proven mod compiler.tests.t_w108_pkg_monorepo_caps

use compiler.crypto.ed25519_fe
use compiler.pkg.alcert_bundle
use compiler.pkg.almeta
use compiler.pkg.hier_seal
use compiler.pkg.lockfile
use compiler.pkg.mangle
use compiler.pkg.resolver
use compiler.tcb.al_cert

fun buildEufCert648(cert: inout Span<u32>) -> usize {
    // 161-step EUF transitivity chain: 1 + 3 + 161*4 = 648 words (> legacy 512 maxCertWords cap!)
    let nSteps: u32 = 161
    let payloadLen: u32 = 3 +% (nSteps *% 4)
    cert[0] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleEufAxiom, payloadWords: payloadLen)
    cert[1] = nSteps
    cert[2] = 100
    cert[3] = 181
    cert[4] = 5
    cert[5] = 100
    cert[6] = 101
    cert[7] = 1
    for k in 1..81 {
        let ku = k as u32
        let sAx: usize = (k *% 2) -% 1
        let oAx: usize = 4 +% (sAx *% 4)
        cert[oAx] = 5
        cert[oAx +% 1] = 100 +% ku
        cert[oAx +% 2] = 101 +% ku
        cert[oAx +% 3] = 1
        let sTr: usize = k *% 2
        let oTr: usize = 4 +% (sTr *% 4)
        cert[oTr] = 3
        cert[oTr +% 1] = 100
        cert[oTr +% 2] = 101 +% ku
        cert[oTr +% 3] = ((sAx -% 1) as u32) | ((sAx as u32) << 16)
    }
    (1 +% payloadLen) as usize
}

test "W108-B: PkgResolver resolves 1,500 packages (> legacy 1,024 cap) with direct-import isolation" {
    expect(PkgResolver.maxPackages() == 4_096)
    let nPkg: usize = 1_500
    let nEdges: usize = 1_499
    let b1: u64 = PkgMangle.compatBucket(major: 1, minor: 0, patch: 0)
    let v1: u64 = PkgMangle.packVersion(major: 1, minor: 0, patch: 0)

    var cands = Span<u64>.allocate(count: nPkg *% 6)
    var edges = Span<u64>.allocate(count: nEdges *% 6)
    var patches = Span<u64>(stack: 3)
    var roots = Span<u32>(stack: 1)
    var sel = Span<u64>.allocate(count: 16_384)
    defer { cands.deallocate() }
    defer { edges.deallocate() }
    defer { sel.deallocate() }

    // Candidate 0 = root monorepo app depending on packages 1..1499
    PkgResolver.setCandidate(&cands, idx: 0, nameHash: 1_000_000, bucket: b1, packedVer: v1, sourceHash: 1, depOff: 0, depCnt: nEdges)
    for k in 1..nPkg {
        let h: u64 = 1_000_000 +% (k as u64)
        PkgResolver.setCandidate(&cands, idx: k, nameHash: h, bucket: b1, packedVer: v1, sourceHash: (k as u64) +% 1, depOff: 0, depCnt: 0)
        PkgResolver.setEdge(&edges, idx: k -% 1, targetNameHash: h, targetBucket: b1, minVer: v1, maxVer: 0, isExact: false)
    }
    roots[0] = 0

    let res: ResolveResult = PkgResolver.resolve(cands, candCount: nPkg, edges, edgeCount: nEdges, patches, patchCount: 0, roots, rootCount: 1, &sel)
    let okDirect: u32 = PkgResolver.checkDirectImport(cands, candCount: nPkg, edges, edgeCount: nEdges, importerCandIdx: 0, importedNameHash: 1_001_499)
    let okPhantom: u32 = PkgResolver.checkDirectImport(cands, candCount: nPkg, edges, edgeCount: nEdges, importerCandIdx: 1, importedNameHash: 1_001_499)
    expect(res.status == 0 && res.selectedCount == 1_500 && okDirect == 0 && okPhantom == PkgResolver.statusPhantomImport())
}

test "W108-B: HierSeal seals & verifies 1,500 packages (>1,024) & 70,000 files (>65,536)" {
    expect(HierSeal.maxPackages() == 4_096 && HierSeal.maxFiles() == 262_144)
    var hdr = Span<u64>(stack: 4)
    hdr[0] = 0x1111_2222
    hdr[1] = 0x3333_4444
    hdr[2] = 0x5555_6666
    hdr[3] = 0x7777_8888

    // 1,500 packages (1,499 O(1) CAS + 1 local workspace with 70,000 tracked files)
    let pkgCnt: usize = 1_500
    let fileCnt: usize = 70_000
    var pkgs = Span<u64>.allocate(count: pkgCnt *% 6)
    var files = Span<u64>.allocate(count: fileCnt *% 5)
    let sealBytes: usize = HierSeal.sealSize(pkgCount: pkgCnt, fileCount: fileCnt)
    var seal = Span<u8>.allocate(count: sealBytes)
    defer { pkgs.deallocate() }
    defer { files.deallocate() }
    defer { seal.deallocate() }

    for p in 0..1_499 {
        let b: usize = p *% 6
        pkgs[b] = 0xCAFE_0000 +% (p as u64)
        pkgs[b +% 1] = HierSeal.pkgImmutableCas() as u64
        pkgs[b +% 2] = 0
        pkgs[b +% 3] = 0xAA00_0000 +% (p as u64)
        pkgs[b +% 4] = 0xBB00_0000 +% (p as u64)
        pkgs[b +% 5] = 0xCC00_0000 +% (p as u64)
    }
    let lb: usize = 1_499 *% 6
    pkgs[lb] = 0xDEAD_BEEF
    pkgs[lb +% 1] = (HierSeal.pkgMutableLocal() as u64) | (0 << 32)
    pkgs[lb +% 2] = fileCnt as u64
    for f in 0..fileCnt {
        let fb: usize = f *% 5
        files[fb] = (f as u64) +% 1
        files[fb +% 1] = 1_760_000_000
        files[fb +% 2] = 512
        files[fb +% 3] = (f as u64) +% 100
        files[fb +% 4] = 1_760_000_000
    }
    let wrote: usize = HierSeal.emitSeal(hdr, pkgs, pkgCount: pkgCnt, files, fileCount: fileCnt, &seal)
    var stats = Span<u32>(stack: 1)
    let rcHit: u32 = HierSeal.verifySeal(seal, sealLen: wrote, hdr, pkgs, curPkgCount: pkgCnt, files, curFileCount: fileCnt, &stats)
    files[69_999 *% 5 +% 1] = 1_760_000_001
    let rcMiss: u32 = HierSeal.verifySeal(seal, sealLen: wrote, hdr, pkgs, curPkgCount: pkgCnt, files, curFileCount: fileCnt, &stats)
    expect(wrote == sealBytes && rcHit == HierSeal.hit() && stats[0] == 70_000 && rcMiss == HierSeal.missLocalFile())
}

test "W108-B: PkgLockfile round-trips 1,500 entries & validates AL-SEC-36 grants on 1,500 packages (>1,024)" {
    let nPkg: usize = 1_500
    let b1: u64 = PkgMangle.compatBucket(major: 1, minor: 0, patch: 0)
    let net: u64 = PkgLockfile.capIoNet()
    var lockBuf = Span<u8>.allocate(count: 262_144)
    defer { lockBuf.deallocate() }
    var pos: usize = PkgLockfile.writeHeader(&lockBuf, at: 0)
    let pStart: usize = pos
    let pkgName: Span<u8> = b"monopkg"
    let pNameH: u64 = PkgMangle.hashBytes(pkgName, length: 7)
    for k in 0..nPkg {
        let e = LockEntry(nameHash: pNameH, compatBucket: b1, major: 1, minor: 0, patch: k as u32, treeHash: 0x0100_0000 +% (k as u64), maxCaps: net)
        pos = PkgLockfile.writeEntry(&lockBuf, at: pos, pkgName, nameLen: 7, e)
    }
    var cur: usize = pStart
    var fields = Span<u64>(stack: 7)
    var parsed: usize = 0
    for _i in 0..nPkg {
        let nx: usize = PkgLockfile.parseEntryFields(lockBuf, at: cur, end: pos, &fields)
        if nx == 0 { break }
        cur = nx
        parsed +%= 1
    }
    let roundTripOk: bool = pos <= lockBuf.count && parsed == nPkg && cur == pos && fields[4] == 1_499

    // AL-SEC-36 over 1,500 packages: root(0) -> pkg(1..1499); all granted except pkg 1499 requests unauthorized net!
    var rp = Span<u32>.allocate(count: nPkg +% 1)
    var ci = Span<u32>.allocate(count: nPkg)
    var triples = Span<u64>.allocate(count: nPkg *% 3)
    var req = Span<u64>.allocate(count: nPkg)
    var grants = Span<u64>.allocate(count: nPkg *% 4)
    var eff = Span<u64>.allocate(count: nPkg)
    defer { rp.deallocate() }
    defer { ci.deallocate() }
    defer { triples.deallocate() }
    defer { req.deallocate() }
    defer { grants.deallocate() }
    defer { eff.deallocate() }

    rp[0] = 0
    rp[1] = (nPkg -% 1) as u32
    for k in 2..(nPkg +% 1) { rp[k] = (nPkg -% 1) as u32 }
    PkgLockfile.setPkgTriple(&triples, idx: 0, nameHash: 1, bucket: b1, treeHash: 1)
    req[0] = net
    for k in 1..nPkg {
        ci[k -% 1] = k as u32
        let h: u64 = 100 +% (k as u64)
        let t: u64 = 10_000 +% (k as u64)
        PkgLockfile.setPkgTriple(&triples, idx: k, nameHash: h, bucket: b1, treeHash: t)
        PkgLockfile.setGrant(&grants, idx: k -% 1, nameHash: h, bucket: b1, treeHash: t, caps: k == 1_499 ? 0 : net)
        req[k] = net
    }
    var diag = Span<u32>(stack: 2)
    let esc: u32 = PkgLockfile.validateCapabilityGrants(pkgCount: nPkg, rp, ci, triples, req, grants, grantCount: nPkg -% 1, rootCaps: net, &eff, &diag)
    expect(roundTripOk && esc == PkgLockfile.diagPrivilegeEscalation && diag[1] == 1_499)
}

test "W108-B: AlMeta handles 5,000 symbols & 1,500 deps (>4,096 / 1,024 caps) with CH-10 early cutoff" {
    expect(AlMeta.maxSymbols() == 16_384 && AlMeta.maxDeps() == 4_096)
    let nSyms: usize = 5_000
    let nDeps: usize = 1_500
    let need: usize = AlMeta.encodedSize(symCount: nSyms, depCount: nDeps)
    var syms = Span<u64>.allocate(count: nSyms *% 7)
    var deps = Span<u64>.allocate(count: nDeps *% 4)
    var sec2 = Span<u64>(stack: 4)
    var metaA = Span<u8>.allocate(count: need)
    var metaB = Span<u8>.allocate(count: need)
    defer { syms.deallocate() }
    defer { deps.deallocate() }
    defer { metaA.deallocate() }
    defer { metaB.deallocate() }

    for s in 0..nSyms {
        AlMeta.setSymbolDesc(&syms, idx: s, nameHash: (s as u64) +% 1, sigOrTypeHash: 0xAA00 +% (s as u64), sizeBytes: 8, alignBytes: 8, fieldOffset: 0, flags: AlMeta.flagPubFn, effectsMask: 0, codableTag: s as u64, staticLetValHash: 0)
    }
    for d in 0..nDeps {
        deps[d *% 4] = (d as u64) +% 10
        deps[d *% 4 +% 1] = (d as u64) +% 20
        deps[d *% 4 +% 2] = (d as u64) +% 30
        deps[d *% 4 +% 3] = (d as u64) +% 40
    }
    let nA: usize = AlMeta.serialize(pkgIdHash: 0xBEEF, targetArch: AlMeta.archArm64, privateBodyDigest: 0x1111, syms, symCount: nSyms, sec2, deps, depCount: nDeps, effectSummary: 1, alCertDigest: 2, &metaA)
    let nB: usize = AlMeta.serialize(pkgIdHash: 0xBEEF, targetArch: AlMeta.archArm64, privateBodyDigest: 0x9999, syms, symCount: nSyms, sec2, deps, depCount: nDeps, effectSummary: 1, alCertDigest: 2, &metaB)
    var ih = Span<u64>(stack: 4)
    let hdr: AlMetaHeader = AlMeta.deserializeHeader(metaA, length: nA, &ih)
    var descLast = Span<u64>(stack: 7)
    let readOk: bool = AlMeta.readSymbolDesc(metaA, length: nA, idx: 4_999, &descLast)
    let cutOk: bool = AlMeta.earlyCutoffMatch(metaA, oldLen: nA, metaB, newLen: nB)
    expect(nA == need && hdr.valid && hdr.symCount == 5_000 && hdr.depCount == 1_500 && readOk && descLast[5] == 4_999 && cutOk)
}

test "W108-B: AlCertBundle signs & replays 648-word embedded AlCertKernel EUF proof (> legacy 512 cap)" {
    expect(AlCertBundle.maxCertWords() == 2_048)
    var cert = Span<u32>.allocate(count: 1024)
    defer { cert.deallocate() }
    let certWords: usize = buildEufCert648(&cert)
    var digests = Span<u64>(stack: 20)
    for i in 0..20 { digests[i] = (i as u64) *% 0x1010_0101 +% 9 }
    var seed = Span<u8>(stack: 32)
    Ed25519Fe.storeLe64(&seed, at: 0, 0x605afdef9db1619d)
    Ed25519Fe.storeLe64(&seed, at: 8, 0xc42cec92f44a84ba)
    Ed25519Fe.storeLe64(&seed, at: 16, 0x1969327b69c54944)
    Ed25519Fe.storeLe64(&seed, at: 24, 0x607fae1c03ac3b70)
    var pk = Span<u8>(stack: 32)
    let flags: u32 = AlCertBundle.flagZeroUnsafe | AlCertBundle.flagPostRaCt | AlCertBundle.flagSignedEd25519
    let bSize: usize = AlCertBundle.bundleSize(certWords: certWords, hasSig: true)
    var bundle = Span<u8>.allocate(count: bSize)
    defer { bundle.deallocate() }
    let wrote: usize = AlCertBundle.emitSignedBundle(flags: flags, targetArch: 0x61726D3634, digests, cert, certWords: certWords, seed, &pk, &bundle)
    let vOk: u32 = AlCertBundle.verifyBundle(bundle, bufLen: wrote, requiredFlags: flags, replayAlCert: true, requireSigned: true, pk)
    bundle[400] = bundle[400] ^ 1
    let vTamper: u32 = AlCertBundle.verifyBundle(bundle, bufLen: wrote, requiredFlags: flags, replayAlCert: true, requireSigned: true, pk)
    expect(certWords == 648 && wrote == bSize && vOk == AlCertBundle.ok() && vTamper == AlCertBundle.errIntegrity)
}
