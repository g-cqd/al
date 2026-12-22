// style:disable:file naming_convention -- C-ABI benchmark entrypoint `count_newlines_al` linked by bench_al.c
mod bench.log_indexer

/// SIMD-accelerated (`Simd16<u8>`) log-line counter in pure `al` (4x unrolled 64-byte NEON loop).
pub fun count_newlines_al(_ buf: Span<u8>) -> usize {
    let nl = Simd16<u8>.splat(10)
    let ones = Simd16<u8>.splat(1)
    var total: usize = 0
    var i: usize = 0
    for i + 64 <= buf.count limit buf.count - i {
        var acc = Simd16<u8>.zero()
        var chunk: usize = 0
        for chunk < 32 && i + 64 <= buf.count limit 32 - chunk {
            let m0 = Simd16<u8>.load(buf, at: i).eq_mask(nl).and(ones)
            let m1 = Simd16<u8>.load(buf, at: i + 16).eq_mask(nl).and(ones)
            let m2 = Simd16<u8>.load(buf, at: i + 32).eq_mask(nl).and(ones)
            let m3 = Simd16<u8>.load(buf, at: i + 48).eq_mask(nl).and(ones)
            acc = acc.add(m0.add(m1).add(m2.add(m3)))
            i += 64
            chunk += 1
        }
        for lane in 0..16 {
            total += acc.lane(lane) as usize
        }
    }
    for i < buf.count limit buf.count - i {
        if buf[i] == 10 {
            total += 1
        }
        i += 1
    }
    total
}
