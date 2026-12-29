/// Zero-allocation, formally verified minimal-move keyed list reconciler (`al.std.ui.core.reconcile`).
///
/// Combines Vue 3 / ivi common prefix & suffix trimming (`O(k)`), a stack-allocated open-addressing
/// Fibonacci hash index (`O(m)` key lookup, avoiding `O(m^2)` scans), and patience-sorting
/// `LongestIncreasingSubsequence` (`O(m log m)`) to emit a mathematically minimal move script
/// (`moved == surviving - |LIS|`).
///
/// ```al
/// let oldKeys: Span<u64> = [10, 20, 30]
/// let newKeys: Span<u64> = [20, 30, 10]
/// var ops = Span<ReconcileOp>(stack: 8)
/// var opCount: Span<usize> = [0]
/// let st: ReconcileStats = KeyedReconciler.diff(oldKeys, oldCount: 3, newKeys, newCount: 3, &ops, &opCount)
/// !st.truncated && st.moved == 1
/// ```
proven mod al.std.ui.core.reconcile

use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream
use al.std.ui.core.lis

/// Edit operation kind emitted by `KeyedReconciler.diff`.
pub struct ReconcileOpKind: Sendable {
    pub static let remove: u8 = 0
    pub static let insert: u8 = 1
    pub static let move: u8 = 2

    /// Human-readable operation kind label (`remove`, `insert`, `move`, `unknown`).
    pub static fun name(_ kind: u8) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        kind == 0 ? b"remove" : (kind == 1 ? b"insert" : (kind == 2 ? b"move" : b"unknown"))
    }
}

/// One minimal-move reconciliation instruction emitted into a caller-owned `Span<ReconcileOp>`.
pub struct ReconcileOp: Equatable, TextOutputStreamable, Sendable {
    pub let kind: u8
    pub let key: u64
    pub let oldIndex: u32
    pub let newIndex: u32
    pub let anchorKey: u64

    /// `TextOutputStreamable`: streams `"ReconcileOp(kind=<k>, key=<key>, new=<idx>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"ReconcileOp(kind=")
            && TextStreamFmt.writeText(to: &out, ReconcileOpKind.name(self.kind))
            && TextStreamFmt.writeText(to: &out, b", key=")
            && TextStreamFmt.writeU64(to: &out, self.key)
            && TextStreamFmt.writeText(to: &out, b", new=")
            && TextStreamFmt.writeU64(to: &out, self.newIndex as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this reconciliation edit into an owned `String`.
    pub fun toString() -> String { var s = String(capacity: 64)
        _ = self.write(to: &s)
        s }
}

/// Summary telemetry returned by `KeyedReconciler.diff`.
pub struct ReconcileStats: Equatable, TextOutputStreamable, Sendable {
    pub let kept: u32
    pub let moved: u32
    pub let inserted: u32
    pub let removed: u32
    pub let lisLength: u32
    pub let trimmedPrefix: u32
    pub let trimmedSuffix: u32
    pub let truncated: bool

    private fun writeTail(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b", removed=")
            && TextStreamFmt.writeU64(to: &out, self.removed as u64)
            && TextStreamFmt.writeText(to: &out, b", lis=")
            && TextStreamFmt.writeU64(to: &out, self.lisLength as u64)
            && TextStreamFmt.writeText(to: &out, self.truncated ? b", truncated=true)" : b", truncated=false)")
    }

    /// `TextOutputStreamable`: streams `"ReconcileStats(kept=..., moved=..., inserted=..., removed=..., lis=..., truncated=...)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"ReconcileStats(kept=")
            && TextStreamFmt.writeU64(to: &out, self.kept as u64)
            && TextStreamFmt.writeText(to: &out, b", moved=")
            && TextStreamFmt.writeU64(to: &out, self.moved as u64)
            && TextStreamFmt.writeText(to: &out, b", inserted=")
            && TextStreamFmt.writeU64(to: &out, self.inserted as u64)
            && self.writeTail(to: &out)
    }

    /// Formats this diff telemetry summary into an owned `String`.
    pub fun toString() -> String { var s = String(capacity: 96)
        _ = self.write(to: &s)
        s }
}

