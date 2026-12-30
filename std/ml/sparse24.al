/// Verified 2:4 Structured Sparsity Packing & Register-Expanded GEMV (`proven mod`, zero `unsafe`).
///
/// Ported from Basalt's `Sparse24Format.swift` (`metalSPARSE`, arXiv:2611.14545, Oct 2026):
/// Stores 50%-pruned weights in **2:4 semi-structured form** (every block of 4 weights keeps the 2
/// largest-magnitude entries plus a 4-bit position nibble `(lo & 3) | ((hi & 3) << 2)`, packed two groups
/// per metadata byte), cutting memory bandwidth by ~2× on FP32/FP16 inference without dense zero reads.
///
/// ```al
/// expect(Sparse24.metaBytesPerRow(cols: 1024) == 128 && Sparse24.metaBytesPerRow(cols: 8) == 1)
/// ```
proven mod al.std.ml.sparse24

use al.std.math.float_math

/// `al` 2:4 structured sparsity magnitude pruner, packer, and unrolled register-expansion GEMV.
pub struct Sparse24: Sendable {
    /// Required metadata byte count per row for `cols` columns (`cols % 4 == 0`).
    pub static fun metaBytesPerRow(cols: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        let groups: usize = cols / 4
        (groups +% 1) / 2
    }

    /// Selects the 2 largest-magnitude indices in `dense[gBase .. gBase + 4)`, returning `(lo | (hi << 2))` with `lo < hi`.
    private static fun pickTop2Indices(_ dense: Span<f32>, gBase: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires gBase +% 4 <= dense.count
    } {
        var b0: usize = 0
        var b1: usize = 1
        var m0: f32 = Math.abs32(dense[gBase])
        var m1: f32 = Math.abs32(dense[gBase +% 1])
        if m1 > m0 {
            let ti: usize = b0
            b0 = b1
            b1 = ti
            let tm: f32 = m0
            m0 = m1
            m1 = tm
        }
        for j in 2..4 {
            let m: f32 = Math.abs32(dense[gBase +% j])
            if m > m0 {
                b1 = b0
                m1 = m0
                b0 = j
                m0 = m
            } else if m > m1 {
                b1 = j
                m1 = m
            }
        }
        let lo: usize = b0 < b1 ? b0 : b1
        let hi: usize = b0 < b1 ? b1 : b0
        ((lo & 3) | ((hi & 3) << 2)) as u8
    }

    /// Packs a dense row-major `[rows, cols]` `f32` matrix into 2:4 sparse `(outValues[rows * cols / 2], outMeta[rows * metaBytesPerRow])`.
    pub static fun packF32(
        _ dense: Span<f32>,
        rows: usize,
        cols: usize,
        outValues: inout Span<f32>,
        outMeta: inout Span<u8>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if rows == 0 || cols == 0 || (cols % 4) != 0 {
            return false
        }
        let groupsPerRow: usize = cols / 4
        let metaStride: usize = (groupsPerRow +% 1) / 2
        let valStride: usize = groupsPerRow *% 2
        if rows *% cols > dense.count || rows *% valStride > outValues.count || rows *% metaStride > outMeta.count {
            return false
        }
        for i in 0..(rows *% metaStride) {
            outMeta[i] = 0
        }
        for r in 0..rows {
            let rDense: usize = r *% cols
            let rVal: usize = r *% valStride
            let rMeta: usize = r *% metaStride
            for g in 0..groupsPerRow {
                let gBase: usize = rDense +% g *% 4
                let nib: u8 = Sparse24.pickTop2Indices(dense, gBase: gBase)
                let lo = (nib & 3) as usize
                let hi = ((nib >> 2) & 3) as usize
                outValues[rVal +% g *% 2] = dense[gBase +% lo]
                outValues[rVal +% g *% 2 +% 1] = dense[gBase +% hi]
                let byteIdx: usize = rMeta +% (g >> 1)
                if (g & 1) == 0 {
                    outMeta[byteIdx] = outMeta[byteIdx] | nib
                } else {
                    outMeta[byteIdx] = outMeta[byteIdx] | (nib << 4)
                }
            }
        }
        true
    }

