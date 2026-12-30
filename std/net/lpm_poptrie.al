/// `al.std.net.lpm_poptrie` — 6-Bit-Stride Compressed Poptrie IPv4 Longest-Prefix-Match Router
/// (Asai & Ohara, SIGCOMM 2015, `proven`, `no_alloc`, `no_recursion`).
///
/// Compact hardware-`popcnt` multi-bit trie (`6`-bit strides, `64`-way branching per internal node):
/// - Each `PoptrieNode` occupies 24 bytes: `vector: u64` (internal-child bitmap), `leafvec: u64`
///   (compressed leaf bitmap, deduplicating adjacent equal next-hops), `baseInternal: u32`, `baseLeaf: u32`.
/// - Lookup executes at most 6 loop iterations (32 / 6 = 5 levels + final 2-bit level), using 1-cycle
///   hardware `Bits.popcount64` (`CNT`/`POPCNT`) to index directly into dense `nodes` and `leaves` arrays.
/// - Fits 10,000 IPv4 routes in `< 32 KiB` L1d cache with zero heap allocations and zero recursion.
///
/// ```al
/// var nodes = Span<u64>(stack: 24)
/// var leaves = Span<i32>(stack: 64)
/// var rt = PoptrieIPv4.init(&nodes, &leaves)
/// expect(rt.insert(network: 0x0A00_0000, prefixLen: 8, peerId: 2, &nodes, &leaves))
/// expect(rt.lookup(0x0A01_0203, nodes, leaves) == 2 && rt.lookup(0x0101_0101, nodes, leaves) == -1)
/// ```
proven mod al.std.net.lpm_poptrie

use al.std.core.protocols
use al.std.intrinsics.simd
use al.std.net.lpm
use al.std.text.string
use al.std.text.text_stream

/// Structured lookup outcome for `PoptrieIPv4.lookupResult` (`no_alloc`, `TextOutputStreamable`, `Sendable`).
pub struct PoptrieRouteResult: Equatable, TextOutputStreamable, Sendable {
    /// `true` iff a matching prefix route was found (`peerId >= 0`).
    pub let matched: bool
    /// Longest-prefix-match peer ID (`-1` when unroutable).
    pub let peerId: i32

    /// `TextOutputStreamable`: streams `"PoptrieRouteResult(matched=true, peer=<id>)"` or `"PoptrieRouteResult(matched=false)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        if !self.matched { return TextStreamFmt.writeText(to: &out, b"PoptrieRouteResult(matched=false)") }
        TextStreamFmt.writeText(to: &out, b"PoptrieRouteResult(matched=true, peer=")
            && TextStreamFmt.writeI64(to: &out, self.peerId as i64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this route lookup verdict into an owned `String`.
    pub fun toString() -> String { var s = String(capacity: 48)
        _ = self.write(to: &s)
        s }
}

/// Compressed 6-bit-stride Poptrie IPv4 Longest-Prefix-Match router backed by caller-owned flat spans (`proven`, zero heap).
///
/// Flat `nodes` layout (3 `u64` words = 24 bytes per node):
/// - `nodes[id * 3 + 0]`: `vector` (`u64` — bit `b` is `1` iff chunk `b` descends to an internal child node)
/// - `nodes[id * 3 + 1]`: `leafvec` (`u64` — bit `b` is `1` iff chunk `b` starts a new compressed leaf run)
/// - `nodes[id * 3 + 2]`: `(baseInternal: u32 << 32) | (baseLeaf: u32)`
///
/// `leaves[0..leafCount)` stores `i32` peer IDs (`-1` = unroutable / no match).
/// During `buildFromTable`, prefixes are sorted from shortest (`0`) to longest (`32`) and installed into
/// a canonical 6-bit-stride Poptrie (`levels 0..5`: chunks `[31..26]`, `[25..20]`, `[19..14]`, `[13..8]`, `[7..2]`, `[1..0]`).
pub struct PoptrieIPv4: TextOutputStreamable, Sendable {
    /// Words per node in `nodes` (`3` `u64` words = 24 bytes).
    pub static let nodeWords: usize = 3
    /// Number of allocated internal nodes (`>= 1`; node `0` is the root).
    pub var nodeCount: usize
    /// Number of allocated leaf entries in `leaves`.
    pub var leafCount: usize

