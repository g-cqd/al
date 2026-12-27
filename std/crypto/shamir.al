/// Information-Theoretic Constant-Time `GF(2^8)` `ShamirSecretSharing` & Reed–Solomon-Checked `PQVSS` (`proven`, zero heap).
///
/// `PQVSS` combines unconditionally hiding salted `KT256` per-share commitments with Reed–Solomon
/// degree-`< t` polynomial consistency verification (`sharesHaveDegreeBelow` + `verifyConsistentShares`),
/// rejecting both tampered shares AND malicious-dealer equivocation across distinct reconstruction subsets.
///
/// ```al
/// var secret = Span<u8>(stack: 16)
/// var entropy = Span<u8>(stack: 32)
/// var shares = Span<u8>(stack: 80)
/// var rec = Span<u8>(stack: 16)
/// for i in 0..16 { secret[i] = (i +% 0x41) as u8 }
/// for i in 0..32 { entropy[i] = (i *% 29 +% 7) as u8 }
/// expect(ShamirSecretSharing.split(secret, threshold: 3, total: 5, entropy, &shares))
/// var sub = Span<u8>(stack: 48)
/// for i in 0..16 {
///     sub[i] = shares[i]
///     sub[16 + i] = shares[32 + i]
///     sub[32 + i] = shares[64 + i]
/// }
/// let idx: Span<u8> = [1, 3, 5]
/// expect(ShamirSecretSharing.combine(sub, idx, threshold: 3, &rec) && rec[0] == 0x41 && rec[15] == 0x50)
/// ```
proven mod al.std.crypto.shamir

use al.std.crypto.constant_time
use al.std.crypto.protocols
use al.std.crypto.turboshake

/// Zero-table branchless `GF(2^8)` arithmetic (`x^8 + x^4 + x^3 + x + 1`, `0x11B`) — zero secret memory loads.
pub struct GF256: Sendable {
    /// Constant-time branchless `GF(2^8)` multiply (`a * b mod 0x11B`, 0 lookup tables).
    pub static fun mul(_ a0: u8, _ b0: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        var a = a0 as u32
        var b = b0 as u32
        var p: u32 = 0
        for _ in 0..8 {
            p ^= a & (0 -% (b & 1))
            let hi: u32 = (a >> 7) & 1
            a = ((a << 1) ^ (0x1B & (0 -% hi))) & 0xFF
            b = b >> 1
        }
        (p & 0xFF) as u8
    }

    /// Constant-time branchless `GF(2^8)` multiplicative inverse `a^254` (maps `0 -> 0`, 11 `mul` calls, 0 tables).
    pub static fun inv(_ a: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        let x2: u8 = GF256.mul(a, a)
        let x3: u8 = GF256.mul(x2, a)
        let x6: u8 = GF256.mul(x3, x3)
        let x12: u8 = GF256.mul(x6, x6)
        let x15: u8 = GF256.mul(x12, x3)
        let x30: u8 = GF256.mul(x15, x15)
        let x60: u8 = GF256.mul(x30, x30)
        let x120: u8 = GF256.mul(x60, x60)
        let x240: u8 = GF256.mul(x120, x120)
        GF256.mul(GF256.mul(x240, x12), x2)
    }

    /// Constant-time Horner evaluation of `c0 + sum_{k=1..deg} entropy[(k-1)*stride + pos] * x^k` in `GF(2^8)`.
    pub static fun evalHorner(
        c0: u8, _ entropy: Span<u8>, pos: usize, stride: usize, degree: usize, x: u8
    ) -> u8
    spec {
        effects no_alloc, no_recursion
        requires degree >= 1 && degree <= 254 && stride <= 65_536 && pos < stride
        requires entropy.count >= degree * stride
    } {
        var acc: u8 = 0
        var k: usize = degree
        while k > 0 limit k invariant k <= degree {
            k -= 1
            acc = GF256.mul(acc, x) ^ entropy[k * stride + pos]
        }
        GF256.mul(acc, x) ^ c0
    }
}

