proven mod aemi.kernels.scan

pub fun find_byte(_ buf: Span<u8>, target needle: u8) -> usize
spec {
    effects total
} {
    for i in 0..buf.len {
        if buf[i] == needle { return i }
    }
    buf.len
}