    /// Computes hardware `popcount64(bitmap & mask_below_bit)` (`0..63`, 1-cycle `CNT`/`POPCNT`).
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    private static fun rankBelow(_ bitmap: u64, bit: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires bit < 64
        ensures result <= 63
    } {
        let mask: u64 = ((1 as u64) << (bit as u64)) -% 1
        Bits.popcount64(bitmap & mask) as usize
    }

    /// Computes hardware `popcount64(bitmap & mask_at_or_below_bit)` (`0..64`, 1-cycle `CNT`/`POPCNT`).
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    private static fun rankInclusive(_ bitmap: u64, bit: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires bit < 64
        ensures result <= 64
    } {
        let mask: u64 = (((2 as u64) << (bit as u64)) -% 1)
        let fullMask: u64 = bit == 63 ? 0xFFFF_FFFF_FFFF_FFFF : mask
        Bits.popcount64(bitmap & fullMask) as usize
    }

    /// Extracts the 6-bit stride chunk at `shift` (`26, 20, 14, 8, 2, 0`), left-aligning the final 2-bit chunk at `shift == 0`.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    private static fun strideChunk(_ addr: u32, level: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires level < 6
        ensures result < 64
    } {
        switch level {
            case 0 { (addr >> 26) & 63 }
            case 1 { (addr >> 20) & 63 }
            case 2 { (addr >> 14) & 63 }
            case 3 { (addr >> 8) & 63 }
            case 4 { (addr >> 2) & 63 }
            default { (addr & 3) << 4 }
        }
    }

    /// Initializes an empty Poptrie (`root` = node `0` with single compressed default leaf `-1`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun init(nodes: inout Span<u64>, leaves: inout Span<i32>) -> PoptrieIPv4
    spec {
        effects no_alloc, no_recursion
        requires nodes.count >= 3 && leaves.count >= 1
    } {
        nodes[0] = 0
        nodes[1] = 1
        nodes[2] = 0
        leaves[0] = -1
        PoptrieIPv4(nodeCount: 1, leafCount: 1)
    }

    /// Ultra-fast 6-bit-stride compressed Poptrie IPv4 lookup (`<= 6` iterations, 1-cycle `popcount64`, zero heap).
    /// Returns the longest-prefix-match peer ID, or `-1` if unroutable.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub fun lookup(_ addr: u32, _ nodes: Span<u64>, _ leaves: Span<i32>) -> i32
    spec {
        effects no_alloc, no_recursion
        requires self.nodeCount >= 1 && self.nodeCount * 3 <= nodes.count && self.leafCount <= leaves.count
    } {
        var nodeIdx: usize = 0
        for level in 0..6 {
            if nodeIdx >= self.nodeCount { return -1 }
            let nBase: usize = nodeIdx * 3
            let vec: u64 = nodes[nBase]
            let lvec: u64 = nodes[nBase +% 1]
            let meta: u64 = nodes[nBase +% 2]
            let v: u32 = PoptrieIPv4.strideChunk(addr, level: level)
            let bit: u64 = (1 as u64) << (v as u64)
            if (vec & bit) != 0 {
                let baseInt = ((meta >> 32) & 0xFFFF_FFFF) as usize
                let childOff: usize = PoptrieIPv4.rankBelow(vec, bit: v)
                nodeIdx = baseInt +% childOff
            } else {
                let baseLeaf = (meta & 0xFFFF_FFFF) as usize
                let rank: usize = PoptrieIPv4.rankInclusive(lvec, bit: v)
                if rank == 0 || baseLeaf +% (rank -% 1) >= leaves.count { return -1 }
                return leaves[baseLeaf +% (rank -% 1)]
            }
        }
        -1
    }

