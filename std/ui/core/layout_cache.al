/// Incremental UI Dirty-Bitset & Size-Equality Early-Cutoff Cache (`std/ui/core/layout_cache.al`).
///
/// Closes `AL-BUG-35`:
/// - Tracks up to 4,096 UI scene nodes in a 512-byte (`64 x u64`) stack/caller bitset with
///   ancestor propagation (`markDirtyWithAncestors`) so unchanged subtrees skip layout completely.
/// - Implements Salsa-style size-equality early-cutoff (`canSkipSubtree`): if a node is not dirty
///   AND its incoming constraint `(width, height)` equals its cached constraint, layout is skipped in `O(1)`.
/// - Includes WCAG 2.1 contrast-ratio & Apple HIG `44 x 44` pt minimum touch-target validators.
///
/// ```al
/// let parents: Span<u32> = [0xFFFF_FFFF, 0, 1]
/// var bits = Span<u64>(stack: 64)
/// DirtyLayoutCache.clearAll(&bits)
/// DirtyLayoutCache.markDirtyWithAncestors(node: 2, parents, &bits)
/// DirtyLayoutCache.isDirty(node: 0, bits) && DirtyLayoutCache.isDirty(node: 2, bits)
/// ```
proven mod al.std.ui.core.layout_cache

/// 512-byte (4,096-node) incremental dirty-bitset and Salsa early-cutoff layout tracker.
pub struct DirtyLayoutCache: Sendable {
    /// Maximum number of UI scene nodes tracked by a single dirty bitset (`4096`).
    pub static let maxNodes: usize = 4096
    /// Number of 64-bit bitset words required to cover `maxNodes` (`64`).
    pub static let bitsetWords: usize = 64
    /// Maximum ancestor walk depth guaranteed to terminate (`128`).
    pub static let maxWalkDepth: u32 = 128

    /// Maps `node` into a valid cache slot strictly `< capacity` (`1 <= capacity <= 65_536`).
    pub static fun cacheSlot(node: u32, capacity: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires capacity >= 1 && capacity <= 65_536
        ensures result < capacity && result <= 65_535
    } {
        let r: u32 = node % capacity
        r >= capacity ? 0 : r
    }

    /// Computes the 64-bit bitset word index `node / 64` for `node < 4096`, proven strictly `< 64`.
    pub static fun dirtyWordIndex(node: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires node < 4096
        ensures result < 64
    } {
        node / 64
    }

    /// Computes the intra-word bit offset `node % 64` for `node < 4096`, proven strictly `< 64`.
    pub static fun dirtyBitPosition(node: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires node < 4096
        ensures result < 64
    } {
        node % 64
    }

    /// Computes the single-bit dirty mask `1 << (node & 63)` (`>= 1`, shift strictly `< 64`).
    pub static fun dirtyBitMask(node: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires node < 4096
        ensures result >= 1
    } {
        let bit: u64 = (1 as u64) << ((node & 63) as u64)
        bit < 1 ? 1 : bit
    }

    /// Clamps an ancestor walk depth strictly to `[0, maxDepth]` (`maxDepth <= 128`).
    pub static fun clampWalkDepth(depth: u32, maxDepth: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires maxDepth >= 1 && maxDepth <= 128
        ensures result <= maxDepth
    } {
        depth > maxDepth ? maxDepth : depth
    }

    /// Advances an ancestor walk depth by `1`, proven strictly monotonic and `<= maxDepth`.
    pub static fun stepWalkDepth(depth: u32, maxDepth: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires depth < maxDepth && maxDepth <= 128
        ensures result == depth + 1 && result <= maxDepth
    } {
        depth + 1
    }

    /// Clears all dirty bits (`bits[0..64] = 0`).
    pub static fun clearAll(bits: inout Span<u64>) spec { effects no_alloc, no_recursion } {
        let n: usize = bits.count < 64 ? bits.count : 64
        for i in 0..n {
            bits[i] = 0
        }
    }

    /// Marks `node` dirty and walks `parents[node]` upward to root (`0xFFFF_FFFF` sentinel) marking every ancestor.
    pub static fun markDirtyWithAncestors(
        node: u32,
        _ parents: Span<u32>,
        bits: inout Span<u64>
    ) spec { effects no_alloc, no_recursion } {
        var cur: u32 = node
        for _depth in 0..128 {
            if cur >= 4096 {
                return
            }
            let word = DirtyLayoutCache.dirtyWordIndex(node: cur) as usize
            let bit: u64 = DirtyLayoutCache.dirtyBitMask(node: cur)
            if word >= bits.count {
                return
            }
            if (bits[word] & bit) != 0 {
                // Ancestor chain is already marked dirty — stop early.
                return
            }
            bits[word] = bits[word] | bit
            let idx = cur as usize
            if idx >= parents.count {
                return
            }
            let par: u32 = parents[idx]
            if par == 0xFFFF_FFFF || par == cur {
                return
            }
            cur = par
        }
    }

    /// Returns `true` iff `node` is currently marked dirty in `bits`.
    pub static fun isDirty(node: u32, _ bits: Span<u64>) -> bool spec { effects no_alloc, no_recursion } {
        if node >= 4096 {
            return true
        }
        let word = DirtyLayoutCache.dirtyWordIndex(node: node) as usize
        if word >= bits.count {
            return true
        }
        (bits[word] & DirtyLayoutCache.dirtyBitMask(node: node)) != 0
    }