/// Zero-allocation `O(n log n)` keyed list reconciler (`proven`, `no_alloc`, `no_recursion`).
///
/// Supports up to `512` items in the untrimmed middle region per call using strictly stack storage
/// (`1024`-slot open-addressing key map + `512`-element patience-sorting tables).
pub struct KeyedReconciler: Sendable {
    /// Sentinel index marking a missing/new entry (`0xFFFF_FFFF`).
    pub static let noneIndex: u32 = 0xFFFF_FFFF
    /// Sentinel anchor key meaning "append at the end of the container" (`0xFFFF_FFFF_FFFF_FFFF`).
    pub static let endAnchor: u64 = 0xFFFF_FFFF_FFFF_FFFF
    /// Maximum untrimmed middle-slice capacity supported in stack storage (`512`).
    pub static let maxMiddleItems: usize = 512

    /// Fibonacci 64-to-10-bit hash into the `1024`-slot stack key table.
    private static fun hashKey(_ key: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result < 1024
    } {
        (((key *% 0x9E37_79B9_7F4A_7C15) >> 54) & 1023) as usize
    }

    /// Inserts `(key -> localIndex)` into the `1024`-slot open-addressing stack map.
    private static fun mapInsert(
        mapKeys: inout Span<u64>,
        mapVals: inout Span<u32>,
        mapUsed: inout Span<u8>,
        key: u64,
        localIndex: u32
    )
    spec {
        effects no_alloc, no_recursion
        requires mapKeys.count >= 1024 && mapVals.count >= 1024 && mapUsed.count >= 1024
    } {
        let h: usize = KeyedReconciler.hashKey(key)
        for step in 0..1024 {
            let slot: usize = (h +% step) & 1023
            if mapUsed[slot] == 0 || mapKeys[slot] == key {
                mapKeys[slot] = key
                mapVals[slot] = localIndex
                mapUsed[slot] = 1
                return
            }
        }
    }

    /// Looks up `key` in the `1024`-slot open-addressing stack map; returns local index or `noneIndex`.
    private static fun mapFind(_ mapKeys: Span<u64>, _ mapVals: Span<u32>, _ mapUsed: Span<u8>, key: u64) -> u32
    spec {
        effects no_alloc, no_recursion
        requires mapKeys.count >= 1024 && mapVals.count >= 1024 && mapUsed.count >= 1024
    } {
        let h: usize = KeyedReconciler.hashKey(key)
        for step in 0..1024 {
            let slot: usize = (h +% step) & 1023
            if mapUsed[slot] == 0 {
                return KeyedReconciler.noneIndex
            }
            if mapKeys[slot] == key {
                return mapVals[slot]
            }
        }
        KeyedReconciler.noneIndex
    }

    /// Builds `oldPos[0..newMid)` and `oldSurvived[0..oldMid)` via a `1024`-slot open-addressing stack map.
    private static fun mapMiddleKeys(
        _ oldKeys: Span<u64>,
        _ newKeys: Span<u64>,
        prefix: usize,
        oldMid: usize,
        newMid: usize,
        oldPos: inout Span<u32>,
        oldSurvived: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires oldMid <= 512 && newMid <= 512 && prefix + oldMid <= oldKeys.count && prefix + newMid <= newKeys.count
        requires newMid <= oldPos.count && oldMid <= oldSurvived.count
    } {
        var mapKeys = Span<u64>(stack: 1024)
        var mapVals = Span<u32>(stack: 1024)
        var mapUsed = Span<u8>(stack: 1024)
        for k in 0..1024 {
            mapUsed[k] = 0
        }
        for i in 0..oldMid {
            KeyedReconciler.mapInsert(&mapKeys, &mapVals, &mapUsed, key: oldKeys[prefix +% i], localIndex: i as u32)
            oldSurvived[i] = 0
        }
        for j in 0..newMid {
            let found: u32 = KeyedReconciler.mapFind(mapKeys, mapVals, mapUsed, key: newKeys[prefix +% j])
            oldPos[j] = found
            if found != KeyedReconciler.noneIndex && (found as usize) < oldMid {
                oldSurvived[found as usize] = 1
            }
        }
    }

    /// Appends one `ReconcileOp` into `ops[opCountOut[0]]`, returning `true` if written or `false` on truncation.
    private static fun emitOp(ops: inout Span<ReconcileOp>, opCountOut: inout Span<usize>, _ op: ReconcileOp) -> bool
    spec {
        effects no_alloc, no_recursion
        requires opCountOut.count >= 1
    } {
        let idx: usize = opCountOut[0]
        if idx >= ops.count {
            return false
        }
        ops[idx] = op
        opCountOut[0] = idx +% 1
        true
    }