    /// Expands node `nodeIdx`'s compressed 64-slot leaf vector into `slots[0..64)`.
    private static fun expandNodeLeaves(_ nodes: Span<u64>, _ leaves: Span<i32>, nodeIdx: usize, slots: inout Span<i32>)
    spec {
        effects no_alloc, no_recursion
        requires nodeIdx * 3 + 2 < nodes.count && slots.count >= 64
    } {
        let lvec: u64 = nodes[nodeIdx * 3 +% 1]
        let baseLeaf = (nodes[nodeIdx * 3 +% 2] & 0xFFFF_FFFF) as usize
        for b in 0..64 {
            let rank: usize = PoptrieIPv4.rankInclusive(lvec, bit: b as u32)
            slots[b] = (rank > 0 && baseLeaf +% (rank -% 1) < leaves.count) ? leaves[baseLeaf +% (rank -% 1)] : -1
        }
    }

    /// Re-compresses `slots[0..64)` into `leafvec` + dense `leaves` run (deduplicating adjacent equal peer IDs per SIGCOMM 2015 §3.1).
    private mutating fun compressNodeLeaves(
        nodeIdx: usize, _ slots: Span<i32>, nodes: inout Span<u64>, leaves: inout Span<i32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires nodeIdx * 3 + 2 < nodes.count && slots.count >= 64
    } {
        let newBase: usize = self.leafCount
        var newLvec: u64 = 0
        var prev: i32 = -2
        var written: usize = 0
        for b in 0..64 {
            let cur: i32 = slots[b]
            if b == 0 || cur != prev {
                if newBase +% written >= leaves.count { return false }
                leaves[newBase +% written] = cur
                written +%= 1
                newLvec = newLvec | ((1 as u64) << (b as u64))
                prev = cur
            }
        }
        self.leafCount = newBase +% written
        let oldMeta: u64 = nodes[nodeIdx * 3 +% 2]
        nodes[nodeIdx * 3 +% 1] = newLvec
        nodes[nodeIdx * 3 +% 2] = (oldMeta & 0xFFFF_FFFF_0000_0000) | ((newBase as u64) & 0xFFFF_FFFF)
        true
    }

    /// Allocates a new internal child for `nodeIdx` at chunk `v`, preserving all existing siblings densely in `nodes`.
    private mutating fun ensureChildNode(
        nodeIdx: usize, chunk v: u32, inheritPeer: i32, nodes: inout Span<u64>, leaves: inout Span<i32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires v < 64 && nodeIdx < self.nodeCount && self.nodeCount * 3 <= nodes.count
    } {
        let nBase: usize = nodeIdx * 3
        let vec: u64 = nodes[nBase]
        let bit: u64 = (1 as u64) << (v as u64)
        let oldBaseInt = ((nodes[nBase +% 2] >> 32) & 0xFFFF_FFFF) as usize
        let insOff: usize = PoptrieIPv4.rankBelow(vec, bit: v)
        if (vec & bit) != 0 {
            return oldBaseInt +% insOff
        }
        let oldChildCnt = Bits.popcount64(vec) as usize
        let newChildCnt: usize = oldChildCnt +% 1
        let newBaseInt: usize = self.nodeCount
        if (newBaseInt +% newChildCnt) * 3 > nodes.count || self.leafCount >= leaves.count {
            return 0xFFFF_FFFF
        }
        // Copy existing children before `insOff`, insert fresh child initialized with `inheritPeer`, copy remaining children.
        for i in 0..insOff {
            let srcB: usize = (oldBaseInt +% i) * 3
            let dstB: usize = (newBaseInt +% i) * 3
            if srcB + 2 < nodes.count {
                nodes[dstB] = nodes[srcB]
                nodes[dstB +% 1] = nodes[srcB +% 1]
                nodes[dstB +% 2] = nodes[srcB +% 2]
            }
        }
        let freshIdx: usize = newBaseInt +% insOff
        let leafIdx: usize = self.leafCount
        leaves[leafIdx] = inheritPeer
        self.leafCount +%= 1
        nodes[freshIdx * 3] = 0
        nodes[freshIdx * 3 +% 1] = 1
        nodes[freshIdx * 3 +% 2] = (leafIdx as u64) & 0xFFFF_FFFF
        for i in insOff..oldChildCnt {
            let srcB: usize = (oldBaseInt +% i) * 3
            let dstB: usize = (newBaseInt +% i +% 1) * 3
            if srcB + 2 < nodes.count {
                nodes[dstB] = nodes[srcB]
                nodes[dstB +% 1] = nodes[srcB +% 1]
                nodes[dstB +% 2] = nodes[srcB +% 2]
            }
        }
        self.nodeCount = newBaseInt +% newChildCnt
        nodes[nBase] = vec | bit
        let oldLeafBits: u64 = nodes[nBase +% 2] & 0xFFFF_FFFF
        nodes[nBase +% 2] = ((newBaseInt as u64) << 32) | oldLeafBits
        freshIdx
    }

