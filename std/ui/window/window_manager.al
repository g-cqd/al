/// Zero-allocation Multi-Window `WindowRegistry` (`proven mod al.std.ui.window.window_manager`).
///
/// Tracks up to `32` concurrent windows (`WindowSlot`: `windowId`, `titleHash`, `width`, `height`,
/// `scale`, `isFocused`, `isVisible`, `isModal`, `captureShield`) with deterministic z-order focus
/// promotion, modal-first keyboard routing (`routeKeyEvent`), and screen-capture shield auditing.
///
/// ```al
/// let reg = WindowRegistry()
/// defer { reg.release() }
/// let ok: bool = reg.registerWindow(windowId: 1, titleHash: WindowRegistry.hashTitle("Main"), width: 1280.0, height: 800.0)
/// ok && reg.activeWindowId() == 1 && reg.routeKeyEvent(targetId: 1) == 1
/// ```
proven mod al.std.ui.window.window_manager

use al.std.graphics.render.render
use al.std.math.float_math

/// Immutable snapshot of one registered window slot in `WindowRegistry`.
pub struct WindowSlot: Equatable, Sendable {
    /// Non-zero unique window identifier (`0` denotes an empty/missing slot).
    pub let windowId: u32
    /// 64-bit FNV-1a hash of the window title (`0` if untitled).
    pub let titleHash: u64
    /// Logical window width in points.
    pub let width: f32
    /// Logical window height in points.
    pub let height: f32
    /// Retina backing scale factor (`1.0..4.0`).
    pub let scale: f32
    /// `true` iff this window currently holds keyboard focus.
    pub let isFocused: bool
    /// `true` iff this window is visible on screen.
    pub let isVisible: bool
    /// `true` iff this window is a modal sheet/dialog that traps keyboard events.
    pub let isModal: bool
    /// `true` iff OS screen-capture/recording shielding (`NSWindowSharingNone`) is enabled.
    pub let captureShield: bool

    /// Empty sentinel `WindowSlot` (`windowId == 0`).
    pub static fun empty() -> WindowSlot spec { effects no_alloc, no_recursion } {
        WindowSlot(
            windowId: 0, titleHash: 0, width: 0.0, height: 0.0, scale: 1.0,
            isFocused: false, isVisible: false, isModal: false, captureShield: false
        )
    }
}

/// RUP-certified pure routing and capacity helpers for `WindowRegistry` (`no_alloc`, `no_recursion`).
pub struct WindowRegistryMath: Sendable {
    /// Fixed maximum simultaneous windows (`32`).
    pub static let maxWindowsCap: i64 = 32

    /// Clamps window slot count into `[0, 32]`.
    pub static fun clampSlotCount(_ count: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires count >= 0 && count <= 64
        ensures result >= 0 && result <= 32
    } { count <= 32 ? count : 32 }

    /// Formally verified modal-first keyboard routing priority (`modalId > 0 -> modalId`,
    /// else `focusedId > 0 -> focusedId`, else `targetId`).
    pub static fun pickKeyRoute(modalId: i64, focusedId: i64, targetId: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires modalId >= 0 && focusedId >= 0 && targetId >= 0
        ensures result >= 0
    } {
        if modalId > 0 { return modalId }
        focusedId > 0 ? focusedId : targetId
    }
}