    /// Computes one 2:4 sparse row dot product using 4-wide NEON `Simd4<f32>.fma` (`FMLA.4S`) over 2-group (8-column) chunks.
    private static fun dotSparse24Row(
        _ values: Span<f32>,
        valBase: usize,
        _ meta: Span<u8>,
        metaBase: usize,
        _ x: Span<f32>,
        groupsPerRow: usize
    ) -> f32
    spec { effects no_alloc, no_recursion } {
        var acc0 = Simd4<f32>.splat(0.0)
        var acc1 = Simd4<f32>.splat(0.0)
        let fullBytes: usize = groupsPerRow >> 1
        var mb: usize = 0
        while mb +% 2 <= fullBytes limit 65_536 {
            let m0: u8 = meta[metaBase +% mb]
            let g0: usize = mb << 1
            let v0Off: usize = valBase +% (g0 << 1)
            let x0Off: usize = g0 << 2
            let vv0 = Simd4<f32>.load(values, at: v0Off)
            let vx0 = Simd4<f32>.make(
                x[x0Off +% ((m0 & 3) as usize)],
                x[x0Off +% (((m0 >> 2) & 3) as usize)],
                x[x0Off +% 4 +% (((m0 >> 4) & 3) as usize)],
                x[x0Off +% 4 +% (((m0 >> 6) & 3) as usize)]
            )
            acc0 = vv0.fma(vx0, acc0)

            let m1: u8 = meta[metaBase +% mb +% 1]
            let g1: usize = (mb +% 1) << 1
            let v1Off: usize = valBase +% (g1 << 1)
            let x1Off: usize = g1 << 2
            let vv1 = Simd4<f32>.load(values, at: v1Off)
            let vx1 = Simd4<f32>.make(
                x[x1Off +% ((m1 & 3) as usize)],
                x[x1Off +% (((m1 >> 2) & 3) as usize)],
                x[x1Off +% 4 +% (((m1 >> 4) & 3) as usize)],
                x[x1Off +% 4 +% (((m1 >> 6) & 3) as usize)]
            )
            acc1 = vv1.fma(vx1, acc1)
            mb +%= 2
        }
        if mb < fullBytes {
            let m0: u8 = meta[metaBase +% mb]
            let g0: usize = mb << 1
            let v0Off: usize = valBase +% (g0 << 1)
            let x0Off: usize = g0 << 2
            let vv0 = Simd4<f32>.load(values, at: v0Off)
            let vx0 = Simd4<f32>.make(
                x[x0Off +% ((m0 & 3) as usize)],
                x[x0Off +% (((m0 >> 2) & 3) as usize)],
                x[x0Off +% 4 +% (((m0 >> 4) & 3) as usize)],
                x[x0Off +% 4 +% (((m0 >> 6) & 3) as usize)]
            )
            acc0 = vv0.fma(vx0, acc0)
        }
        var total: f32 = acc0.add(acc1).reduceAdd()
        if (groupsPerRow & 1) != 0 {
            let lastG: usize = groupsPerRow -% 1
            let mByte: u8 = meta[metaBase +% fullBytes]
            let vOff: usize = valBase +% (lastG << 1)
            let xOff: usize = lastG << 2
            total = Math.fma32(values[vOff], x[xOff +% ((mByte & 3) as usize)], total)
            total = Math.fma32(values[vOff +% 1], x[xOff +% (((mByte >> 2) & 3) as usize)], total)
        }
        total
    }

    /// Executes 2:4 structured sparse GEMV `out = W_2:4 * x` (`[rows, cols] * [cols] -> [rows]`).
    pub static fun gemvF32(
        _ values: Span<f32>,
        _ meta: Span<u8>,
        _ x: Span<f32>,
        rows: usize,
        cols: usize,
        out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if rows == 0 || cols == 0 || (cols % 4) != 0 || cols > x.count || rows > out.count {
            return false
        }
        let groupsPerRow: usize = cols / 4
        let metaStride: usize = (groupsPerRow +% 1) / 2
        let valStride: usize = groupsPerRow *% 2
        if rows *% valStride > values.count || rows *% metaStride > meta.count {
            return false
        }
        for r in 0..rows {
            out[r] = Sparse24.dotSparse24Row(values, valBase: r *% valStride, meta, metaBase: r *% metaStride, x, groupsPerRow: groupsPerRow)
        }
        true
    }
}

test "Sparse24 2:4 magnitude pruning, packing & register-expanded GEMV match pruned dense reference" {
    // 2 rows × 8 cols: each 4-group has 2 large entries and 2 small entries
    var dense = Span<f32>(stack: 16)
    // Row 0 group 0: [0.1, -3.0, 0.2, 4.0] -> keeps (-3.0 @ 1, 4.0 @ 3)
    dense[0] = 0.1
    dense[1] = -3.0
    dense[2] = 0.2
    dense[3] = 4.0
    // Row 0 group 1: [5.0, 0.1, -2.0, 0.05] -> keeps (5.0 @ 0, -2.0 @ 2)
    dense[4] = 5.0
    dense[5] = 0.1
    dense[6] = -2.0
    dense[7] = 0.05
    // Row 1 group 0: [2.0, 3.0, 0.0, 0.1] -> keeps (2.0 @ 0, 3.0 @ 1)
    dense[8] = 2.0
    dense[9] = 3.0
    dense[10] = 0.0
    dense[11] = 0.1
    // Row 1 group 1: [0.0, 0.1, 6.0, -1.0] -> keeps (6.0 @ 2, -1.0 @ 3)
    dense[12] = 0.0
    dense[13] = 0.1
    dense[14] = 6.0
    dense[15] = -1.0

    var vals = Span<f32>(stack: 8)
    var meta = Span<u8>(stack: 2)
    expect(Sparse24.packF32(dense, rows: 2, cols: 8, &vals, &meta))

    var x = Span<f32>(stack: 8)
    for i in 0..8 {
        x[i] = (i +% 1) as f32
    }
    var out = Span<f32>(stack: 2)
    expect(Sparse24.gemvF32(vals, meta, x, rows: 2, cols: 8, &out))
    // Row 0: (-3*2 + 4*4) + (5*5 - 2*7) = (-6 + 16) + (25 - 14) = 10 + 11 = 21.0
    // Row 1: (2*1 + 3*2) + (6*7 - 1*8) = (2 + 6) + (42 - 8) = 8 + 34 = 42.0
    expect(FloatMath.abs(out[0] - 21.0) < 0.001 && FloatMath.abs(out[1] - 42.0) < 0.001)
}
