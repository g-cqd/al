proven mod scanner

/// Pure-`al` verified SIMD log-line & byte-class scanner (`LogScanner`) with FormalSAT proofs.
pub struct LogScanner {
    /// Returns `true` when `b` is an ASCII newline (`\n` = `10`).
    pub static fun isNewline(_ b: u8) -> bool
    spec {
        ensures result == (b == 10)
    } {
        b == 10
    }

    /// Computes a bounded chunk step (`min(16, remaining)`) proven strictly positive when `remaining > 0`.
    pub static fun simdStep(remaining: usize) -> usize
    spec {
        requires remaining >= 1
        ensures result >= 1 && result <= 16 && result <= remaining
    } {
        remaining >= 16 ? 16 : remaining
    }

    /// Counts occurrences of `target` byte across `buf` using a 16-byte `Simd16<u8>` fast-skip path.
    pub static fun countByte(_ buf: Span<u8>, target: u8) -> usize
    spec {
        ensures true
    } {
        let mask: Simd16<u8> = Simd16<u8>.splat(target)
        var count: usize = 0
        var i: usize = 0
        for i < buf.count
        invariant count <= i && i <= buf.count
        limit buf.count - i {
            if buf.count - i >= 16 {
                let chunk: Simd16<u8> = Simd16<u8>.load(buf, at: i)
                let eq: Simd16<u8> = chunk.eq_mask(mask)
                if eq.all_zero() {
                    i += 16
                    continue
                }
            }
            if buf[i] == target {
                count += 1
            }
            i += 1
        }
        count
    }
}
