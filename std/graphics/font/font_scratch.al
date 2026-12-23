/// Reusable linear scratch arena for TrueType outline decoding & scanline rasterization
/// (`al.std.graphics.font.font_scratch`) — primary type `GlyphRasterScratch`.
///
/// ```al
/// let sc = GlyphRasterScratch(maxPoints: 10, maxEdges: 10, maxWidth: 8)
/// let ok: bool = sc.maxPoints == 256 && sc.maxEdges == 512 && sc.maxWidth == 64
/// sc.release()
/// ok
/// ```
proven mod al.std.graphics.font.font_scratch

use al.std.graphics.render.render

/// Reusable linear scratch arena for outline decoding, edge flattening, and scanline coverage.
pub linear struct GlyphRasterScratch {
    let ptX: u64
    let ptY: u64
    let ptFlags: u64
    let endPts: u64
    let edges: u64
    let scanCov: u64
    /// Maximum outline points supported by this scratch buffer (`256..16384`).
    pub let maxPoints: u32
    /// Maximum flattened scanline edges supported by this scratch buffer (`512..65536`).
    pub let maxEdges: u32
    /// Maximum rasterized glyph pixel width supported (`64..2048`).
    pub let maxWidth: u32

    invariant {
        self.maxPoints >= 256 && self.maxPoints <= 16_384
            && self.maxEdges >= 512 && self.maxEdges <= 65_536
            && self.maxWidth >= 64 && self.maxWidth <= 2048
    }

    /// Allocates reusable scratch memory for outline decoding and analytical rasterization.
    pub init(maxPoints: u32 = 2048, maxEdges: u32 = 8192, maxWidth: u32 = 512) {
        let mp: u32 = maxPoints < 256 ? 256 : (maxPoints > 16_384 ? 16_384 : maxPoints)
        let me: u32 = maxEdges < 512 ? 512 : (maxEdges > 65_536 ? 65_536 : maxEdges)
        let mw: u32 = maxWidth < 64 ? 64 : (maxWidth > 2048 ? 2048 : maxWidth)
        Self(
            ptX: unsafe { allocateZeroed(mp as u64, stride: 4) }, ptY: unsafe { allocateZeroed(mp as u64, stride: 4) },
            ptFlags: unsafe { allocateZeroed(mp as u64, stride: 1) }, endPts: unsafe { allocateZeroed(256, stride: 2) },
            edges: unsafe { allocateZeroed((me as u64) * 4, stride: 4) }, scanCov: unsafe { allocateZeroed((mw as u64) * 2, stride: 4) },
            maxPoints: mp, maxEdges: me, maxWidth: mw
        )
    }

    /// Releases all scratch allocations cleanly.
    pub consuming fun release() {
        if self.ptX != 0 {
            unsafe { UnsafeRawBuffer.free(self.ptX) }
        }
        if self.ptY != 0 {
            unsafe { UnsafeRawBuffer.free(self.ptY) }
        }
        if self.ptFlags != 0 {
            unsafe { UnsafeRawBuffer.free(self.ptFlags) }
        }
        if self.endPts != 0 {
            unsafe { UnsafeRawBuffer.free(self.endPts) }
        }
        if self.edges != 0 {
            unsafe { UnsafeRawBuffer.free(self.edges) }
        }
        if self.scanCov != 0 {
            unsafe { UnsafeRawBuffer.free(self.scanCov) }
        }
    }

    /// Borrows pre-allocated persistent scratch buffers (`effects unsafe`, paired with `forget`).
    pub static fun borrowRaw(ptX: u64, ptY: u64, ptFlags: u64, endPts: u64, edges: u64, scanCov: u64) -> GlyphRasterScratch spec { effects unsafe } {
        GlyphRasterScratch(ptX: ptX, ptY: ptY, ptFlags: ptFlags, endPts: endPts, edges: edges, scanCov: scanCov, maxPoints: 2048, maxEdges: 8192, maxWidth: 512)
    }

    /// Consumes a borrowed `GlyphRasterScratch` without freeing (`effects unsafe`).
    pub consuming fun forget() spec { effects unsafe } {
        let _p: u64 = self.ptX
    }
    /// Raw decoded X-coordinate buffer (`effects unsafe`).
    pub fun rawPtX() -> u64 spec { effects unsafe } { self.ptX }
    /// Raw decoded Y-coordinate buffer (`effects unsafe`).
    pub fun rawPtY() -> u64 spec { effects unsafe } { self.ptY }
    /// Raw decoded point-flag buffer (`effects unsafe`).
    pub fun rawFlags() -> u64 spec { effects unsafe } { self.ptFlags }
    /// Raw contour endpoint index buffer (`effects unsafe`).
    pub fun rawEndPts() -> u64 spec { effects unsafe } { self.endPts }
    /// Raw flattened edge segment buffer (`effects unsafe`).
    pub fun rawEdges() -> u64 spec { effects unsafe } { self.edges }
    /// Raw scanline coverage accumulator buffer (`effects unsafe`).
    pub fun rawScan() -> u64 spec { effects unsafe } { self.scanCov }
}

suite "GlyphRasterScratch Linear Allocation & Bounds Clamping" {
    test "clamps below-minimum and above-maximum capacities and releases cleanly" {
        let lo = GlyphRasterScratch(maxPoints: 10, maxEdges: 10, maxWidth: 8)
        expect(lo.maxPoints == 256 && lo.maxEdges == 512 && lo.maxWidth == 64)
        expect(unsafe { lo.rawPtX() } != 0 && unsafe { lo.rawScan() } != 0)
        lo.release()

        let hi = GlyphRasterScratch(maxPoints: 99_999, maxEdges: 99_999, maxWidth: 9_999)
        expect(hi.maxPoints == 16_384 && hi.maxEdges == 65_536 && hi.maxWidth == 2048)
        hi.release()
    }
}