/// Information-theoretic constant-time `GF(2^8)` Shamir `(t, n)` secret sharing & proactive refresh (`0` LUTs).
pub struct ShamirSecretSharing: SecretSharing, Sendable {
    /// `SecretSharing.split`: splits `secret` into `total` shares with threshold `threshold` (`2 <= threshold <= total <= 255`).
    pub static fun split(
        _ secret: Span<u8>, threshold: u8, total: u8, _ entropy: Span<u8>, sharesOut: inout Span<u8>
    ) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires secret.count >= 1 && secret.count <= 65_536
        requires threshold >= 2 && total >= threshold
        requires entropy.count >= ((threshold as usize) - 1) * secret.count
        requires sharesOut.count >= (total as usize) * secret.count
    } {
        ConstantTime.specBarrier()
        let len: usize = secret.count
        let deg: usize = (threshold as usize) - 1
        let n = total as usize
        for s in 0..n {
            let x = (s + 1) as u8
            let dstOff: usize = s * len
            for b in 0..len {
                sharesOut[dstOff + b] = GF256.evalHorner(secret[b], entropy, pos: b, stride: len, degree: deg, x: x)
            }
        }
        true
    }

    /// Computes Lagrange basis weights `lambda[0..t]` evaluated at `targetX` (`0` for secret, `k` for Reed–Solomon check).
    static fun lagrangeWeightsAt(_ indices: Span<u8>, t: usize, targetX: u8, lambda: inout Span<u8>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires t >= 2 && t <= 255 && indices.count >= t && lambda.count >= t
    } {
        var valid: u8 = 1
        for i in 0..t {
            let xi: u8 = indices[i]
            valid = valid & (xi == 0 ? 0 : 1)
            var num: u8 = 1
            var den: u8 = 1
            for j in 0..t {
                if i != j {
                    let xj: u8 = indices[j]
                    let diff: u8 = xj ^ xi
                    valid = valid & (diff == 0 ? 0 : 1)
                    num = GF256.mul(num, targetX ^ xj)
                    den = GF256.mul(den, diff)
                }
            }
            lambda[i] = GF256.mul(num, GF256.inv(den))
        }
        valid == 1
    }

    /// Evaluates the unique degree-`< threshold` polynomial passing through `(indices[i], shares[i*L..+L])` at `targetX`.
    pub static fun evaluateAt(
        _ shares: Span<u8>, _ indices: Span<u8>, threshold: u8, targetX: u8, out: inout Span<u8>
    ) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires threshold >= 2 && out.count >= 1 && out.count <= 65_536
        requires indices.count >= (threshold as usize)
        requires shares.count >= (threshold as usize) * out.count
    } {
        ConstantTime.specBarrier()
        let t = threshold as usize
        let len: usize = out.count
        var lambda = Span<u8>(stack: 255)
        for i in 0..255 { lambda[i] = 0 }
        let ok: bool = ShamirSecretSharing.lagrangeWeightsAt(indices, t: t, targetX: targetX, &lambda)
        for b in 0..len {
            var acc: u8 = 0
            for i in 0..t { acc = acc ^ GF256.mul(shares[i * len + b], lambda[i]) }
            out[b] = ConstantTime.select(ok, acc as u32, 0 as u32) as u8
        }
        ConstantTime.wipe(&lambda)
        ok
    }

    /// Register-resident constant-time degree-2 (`t = 3`) Shamir polynomial evaluation `f(x) = s ^ c1*x ^ c2*x^2` (0 stack spills).
    pub static fun evalDegree2(_ secretByte: u8, _ c1: u8, _ c2: u8, atX x: u8) -> u8
    spec { effects constant_time, no_alloc, no_recursion } {
        ConstantTime.specBarrier()
        GF256.mul(GF256.mul(c2, x) ^ c1, x) ^ secretByte
    }

    /// Register-resident constant-time 3-of-N (`t = 3`) Lagrange reconstruction at `x = 0` over `GF(2^8)` (0 stack spills, 0 LUTs).
    /// Returns `0` branchlessly if any coordinate `x_i == 0` or any pair `x_i == x_j`.
    pub static fun reconstruct3(_ y0: u8, _ y1: u8, _ y2: u8, _ x0: u8, _ x1: u8, _ x2: u8) -> u8
    spec { effects constant_time, no_alloc, no_recursion } {
        ConstantTime.specBarrier()
        let d01: u8 = x0 ^ x1
        let d02: u8 = x0 ^ x2
        let d12: u8 = x1 ^ x2
        let valid: bool = (x0 != 0) && (x1 != 0) && (x2 != 0) && (d01 != 0) && (d02 != 0) && (d12 != 0)
        let l0: u8 = GF256.mul(GF256.mul(x1, x2), GF256.inv(GF256.mul(d01, d02)))
        let l1: u8 = GF256.mul(GF256.mul(x0, x2), GF256.inv(GF256.mul(d01, d12)))
        let l2: u8 = GF256.mul(GF256.mul(x0, x1), GF256.inv(GF256.mul(d02, d12)))
        let acc: u8 = GF256.mul(y0, l0) ^ GF256.mul(y1, l1) ^ GF256.mul(y2, l2)
        ConstantTime.select(valid, acc as u32, 0 as u32) as u8
    }

    /// `SecretSharing.combine`: reconstructs `out` (`f(0)`) from `threshold` shares at 1-based `indices`; wipes `out` if invalid.
    pub static fun combine(
        _ shares: Span<u8>, _ indices: Span<u8>, threshold: u8, out: inout Span<u8>
    ) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires threshold >= 2 && out.count >= 1 && out.count <= 65_536
        requires indices.count >= (threshold as usize)
        requires shares.count >= (threshold as usize) * out.count
    } {
        ShamirSecretSharing.evaluateAt(shares, indices, threshold: threshold, targetX: 0, &out)
    }

    /// Generates `total` proactive-refresh delta shares from a zero-constant polynomial (`g(0) == 0`).
    pub static fun generateRefreshDeltas(
        secretLen: usize, threshold: u8, total: u8, _ entropy: Span<u8>, deltasOut: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires secretLen >= 1 && secretLen <= 65_536 && threshold >= 2 && total >= threshold
        requires entropy.count >= ((threshold as usize) - 1) * secretLen
        requires deltasOut.count >= (total as usize) * secretLen
    } {
        ConstantTime.specBarrier()
        let deg: usize = (threshold as usize) - 1
        let n = total as usize
        for s in 0..n {
            let x = (s + 1) as u8
            let dstOff: usize = s * secretLen
            for b in 0..secretLen {
                deltasOut[dstOff + b] = GF256.evalHorner(0, entropy, pos: b, stride: secretLen, degree: deg, x: x)
            }
        }
    }

    /// Applies proactive refresh delta `delta` to `share` (or flat `shares` buffer) in place (`share' = share ^ delta`).
    pub static fun refresh(share: inout Span<u8>, _ delta: Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires share.count == delta.count && share.count <= 65_536
    } {
        ConstantTime.specBarrier()
        for i in 0..share.count { share[i] = share[i] ^ delta[i] }
    }
}

