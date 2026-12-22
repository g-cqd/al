/// Claim fixture (`PostRaCtCert` bit 5 — `SECRET_MEM_INDEX`): lookup-table indexing by secret index compiles to a
/// register-offset load and MUST be rejected by `al build-obj -O2 --cert-ct` (`mask & 32 != 0`).
proven mod fixtures.verify.claims.ct_secret_table_index

pub fun ctTableLoad(buf: Span<u8>, secretIdx: u64) -> u8
spec { effects constant_time } {
    let idx = (secretIdx & 15) as usize
    idx < buf.count ? buf[idx] : 0
}