    /// Emits `.remove` operations for old middle items absent from `newKeys`, returning `(removed << 1) | truncated`.
    private static fun emitRemovals(
        _ oldKeys: Span<u64>,
        prefix: usize,
        oldMid: usize,
        _ oldSurvived: Span<u8>,
        ops: inout Span<ReconcileOp>,
        opCountOut: inout Span<usize>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires oldMid <= 512 && prefix + oldMid <= oldKeys.count && oldMid <= oldSurvived.count && opCountOut.count >= 1
    } {
        var removed: u32 = 0
        var trunc: u64 = 0
        for i in 0..oldMid {
            if oldSurvived[i] == 0 {
                let op = ReconcileOp(
                    kind: ReconcileOpKind.remove,
                    key: oldKeys[prefix +% i],
                    oldIndex: (prefix +% i) as u32,
                    newIndex: KeyedReconciler.noneIndex,
                    anchorKey: KeyedReconciler.endAnchor
                )
                if !KeyedReconciler.emitOp(&ops, &opCountOut, op) {
                    trunc = 1
                }
                removed +%= 1
            }
        }
        ((removed as u64) << 1) | trunc
    }

    /// Emits backward-ordered `.insert` and `.move` operations for all non-LIS items in `newKeys[prefix..prefix+newMid)`.
    /// Returns `(inserted << 33) | (moved << 1) | truncated`.
    private static fun emitMovesAndInserts(
        _ newKeys: Span<u64>,
        newCount: usize,
        prefix: usize,
        newMid: usize,
        _ oldPos: Span<u32>,
        _ keep: Span<u8>,
        ops: inout Span<ReconcileOp>,
        opCountOut: inout Span<usize>
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires newMid <= 512 && prefix + newMid <= newCount && newCount <= newKeys.count
        requires newMid <= oldPos.count && newMid <= keep.count && opCountOut.count >= 1
    } {
        var inserted: u64 = 0
        var moved: u64 = 0
        var trunc: u64 = 0
        var j: usize = newMid
        while j > 0 invariant j <= newMid limit j {
            j -%= 1
            if keep[j] == 0 {
                let absNew: usize = prefix +% j
                let anchor: u64 = absNew +% 1 < newCount ? newKeys[absNew +% 1] : KeyedReconciler.endAnchor
                let oldLocal: u32 = oldPos[j]
                let isInsert: bool = oldLocal == KeyedReconciler.noneIndex
                let op = ReconcileOp(
                    kind: isInsert ? ReconcileOpKind.insert : ReconcileOpKind.move,
                    key: newKeys[absNew],
                    oldIndex: isInsert ? KeyedReconciler.noneIndex : ((prefix as u32) +% oldLocal),
                    newIndex: absNew as u32,
                    anchorKey: anchor
                )
                if !KeyedReconciler.emitOp(&ops, &opCountOut, op) {
                    trunc = 1
                }
                if isInsert {
                    inserted +%= 1
                } else {
                    moved +%= 1
                }
            }
        }
        (inserted << 33) | (moved << 1) | trunc
    }

    /// Computes the common prefix length of `oldKeys[0..oldCount)` and `newKeys[0..newCount)`.
    private static fun commonPrefix(_ oldKeys: Span<u64>, oldCount: usize, _ newKeys: Span<u64>, newCount: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires oldCount <= oldKeys.count && newCount <= newKeys.count && oldCount <= 1_000_000 && newCount <= 1_000_000
        ensures result <= oldCount && result <= newCount
    } {
        let minCount: usize = oldCount < newCount ? oldCount : newCount
        var p: usize = 0
        while p < minCount && oldKeys[p] == newKeys[p] invariant p <= minCount limit minCount -% p {
            p +%= 1
        }
        p
    }

    /// Computes the common suffix length of `oldKeys[prefix..oldCount)` and `newKeys[prefix..newCount)`.
    private static fun commonSuffix(
        _ oldKeys: Span<u64>,
        oldCount: usize,
        _ newKeys: Span<u64>,
        newCount: usize,
        prefix: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires prefix <= oldCount && oldCount <= oldKeys.count && prefix <= newCount && newCount <= newKeys.count
        requires oldCount <= 1_000_000 && newCount <= 1_000_000
        ensures prefix + result <= oldCount && prefix + result <= newCount
    } {
        let oldRem: usize = oldCount -% prefix
        let newRem: usize = newCount -% prefix
        let maxSuf: usize = oldRem < newRem ? oldRem : newRem
        var s: usize = 0
        while s < maxSuf && oldKeys[oldCount -% 1 -% s] == newKeys[newCount -% 1 -% s] invariant s <= maxSuf limit maxSuf -% s {
            s +%= 1
        }
        s
    }