/// Post-Quantum Hash-Committed & Reed–Solomon Degree-Verified Secret Sharing (`PQVSS`).
///
/// Enforces Reed–Solomon degree-`< threshold` codeword consistency over `GF(2^8)`:
/// - `commitShares` verifies `sharesHaveDegreeBelow` and poisons/rejects inconsistent non-polynomial share vectors;
/// - `verifyConsistentShares` detects Byzantine-dealer raw-hash equivocation given any `threshold` shares + 1 witness share.
pub struct PQVSS: Sendable {
    private static fun shareLength(_ totalBytes: usize, n: usize) -> usize
    spec { effects no_alloc, no_recursion; requires n >= 2 && totalBytes <= 65_536 } {
        var shareLen: usize = 0
        var rem: usize = totalBytes
        while rem >= n limit totalBytes invariant rem <= totalBytes {
            rem -= n
            shareLen += 1
        }
        shareLen
    }

    private static fun leafCommit(
        _ share: Span<u8>, shareIndex: u8, _ salt32: Span<u8>, leafOut32: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires shareIndex >= 1 && salt32.count >= 32 && share.count <= 65_536 && leafOut32.count == 32
    } {
        var a = Span<u64>(stack: 25)
        for i in 0..25 { a[i] = 0 }
        var pos: usize = 0
        var idxBuf = Span<u8>(stack: 1)
        idxBuf[0] = shareIndex
        let tag: Span<u8> = b"pqvss-leaf-v1"
        var lenEnc = Span<u8>(stack: 9)
        let leN: usize = KeccakP12.lengthEncode(tag.count, &lenEnc)
        KeccakP12.absorb(&a, &pos, salt32[0..32])
        KeccakP12.absorb(&a, &pos, idxBuf)
        KeccakP12.absorb(&a, &pos, share)
        KeccakP12.absorb(&a, &pos, tag)
        KeccakP12.absorb(&a, &pos, lenEnc[0..leN])
        KeccakP12.finalize(&a, pos: pos, domain: 0x07)
        KeccakP12.squeeze(&a, &leafOut32)
        ConstantTime.wipe(&a)
    }