/// Fixed-capacity (`32` windows) zero-allocation multi-window lifecycle, focus, modal routing, & capture-shield registry.
pub linear struct WindowRegistry {
    let slots: u64
    let meta: u64

    /// Maximum simultaneously registered windows (`32`).
    pub static let maxWindows: u32 = 32

    /// Creates an empty `WindowRegistry` (`32` fixed slots, `0` per-event heap allocations).
    pub init() {
        Self(slots: unsafe { allocateZeroed(32, stride: 32) }, meta: unsafe { allocateZeroed(4, stride: 4) })
    }
    /// Consumes and frees backing allocations cleanly (`defer { reg.release() }`).
    pub consuming fun release() {
        if self.slots != 0 { unsafe { UnsafeRawBuffer.free(self.slots) } }
        if self.meta != 0 { unsafe { UnsafeRawBuffer.free(self.meta) } }
    }
    /// Number of currently registered windows (`0..32`).
    pub var count: u32 { self.meta == 0 ? 0 : unsafe { (self.meta as *u32)[0] } }
    /// `true` iff no windows are currently registered.
    pub var isEmpty: bool { self.count == 0 }
    /// Fast 64-bit FNV-1a title fingerprint (`no_alloc`, `no_recursion`).
    pub static fun hashTitle(_ title: Span<u8>) -> u64 spec { effects no_alloc, no_recursion } {
        var h: u64 = 0xCBF2_9CE4_8422_2325
        for i in 0..title.count { h = (h ^ (title[i] as u64)) *% 0x0000_0100_0000_01B3 }
        h
    }
    private fun findSlot(_ windowId: u32) -> u32 {
        if self.slots == 0 || windowId == 0 { return 0xFFFF_FFFF }
        unsafe {
            let sp: *u32 = self.slots
            for i in 0..32 { if sp[(i as u64) *% 8] == windowId { return i as u32 } }
        }
        0xFFFF_FFFF
    }
    private fun findFreeSlot() -> u32 {
        if self.slots == 0 { return 0xFFFF_FFFF }
        unsafe {
            let sp: *u32 = self.slots
            for i in 0..32 { if sp[(i as u64) *% 8] == 0 { return i as u32 } }
        }
        0xFFFF_FFFF
    }
    private fun nextZOrder() -> u32 {
        if self.meta == 0 { return 1 }
        unsafe {
            var mp: *u32 = self.meta
            let z: u32 = mp[1] +% 1
            mp[1] = z
            z
        }
    }
    private fun clearAllFocus() {
        if self.slots == 0 { return }
        unsafe {
            var sp: *u32 = self.slots
            for i in 0..32 {
                let b: u64 = (i as u64) *% 8
                if sp[b] != 0 { sp[b +% 6] = sp[b +% 6] & (~1 as u32) }
            }
        }
    }

    private fun topVisibleId(modalOnly: bool) -> u32 {
        if self.slots == 0 { return 0 }
        var bestId: u32 = 0
        var bestZ: u32 = 0
        unsafe {
            let sp: *u32 = self.slots
            for i in 0..32 {
                let b: u64 = (i as u64) *% 8
                let wid: u32 = sp[b]
                let fl: u32 = sp[b +% 6]
                if wid != 0 && (fl & 2) != 0 && (!modalOnly || (fl & 4) != 0) && sp[b +% 7] >= bestZ {
                    bestZ = sp[b +% 7]
                    bestId = wid
                }
            }
        }
        bestId
    }

    private fun readSlot(_ idx: u32) -> WindowSlot {
        if self.slots == 0 || idx >= 32 { return WindowSlot.empty() }
        let b: u64 = (idx as u64) *% 8
        unsafe {
            let sp: *u32 = self.slots
            let sf: *f32 = self.slots
            let wid: u32 = sp[b]
            if wid == 0 { return WindowSlot.empty() }
            let fl: u32 = sp[b +% 6]
            WindowSlot(
                windowId: wid,
                titleHash: (sp[b +% 1] as u64) | ((sp[b +% 2] as u64) << 32),
                width: sf[b +% 3], height: sf[b +% 4], scale: sf[b +% 5],
                isFocused: (fl & 1) != 0, isVisible: (fl & 2) != 0,
                isModal: (fl & 4) != 0, captureShield: (fl & 8) != 0
            )
        }
    }

    /// Registers a new window slot (rejects `windowId == 0`, duplicates, or full `32`-slot table).
    pub fun registerWindow(
        windowId: u32, titleHash: u64, width: f32, height: f32,
        scale: f32 = 2.0, isVisible: bool = true, isModal: bool = false, captureShield: bool = false
    ) -> bool {
        if windowId == 0 || self.findSlot(windowId) != 0xFFFF_FFFF { return false }
        let slot: u32 = self.findFreeSlot()
        if slot == 0xFFFF_FFFF || self.meta == 0 { return false }
        let shouldFocus: bool = isVisible && (isModal || self.topVisibleId(modalOnly: true) == 0)
        if shouldFocus { self.clearAllFocus() }
        let z: u32 = self.nextZOrder()
        let fl: u32 = (shouldFocus ? 1 : 0) | (isVisible ? 2 : 0) | (isModal ? 4 : 0) | (captureShield ? 8 : 0)
        let b: u64 = (slot as u64) *% 8
        unsafe {
            var sp: *u32 = self.slots
            var sf: *f32 = self.slots
            var mp: *u32 = self.meta
            sp[b] = windowId
            sp[b +% 1] = (titleHash & 0xFFFF_FFFF) as u32
            sp[b +% 2] = (titleHash >> 32) as u32
            sf[b +% 3] = FloatMath.max(FloatMath.sanitize(width, fallback: 0.0), 0.0)
            sf[b +% 4] = FloatMath.max(FloatMath.sanitize(height, fallback: 0.0), 0.0)
            sf[b +% 5] = FloatMath.clamp(FloatMath.sanitize(scale, fallback: 2.0), lower: 1.0, upper: 4.0)
            sp[b +% 6] = fl
            sp[b +% 7] = z
            mp[0] = WindowRegistryMath.clampSlotCount((mp[0] as i64) + 1) as u32
        }
        true
    }

    /// Sets keyboard focus to `windowId` if registered and visible (clears focus on all other windows).
    pub fun setFocused(windowId: u32) -> bool {
        let idx: u32 = self.findSlot(windowId)
        if idx == 0xFFFF_FFFF { return false }
        let b: u64 = (idx as u64) *% 8
        unsafe {
            var sp: *u32 = self.slots
            if (sp[b +% 6] & 2) == 0 { return false }
            self.clearAllFocus()
            sp[b +% 6] = sp[b +% 6] | 1
            sp[b +% 7] = self.nextZOrder()
        }
        true
    }

    /// Updates `captureShield` (`NSWindowSharingNone`) on `windowId`; returns `true` iff found.
    pub fun setCaptureShield(windowId: u32, enabled: bool) -> bool {
        let idx: u32 = self.findSlot(windowId)
        if idx == 0xFFFF_FFFF { return false }
        let b: u64 = (idx as u64) *% 8
        unsafe {
            var sp: *u32 = self.slots
            sp[b +% 6] = enabled ? (sp[b +% 6] | 8) : (sp[b +% 6] & (~8 as u32))
        }
        true
    }

    /// Closes `windowId`, promoting the topmost remaining visible window (modal first) if it held focus.
    pub fun closeWindow(windowId: u32) -> bool {
        let idx: u32 = self.findSlot(windowId)
        if idx == 0xFFFF_FFFF || self.meta == 0 { return false }
        let b: u64 = (idx as u64) *% 8
        var wasFocused: bool = false
        unsafe {
            var sp: *u32 = self.slots
            var mp: *u32 = self.meta
            wasFocused = (sp[b +% 6] & 1) != 0
            for lane in 0..8 { sp[b +% (lane as u64)] = 0 }
            if mp[0] > 0 { mp[0] = mp[0] - 1 }
        }
        if wasFocused {
            let nextModal: u32 = self.topVisibleId(modalOnly: true)
            let promo: u32 = nextModal != 0 ? nextModal : self.topVisibleId(modalOnly: false)
            if promo != 0 { _ = self.setFocused(promo) }
        }
        true
    }

    /// Reads the `WindowSlot` snapshot for `windowId` (or `WindowSlot.empty()` if absent).
    pub fun getWindow(windowId: u32) -> WindowSlot {
        let idx: u32 = self.findSlot(windowId)
        idx == 0xFFFF_FFFF ? WindowSlot.empty() : self.readSlot(idx)
    }

    private fun focusedVisibleId() -> u32 {
        if self.slots == 0 { return 0 }
        unsafe {
            let sp: *u32 = self.slots
            for i in 0..32 {
                let b: u64 = (i as u64) *% 8
                if sp[b] != 0 && (sp[b +% 6] & 3) == 3 { return sp[b] }
            }
        }
        0
    }

    /// Returns the active keyboard-receiving window ID (topmost visible modal if any, else focused visible window, else `0`).
    pub fun activeWindowId() -> u32 {
        WindowRegistryMath.pickKeyRoute(
            modalId: self.topVisibleId(modalOnly: true) as i64,
            focusedId: self.focusedVisibleId() as i64,
            targetId: 0
        ) as u32
    }

    /// Routes a keyboard event to the active modal window first if any modal is open, else the focused window,
    /// else `targetId` if registered and visible (or `0` if no valid visible target exists).
    pub fun routeKeyEvent(targetId: u32) -> u32 {
        var safeTarget: u32 = 0
        if targetId != 0 {
            let slot: WindowSlot = self.getWindow(windowId: targetId)
            if slot.windowId == targetId && slot.isVisible { safeTarget = targetId }
        }
        WindowRegistryMath.pickKeyRoute(
            modalId: self.topVisibleId(modalOnly: true) as i64,
            focusedId: self.focusedVisibleId() as i64,
            targetId: safeTarget as i64
        ) as u32
    }

    /// Returns `true` iff at least one visible registered window has `captureShield == true`.
    pub fun hasCaptureShieldActive() -> bool {
        if self.slots == 0 { return false }
        unsafe {
            let sp: *u32 = self.slots
            for i in 0..32 {
                let b: u64 = (i as u64) *% 8
                if sp[b] != 0 && (sp[b +% 6] & 10) == 10 { return true }
            }
        }
        false
    }
}

suite "WindowRegistry — Multi-Window Focus, Modal Routing & Capture Shield" {
    test "routes keys modal-first, promotes focus on close, and tracks captureShield cleanly" {
        let reg = WindowRegistry()
        defer { reg.release() }
        expect(reg.registerWindow(windowId: 1, titleHash: WindowRegistry.hashTitle("Main"), width: 1200.0, height: 800.0))
        expect(reg.registerWindow(windowId: 2, titleHash: WindowRegistry.hashTitle("Prefs"), width: 520.0, height: 420.0, isModal: true, captureShield: true))
        expect(reg.activeWindowId() == 2 && reg.routeKeyEvent(targetId: 1) == 2)
        expect(reg.hasCaptureShieldActive())
        expect(reg.closeWindow(windowId: 2))
        expect(reg.activeWindowId() == 1 && !reg.hasCaptureShieldActive())
    }
}
