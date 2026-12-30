/// Zero-Allocation Strided Multi-Dimensional View (`NdSpan`, `1D..4D`, `64 B` value struct)
/// & Counted-Loop SIMD Broadcast Operations (`NdOps`) — C++23 `std::mdspan` (P0009R18) / NumPy layout
/// with checked dimension-overflow protection and zero hidden temporary heap allocations (`proven mod`).
///
/// ```al
/// var buf: Span<f64> = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0]
/// let m: NdSpan = do { try NdSpan.matrix(buf, rows: 2, cols: 3) } catch _ { NdSpan.vector(buf) }
/// let mt: NdSpan = m.transpose()
/// expect(m.rows == 2 && m.cols == 3 && mt.rows == 3 && mt.cols == 2 && mt.at(2, 1) == 6.0)
/// ```
proven mod al.std.math.nd_span

use al.std.core.error
use al.std.core.protocols
use al.std.math.simd
use al.std.text.string
/// Non-owning strided `1D..4D` view over a backing `Span<f64>` or `Span<f32>` (`64 B` = 8 words, 0 heap allocs).
pub struct NdSpan: Sendable, CustomStringConvertible {
    pub let dataPtr: u64
    pub let dataCount: usize
    pub let offset: usize
    pub let rank: u64
    pub let dims01: u64
    pub let dims23: u64
    pub let strides01: u64
    pub let strides23: u64
    private static fun packPair(_ lo: usize, _ hi: usize) -> u64 spec { effects no_alloc, no_recursion } { ((lo as u64) & 0xFFFF_FFFF) | (((hi as u64) & 0xFFFF_FFFF) << 32) }
    private static fun mulChecked(_ a: usize, _ b: usize) throws(MathError) -> usize spec { effects no_alloc, no_recursion } {
        if a == 0 || b == 0 { return 0 }
        if a > 0x3FFF_FFFF_FFFF_FFFF / b { throw .dimensionOverflow }
        a *% b
    }
    private static fun addChecked(_ a: usize, _ b: usize) throws(MathError) -> usize spec { effects no_alloc, no_recursion } {
        if b > 0x3FFF_FFFF_FFFF_FFFF -% a { throw .dimensionOverflow }
        a +% b
    }
    private static fun validateDim(_ d: usize) throws(MathError) spec { effects no_alloc, no_recursion } { if (d as u64) > 0xFFFF_FFFF { throw .dimensionOverflow } }
    private static fun requiredExtentTerm(dim: usize, stride: usize) throws(MathError) -> usize spec { effects no_alloc, no_recursion } {
        try NdSpan.validateDim(dim)
        try NdSpan.validateDim(stride)
        dim <= 1 ? 0 : (try NdSpan.mulChecked(dim -% 1, stride))
    }
    /// Computes exact minimum backing `Span` length needed for `(offset, shape[0..rank), stride[0..rank))`.
    pub static fun requiredSpanSize(offset: usize, rank: usize, d0: usize, d1: usize, d2: usize, d3: usize, s0: usize, s1: usize, s2: usize, s3: usize) throws(MathError) -> usize
    spec { effects no_alloc, no_recursion } {
        if rank == 0 || rank > 4 { throw .shapeMismatch }
        try NdSpan.validateDim(d0)
        try NdSpan.validateDim(d1)
        try NdSpan.validateDim(d2)
        try NdSpan.validateDim(d3)
        let e0: usize = d0
        let e1: usize = rank >= 2 ? d1 : 1
        let e2: usize = rank >= 3 ? d2 : 1
        let e3: usize = rank >= 4 ? d3 : 1
        let total: usize = try NdSpan.mulChecked(try NdSpan.mulChecked(e0, e1), try NdSpan.mulChecked(e2, e3))
        if total == 0 { return offset }
        var maxIdx: usize = try NdSpan.addChecked(offset, try NdSpan.requiredExtentTerm(dim: e0, stride: s0))
        if rank >= 2 { maxIdx = try NdSpan.addChecked(maxIdx, try NdSpan.requiredExtentTerm(dim: e1, stride: s1)) }
        if rank >= 3 { maxIdx = try NdSpan.addChecked(maxIdx, try NdSpan.requiredExtentTerm(dim: e2, stride: s2)) }
        if rank >= 4 { maxIdx = try NdSpan.addChecked(maxIdx, try NdSpan.requiredExtentTerm(dim: e3, stride: s3)) }
        try NdSpan.addChecked(maxIdx, 1)
    }
    /// Constructs a `1D` contiguous view over `Span<f64>`.
    pub static fun vector(_ data: Span<f64>) -> NdSpan spec { effects no_alloc, no_recursion } {
        NdSpan(dataPtr: data.rawPtr as u64, dataCount: data.count, offset: 0, rank: 1, dims01: NdSpan.packPair(data.count, 1), dims23: NdSpan.packPair(1, 1), strides01: NdSpan.packPair(1, 1), strides23: NdSpan.packPair(1, 1))
    }
    /// Constructs a `1D` contiguous view over `Span<f32>`.
    pub static fun vectorF32(_ data: Span<f32>) -> NdSpan spec { effects no_alloc, no_recursion } {
        NdSpan(dataPtr: data.rawPtr as u64, dataCount: data.count, offset: 0, rank: 1, dims01: NdSpan.packPair(data.count, 1), dims23: NdSpan.packPair(1, 1), strides01: NdSpan.packPair(1, 1), strides23: NdSpan.packPair(1, 1))
    }
    /// Constructs a `2D` row-major `f64` view `(rows × cols)` over `data`, throwing `MathError` on overflow or truncation.
    pub static fun matrix(_ data: Span<f64>, rows: usize, cols: usize) throws(MathError) -> NdSpan spec { effects no_alloc, no_recursion } {
        let req: usize = try NdSpan.requiredSpanSize(offset: 0, rank: 2, d0: rows, d1: cols, d2: 1, d3: 1, s0: cols, s1: 1, s2: 1, s3: 1)
        if req > data.count { throw .outOfBounds(req) }
        NdSpan(dataPtr: data.rawPtr as u64, dataCount: data.count, offset: 0, rank: 2, dims01: NdSpan.packPair(rows, cols), dims23: NdSpan.packPair(1, 1), strides01: NdSpan.packPair(cols, 1), strides23: NdSpan.packPair(1, 1))
    }
    /// Constructs a `2D` row-major `f32` view `(rows × cols)` over `data`, throwing `MathError` on overflow or truncation.
    pub static fun matrixF32(_ data: Span<f32>, rows: usize, cols: usize) throws(MathError) -> NdSpan spec { effects no_alloc, no_recursion } {
        let req: usize = try NdSpan.requiredSpanSize(offset: 0, rank: 2, d0: rows, d1: cols, d2: 1, d3: 1, s0: cols, s1: 1, s2: 1, s3: 1)
        if req > data.count { throw .outOfBounds(req) }
        NdSpan(dataPtr: data.rawPtr as u64, dataCount: data.count, offset: 0, rank: 2, dims01: NdSpan.packPair(rows, cols), dims23: NdSpan.packPair(1, 1), strides01: NdSpan.packPair(cols, 1), strides23: NdSpan.packPair(1, 1))
    }
    /// Constructs a `3D` row-major `f64` view `(d0 × d1 × d2)` over `data`.
    pub static fun tensor3(_ data: Span<f64>, d0: usize, d1: usize, d2: usize) throws(MathError) -> NdSpan spec { effects no_alloc, no_recursion } {
        let s0: usize = try NdSpan.mulChecked(d1, d2)
        let req: usize = try NdSpan.requiredSpanSize(offset: 0, rank: 3, d0: d0, d1: d1, d2: d2, d3: 1, s0: s0, s1: d2, s2: 1, s3: 1)
        if req > data.count { throw .outOfBounds(req) }
        NdSpan(dataPtr: data.rawPtr as u64, dataCount: data.count, offset: 0, rank: 3, dims01: NdSpan.packPair(d0, d1), dims23: NdSpan.packPair(d2, 1), strides01: NdSpan.packPair(s0, d2), strides23: NdSpan.packPair(1, 1))
    }
    /// Constructs a `4D` row-major `f64` view `(d0 × d1 × d2 × d3)` over `data`.
    pub static fun tensor4(_ data: Span<f64>, d0: usize, d1: usize, d2: usize, d3: usize) throws(MathError) -> NdSpan spec { effects no_alloc, no_recursion } {
        let s1: usize = try NdSpan.mulChecked(d2, d3)
        let s0: usize = try NdSpan.mulChecked(d1, s1)
        let req: usize = try NdSpan.requiredSpanSize(offset: 0, rank: 4, d0: d0, d1: d1, d2: d2, d3: d3, s0: s0, s1: s1, s2: d3, s3: 1)
        if req > data.count { throw .outOfBounds(req) }
        NdSpan(dataPtr: data.rawPtr as u64, dataCount: data.count, offset: 0, rank: 4, dims01: NdSpan.packPair(d0, d1), dims23: NdSpan.packPair(d2, d3), strides01: NdSpan.packPair(s0, s1), strides23: NdSpan.packPair(d3, 1))
    }
    /// Constructs an arbitrary strided `2D` `f64` view with explicit `offset`, `rowStride`, and `colStride`.
    pub static fun stridedMatrix(_ data: Span<f64>, offset: usize, rows: usize, cols: usize, rowStride: usize, colStride: usize) throws(MathError) -> NdSpan spec { effects no_alloc, no_recursion } {
        let req: usize = try NdSpan.requiredSpanSize(offset: offset, rank: 2, d0: rows, d1: cols, d2: 1, d3: 1, s0: rowStride, s1: colStride, s2: 1, s3: 1)
        if req > data.count { throw .outOfBounds(req) }
        NdSpan(dataPtr: data.rawPtr as u64, dataCount: data.count, offset: offset, rank: 2, dims01: NdSpan.packPair(rows, cols), dims23: NdSpan.packPair(1, 1), strides01: NdSpan.packPair(rowStride, colStride), strides23: NdSpan.packPair(1, 1))
    }
    /// Shape extents along axes `0..3` (`rows == shape0`, `cols == shape1`).
    pub var shape0: usize spec { effects no_alloc, no_recursion } { (self.dims01 & 0xFFFF_FFFF) as usize }
    pub var shape1: usize spec { effects no_alloc, no_recursion } { ((self.dims01 >> 32) & 0xFFFF_FFFF) as usize }
    pub var shape2: usize spec { effects no_alloc, no_recursion } { (self.dims23 & 0xFFFF_FFFF) as usize }
    pub var shape3: usize spec { effects no_alloc, no_recursion } { ((self.dims23 >> 32) & 0xFFFF_FFFF) as usize }
    pub var rows: usize spec { effects no_alloc, no_recursion } { (self.dims01 & 0xFFFF_FFFF) as usize }
    pub var cols: usize spec { effects no_alloc, no_recursion } { ((self.dims01 >> 32) & 0xFFFF_FFFF) as usize }
    /// Element strides along axes `0..3`.
    pub var stride0: usize spec { effects no_alloc, no_recursion } { (self.strides01 & 0xFFFF_FFFF) as usize }
    pub var stride1: usize spec { effects no_alloc, no_recursion } { ((self.strides01 >> 32) & 0xFFFF_FFFF) as usize }
    pub var stride2: usize spec { effects no_alloc, no_recursion } { (self.strides23 & 0xFFFF_FFFF) as usize }
    pub var stride3: usize spec { effects no_alloc, no_recursion } { ((self.strides23 >> 32) & 0xFFFF_FFFF) as usize }
    /// Total number of logical elements across active axes (`0` when any active extent is `0`).
    pub var elementCount: usize spec { effects no_alloc, no_recursion } {
        (self.shape0 *% (self.rank >= 2 ? self.shape1 : 1)) *% ((self.rank >= 3 ? self.shape2 : 1) *% (self.rank >= 4 ? self.shape3 : 1))
    }
    /// `true` iff elements are densely packed in C/row-major order with unit innermost stride.
    pub var isContiguous: bool spec { effects no_alloc, no_recursion } {
        if self.elementCount == 0 { return true }
        if self.rank == 1 { return self.stride0 == 1 }
        if self.rank == 2 { return self.stride1 == 1 && (self.shape0 <= 1 || self.stride0 == self.shape1) }
        if self.rank == 3 { return self.stride2 == 1 && self.stride1 == self.shape2 && self.stride0 == self.shape1 *% self.shape2 }
        self.stride3 == 1 && self.stride2 == self.shape3 && self.stride1 == self.shape2 *% self.shape3 && self.stride0 == self.shape1 *% self.shape2 *% self.shape3
    }
    /// Linear backing index for `1D`, `2D`, and `3D` coordinates.
    pub fun index1(_ i: usize) -> usize spec { effects no_alloc, no_recursion } { self.offset +% i *% self.stride0 }
    pub fun index2(_ row: usize, _ col: usize) -> usize spec { effects no_alloc, no_recursion } { self.offset +% row *% self.stride0 +% col *% self.stride1 }
    pub fun index3(_ i: usize, _ j: usize, _ k: usize) -> usize spec { effects no_alloc, no_recursion } { self.offset +% i *% self.stride0 +% j *% self.stride1 +% k *% self.stride2 }
    /// Reads `f64` element at `1D` coordinate `i` (traps on OOB).
    pub fun at1(_ i: usize) -> f64 spec { effects no_alloc, no_recursion } {
        let idx: usize = self.index1(i)
        if i >= self.shape0 || idx >= self.dataCount || self.dataPtr == 0 { unsafe { UnsafeRawBuffer.trap() } }
        unsafe { UnsafeRawBuffer.load<f64>(self.dataPtr, at: idx as u64) }
    }
    /// Reads `f64` element at `2D` coordinate `(row, col)` (traps on OOB).
    pub fun at(_ row: usize, _ col: usize) -> f64 spec { effects no_alloc, no_recursion } {
        let idx: usize = self.index2(row, col)
        if row >= self.shape0 || col >= self.shape1 || idx >= self.dataCount || self.dataPtr == 0 { unsafe { UnsafeRawBuffer.trap() } }
        unsafe { UnsafeRawBuffer.load<f64>(self.dataPtr, at: idx as u64) }
    }
    /// Writes `f64` `value` at `2D` coordinate `(row, col)` (traps on OOB).
    pub fun set(_ row: usize, _ col: usize, _ value: f64) spec { effects no_alloc, no_recursion } {
        let idx: usize = self.index2(row, col)
        if row >= self.shape0 || col >= self.shape1 || idx >= self.dataCount || self.dataPtr == 0 { unsafe { UnsafeRawBuffer.trap() } }
        unsafe { UnsafeRawBuffer.store<f64>(self.dataPtr, at: idx as u64, value) }
    }
    /// Reads `f32` element at `2D` coordinate `(row, col)` (exact 4-byte stride, traps on OOB).
    pub fun atF32(_ row: usize, _ col: usize) -> f32 spec { effects no_alloc, no_recursion } {
        let idx: usize = self.index2(row, col)
        if row >= self.shape0 || col >= self.shape1 || idx >= self.dataCount || self.dataPtr == 0 { unsafe { UnsafeRawBuffer.trap() } }
        unsafe { UnsafeRawBuffer.load<f32>(self.dataPtr, at: idx as u64) }
    }
    /// Writes `f32` `value` at `2D` coordinate `(row, col)` (exact 4-byte stride, traps on OOB).
    pub fun setF32(_ row: usize, _ col: usize, _ value: f32) spec { effects no_alloc, no_recursion } {
        let idx: usize = self.index2(row, col)
        if row >= self.shape0 || col >= self.shape1 || idx >= self.dataCount || self.dataPtr == 0 { unsafe { UnsafeRawBuffer.trap() } }
        unsafe { UnsafeRawBuffer.store<f32>(self.dataPtr, at: idx as u64, value) }
    }
    /// Zero-copy `1D` row view (`O(1)`): preserves `colStride`.
    pub fun row(_ index: usize) throws(MathError) -> NdSpan spec { effects no_alloc, no_recursion } {
        if self.rank < 2 || index >= self.shape0 { throw .outOfBounds(index) }
        NdSpan(dataPtr: self.dataPtr, dataCount: self.dataCount, offset: self.offset +% index *% self.stride0, rank: 1, dims01: NdSpan.packPair(self.shape1, 1), dims23: NdSpan.packPair(1, 1), strides01: NdSpan.packPair(self.stride1, 1), strides23: NdSpan.packPair(1, 1))
    }
    /// Zero-copy `1D` column view (`O(1)`): stride equals `self.stride0`.
    pub fun col(_ index: usize) throws(MathError) -> NdSpan spec { effects no_alloc, no_recursion } {
        if self.rank < 2 || index >= self.shape1 { throw .outOfBounds(index) }
        NdSpan(dataPtr: self.dataPtr, dataCount: self.dataCount, offset: self.offset +% index *% self.stride1, rank: 1, dims01: NdSpan.packPair(self.shape0, 1), dims23: NdSpan.packPair(1, 1), strides01: NdSpan.packPair(self.stride0, 1), strides23: NdSpan.packPair(1, 1))
    }
    /// Zero-copy contiguous `Span<f64>` over `row(index)` when `stride1 == 1`.
    pub fun rowSpan(_ index: usize) throws(MathError) -> Span<f64> spec { effects no_alloc, no_recursion } {
        if self.rank < 2 || index >= self.shape0 { throw .outOfBounds(index) }
        if self.stride1 != 1 && self.shape1 > 1 { throw .shapeMismatch }
        let addr: u64 = self.dataPtr +% ((self.offset +% index *% self.stride0) as u64) *% 8
        unsafe { Span(addr as *f64, count: self.shape1) }
    }
    /// Zero-copy `2D` submatrix slice `self[rowStart ..< rowStart + rowCount, colStart ..< colStart + colCount]`.
    pub fun slice(rowStart: usize, rowCount: usize, colStart: usize, colCount: usize) throws(MathError) -> NdSpan spec { effects no_alloc, no_recursion } {
        if self.rank != 2 || rowStart > self.shape0 || rowCount > self.shape0 -% rowStart || colStart > self.shape1 || colCount > self.shape1 -% colStart { throw .outOfBounds(rowStart) }
        NdSpan(dataPtr: self.dataPtr, dataCount: self.dataCount, offset: self.offset +% rowStart *% self.stride0 +% colStart *% self.stride1, rank: 2, dims01: NdSpan.packPair(rowCount, colCount), dims23: NdSpan.packPair(1, 1), strides01: self.strides01, strides23: NdSpan.packPair(1, 1))
    }
    /// Zero-copy `O(1)` `2D` matrix transpose (swaps `shape0 <-> shape1` and `stride0 <-> stride1`).
    pub fun transpose() -> NdSpan spec { effects no_alloc, no_recursion } {
        NdSpan(dataPtr: self.dataPtr, dataCount: self.dataCount, offset: self.offset, rank: 2, dims01: NdSpan.packPair(self.shape1, self.shape0), dims23: self.dims23, strides01: NdSpan.packPair(self.stride1, self.stride0), strides23: self.strides23)
    }
    /// Zero-copy `2D` reshape requiring a contiguous view with matching `rows * cols == elementCount`.
    pub fun reshape(rows: usize, cols: usize) throws(MathError) -> NdSpan spec { effects no_alloc, no_recursion } {
        if !self.isContiguous { throw .shapeMismatch }
        try NdSpan.validateDim(rows)
        try NdSpan.validateDim(cols)
        if (try NdSpan.mulChecked(rows, cols)) != self.elementCount { throw .shapeMismatch }
        NdSpan(dataPtr: self.dataPtr, dataCount: self.dataCount, offset: self.offset, rank: 2, dims01: NdSpan.packPair(rows, cols), dims23: NdSpan.packPair(1, 1), strides01: NdSpan.packPair(cols, 1), strides23: NdSpan.packPair(1, 1))
    }
    /// Zero-copy contiguous `Span<f64>` viewing `elementCount` elements (throws `shapeMismatch` if strided).
    pub fun asContiguousSpan() throws(MathError) -> Span<f64> spec { effects no_alloc, no_recursion } {
        if !self.isContiguous { throw .shapeMismatch }
        unsafe { Span((self.dataPtr +% (self.offset as u64) *% 8) as *f64, count: self.elementCount) }
    }
    /// Legible `CustomStringConvertible` description (`NdSpan(shape=[r, c], count=N)`), zero leaks.
    pub fun description() -> String {
        var sb = String(capacity: 48)
        sb.appendBytes(b"NdSpan(shape=[")
        sb.appendI64(self.shape0 as i64)
        if self.rank >= 2 { sb.appendBytes(b", ")
            sb.appendI64(self.shape1 as i64) }
        if self.rank >= 3 { sb.appendBytes(b", ")
            sb.appendI64(self.shape2 as i64) }
        if self.rank >= 4 { sb.appendBytes(b", ")
            sb.appendI64(self.shape3 as i64) }
        sb.appendBytes(b"], count=")
        sb.appendI64(self.elementCount as i64)
        sb.append(')')
        sb
    }
}