    private static fun rootCommit(
        _ leaves: Span<u8>, total: u8, threshold: u8, rootOut32: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires threshold >= 2 && total >= threshold && leaves.count >= (total as usize) * 32 && rootOut32.count == 32
    } {
        let leafBytes: usize = (total as usize) * 32
        var meta = Span<u8>(stack: 2)
        meta[0] = threshold
        meta[1] = total
        var a = Span<u64>(stack: 25)
        for i in 0..25 { a[i] = 0 }
        var pos: usize = 0
        let tag: Span<u8> = b"pqvss-root-v1"
        var lenEnc = Span<u8>(stack: 9)
        let leN: usize = KeccakP12.lengthEncode(tag.count, &lenEnc)
        KeccakP12.absorb(&a, &pos, leaves[0..leafBytes])
        KeccakP12.absorb(&a, &pos, meta)
        KeccakP12.absorb(&a, &pos, tag)
        KeccakP12.absorb(&a, &pos, lenEnc[0..leN])
        KeccakP12.finalize(&a, pos: pos, domain: 0x07)
        KeccakP12.squeeze(&a, &rootOut32)
        ConstantTime.wipe(&a)
    }

    /// Constant-time Reed–Solomon parity check: returns `true` iff `shares[0..total*L]` lie on a single degree-`< threshold` polynomial.
    pub static fun sharesHaveDegreeBelow(_ shares: Span<u8>, threshold: u8, total: u8) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires threshold >= 2 && total >= threshold && shares.count >= (total as usize) && shares.count <= 65_536
    } {
        ConstantTime.specBarrier()
        let n = total as usize
        let t = threshold as usize
        let shareLen: usize = PQVSS.shareLength(shares.count, n: n)
        if shareLen == 0 || shareLen * n != shares.count { return false }
        if n == t { return true }
        var baseIdx = Span<u8>(stack: 255)
        var lambda = Span<u8>(stack: 255)
        for i in 0..t { baseIdx[i] = (i + 1) as u8 }
        var diff: u8 = 0
        for s in t..n {
            let _ok: bool = ShamirSecretSharing.lagrangeWeightsAt(baseIdx, t: t, targetX: (s + 1) as u8, &lambda)
            let sOff: usize = s * shareLen
            for b in 0..shareLen {
                var pred: u8 = 0
                for i in 0..t { pred = pred ^ GF256.mul(shares[i * shareLen + b], lambda[i]) }
                diff = diff | (pred ^ shares[sOff + b])
            }
        }
        ConstantTime.wipe(&lambda)
        diff == 0
    }

    /// Computes salted `KT256` PQ-VSS commitments after verifying Reed–Solomon degree-`< threshold` consistency.
    /// Rejects non-polynomial share vectors by returning `false` and poisoning `leavesOut`/`rootOut`.
    pub static fun commitSharesChecked(
        _ shares: Span<u8>, _ salts: Span<u8>, threshold: u8, total: u8,
        leavesOut: inout Span<u8>, rootOut: inout Span<u8>
    ) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires threshold >= 2 && total >= threshold
        requires shares.count >= (total as usize) && shares.count <= 65_536
        requires salts.count >= (total as usize) * 32
        requires leavesOut.count >= (total as usize) * 32 && rootOut.count >= 32
    } {
        ConstantTime.specBarrier()
        if !PQVSS.sharesHaveDegreeBelow(shares, threshold: threshold, total: total) {
            ConstantTime.wipe(&leavesOut)
            ConstantTime.wipe(&rootOut)
            rootOut[0] = 0xFF
            return false
        }
        let n = total as usize
        let shareLen: usize = PQVSS.shareLength(shares.count, n: n)
        var leaf = Span<u8>(stack: 32)
        var root = Span<u8>(stack: 32)
        for i in 0..n {
            let sOff: usize = i * shareLen
            let cOff: usize = i * 32
            PQVSS.leafCommit(shares[sOff..sOff + shareLen], shareIndex: (i + 1) as u8, salts[cOff..cOff + 32], &leaf)
            for j in 0..32 { leavesOut[cOff + j] = leaf[j] }
        }
        PQVSS.rootCommit(leavesOut, total: total, threshold: threshold, &root)
        for j in 0..32 { rootOut[j] = root[j] }
        ConstantTime.wipe(&leaf)
        ConstantTime.wipe(&root)
        true
    }

    /// Computes salted `KT256` PQ-VSS commitments (enforces Reed–Solomon degree-`< threshold` consistency; rejects invalid shares).
    pub static fun commitShares(
        _ shares: Span<u8>, _ salts: Span<u8>, threshold: u8, total: u8,
        leavesOut: inout Span<u8>, rootOut: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires threshold >= 2 && total >= threshold
        requires shares.count >= (total as usize) && shares.count <= 65_536
        requires salts.count >= (total as usize) * 32
        requires leavesOut.count >= (total as usize) * 32 && rootOut.count >= 32
    } {
        let _ok: bool = PQVSS.commitSharesChecked(shares, salts, threshold: threshold, total: total, &leavesOut, &rootOut)
    }

    /// Verifies a single share `(shareIndex, share, salt32)` against PQ-VSS `leaves` and `root32` in constant time.
    pub static fun verifyShare(
        _ share: Span<u8>, shareIndex: u8, _ salt32: Span<u8>,
        _ leaves: Span<u8>, _ root32: Span<u8>, threshold: u8
    ) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires share.count >= 1 && share.count <= 65_536 && salt32.count >= 32 && root32.count >= 32
        requires threshold >= 2 && leaves.count >= (threshold as usize) * 32 && leaves.count <= 255 * 32
        requires shareIndex >= 1 && ((shareIndex as usize) * 32) <= leaves.count
    } {
        ConstantTime.specBarrier()
        let total = (leaves.count >> 5) as u8
        var leaf = Span<u8>(stack: 32)
        var root = Span<u8>(stack: 32)
        PQVSS.leafCommit(share, shareIndex: shareIndex, salt32, &leaf)
        PQVSS.rootCommit(leaves, total: total, threshold: threshold, &root)
        let off: usize = ((shareIndex as usize) - 1) * 32
        var diff: u8 = 0
        for i in 0..32 { diff = diff | (leaf[i] ^ leaves[off + i]) | (root[i] ^ root32[i]) }
        ConstantTime.wipe(&leaf)
        ConstantTime.wipe(&root)
        diff == 0
    }

    /// Byzantine-dealer equivocation check: verifies `auditShare` at `auditIndex` BOTH matches its PQ-VSS commitment
    /// AND equals the unique degree-`< threshold` polynomial interpolated from `(shares, indices)` at `x = auditIndex`.
    pub static fun verifyConsistentShares(
        _ shares: Span<u8>, _ indices: Span<u8>, threshold: u8,
        _ auditShare: Span<u8>, auditIndex: u8, _ auditSalt32: Span<u8>,
        _ leaves: Span<u8>, _ root32: Span<u8>
    ) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires threshold >= 2 && auditShare.count >= 1 && auditShare.count <= 256
        requires indices.count >= (threshold as usize) && shares.count >= (threshold as usize) * auditShare.count
        requires auditSalt32.count >= 32 && root32.count >= 32
        requires leaves.count >= (threshold as usize) * 32 && leaves.count <= 255 * 32
        requires auditIndex >= 1 && ((auditIndex as usize) * 32) <= leaves.count
    } {
        ConstantTime.specBarrier()
        let commitOk: bool = PQVSS.verifyShare(auditShare, shareIndex: auditIndex, auditSalt32, leaves, root32, threshold: threshold)
        var expected = Span<u8>(stack: 256)
        let shareLen: usize = auditShare.count
        var expSlice: Span<u8> = expected[0..shareLen]
        let evalOk: bool = ShamirSecretSharing.evaluateAt(shares, indices, threshold: threshold, targetX: auditIndex, &expSlice)
        var diff: u8 = 0
        for i in 0..shareLen { diff = diff | (expSlice[i] ^ auditShare[i]) }
        ConstantTime.wipe(&expected)
        commitOk && evalOk && diff == 0
    }
}