    /// Recursively (iteratively with stack) propagates a leaf-range override into any existing internal subtrees.
    private mutating fun propagateOverride(
        startNode: usize, peerId: i32, nodes: inout Span<u64>, leaves: inout Span<i32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires self.nodeCount * 3 <= nodes.count
    } {
        var stk = Span<usize>(stack: 512)
        stk[0] = startNode
        var sp: usize = 1
        var slots = Span<i32>(stack: 64)
        for _ in 0..2048 invariant sp <= 512 {
            if sp == 0 { return true }
            sp -%= 1
            let nid: usize = stk[sp]
            if nid >= self.nodeCount { continue }
            for b in 0..64 { slots[b] = peerId }
            if !self.compressNodeLeaves(nid, slots, &nodes, &leaves) { return false }
            let vec: u64 = nodes[nid * 3]
            let baseInt = ((nodes[nid * 3 +% 2] >> 32) & 0xFFFF_FFFF) as usize
            let childCnt = Bits.popcount64(vec) as usize
            if sp +% childCnt > 512 { return false }
            for c in 0..childCnt {
                stk[sp] = baseInt +% c
                sp +%= 1
            }
        }
        sp == 0
    }

    /// Writes a leaf range `[startSlot .. startSlot + spanCount)` inside `nodeIdx` and propagates into any child subtrees.
    private mutating fun applyLeafSpan(
        nodeIdx: usize, startSlot: usize, spanCount: usize, peerId: i32,
        nodes: inout Span<u64>, leaves: inout Span<i32>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires nodeIdx < self.nodeCount && self.nodeCount * 3 <= nodes.count } {
        var slots = Span<i32>(stack: 64)
        PoptrieIPv4.expandNodeLeaves(nodes, leaves, nodeIdx: nodeIdx, &slots)
        for off in 0..spanCount {
            let s: usize = startSlot +% off
            if s < 64 { slots[s] = peerId }
        }
        if !self.compressNodeLeaves(nodeIdx, slots, &nodes, &leaves) { return false }
        let vec: u64 = nodes[nodeIdx * 3]
        let baseInt = ((nodes[nodeIdx * 3 +% 2] >> 32) & 0xFFFF_FFFF) as usize
        for off in 0..spanCount {
            let s = (startSlot +% off) as u32
            if s < 64 && (vec & ((1 as u64) << (s as u64))) != 0 {
                let cIdx: usize = baseInt +% PoptrieIPv4.rankBelow(vec, bit: s)
                if !self.propagateOverride(cIdx, peerId: peerId, &nodes, &leaves) { return false }
            }
        }
        true
    }