/// Zero-allocation counted-`for` SIMD elementwise & fused-broadcast kernels (`Simd4<f32>` & `Simd2<f64>`).
pub struct NdOps: Sendable {
    /// Elementwise `out[i] = a[i] + b[i]` (`f32`, 2x4-wide `Simd4<f32>` unrolled NEON `FADD.4S` + 4-wide & scalar tails).
    pub static fun addF32(_ a: Span<f32>, _ b: Span<f32>, into out: inout Span<f32>) throws(MathError) spec { effects no_alloc, no_recursion } {
        if a.count != b.count || a.count != out.count { throw .shapeMismatch }
        let groups8: usize = a.count >> 3
        for g in 0..groups8 {
            let off: usize = g << 3
            Simd4<f32>.load(a, at: off).add(Simd4<f32>.load(b, at: off)).store(&out, at: off)
            Simd4<f32>.load(a, at: off +% 4).add(Simd4<f32>.load(b, at: off +% 4)).store(&out, at: off +% 4)
        }
        var i: usize = groups8 << 3
        if i +% 4 <= a.count { Simd4<f32>.load(a, at: i).add(Simd4<f32>.load(b, at: i)).store(&out, at: i)
            i +%= 4 }
        while i < a.count limit 4 { out[i] = a[i] + b[i]
            i +%= 1 }
    }
    /// Elementwise `out[i] = a[i] * b[i]` (`f32`, 2x4-wide `Simd4<f32>` NEON `FMUL.4S` + 4-wide & scalar tails).
    pub static fun mulF32(_ a: Span<f32>, _ b: Span<f32>, into out: inout Span<f32>) throws(MathError) spec { effects no_alloc, no_recursion } {
        if a.count != b.count || a.count != out.count { throw .shapeMismatch }
        let groups8: usize = a.count >> 3
        for g in 0..groups8 {
            let off: usize = g << 3
            Simd4<f32>.load(a, at: off).mul(Simd4<f32>.load(b, at: off)).store(&out, at: off)
            Simd4<f32>.load(a, at: off +% 4).mul(Simd4<f32>.load(b, at: off +% 4)).store(&out, at: off +% 4)
        }
        var i: usize = groups8 << 3
        if i +% 4 <= a.count { Simd4<f32>.load(a, at: i).mul(Simd4<f32>.load(b, at: i)).store(&out, at: i)
            i +%= 4 }
        while i < a.count limit 4 { out[i] = a[i] * b[i]
            i +%= 1 }
    }
    /// Fused scalar broadcast `out[i] = alpha * a[i]` (`f32`, 2x4-wide `Simd4<f32>` NEON `FMUL.4S` + 4-wide & scalar tails).
    pub static fun scaleF32(_ a: Span<f32>, by alpha: f32, into out: inout Span<f32>) throws(MathError) spec { effects no_alloc, no_recursion } {
        if a.count != out.count { throw .shapeMismatch }
        let va: Simd4<f32> = Simd4<f32>.splat(alpha)
        let groups8: usize = a.count >> 3
        for g in 0..groups8 {
            let off: usize = g << 3
            Simd4<f32>.load(a, at: off).mul(va).store(&out, at: off)
            Simd4<f32>.load(a, at: off +% 4).mul(va).store(&out, at: off +% 4)
        }
        var i: usize = groups8 << 3
        if i +% 4 <= a.count { Simd4<f32>.load(a, at: i).mul(va).store(&out, at: i)
            i +%= 4 }
        while i < a.count limit 4 { out[i] = a[i] * alpha
            i +%= 1 }
    }
    /// Fused multiply-add `out[i] = a[i] * b[i] + c[i]` (`f32`, 2x4-wide `Simd4<f32>.fma` NEON `FMLA.4S` + 4-wide & scalar tails).
    pub static fun fmaF32(_ a: Span<f32>, _ b: Span<f32>, _ c: Span<f32>, into out: inout Span<f32>) throws(MathError) spec { effects no_alloc, no_recursion } {
        if a.count != b.count || a.count != c.count || a.count != out.count { throw .shapeMismatch }
        let groups8: usize = a.count >> 3
        for g in 0..groups8 {
            let off: usize = g << 3
            Simd4<f32>.load(a, at: off).fma(Simd4<f32>.load(b, at: off), Simd4<f32>.load(c, at: off)).store(&out, at: off)
            Simd4<f32>.load(a, at: off +% 4).fma(Simd4<f32>.load(b, at: off +% 4), Simd4<f32>.load(c, at: off +% 4)).store(&out, at: off +% 4)
        }
        var i: usize = groups8 << 3
        if i +% 4 <= a.count { Simd4<f32>.load(a, at: i).fma(Simd4<f32>.load(b, at: i), Simd4<f32>.load(c, at: i)).store(&out, at: i)
            i +%= 4 }
        while i < a.count limit 4 { out[i] = Math.fma32(a[i], b[i], c[i])
            i +%= 1 }
    }
    /// Elementwise `out[i] = a[i] + b[i]` (`f64`, 2x2-wide `Simd2<f64>` NEON `FADD.2D` + pair & scalar tails).
    pub static fun add(_ a: Span<f64>, _ b: Span<f64>, into out: inout Span<f64>) throws(MathError) spec { effects no_alloc, no_recursion } {
        if a.count != b.count || a.count != out.count { throw .shapeMismatch }
        let quads: usize = a.count >> 2
        for g in 0..quads {
            let off: usize = g << 2
            Simd2<f64>.load(a, at: off).add(Simd2<f64>.load(b, at: off)).store(&out, at: off)
            Simd2<f64>.load(a, at: off +% 2).add(Simd2<f64>.load(b, at: off +% 2)).store(&out, at: off +% 2)
        }
        var i: usize = quads << 2
        if i +% 2 <= a.count { Simd2<f64>.load(a, at: i).add(Simd2<f64>.load(b, at: i)).store(&out, at: i)
            i +%= 2 }
        if i < a.count { out[i] = a[i] + b[i] }
    }
    /// Elementwise `out[i] = a[i] * b[i]` (`f64`, 2x2-wide `Simd2<f64>` NEON `FMUL.2D` + pair & scalar tails).
    pub static fun mul(_ a: Span<f64>, _ b: Span<f64>, into out: inout Span<f64>) throws(MathError) spec { effects no_alloc, no_recursion } {
        if a.count != b.count || a.count != out.count { throw .shapeMismatch }
        let quads: usize = a.count >> 2
        for g in 0..quads {
            let off: usize = g << 2
            Simd2<f64>.load(a, at: off).mul(Simd2<f64>.load(b, at: off)).store(&out, at: off)
            Simd2<f64>.load(a, at: off +% 2).mul(Simd2<f64>.load(b, at: off +% 2)).store(&out, at: off +% 2)
        }
        var i: usize = quads << 2
        if i +% 2 <= a.count { Simd2<f64>.load(a, at: i).mul(Simd2<f64>.load(b, at: i)).store(&out, at: i)
            i +%= 2 }
        if i < a.count { out[i] = a[i] * b[i] }
    }
    /// Fused scalar broadcast `out[i] = alpha * a[i]` (`f64`, 2x2-wide `Simd2<f64>` NEON `FMUL.2D` + pair & scalar tails).
    pub static fun scale(_ a: Span<f64>, by alpha: f64, into out: inout Span<f64>) throws(MathError) spec { effects no_alloc, no_recursion } {
        if a.count != out.count { throw .shapeMismatch }
        let va: Simd2<f64> = Simd2<f64>.splat(alpha)
        let quads: usize = a.count >> 2
        for g in 0..quads {
            let off: usize = g << 2
            Simd2<f64>.load(a, at: off).mul(va).store(&out, at: off)
            Simd2<f64>.load(a, at: off +% 2).mul(va).store(&out, at: off +% 2)
        }
        var i: usize = quads << 2
        if i +% 2 <= a.count { Simd2<f64>.load(a, at: i).mul(va).store(&out, at: i)
            i +%= 2 }
        if i < a.count { out[i] = a[i] * alpha }
    }
    /// Fused multiply-add `out[i] = a[i] * b[i] + c[i]` (`f64`, 2x2-wide `Simd2<f64>.fma` NEON `FMLA.2D` + pair & scalar tails).
    pub static fun fma(_ a: Span<f64>, _ b: Span<f64>, _ c: Span<f64>, into out: inout Span<f64>) throws(MathError) spec { effects no_alloc, no_recursion } {
        if a.count != b.count || a.count != c.count || a.count != out.count { throw .shapeMismatch }
        let quads: usize = a.count >> 2
        for g in 0..quads {
            let off: usize = g << 2
            Simd2<f64>.load(a, at: off).fma(Simd2<f64>.load(b, at: off), Simd2<f64>.load(c, at: off)).store(&out, at: off)
            Simd2<f64>.load(a, at: off +% 2).fma(Simd2<f64>.load(b, at: off +% 2), Simd2<f64>.load(c, at: off +% 2)).store(&out, at: off +% 2)
        }
        var i: usize = quads << 2
        if i +% 2 <= a.count { Simd2<f64>.load(a, at: i).fma(Simd2<f64>.load(b, at: i), Simd2<f64>.load(c, at: i)).store(&out, at: i)
            i +%= 2 }
        if i < a.count { out[i] = Math.fma64(a[i], b[i], c[i]) }
    }
    /// SIMD dot product (`f64`, dual-accumulator `Simd2<f64>.fma` hiding NEON FMA latency).
    pub static fun dot(_ a: Span<f64>, _ b: Span<f64>) throws(MathError) -> f64 spec { effects no_alloc, no_recursion } {
        if a.count != b.count || a.count > 1_000_000_000 { throw .shapeMismatch }
        var acc0: Simd2<f64> = Simd2<f64>.splat(0.0)
        var acc1: Simd2<f64> = Simd2<f64>.splat(0.0)
        let quads: usize = a.count >> 2
        for g in 0..quads {
            let off: usize = g << 2
            acc0 = Simd2<f64>.load(a, at: off).fma(Simd2<f64>.load(b, at: off), acc0)
            acc1 = Simd2<f64>.load(a, at: off +% 2).fma(Simd2<f64>.load(b, at: off +% 2), acc1)
        }
        var i: usize = quads << 2
        if i +% 2 <= a.count { acc0 = Simd2<f64>.load(a, at: i).fma(Simd2<f64>.load(b, at: i), acc0)
            i +%= 2 }
        let total: f64 = acc0.add(acc1).reduceAdd()
        i < a.count ? Math.fma64(a[i], b[i], total) : total
    }
    /// SIMD horizontal sum (`f64`, dual-accumulator `Simd2<f64>` hiding NEON `FADD.2D` latency).
    pub static fun sum(_ a: Span<f64>) -> f64 spec { effects no_alloc, no_recursion } {
        var acc0: Simd2<f64> = Simd2<f64>.splat(0.0)
        var acc1: Simd2<f64> = Simd2<f64>.splat(0.0)
        let quads: usize = a.count >> 2
        for g in 0..quads {
            let off: usize = g << 2
            acc0 = acc0.add(Simd2<f64>.load(a, at: off))
            acc1 = acc1.add(Simd2<f64>.load(a, at: off +% 2))
        }
        var i: usize = quads << 2
        if i +% 2 <= a.count { acc0 = acc0.add(Simd2<f64>.load(a, at: i))
            i +%= 2 }
        acc0.add(acc1).reduceAdd() + (i < a.count ? a[i] : 0.0)
    }
    /// Fused row-bias broadcast `out[r, c] = matrix[r, c] + bias[c]` (0 temporary allocations).
    pub static fun addRowBroadcast(_ matrix: NdSpan, bias: Span<f64>, into out: NdSpan) throws(MathError) spec { effects no_alloc, no_recursion } {
        if matrix.rank != 2 || out.rank != 2 || matrix.rows != out.rows || matrix.cols != out.cols || bias.count != matrix.cols { throw .shapeMismatch }
        if matrix.stride1 == 1 && out.stride1 == 1 {
            for r in 0..matrix.rows { var dstRow: Span<f64> = try out.rowSpan(r)
                try NdOps.add(try matrix.rowSpan(r), bias, into: &dstRow) }
            return
        }
        for r in 0..matrix.rows { for c in 0..matrix.cols { out.set(r, c, matrix.at(r, c) + bias[c]) } }
    }
}

