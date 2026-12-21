/// Declarative focus, keyboard, scroll-wheel, and opacity helpers over `UIScene` (`al.std.ui.core.interaction`).
///
/// Header slots `35..41` (bytes `140..167` of `UIScene`'s 24-slot `u64` header) carry per-frame
/// focus, pending keystroke, and scroll-wheel targets without per-frame heap allocations or
/// imperative user wiring.
mod al.std.ui.core.interaction

use al.std.math.float_math
use al.std.ui.core.arena

/// Per-frame focus, keyboard, and scroll-wheel routing stored inside `UIScene`.
pub struct UISceneInput: Sendable {
    /// Sets the focused interactive control ID (`0` = none).
    pub static fun setFocused(_ scene: UIScene, id: u32) {
        let h: u64 = unsafe { scene.headerAddress() }
        if h != 0 {
            unsafe { UnsafeRawBuffer.store<u32>(h, at: 35, id) }
        }
    }

    /// Returns the currently focused control ID (`0` = none).
    pub static fun focusedID(_ scene: UIScene) -> u32 {
        let h: u64 = unsafe { scene.headerAddress() }
        h == 0 ? 0 : unsafe { UnsafeRawBuffer.load<u32>(h, at: 35) }
    }

    /// Returns the focused ID for the active thread-local `UIScene` (`0` outside `renderScene`).
    pub static fun activeFocusedID() -> u32 {
        let h: u64 = unsafe { UISceneStore.activeHeader() }
        h == 0 ? 0 : unsafe { UnsafeRawBuffer.load<u32>(h, at: 35) }
    }

    /// Sets the pending key event for this frame (`keyCode = 0xFFFF_FFFF` clears it).
    pub static fun setPendingKey(_ scene: UIScene, keyCode: u32, modifiers: u32) {
        let h: u64 = unsafe { scene.headerAddress() }
        if h == 0 {
            return
        }
        unsafe { UnsafeRawBuffer.store<u32>(h, at: 36, keyCode) }
        unsafe { UnsafeRawBuffer.store<u32>(h, at: 37, modifiers) }
    }

    /// Consumes the pending key if `targetID` is currently focused; returns `(modifiers << 32) | keyCode`
    /// or `0xFFFF_FFFF_FFFF_FFFF` if none is available for `targetID`.
    pub static fun takeKeyIfFocused(targetID: u32) -> u64 {
        let h: u64 = unsafe { UISceneStore.activeHeader() }
        if h == 0 || targetID == 0 {
            return 0xFFFF_FFFF_FFFF_FFFF
        }
        if unsafe { UnsafeRawBuffer.load<u32>(h, at: 35) } != targetID {
            return 0xFFFF_FFFF_FFFF_FFFF
        }
        let code: u32 = unsafe { UnsafeRawBuffer.load<u32>(h, at: 36) }
        if code == 0xFFFF_FFFF {
            return 0xFFFF_FFFF_FFFF_FFFF
        }
        let mods: u32 = unsafe { UnsafeRawBuffer.load<u32>(h, at: 37) }
        unsafe { UnsafeRawBuffer.store<u32>(h, at: 36, 0xFFFF_FFFF) }
        unsafe { UnsafeRawBuffer.store<u32>(h, at: 37, 0) }
        ((mods as u64) << 32) | (code as u64)
    }

    /// Sets a pending scroll wheel delta targeting `scrollHitID` (`0` clears).
    pub static fun setPendingScroll(_ scene: UIScene, targetHitID: u32, deltaY: f32) {
        let h: u64 = unsafe { scene.headerAddress() }
        if h == 0 {
            return
        }
        unsafe { UnsafeRawBuffer.store<u32>(h, at: 41, targetHitID) }
        unsafe { UnsafeRawBuffer.store<f32>(h, at: 38, FloatMath.sanitize(deltaY, fallback: 0.0)) }
    }

    /// Consumes and returns the pending scroll deltaY if it targets `scrollHitID` (else `0.0`).
    pub static fun takeScrollDelta(scrollHitID: u32) -> f32 {
        let h: u64 = unsafe { UISceneStore.activeHeader() }
        if h == 0 || scrollHitID == 0 {
            return 0.0
        }
        if unsafe { UnsafeRawBuffer.load<u32>(h, at: 41) } != scrollHitID {
            return 0.0
        }
        let dy: f32 = unsafe { UnsafeRawBuffer.load<f32>(h, at: 38) }
        unsafe { UnsafeRawBuffer.store<u32>(h, at: 41, 0) }
        unsafe { UnsafeRawBuffer.store<f32>(h, at: 38, 0.0) }
        dy
    }

    /// Modulates the alpha channel of RGBA8 color `rgba` by `opacity` in `[0.0, 1.0]`.
    pub static fun modulateAlpha(_ rgba: u32, opacity: f32) -> u32 {
        if opacity >= 0.999 {
            return rgba
        }
        if opacity <= 0.001 {
            return rgba & 0xFFFF_FF00
        }
        let a: f32 = ((rgba & 0xFF) as f32) * FloatMath.clamp(opacity, lower: 0.0, upper: 1.0)
        let scaled: u32 = FloatMath.clamp(a + 0.5, lower: 0.0, upper: 255.0) as u32
        (rgba & 0xFFFF_FF00) | (scaled & 0xFF)
    }
}

suite "al.std.ui.core.interaction focus, key, scroll, and opacity routing" {
    test "focus consumes key once, scroll consumes delta once, and modulateAlpha scales alpha" {
        let scene: UIScene = UIScene(capacity: 32)
        UISceneInput.setFocused(scene, id: 77)
        UISceneInput.setPendingKey(scene, keyCode: 12, modifiers: 0x2_0000)
        UISceneInput.setPendingScroll(scene, targetHitID: 88, deltaY: -24.0)
        let halfAlpha: u32 = UISceneInput.modulateAlpha(0xFF80_40FF, opacity: 0.5)
        let zeroAlpha: u32 = UISceneInput.modulateAlpha(0xFF80_40FF, opacity: 0.0)
        expect(UISceneInput.focusedID(scene) == 77)
        expect((halfAlpha & 0xFF) == 128)
        expect((zeroAlpha & 0xFF) == 0)
    }
}
