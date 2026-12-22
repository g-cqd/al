/// Claim fixture (`PostRaCtCert` bit 2 — DMP/GoFetch stack spill): register-heavy secret routine at `-O0` spills live 64-bit
/// secret GPRs to the stack and MUST be rejected by `al build-obj -O0 --cert-ct` (`mask=4`).
proven mod fixtures.verify.claims.ct_secret_stack_spill

pub fun ctSpill(a: u64, b: u64, c: u64, d: u64, e: u64, f: u64, g: u64, h: u64, i: u64, j: u64) -> u64
spec { effects constant_time } {
    var x0: u64 = a ^ b
    var x1: u64 = c ^ d
    var x2: u64 = e ^ f
    var x3: u64 = g ^ h
    var x4: u64 = i ^ j
    var x5: u64 = x0 +% x1
    var x6: u64 = x2 +% x3
    var x7: u64 = x4 +% x5
    var x8: u64 = x6 ^ x7
    var x9: u64 = (x0 *% x8) ^ (x1 *% x7) ^ (x2 *% x6) ^ (x3 *% x5) ^ (x4 *% x8)
    x9 +% x0 +% x1 +% x2 +% x3 +% x4
}
