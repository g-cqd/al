/// Linear 64-step zero-allocation undo/redo history stack (`al.std.observation.undo_history`) —
/// primary type `UndoHistory`.
mod al.std.observation.undo_history

use al.std.graphics.render.render

/// Linear 64-step zero-allocation undo/redo history stack for scalar or packed app state (`i64`).
pub linear struct UndoHistory {
    let entries: u64
    let meta: u64

    /// Creates a new undo/redo stack seeded with `initial` state.
    pub init(initial: i64) {
        let e: u64 = unsafe { allocateZeroed(64, stride: 8) }
        let m: u64 = unsafe { allocateZeroed(4, stride: 4) }
        unsafe { UnsafeRawBuffer.store<i64>(e, at: 0, initial) }
        unsafe { UnsafeRawBuffer.store<u32>(m, at: 0, 0) }
        unsafe { UnsafeRawBuffer.store<u32>(m, at: 1, 1) }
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
        self.meta != 0 && unsafe { UnsafeRawBuffer.load<u32>(self.meta, at: 0) } > 0
    }

    /// Returns `true` when `redo()` can step forward to a previously undone state.
    pub fun canRedo() -> bool {
        if self.meta == 0 {
            return false
        }
        let cur: u32 = unsafe { UnsafeRawBuffer.load<u32>(self.meta, at: 0) }
        let cnt: u32 = unsafe { UnsafeRawBuffer.load<u32>(self.meta, at: 1) }
        cur +% 1 < cnt
    }

    /// Records a new state snapshot (truncating any abandoned redo branch; shifts oldest at 64).
    pub fun record(_ value: i64) {
        if self.entries == 0 || self.meta == 0 {
            return
        }
        var cur: u32 = unsafe { UnsafeRawBuffer.load<u32>(self.meta, at: 0) }
        if cur >= 63 {
            for i in 0..63 {
                let nextVal: i64 = unsafe { UnsafeRawBuffer.load<i64>(self.entries, at: (i + 1) as u64) }
                unsafe { UnsafeRawBuffer.store<i64>(self.entries, at: i as u64, nextVal) }
            }
            cur = 62
        }
        let nextIdx: u32 = cur +% 1
        unsafe { UnsafeRawBuffer.store<i64>(self.entries, at: nextIdx as u64, value) }
        unsafe { UnsafeRawBuffer.store<u32>(self.meta, at: 0, nextIdx) }
        unsafe { UnsafeRawBuffer.store<u32>(self.meta, at: 1, nextIdx +% 1) }
    }

    /// Steps backward one snapshot and returns the restored value.
    pub fun undo(fallback: i64) -> i64 {
        if self.entries == 0 || self.meta == 0 {
            return fallback
        }
        let cur: u32 = unsafe { UnsafeRawBuffer.load<u32>(self.meta, at: 0) }
        if cur == 0 {
            return unsafe { UnsafeRawBuffer.load<i64>(self.entries, at: 0) }
        }
        let prev: u32 = cur - 1
        unsafe { UnsafeRawBuffer.store<u32>(self.meta, at: 0, prev) }
        unsafe { UnsafeRawBuffer.load<i64>(self.entries, at: prev as u64) }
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
        let cur: u32 = unsafe { UnsafeRawBuffer.load<u32>(self.meta, at: 0) }
        let cnt: u32 = unsafe { UnsafeRawBuffer.load<u32>(self.meta, at: 1) }
        if cur +% 1 >= cnt || cur >= 63 {
            return unsafe { UnsafeRawBuffer.load<i64>(self.entries, at: cur as u64) }
        }
        let nxt: u32 = cur +% 1
        unsafe { UnsafeRawBuffer.store<u32>(self.meta, at: 0, nxt) }
        unsafe { UnsafeRawBuffer.load<i64>(self.entries, at: nxt as u64) }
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
