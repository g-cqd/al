/// Linear 64-step zero-allocation undo/redo history stack (`al.std.observation.undo_history`) —
/// primary type `UndoHistory`.
///
/// ```al
/// let h = UndoHistory(initial: 10)
/// h.record(20)
/// expect(h.undo(fallback: -1) == 10 && h.redo(fallback: -1) == 20)
/// ```
proven mod al.std.observation.undo_history

use al.std.graphics.render.render

/// Linear 64-step zero-allocation undo/redo history stack for scalar or packed app state (`i64`).
pub linear struct UndoHistory {
    let entries: u64
    let meta: u64

    /// Creates a new undo/redo stack seeded with `initial` state.
    pub init(initial: i64) {
        let e: u64 = unsafe { allocateZeroed(64, stride: 8) }
        let m: u64 = unsafe { allocateZeroed(4, stride: 4) }
        unsafe {
            var ep: *i64 = e
            var mp: *u32 = m
            ep[0] = initial
            mp[0] = 0
            mp[1] = 1
        }
        Self(entries: e, meta: m)
    }

    /// Releases backing memory cleanly (`defer { history.release() }`).
    pub consuming fun release() {
        if self.entries != 0 {
            unsafe { UnsafeRawBuffer.free(self.entries) }
        }
        if self.meta != 0 {
            unsafe { UnsafeRawBuffer.free(self.meta) }
        }
    }

    /// Returns `true` when `undo()` can step back to a previous state.
    pub fun canUndo() -> bool {
        self.meta != 0 && unsafe { (self.meta as *u32)[0] } > 0
    }

    /// Returns `true` when `redo()` can step forward to a previously undone state.
    pub fun canRedo() -> bool {
        if self.meta == 0 {
            return false
        }
        unsafe {
            let mp: *u32 = self.meta
            mp[0] +% 1 < mp[1]
        }
    }

    /// Records a new state snapshot (truncating any abandoned redo branch; shifts oldest at 64).
    pub fun record(_ value: i64) {
        if self.entries == 0 || self.meta == 0 {
            return
        }
        unsafe {
            var ep: *i64 = self.entries
            var mp: *u32 = self.meta
            var cur: u32 = mp[0]
            if cur >= 63 {
                for i in 0..63 {
                    ep[i] = ep[i + 1]
                }
                cur = 62
            }
            let nextIdx: u32 = cur +% 1
            ep[nextIdx as u64] = value
            mp[0] = nextIdx
            mp[1] = nextIdx +% 1
        }
    }

    /// Steps backward one snapshot and returns the restored value.
    pub fun undo(fallback: i64) -> i64 {
        if self.entries == 0 || self.meta == 0 {
            return fallback
        }
        unsafe {
            let ep: *i64 = self.entries
            var mp: *u32 = self.meta
            let cur: u32 = mp[0]
            if cur == 0 {
                return ep[0]
            }
            let prev: u32 = cur - 1
            mp[0] = prev
            ep[prev as u64]
        }
    }

    /// `true` when `undo()` can step back to a previous state (computed property).
    pub var hasUndo: bool { self.canUndo() }

    /// `true` when `redo()` can step forward to a previously undone state (computed property).
    pub var hasRedo: bool { self.canRedo() }

    /// Steps forward one snapshot and returns the redone value.
    pub fun redo(fallback: i64) -> i64 {
        if self.entries == 0 || self.meta == 0 {
            return fallback
        }
        unsafe {
            let ep: *i64 = self.entries
            var mp: *u32 = self.meta
            let cur: u32 = mp[0]
            let cnt: u32 = mp[1]
            if cur +% 1 >= cnt || cur >= 63 {
                return ep[cur as u64]
            }
            let nxt: u32 = cur +% 1
            mp[0] = nxt
            ep[nxt as u64]
        }
    }
}

suite "UndoHistory Linear 64-Step Stack & Branch Truncation" {
    test "records snapshots, undoes, redoes, and truncates abandoned redo branches cleanly" {
        let h = UndoHistory(initial: 10)
        expect(!h.hasUndo && !h.hasRedo)
        h.record(20)
        h.record(30)
        expect(h.hasUndo && !h.hasRedo)
        expect(h.undo(fallback: -1) == 20 && h.hasUndo && h.hasRedo)
        expect(h.undo(fallback: -1) == 10 && !h.hasUndo && h.hasRedo)
        expect(h.redo(fallback: -1) == 20)
        h.record(99)
        expect(!h.hasRedo && h.undo(fallback: -1) == 20)
    }
}
