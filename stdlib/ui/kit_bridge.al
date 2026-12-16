/// Strongly-typed safe bridge over AppKit, NSKit, and UIKit system services
/// (`al.std.ui.kit_bridge`) — primary type `NativeKit`.
///
/// Hides all Objective-C class lookups, selectors, and autorelease pools behind strongly-typed
/// `al` enums (`PointerCursor`, `HapticStyle`, `UIEnvironment`) so application and DSL code
/// never touches raw `u64` pointers or unchecked selector strings.
mod al.std.ui.kit_bridge

use al.std.ui.environment
use al.std.ui.platform_kit

/// Strongly-typed AppKit / NSKit / UIKit platform service bridge.
pub struct NativeKit {
    private fun cursorSelector(_ cursor: PointerCursor) -> Str {
        switch cursor {
            case .arrow { "arrowCursor" }
            case .iBeam { "IBeamCursor" }
            case .pointingHand { "pointingHandCursor" }
            case .openHand { "openHandCursor" }
            case .closedHand { "closedHandCursor" }
            case .resizeHorizontal { "resizeLeftRightCursor" }
            case .resizeVertical { "resizeUpDownCursor" }
            case .crosshair { "crosshairCursor" }
            case .notAllowed { "operationNotAllowedCursor" }
        }
    }

    private fun appKitHapticPattern(_ style: HapticStyle) -> u64 {
        switch style {
            case .alignment { 1 }
            case .levelChange { 2 }
            default { 0 }
        }
    }

    /// Sets the active pointer cursor via AppKit `NSCursor` (no-op when unavailable).
    pub fun setCursor(_ cursor: PointerCursor) -> bool {
        let pool: u64 = ObjC.autoreleasePush()
        let cls: u64 = ObjC.cls("NSCursor")
        if cls == 0 {
            ObjC.autoreleasePop(pool)
            return false
        }
        let obj: u64 = ObjC.msg0(cls, NativeKit.cursorSelector(cursor))
        if obj != 0 { ObjC.void0(obj, "set") }
        ObjC.autoreleasePop(pool)
        obj != 0
    }

    /// Triggers tactile haptic feedback via AppKit `NSHapticFeedbackManager` (Force Touch trackpad).
    pub fun performHaptic(_ style: HapticStyle) -> bool {
        let pool: u64 = ObjC.autoreleasePush()
        let cls: u64 = ObjC.cls("NSHapticFeedbackManager")
        if cls == 0 {
            ObjC.autoreleasePop(pool)
            return false
        }
        let performer: u64 = ObjC.msg0(cls, "defaultPerformer")
        if performer != 0 {
            ObjC.void2(
                performer,
                "performFeedbackPattern:performanceTime:",
                NativeKit.appKitHapticPattern(style),
                1
            )
        }
        ObjC.autoreleasePop(pool)
        performer != 0
    }

    private fun workspaceFlag(_ selector: Str) -> bool spec { effects unsafe } {
        let pool: u64 = ObjC.autoreleasePush()
        let cls: u64 = ObjC.cls("NSWorkspace")
        if cls == 0 {
            ObjC.autoreleasePop(pool)
            return false
        }
        let ws: u64 = ObjC.msg0(cls, "sharedWorkspace")
        let flag: bool = ws != 0 && ((ObjC.msg0(ws, selector) & 255) != 0)
        ObjC.autoreleasePop(pool)
        flag
    }

    /// Queries macOS System Settings -> Accessibility -> Reduce Motion.
    pub fun isReduceMotionEnabled() -> bool {
        NativeKit.workspaceFlag("accessibilityDisplayShouldReduceMotion")
    }

    /// Queries macOS System Settings -> Accessibility -> Reduce Transparency.
    pub fun isReduceTransparencyEnabled() -> bool {
        NativeKit.workspaceFlag("accessibilityDisplayShouldReduceTransparency")
    }

    /// Queries macOS System Settings -> Accessibility -> Increase Contrast.
    pub fun isIncreaseContrastEnabled() -> bool {
        NativeKit.workspaceFlag("accessibilityDisplayShouldIncreaseContrast")
    }

    /// Queries macOS System Settings -> Accessibility -> Differentiate Without Color.
    pub fun isDifferentiateWithoutColorEnabled() -> bool {
        NativeKit.workspaceFlag("accessibilityDisplayShouldDifferentiateWithoutColor")
    }

    /// Captures live system accessibility and display metrics into a strongly-typed `UIEnvironment`.
    pub fun readEnvironment(
        colorScheme: ColorScheme = .dark,
        displayScale: f32 = 2.0,
        refreshRateHz: f32 = 60.0
    ) -> UIEnvironment {
        UIEnvironment.desktopDark()
            .withColorScheme(colorScheme)
            .withDisplay(scale: displayScale, refreshRateHz: refreshRateHz, gamut: .displayP3)
            .withAccessibility(
                reducedMotion: NativeKit.isReduceMotionEnabled(),
                reduceTransparency: NativeKit.isReduceTransparencyEnabled(),
                increaseContrast: NativeKit.isIncreaseContrastEnabled(),
                differentiateWithoutColor: NativeKit.isDifferentiateWithoutColorEnabled()
            )
    }

    /// Copies UTF-8 text to the macOS general clipboard (`NSPasteboard.generalPasteboard`).
    pub fun copyToClipboard(_ text: Str) -> bool {
        let pool: u64 = ObjC.autoreleasePush()
        let cls: u64 = ObjC.cls("NSPasteboard")
        if cls == 0 {
            ObjC.autoreleasePop(pool)
            return false
        }
        let pb: u64 = ObjC.msg0(cls, "generalPasteboard")
        if pb == 0 {
            ObjC.autoreleasePop(pool)
            return false
        }
        let _chg: u64 = ObjC.msg0(pb, "clearContents")
        let nsText: u64 = ObjC.nsstring(text)
        let nsType: u64 = ObjC.nsstring("public.utf8-plain-text")
        let ok: bool = nsText != 0 && nsType != 0
            && ((ObjC.msg2(pb, "setString:forType:", nsText, nsType) & 255) != 0)
        ObjC.autoreleasePop(pool)
        ok
    }
}