#assert(reflect.sizeOf(NdSpan) == 64)

suite "al.std.math.nd_span — Zero-Alloc Strided NdSpan & SIMD NdOps" {
    throws test "NdSpan views, zero-copy transpose/slice/reshape, zero-extent & overflow protection" {
        var buf: Span<f64> = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0]
        let m: NdSpan = try NdSpan.matrix(buf, rows: 2, cols: 3)
        let mt: NdSpan = m.transpose()
        let sub: NdSpan = try m.slice(rowStart: 0, rowCount: 2, colStart: 1, colCount: 2)
        let rsh: NdSpan = try m.reshape(rows: 3, cols: 2)
        let col1: NdSpan = try m.col(1)
        let z: NdSpan = try NdSpan.matrix(buf, rows: 0, cols: 3)
        expect(m.rows == 2 && m.cols == 3 && m.elementCount == 6 && m.isContiguous && !mt.isContiguous && mt.at(0, 1) == 4.0 && mt.at(2, 1) == 6.0)
        expect(sub.at(0, 0) == 2.0 && sub.at(1, 1) == 6.0 && rsh.at(1, 0) == 3.0 && rsh.at(2, 1) == 6.0 && col1.at1(0) == 2.0 && col1.at1(1) == 5.0 && z.elementCount == 0 && z.isContiguous)
        let ovfCode: i32 = do { let _bad: NdSpan = try NdSpan.matrix(buf, rows: 4_294_967_297, cols: 4_294_967_297)
            0 } catch e { e.code() }
        var outBuf = Span<f64>(stack: 6)
        let outM: NdSpan = try NdSpan.matrix(outBuf, rows: 2, cols: 3)
        try NdOps.addRowBroadcast(m, bias: [10.0, 20.0, 30.0], into: outM)
        expect(ovfCode == 4 && outM.at(0, 0) == 11.0 && outM.at(1, 2) == 36.0 && NdOps.sum(buf) == 21.0)
        var fa = Span<f32>(stack: 15)
        var fb = Span<f32>(stack: 15)
        var fc = Span<f32>(stack: 15)
        var fo = Span<f32>(stack: 15)
        for i in 0..15 { fa[i] = (i +% 1) as f32
            fb[i] = 2.0
            fc[i] = 0.5 }
        try NdOps.addF32(fa, fb, into: &fo)
        expect(fo[0] == 3.0 && fo[7] == 10.0 && fo[11] == 14.0 && fo[14] == 17.0)
        try NdOps.mulF32(fa, fb, into: &fo)
        expect(fo[0] == 2.0 && fo[14] == 30.0)
        try NdOps.scaleF32(fa, by: 3.0, into: &fo)
        expect(fo[0] == 3.0 && fo[14] == 45.0)
        try NdOps.fmaF32(fa, fb, fc, into: &fo)
        expect(fo[0] == 2.5 && fo[11] == 24.5 && fo[14] == 30.5)
        var da = Span<f64>(stack: 7)
        var db = Span<f64>(stack: 7)
        var dc = Span<f64>(stack: 7)
        var do64 = Span<f64>(stack: 7)
        for i in 0..7 { da[i] = (i +% 1) as f64
            db[i] = 2.0
            dc[i] = 0.25 }
        try NdOps.fma(da, db, dc, into: &do64)
        expect(do64[0] == 2.25 && do64[5] == 12.25 && do64[6] == 14.25 && (try NdOps.dot(da, db)) == 56.0 && NdOps.sum(da) == 28.0)
    }
}
