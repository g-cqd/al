/// Verification suite for Wave 48 (`t830`, BSOTA-23):
/// 1. Hybrid 3-tier `spec { equiv(scalar) }` (`SimdEquiv`): Tier 1 lane-wise algebraic PASS + mismatch REJECT,
///    Tier 2 RUP-certified `QF_BV` miter PASS/REJECT, Tier 3 honestly-labeled FP/crypto differential verdict;
/// 2. `Faial` + `WarpDRF` Metal `simdgroup` verifier (`GpuFaialWarp`): affine MAP race-freedom PASS,
///    data-race REJECT with exact `(t1, t2)` witness, divergent `threadgroup_barrier` & `simdgroup` REJECT;
/// 3. Official ARMv9/M4+ SME target feature (`TargetMask.featArm64Sme`, `fromName("sme")`);
/// 4. Opt-in `--embed-manifest` `352`-byte fixed binary `SafetyManifest` encode/verify/1-bit-tamper-reject!
mod compiler.tests.t_equiv_faial_sme_manifest

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.crypto.ed25519_fe
use compiler.crypto.sha256
use compiler.lexer.lexer
use compiler.pkg.alcert_bundle
use compiler.sema.target_mask
use compiler.verify.gpu_faial_warp
use compiler.verify.simd_equiv