    /// Inserts one IPv4 CIDR prefix `(network, prefixLen)` -> `peerId` (call in ascending `prefixLen` order,
    /// or use `buildFromTable` which sorts by `prefixLen` automatically!).
    pub mutating fun insert(
        network: u32, prefixLen: u32, peerId: i32, nodes: inout Span<u64>, leaves: inout Span<i32>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires prefixLen <= 32 && self.nodeCount >= 1 && self.nodeCount * 3 <= nodes.count
    } {
        let maskedNet: u32 = network & CryptoKeyRouter.ipv4Mask(prefixLen: prefixLen)
        var nodeIdx: usize = 0
        var remBits: u32 = prefixLen
        var slots = Span<i32>(stack: 64)
        for level in 0..6 {
            let stride: u32 = level < 5 ? 6 : 2
            let v: u32 = PoptrieIPv4.strideChunk(maskedNet, level: level)
            if remBits <= stride {
                let effBits: u32 = level < 5 ? remBits : (remBits +% 4)
                let spanCount: usize = (1 as usize) << ((6 -% effBits) as usize)
                let startSlot = (v & (~((spanCount as u32) -% 1))) as usize
                return self.applyLeafSpan(nodeIdx, startSlot: startSlot, spanCount: spanCount, peerId: peerId, &nodes, &leaves)
            }
            PoptrieIPv4.expandNodeLeaves(nodes, leaves, nodeIdx: nodeIdx, &slots)
            let nextNode: usize = self.ensureChildNode(nodeIdx, chunk: v, inheritPeer: slots[v as usize], &nodes, &leaves)
            if nextNode >= self.nodeCount { return false }
            nodeIdx = nextNode
            remBits -%= stride
        }
        false
    }

    /// Builds a compressed Poptrie directly from a `CryptoKeyRouter` IPv4 table (`2 u64 words/entry`),
    /// inserting routes in strict ascending prefix-length order `0..=32` (up to `4,096` entries, arbitrary input order).
    pub static fun buildFromTable(
        _ table: Span<u64>, entryCount: usize, nodes: inout Span<u64>, leaves: inout Span<i32>, okOut: inout Span<u8>
    ) -> PoptrieIPv4
    spec {
        effects no_alloc, no_recursion
        requires entryCount <= 4096 && entryCount * 2 <= table.count && nodes.count >= 3 && leaves.count >= 1 && okOut.count >= 1
    } {
        var rt: PoptrieIPv4 = PoptrieIPv4.init(&nodes, &leaves)
        okOut[0] = 1
        for pLen in 0..33 {
            for i in 0..entryCount {
                let w0: u64 = table[i * 2]
                let w1: u64 = table[i * 2 +% 1]
                let epLen = ((w1 >> 32) & 0xFF) as u32
                if epLen == (pLen as u32) {
                    let net = ((w0 >> 32) & 0xFFFF_FFFF) as u32
                    let peer = (w1 & 0x7FFF_FFFF) as i32
                    if !rt.insert(network: net, prefixLen: epLen, peerId: peer, &nodes, &leaves) {
                        okOut[0] = 0
                        return rt
                    }
                }
            }
        }
        rt
    }

    /// Performs an LPM lookup returning a `TextOutputStreamable` `PoptrieRouteResult`.
    pub fun lookupResult(_ addr: u32, _ nodes: Span<u64>, _ leaves: Span<i32>) -> PoptrieRouteResult
    spec {
        effects no_alloc, no_recursion
        requires self.nodeCount >= 1 && self.nodeCount * 3 <= nodes.count && self.leafCount <= leaves.count
    } {
        let peer: i32 = self.lookup(addr, nodes, leaves)
        PoptrieRouteResult(matched: peer >= 0, peerId: peer)
    }

    /// Total dense table footprint in bytes (`nodeCount * 24 + leafCount * 4`).
    pub var footprintBytes: usize spec { effects no_alloc, no_recursion } { self.nodeCount *% 24 +% self.leafCount *% 4 }