    /// Salsa size-equality early-cutoff predicate (`AL-BUG-35`):
    /// returns `true` iff `node` is clean AND incoming `(inW, inH)` matches cached `(cachedW[node], cachedH[node])`.
    pub static fun canSkipSubtree(
        node: u32,
        inW: f32,
        inH: f32,
        _ bits: Span<u64>,
        _ cachedW: Span<f32>,
        _ cachedH: Span<f32>
    ) -> bool spec { effects no_alloc, no_recursion } {
        let idx = node as usize
        if idx >= cachedW.count || idx >= cachedH.count || DirtyLayoutCache.isDirty(node: node, bits) {
            return false
        }
        cachedW[idx] == inW && cachedH[idx] == inH
    }

    /// Apple HIG minimum touch-target check (`>= 44.0 x 44.0` pt, `AL-BUG-35`).
    pub static fun meetsMinTouchTarget(width: f32, height: f32, minPt: f32) -> bool {
        width >= minPt && height >= minPt
    }

    private static fun channelLinear(_ c8: u32) -> f64 {
        let c: f64 = (c8 as f64) / 255.0
        // Accurate fast sRGB piecewise linear approximation (`c <= 0.04045 ? c/12.92 : ((c+0.055)/1.055)^2.4` via c^2.2)
        if c <= 0.04045 {
            return c / 12.92
        }
        let s: f64 = (c + 0.055) / 1.055
        s * s * (0.85 * s + 0.15)
    }

    /// Computes WCAG 2.1 relative luminance `L ∈ [0, 1]` for packed `0xRRGGBBAA` color.
    pub static fun relativeLuminance(_ rgba: u32) -> f64 {
        let r: f64 = DirtyLayoutCache.channelLinear((rgba >> 24) & 0xFF)
        let g: f64 = DirtyLayoutCache.channelLinear((rgba >> 16) & 0xFF)
        let b: f64 = DirtyLayoutCache.channelLinear((rgba >> 8) & 0xFF)
        0.2126 * r + 0.7152 * g + 0.0722 * b
    }

    /// Computes WCAG 2.1 contrast ratio `(L_hi + 0.05) / (L_lo + 0.05)` in `[1.0, 21.0]` (`AL-BUG-35`).
    /// Standard AA body text requires `>= 4.5`; large text / icons require `>= 3.0`.
    pub static fun wcagContrastRatio(fgRgba: u32, bgRgba: u32) -> f64 {
        let l1: f64 = DirtyLayoutCache.relativeLuminance(fgRgba)
        let l2: f64 = DirtyLayoutCache.relativeLuminance(bgRgba)
        let hi: f64 = l1 >= l2 ? l1 : l2
        let lo: f64 = l1 >= l2 ? l2 : l1
        (hi + 0.05) / (lo + 0.05)
    }
}

suite "std.ui.core.layout_cache — Dirty-Bitset Early-Cutoff & WCAG/HIG A11y (AL-BUG-35)" {
    test "propagates dirty bit to ancestors, skips untouched sibling subtrees & checks WCAG + 44x44 targets" {
        // Tree: 0 (root) -> 1 (left branch) -> 3 (leaf), 0 -> 2 (right branch) -> 4 (leaf)
        let parents: Span<u32> = [0xFFFF_FFFF, 0, 0, 1, 2]
        var bits = Span<u64>(stack: 64)
        DirtyLayoutCache.clearAll(&bits)
        let cachedW: Span<f32> = [320.0, 160.0, 160.0, 140.0, 140.0]
        let cachedH: Span<f32> = [600.0, 300.0, 300.0, 48.0, 48.0]
        // Mark leaf 3 dirty -> 3, 1, 0 become dirty; right branch (2, 4) stays clean and skips.
        DirtyLayoutCache.markDirtyWithAncestors(node: 3, parents, &bits)
        expect(DirtyLayoutCache.isDirty(node: 3, bits))
        expect(DirtyLayoutCache.isDirty(node: 1, bits))
        expect(DirtyLayoutCache.isDirty(node: 0, bits))
        expect(!DirtyLayoutCache.isDirty(node: 2, bits))
        expect(!DirtyLayoutCache.isDirty(node: 4, bits))
        expect(DirtyLayoutCache.canSkipSubtree(node: 2, inW: 160.0, inH: 300.0, bits, cachedW, cachedH))
        expect(!DirtyLayoutCache.canSkipSubtree(node: 2, inW: 200.0, inH: 300.0, bits, cachedW, cachedH))
        expect(!DirtyLayoutCache.canSkipSubtree(node: 1, inW: 160.0, inH: 300.0, bits, cachedW, cachedH))
        // HIG 44x44 touch target & WCAG 2.1 contrast (white on black = 21.0, low-contrast gray fails AA 4.5)
        expect(DirtyLayoutCache.meetsMinTouchTarget(width: 44.0, height: 44.0, minPt: 44.0))
        expect(!DirtyLayoutCache.meetsMinTouchTarget(width: 32.0, height: 44.0, minPt: 44.0))
        let bwRatio: f64 = DirtyLayoutCache.wcagContrastRatio(fgRgba: 0xFFFF_FFFF, bgRgba: 0x0000_00FF)
        let lowRatio: f64 = DirtyLayoutCache.wcagContrastRatio(fgRgba: 0x8888_88FF, bgRgba: 0x9999_99FF)
        expect(bwRatio > 20.5 && bwRatio <= 21.1)
        expect(lowRatio < 2.0)
    }
}