suite "BSOTA-23: Hybrid 3-Tier equiv(scalar), Faial/WarpDRF, @target(sme) & 352B SafetyManifest (t830)" {
    test "SimdEquiv Tier 1 lane-wise, Tier 2 RUP QF_BV, Tier 3 labeled differential, and spec { equiv(scalar) } parsing" {
        // Parse `spec { equiv(addScalar) }` cleanly from real al source
        let src: Span<u8> = b"proven mod vec\npub fun addVec(_ a: u32, _ b: u32) -> u32 spec { equiv(addScalar) } { a +% b }\n"
        var toks = Span<u64>(stack: 64)
        var scratch = Span<u8>(stack: 16)
        var ast = Span<u32>(stack: 128)
        var extra = Span<u32>(stack: 128)
        var st = Span<u32>(stack: 16)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
        expect(root != 0 && st[3] == 0)
        let fnNode: u32 = extra[AstArena.nodeA(ast, root) as usize]
        var eqSpan = Span<usize>(stack: 2)
        expect(SimdEquiv.parseEquivTarget(src, toks[0..tn], ast, fnNode: fnNode, &eqSpan))
        expect(eqSpan[1] == 9 && src[eqSpan[0]] == 'a' && src[eqSpan[0] +% 8] == 'r')

        // Tier 1: commutative add + xor lane-wise pipeline -> verdictProven (0); broken sub -> verdictRefuted (1)
        var sc = Span<u32>(stack: 4)
        var sm = Span<u32>(stack: 4)
        sc[0] = SimdEquiv.packOp(opCode: SimdEquiv.opAdd, dst: 2, lhs: 0, rhs: 1)
        sc[1] = SimdEquiv.packOp(opCode: SimdEquiv.opXor, dst: 3, lhs: 2, rhs: 1)
        sm[0] = SimdEquiv.packOp(opCode: SimdEquiv.opAdd, dst: 2, lhs: 1, rhs: 0)
        sm[1] = SimdEquiv.packOp(opCode: SimdEquiv.opXor, dst: 3, lhs: 1, rhs: 2)
        expect(SimdEquiv.verifyTier1LaneWise(sc, scalarCount: 2, sm, simdCount: 2, lanes: 8) == SimdEquiv.verdictProven)
        sm[0] = SimdEquiv.packOp(opCode: SimdEquiv.opSub, dst: 2, lhs: 0, rhs: 1)
        expect(SimdEquiv.verifyTier1LaneWise(sc, scalarCount: 2, sm, simdCount: 2, lanes: 8) == SimdEquiv.verdictRefuted)

        // Tier 1 escalates non-associative FP reduction -> verdictDifferential (2) (NEVER falsely proven!)
        sc[0] = SimdEquiv.packOp(opCode: SimdEquiv.opFpReduce, dst: 2, lhs: 0, rhs: 1)
        sm[0] = SimdEquiv.packOp(opCode: SimdEquiv.opFpReduce, dst: 2, lhs: 0, rhs: 1)
        expect(SimdEquiv.verifyTier1LaneWise(sc, scalarCount: 1, sm, simdCount: 1, lanes: 4) == SimdEquiv.verdictDifferential)

        // Tier 2: RUP-certified QF_BV bit-blast miter
        expect(SimdEquiv.verifyTier2BitBlastRup(scalarOp: SimdEquiv.opAnd, simdOp: SimdEquiv.opAnd, bitWidth: 64) == SimdEquiv.verdictProven)
        expect(SimdEquiv.verifyTier2BitBlastRup(scalarOp: SimdEquiv.opAnd, simdOp: SimdEquiv.opXor, bitWidth: 64) == SimdEquiv.verdictRefuted)

        // Tier 3: labeled FP differential within ULP tolerance = 2 -> verdictDifferential (2); exceeds -> verdictRefuted (1)
        var sVals = Span<u64>(stack: 4)
        var vVals = Span<u64>(stack: 4)
        sVals[0] = 0x4049_0FDB
        vVals[0] = 0x4049_0FDD
        expect(SimdEquiv.verifyTier3Differential(sVals, vVals, sampleCount: 1, maxUlpTol: 2) == SimdEquiv.verdictDifferential)
        expect(SimdEquiv.verifyTier3Differential(sVals, vVals, sampleCount: 1, maxUlpTol: 1) == SimdEquiv.verdictRefuted)
    }

    test "GpuFaialWarp proves affine MAP disjointness and rejects data races, barrier divergence & simdgroup divergence" {
        var acc = Span<u32>(stack: 24)
        var acnt = Span<usize>(stack: 1)
        // Race-free disjoint write `buf0[tid * 2 + 0]` + read `buf0[tid * 2 + 1]`
        GpuFaialWarp.pushAccess(bufId: 0, isWrite: 1, stride: 2, offset: 0, loTid: 0, hiTid: 64, &acc, &acnt)
        GpuFaialWarp.pushAccess(bufId: 0, isWrite: 0, stride: 2, offset: 1, loTid: 0, hiTid: 64, &acc, &acnt)
        var ops = Span<u32>(stack: 24)
        var ocnt = Span<usize>(stack: 1)
        GpuFaialWarp.pushCollective(kind: GpuFaialWarp.kindBarrier, isUniformCtrl: 1, activeLaneMask: GpuFaialWarp.simdgroupFullMask, siteId: 1, &ops, &ocnt)
        GpuFaialWarp.pushCollective(kind: GpuFaialWarp.kindSimdgroupMatrix, isUniformCtrl: 1, activeLaneMask: GpuFaialWarp.simdgroupFullMask, siteId: 2, &ops, &ocnt)
        var diag = Span<u32>(stack: 2)
        expect(GpuFaialWarp.verifyKernel(acc, accessCount: acnt[0], tgSize: 64, ops, opCount: ocnt[0], &diag) == GpuFaialWarp.diagClean)

        // Divergent `simd_shuffle` with partial active lane mask (0x0000_FFFF) -> diagSimdgroupDivergence (3)!
        GpuFaialWarp.pushCollective(kind: GpuFaialWarp.kindSimdShuffle, isUniformCtrl: 1, activeLaneMask: 0x0000_FFFF, siteId: 42, &ops, &ocnt)
        expect(GpuFaialWarp.verifyKernel(acc, accessCount: acnt[0], tgSize: 64, ops, opCount: ocnt[0], &diag) == GpuFaialWarp.diagSimdgroupDivergence && diag[0] == 42)

        // Divergent `threadgroup_barrier` inside non-uniform branch -> diagBarrierDivergence (2)!
        ocnt[0] = 0
        GpuFaialWarp.pushCollective(kind: GpuFaialWarp.kindBarrier, isUniformCtrl: 0, activeLaneMask: GpuFaialWarp.simdgroupFullMask, siteId: 77, &ops, &ocnt)
        expect(GpuFaialWarp.verifyKernel(acc, accessCount: acnt[0], tgSize: 64, ops, opCount: ocnt[0], &diag) == GpuFaialWarp.diagBarrierDivergence && diag[0] == 77)

        // Data race: all threads write `buf0[0]` (stride 0) -> diagDataRace (1) with distinct colliding (t1, t2) witness!
        acnt[0] = 0
        ocnt[0] = 0
        GpuFaialWarp.pushAccess(bufId: 0, isWrite: 1, stride: 0, offset: 0, loTid: 0, hiTid: 32, &acc, &acnt)
        expect(GpuFaialWarp.verifyKernel(acc, accessCount: acnt[0], tgSize: 32, ops, opCount: 0, &diag) == GpuFaialWarp.diagDataRace && diag[0] != diag[1])
    }

    test "TargetMask.fromName('sme') encodes official ARM64 SME bit (1<<29) and fails closed on non-SME hosts" {
        let smeReq: u32 = TargetMask.fromName(b"sme", off: 0, len: 3)
        expect((smeReq & TargetMask.archArm64) != 0 && (smeReq & TargetMask.ptr64) != 0 && (smeReq & TargetMask.featArm64Sme) == 0x2000_0000)
        // Generic arm64 without SME does NOT satisfy @target(sme); arm64 + featArm64Sme DOES!
        let plainArm64: u32 = TargetMask.archArm64 | TargetMask.ptr64 | TargetMask.osMacos
        let m4Sme: u32 = plainArm64 | TargetMask.featArm64Sme
        expect(!TargetMask.satisfies(ctxMask: plainArm64, reqMask: smeReq))
        expect(TargetMask.satisfies(ctxMask: m4Sme, reqMask: smeReq))
        var fmtBuf = Span<u8>(stack: 32)
        let fLen: usize = TargetMask.formatArchMask(TargetMask.featArm64Sme, &fmtBuf)
        expect(fLen == 3 && fmtBuf[0] == 's' && fmtBuf[1] == 'm' && fmtBuf[2] == 'e')
    }

    test "352-byte embedded SafetyManifest verifies real RFC 8032 Ed25519 and rejects forged sig, trailing bytes & tamper (F-01/F-02)" {
        var binSha = Span<u8>(stack: 32)
        sha256Bytes(b"al-verified-binary-payload", totalLen: 26, &binSha)
        var seed = Span<u8>(stack: 32)
        Ed25519Fe.storeLe64(&seed, at: 0, 0x605afdef9db1619d)
        Ed25519Fe.storeLe64(&seed, at: 8, 0xc42cec92f44a84ba)
        Ed25519Fe.storeLe64(&seed, at: 16, 0x1969327b69c54944)
        Ed25519Fe.storeLe64(&seed, at: 24, 0x607fae1c03ac3b70)
        var pk = Span<u8>(stack: 32)
        let pFlags: u32 = AlCertBundle.flagZeroUnsafe | AlCertBundle.flagPostRaCt | AlCertBundle.flagSignedEd25519
        var hdr = Span<u8>(stack: 352)
        let n: usize = AlCertBundle.encodeSignedEmbeddedManifest(
            policyFlags: pFlags, targetMask: TargetMask.fromName(b"sme", off: 0, len: 3),
            effectMask: 0x0007, proofCount: 456, binSha, seed, &pk, &hdr
        )
        expect(n == 352 && AlCertBundle.embeddedManifestBytes() == 352)
        expect(AlCertBundle.verifyEmbeddedManifest(hdr, requiredPolicyFlags: pFlags, requireSigned: true, pk) == AlCertBundle.ok())

        // F-01: Forged 1-byte non-zero signature [0x01, 0..] MUST BE REJECTED!
        var fakeSig = Span<u8>(stack: 64)
        fakeSig[0] = 1
        var forgedHdr = Span<u8>(stack: 352)
        let nf: usize = AlCertBundle.encodeEmbeddedManifest(
            policyFlags: pFlags, targetMask: TargetMask.fromName(b"sme", off: 0, len: 3),
            effectMask: 0x0007, proofCount: 456, binSha, pk, fakeSig, &forgedHdr
        )
        expect(nf == 352 && AlCertBundle.verifyEmbeddedManifest(forgedHdr, requiredPolicyFlags: pFlags, requireSigned: true, pk) == AlCertBundle.errMissingSig)

        // F-02: Trailing junk bytes appended past byte 352 MUST BE REJECTED by verifyEmbeddedManifest!
        var oversized = Span<u8>(stack: 384)
        for i in 0..352 { oversized[i] = hdr[i] }
        oversized[352] = 0xDE
        expect(AlCertBundle.verifyEmbeddedManifest(oversized, requiredPolicyFlags: pFlags, requireSigned: true, pk) == AlCertBundle.errFormat)
        expect(AlCertBundle.verifyEmbeddedManifestAt(oversized, offset: 0, requiredPolicyFlags: pFlags, requireSigned: true, pk) == AlCertBundle.ok())

        // 1-bit tamper in policyFlags or trailing manifestSha256 -> errIntegrity!
        hdr[10] = hdr[10] ^ 1
        expect(AlCertBundle.verifyEmbeddedManifest(hdr, requiredPolicyFlags: pFlags, requireSigned: true, pk) == AlCertBundle.errIntegrity)
        hdr[10] = hdr[10] ^ 1
        hdr[340] = hdr[340] ^ 1
        expect(AlCertBundle.verifyEmbeddedManifest(hdr, requiredPolicyFlags: pFlags, requireSigned: true, pk) == AlCertBundle.errIntegrity)
        hdr[340] = hdr[340] ^ 1

        // Wrong pubkey -> errPubKeyMismatch!
        pk[3] = pk[3] ^ 1
        expect(AlCertBundle.verifyEmbeddedManifest(hdr, requiredPolicyFlags: pFlags, requireSigned: true, pk) == AlCertBundle.errPubKeyMismatch)
    }
}