    /// Diffs unique keyed lists `oldKeys[0..oldCount)` -> `newKeys[0..newCount)` in `O(n log n)` with zero heap allocations.
    /// Writes minimal-move edit operations (`remove`, then backward-ordered `insert`/`move`) into `ops[0..opCountOut[0])`.
    /// Requires the untrimmed middle slices to fit within `KeyedReconciler.maxMiddleItems` (`512`).
    pub static fun diff(
        _ oldKeys: Span<u64>,
        oldCount: usize,
        _ newKeys: Span<u64>,
        newCount: usize,
        ops: inout Span<ReconcileOp>,
        opCountOut: inout Span<usize>
    ) -> ReconcileStats
    spec {
        effects no_alloc, no_recursion
        requires oldCount <= oldKeys.count && newCount <= newKeys.count && oldCount <= 1_000_000 && newCount <= 1_000_000
        requires opCountOut.count >= 1
    } {
        opCountOut[0] = 0
        let prefix: usize = KeyedReconciler.commonPrefix(oldKeys, oldCount: oldCount, newKeys, newCount: newCount)
        let suffix: usize = KeyedReconciler.commonSuffix(oldKeys, oldCount: oldCount, newKeys, newCount: newCount, prefix: prefix)
        let oldMid: usize = oldCount -% prefix -% suffix
        let newMid: usize = newCount -% prefix -% suffix
        if oldMid > 512 || newMid > 512 {
            return ReconcileStats(
                kept: (prefix +% suffix) as u32, moved: 0, inserted: 0, removed: 0,
                lisLength: 0, trimmedPrefix: prefix as u32, trimmedSuffix: suffix as u32, truncated: true
            )
        }
        var oldPos = Span<u32>(stack: 512)
        var oldSurvived = Span<u8>(stack: 512)
        KeyedReconciler.mapMiddleKeys(oldKeys, newKeys, prefix: prefix, oldMid: oldMid, newMid: newMid, &oldPos, &oldSurvived)
        let remPacked: u64 = KeyedReconciler.emitRemovals(oldKeys, prefix: prefix, oldMid: oldMid, oldSurvived, &ops, &opCountOut)
        var keep = Span<u8>(stack: 512)
        let lisLen: usize = LongestIncreasingSubsequence.mark(oldPos, count: newMid, &keep)
        let miPacked: u64 = KeyedReconciler.emitMovesAndInserts(
            newKeys, newCount: newCount, prefix: prefix, newMid: newMid, oldPos, keep, &ops, &opCountOut
        )
        ReconcileStats(
            kept: (prefix +% suffix +% lisLen) as u32,
            moved: ((miPacked >> 1) & 0xFFFF_FFFF) as u32,
            inserted: (miPacked >> 33) as u32,
            removed: (remPacked >> 1) as u32,
            lisLength: lisLen as u32,
            trimmedPrefix: prefix as u32,
            trimmedSuffix: suffix as u32,
            truncated: ((remPacked & 1) | (miPacked & 1)) != 0
        )
    }
}

/// Helper: removes `key` from `list[0..len)`, returning the updated length.
private fun simRemove(list: inout Span<u64>, len: usize, key: u64) -> usize {
    for i in 0..len {
        if list[i] == key {
            for s in i..(len -% 1) {
                list[s] = list[s +% 1]
            }
            return len -% 1
        }
    }
    len
}

/// Helper: inserts `key` into `list[0..len)` immediately before `anchorKey` (or at tail for `endAnchor`).
private fun simInsertBefore(list: inout Span<u64>, len: usize, key: u64, anchorKey: u64) -> usize {
    var insAt: usize = len
    if anchorKey != KeyedReconciler.endAnchor {
        for i in 0..len {
            if list[i] == anchorKey {
                insAt = i
                break
            }
        }
    }
    var s: usize = len
    while s > insAt limit len {
        list[s] = list[s -% 1]
        s -%= 1
    }
    list[insAt] = key
    len +% 1
}

