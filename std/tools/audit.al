/// Pure-`al` independent proof-bundle manifest & SHA-256 + LRAT/RUP verifier (`std/tools/audit.al`).
///
/// Re-checks `al-audit` proof bundles without trusting the compiler: computes SHA-256 over the
/// serialized proof payload via `al.std.crypto.sha256` and verifies LRAT certificates via `al.std.formal.lrat`.
///
/// ```al
/// let payload: Span<u8> = "al-bundle".utf8
/// var digest = Span<u8>(stack: 32)
/// SHA256.hash(payload, len: payload.count, &digest)
/// AuditBundle.verifyPayloadDigest(payload, digest)
/// ```
proven mod al.std.tools.audit

use al.std.crypto.sha256
use al.std.formal.lrat

/// Pure-`al` proof-bundle integrity & LRAT certificate auditor.
pub struct AuditBundle: Sendable {
    /// Verifies that `SHA-256(payload)` equals `expectedDigest[0..32]` in constant time.
    pub static fun verifyPayloadDigest(_ payload: Span<u8>, _ expectedDigest: Span<u8>) -> bool {
        if expectedDigest.count < 32 {
            return false
        }
        var actual = Span<u8>(stack: 32)
        SHA256.hash(payload, len: payload.count, &actual)
        var diff: u8 = 0
        for i in 0..32 {
            diff = diff | (actual[i] ^ expectedDigest[i])
        }
        diff == 0
    }

    /// Independently checks an LRAT proof certificate `(cnf, origCnfLen, proof, proofLen, numVars)`
    /// using `std/formal/lrat.al` (strictly linear `O(|proof|)` TCB kernel).
    pub static fun verifyLratProof(
        cnf: inout Span<u32>,
        origCnfLen: usize,
        _ proof: Span<u32>,
        proofLen: usize,
        numVars: usize
    ) -> bool {
        if origCnfLen > cnf.count || proofLen > proof.count || cnf.count > 1_000_000 || proofLen > 1_000_000 {
            return false
        }
        var offsets = Span<u32>(stack: 256)
        LratChecker.verifyUnsat(
            &cnf, origCnfLen: origCnfLen, &offsets, proof, proofLen: proofLen, numVars: numVars
        )
    }

    /// Checks a complete bundle: payload SHA-256 match AND LRAT certificate validity.
    pub static fun verifyBundle(
        _ payload: Span<u8>,
        _ expectedDigest: Span<u8>,
        cnf: inout Span<u32>,
        origCnfLen: usize,
        _ proof: Span<u32>,
        proofLen: usize,
        numVars: usize
    ) -> bool {
        AuditBundle.verifyPayloadDigest(payload, expectedDigest)
            && AuditBundle.verifyLratProof(&cnf, origCnfLen: origCnfLen, proof, proofLen: proofLen, numVars: numVars)
    }
}

suite "std.tools.audit — Pure-al Proof-Bundle SHA-256 & LRAT Verifier" {
    test "accepts valid SHA-256 + LRAT proof bundle and rejects tampered digest" {
        let payload: Span<u8> = "al-proof-bundle-v1".utf8
        var digest = Span<u8>(stack: 32)
        SHA256.hash(payload, len: payload.count, &digest)
        // UNSAT CNF over 1 var (lit 2 = +v1, lit 3 = -v1):
        // Clause 1: [2, 0], Clause 2: [3, 0]; LRAT add clause 3 = empty (0) with hints [1, 2, 0]
        var cnf = Span<u32>(stack: 16)
        cnf[0] = 2
        cnf[1] = 0
        cnf[2] = 3
        cnf[3] = 0
        let proof: Span<u32> = [3, 0, 1, 2, 0]
        let good: bool = AuditBundle.verifyBundle(
            payload, digest, &cnf, origCnfLen: 4, proof, proofLen: 5, numVars: 1
        )
        digest[0] = digest[0] ^ 1
        let badDigest: bool = !AuditBundle.verifyBundle(
            payload, digest, &cnf, origCnfLen: 4, proof, proofLen: 5, numVars: 1
        )
        expect(good)
        expect(badDigest)
    }
}