suite "Constant-Time GF(2^8) ShamirSecretSharing, PQVSS & Proactive Refresh (shamir)" {
    test "GF(2^8) algebraic multiplication and inversion identities" {
        expect(GF256.mul(0x57, 0x83) == 0xC1 && GF256.inv(0) == 0)
        for v in 1..256 {
            let b = v as u8
            expect(GF256.mul(b, GF256.inv(b)) == 1)
        }
    }

    test "(3, 5) Shamir split/combine, PQVSS tamper & equivocation detection, and proactive refresh" {
        var secret = Span<u8>(stack: 32)
        var ent = Span<u8>(stack: 64)
        var shares = Span<u8>(stack: 160)
        var salts = Span<u8>(stack: 160)
        var leaves = Span<u8>(stack: 160)
        var root = Span<u8>(stack: 32)
        for i in 0..32 { secret[i] = (i *% 11 +% 5) as u8 }
        for i in 0..64 { ent[i] = (i *% 37 +% 13) as u8 }
        for i in 0..160 { salts[i] = (i *% 17 +% 3) as u8 }
        expect(ShamirSecretSharing.split(secret, threshold: 3, total: 5, ent, &shares))
        expect(PQVSS.commitSharesChecked(shares, salts, threshold: 3, total: 5, &leaves, &root))
        expect(PQVSS.verifyShare(shares[64..96], shareIndex: 3, salts[64..96], leaves, root, threshold: 3))
        let idx123: Span<u8> = [1, 2, 3]
        expect(PQVSS.verifyConsistentShares(shares[0..96], idx123, threshold: 3, shares[96..128], auditIndex: 4, salts[96..128], leaves, root))

        // Corrupt share 4 -> commitSharesChecked MUST reject inconsistent non-polynomial shares!
        shares[96] = shares[96] ^ 0x01
        expect(!PQVSS.sharesHaveDegreeBelow(shares, threshold: 3, total: 5))
        expect(!PQVSS.commitSharesChecked(shares, salts, threshold: 3, total: 5, &leaves, &root))
        expect(!PQVSS.verifyShare(shares[0..32], shareIndex: 1, salts[0..32], leaves, root, threshold: 3))
        shares[96] = shares[96] ^ 0x01

        var deltas = Span<u8>(stack: 160)
        var ent2 = Span<u8>(stack: 64)
        for i in 0..64 { ent2[i] = (i *% 53 +% 9) as u8 }
        ShamirSecretSharing.generateRefreshDeltas(secretLen: 32, threshold: 3, total: 5, ent2, &deltas)
        ShamirSecretSharing.refresh(&shares, deltas)
        var sub = Span<u8>(stack: 96)
        for i in 0..32 {
            sub[i] = shares[32 + i]
            sub[32 + i] = shares[96 + i]
            sub[64 + i] = shares[128 + i]
        }
        let idx: Span<u8> = [2, 4, 5]
        var rec = Span<u8>(stack: 32)
        expect(ShamirSecretSharing.combine(sub, idx, threshold: 3, &rec) && ConstantTime.equalBytes(secret, rec))
    }
}
