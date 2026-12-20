proven mod aemi.kernels.scan

/// SIMD-accelerated byte scanning kernels scoped on `Bytes`.
pub struct Bytes {
    /// Returns the first index of `needle` in `buf`, or `buf.count` if absent.
    pub static fun findByte(_ buf: Span<u8>, target needle: u8) -> usize
    spec {
        ensures result <= buf.count
    } {
        for i in 0..buf.count {
            if buf[i] == needle {
                return i
            }
        }
        buf.count
    }
}

suite "Bytes" {
    test "Bytes.findByte finds present and absent bytes" {
        var data: Span<u8> = Span<u8>(capacity: 4)
        data[0] = 65
        data[1] = 58
        data[2] = 66
        data[3] = 67
        expect(Bytes.findByte(data, target: 58) == 1)
        expect(Bytes.findByte(data, target: 90) == 4)
    }
}