/// Applies a `KeyedReconciler.diff` edit script to `list[0..initialLen)` in place for end-to-end verification tests.
private fun simulateApplyOps(list: inout Span<u64>, initialLen: usize, _ ops: Span<ReconcileOp>, opCount: usize) -> usize {
    var len: usize = initialLen
    for k in 0..opCount {
        let op: ReconcileOp = ops[k]
        if op.kind == ReconcileOpKind.remove || op.kind == ReconcileOpKind.move {
            len = simRemove(&list, len: len, key: op.key)
        }
        if op.kind == ReconcileOpKind.insert || op.kind == ReconcileOpKind.move {
            len = simInsertBefore(&list, len: len, key: op.key, anchorKey: op.anchorKey)
        }
    }
    len
}

suite "al.std.ui.core.reconcile — Zero-Alloc O(n log n) LIS Minimal-Move Keyed Reconciler" {
    test "rotating first item to end performs exactly 1 move and script reproduces exact order" {
        let oldKeys: Span<u64> = [10, 20, 30, 40, 50]
        let newKeys: Span<u64> = [20, 30, 40, 50, 10]
        var ops = Span<ReconcileOp>(stack: 16)
        var opCount = Span<usize>(stack: 1)
        let st: ReconcileStats = KeyedReconciler.diff(oldKeys, oldCount: 5, newKeys, newCount: 5, &ops, &opCount)
        expect(!st.truncated && st.lisLength == 4 && st.moved == 1 && st.inserted == 0 && st.removed == 0 && opCount[0] == 1)

        var sim = Span<u64>(stack: 16)
        for i in 0..5 {
            sim[i] = oldKeys[i]
        }
        let finalLen: usize = simulateApplyOps(&sim, initialLen: 5, ops, opCount: opCount[0])
        expect(finalLen == 5 && sim[0] == 20 && sim[3] == 50 && sim[4] == 10)
    }

    test "common prefix/suffix trim performs 0 moves on append and handles mixed insert+remove+reorder" {
        let base: Span<u64> = [1, 2, 3, 4]
        let appended: Span<u64> = [1, 2, 3, 4, 5, 6]
        var ops = Span<ReconcileOp>(stack: 32)
        var opCount = Span<usize>(stack: 1)
        let stApp: ReconcileStats = KeyedReconciler.diff(base, oldCount: 4, appended, newCount: 6, &ops, &opCount)
        expect(stApp.trimmedPrefix == 4 && stApp.moved == 0 && stApp.inserted == 2 && stApp.removed == 0)

        let oldMix: Span<u64> = [10, 20, 30, 40, 50, 60]
        let newMix: Span<u64> = [10, 50, 99, 20, 40, 77, 60]
        let stMix: ReconcileStats = KeyedReconciler.diff(oldMix, oldCount: 6, newMix, newCount: 7, &ops, &opCount)
        expect(!stMix.truncated && stMix.trimmedPrefix == 1 && stMix.trimmedSuffix == 1)
        expect(stMix.removed == 1 && stMix.inserted == 2 && stMix.moved == 1 && stMix.lisLength == 2)

        var sim = Span<u64>(stack: 16)
        for i in 0..6 {
            sim[i] = oldMix[i]
        }
        let finalLen: usize = simulateApplyOps(&sim, initialLen: 6, ops, opCount: opCount[0])
        expect(finalLen == 7 && sim[0] == 10 && sim[1] == 50 && sim[2] == 99 && sim[3] == 20 && sim[4] == 40 && sim[5] == 77 && sim[6] == 60)
    }

    test "full reversal emits n-1 moves, reproduces reversed order & reports truncation fail-closed" {
        let fwd: Span<u64> = [1, 2, 3, 4, 5, 6]
        let rev: Span<u64> = [6, 5, 4, 3, 2, 1]
        var ops = Span<ReconcileOp>(stack: 16)
        var opCount = Span<usize>(stack: 1)
        let st: ReconcileStats = KeyedReconciler.diff(fwd, oldCount: 6, rev, newCount: 6, &ops, &opCount)
        expect(!st.truncated && st.lisLength == 1 && st.moved == 5 && opCount[0] == 5)

        var sim = Span<u64>(stack: 16)
        for i in 0..6 {
            sim[i] = fwd[i]
        }
        let finalLen: usize = simulateApplyOps(&sim, initialLen: 6, ops, opCount: opCount[0])
        expect(finalLen == 6 && sim[0] == 6 && sim[2] == 4 && sim[5] == 1)

        var tinyOps = Span<ReconcileOp>(stack: 2)
        let stTrunc: ReconcileStats = KeyedReconciler.diff(fwd, oldCount: 6, rev, newCount: 6, &tinyOps, &opCount)
        expect(stTrunc.truncated && opCount[0] == 2)
    }
}
