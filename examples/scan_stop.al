proven mod aemi.kernels.scan

/// SIMD-accelerated byte scanning kernels scoped on `Bytes`.
pub struct Bytes {
    pub fun find_byte(_ buf: Span<u8>, target needle: u8) -> usize
    spec {
        ensures result <= buf.count
    } {
        for i in 0..buf.count {
            if buf[i] == needle { return i }
        }
        buf.count
    }
}