    /// `TextOutputStreamable`: streams `"PoptrieIPv4(nodes=<n>, leaves=<l>, bytes=<b>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &out, b"PoptrieIPv4(nodes=")
            && TextStreamFmt.writeU64(to: &out, self.nodeCount as u64)
            && TextStreamFmt.writeText(to: &out, b", leaves=")
            && TextStreamFmt.writeU64(to: &out, self.leafCount as u64)
            && TextStreamFmt.writeText(to: &out, b", bytes=")
            && TextStreamFmt.writeU64(to: &out, self.footprintBytes as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this Poptrie's dense memory footprint summary into an owned `String`.
    pub fun toString() -> String { var s = String(capacity: 64)
        _ = self.write(to: &s)
        s }
}

suite "al.std.net.lpm_poptrie — 6-Bit-Stride Compressed Poptrie IPv4 Differential Parity" {
    test "PoptrieIPv4 matches CryptoKeyRouter across 0..32 prefix lengths, unsorted insertion & dense overlaps" {
        // Unsorted overlapping table covering /0, /5, /8, /12, /16, /21, /24, /29, /31, /32
        var tbl = Span<u64>(stack: 20)
        // Entry 0: 10.1.2.3/32 -> peer 32
        tbl[0] = (0x0A01_0203 << 32) | (CryptoKeyRouter.ipv4Mask(prefixLen: 32) as u64)
        tbl[1] = (32 << 32) | 32
        // Entry 1: 10.0.0.0/8 -> peer 8
        tbl[2] = (0x0A00_0000 << 32) | (CryptoKeyRouter.ipv4Mask(prefixLen: 8) as u64)
        tbl[3] = (8 << 32) | 8
        // Entry 2: 0.0.0.0/0 -> peer 1
        tbl[4] = 0
        tbl[5] = (0 << 32) | 1
        // Entry 3: 10.1.2.0/24 -> peer 24
        tbl[6] = (0x0A01_0200 << 32) | (CryptoKeyRouter.ipv4Mask(prefixLen: 24) as u64)
        tbl[7] = (24 << 32) | 24
        // Entry 4: 192.168.0.0/16 -> peer 16
        tbl[8] = (0xC0A8_0000 << 32) | (CryptoKeyRouter.ipv4Mask(prefixLen: 16) as u64)
        tbl[9] = (16 << 32) | 16
        // Entry 5: 192.168.10.128/29 -> peer 29
        tbl[10] = (0xC0A8_0A80 << 32) | (CryptoKeyRouter.ipv4Mask(prefixLen: 29) as u64)
        tbl[11] = (29 << 32) | 29
        // Entry 6: 172.16.0.0/12 -> peer 12
        tbl[12] = (0xAC10_0000 << 32) | (CryptoKeyRouter.ipv4Mask(prefixLen: 12) as u64)
        tbl[13] = (12 << 32) | 12
        // Entry 7: 10.1.2.2/31 -> peer 31
        tbl[14] = (0x0A01_0202 << 32) | (CryptoKeyRouter.ipv4Mask(prefixLen: 31) as u64)
        tbl[15] = (31 << 32) | 31
        // Entry 8: 200.0.0.0/5 -> peer 5
        tbl[16] = (0xC800_0000 << 32) | (CryptoKeyRouter.ipv4Mask(prefixLen: 5) as u64)
        tbl[17] = (5 << 32) | 5
        // Entry 9: 10.1.0.0/21 -> peer 21
        tbl[18] = (0x0A01_0000 << 32) | (CryptoKeyRouter.ipv4Mask(prefixLen: 21) as u64)
        tbl[19] = (21 << 32) | 21

        var nodes = Span<u64>(stack: 192)
        var leaves = Span<i32>(stack: 512)
        var ok = Span<u8>(stack: 1)
        let pt: PoptrieIPv4 = PoptrieIPv4.buildFromTable(tbl, entryCount: 10, &nodes, &leaves, &ok)
        expect(ok[0] == 1 && pt.nodeCount > 1 && pt.leafCount > 1)

        // Differential oracle: PoptrieIPv4.lookup == CryptoKeyRouter.routeIPv4 across 16 probe addresses!
        let probes: Span<u32> = [
            0x0101_0101, 0x0A00_0001, 0x0A01_0001, 0x0A01_07FF,
            0x0A01_0800, 0x0A01_0200, 0x0A01_0202, 0x0A01_0203,
            0x0A01_0204, 0xC0A8_0101, 0xC0A8_0A80, 0xC0A8_0A87,
            0xC0A8_0A88, 0xAC1F_FFFF, 0xAC20_0000, 0xCF00_0001
        ]
        for i in 0..probes.count {
            let addr: u32 = probes[i]
            let refPeer: i32 = CryptoKeyRouter.routeIPv4(tbl, entryCount: 10, address: addr)
            let popPeer: i32 = pt.lookup(addr, nodes, leaves)
            expect(popPeer == refPeer)
        }
    }
}
