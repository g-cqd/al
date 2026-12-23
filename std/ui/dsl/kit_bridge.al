/// Strongly-typed safe bridge over AppKit, NSKit, and UIKit system services
/// (`al.std.ui.dsl.kit_bridge`) — primary type `NativeKit`.
///
/// Built on `al.std.platform.objc.objc_runtime` (`Abysm`-grade image-verified class lookup, signature-checked
/// dispatch, opaque `ObjCObject`/`ObjCClass` handles, and linear `AutoreleaseScope`) with zero
/// raw `ObjC.*` calls or unchecked `u64` pointers.
///
/// ```al
/// let env: UIEnvironment = NativeKit.readEnvironment(colorScheme: .dark, displayScale: 2.0, refreshRateHz: 120.0)
/// env.displayScale == 2.0 && env.refreshRateHz == 120.0
/// ```
proven mod al.std.ui.dsl.kit_bridge

use al.std.math.float_math
use al.std.platform.objc.objc_object
use al.std.platform.objc.objc_runtime
use al.std.ui.dsl.environment
use al.std.ui.window.platform_kit

/// Strongly-typed AppKit / NSKit / UIKit platform service bridge.
pub struct NativeKit: Sendable {
    private static fun cursorSelector(_ cursor: PointerCursor) -> Str {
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

    private static fun appKitHapticPattern(_ style: HapticStyle) -> u64 {
        switch style {
            case .alignment { 1 }
            case .levelChange { 2 }
            default { 0 }
        }
    }

    /// Sets the active pointer cursor via image- & signature-verified AppKit `NSCursor` (macOS only).
    pub static fun setCursor(_ cursor: PointerCursor) -> bool {
        if Target.os != .macOS {
            return false
        }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let cls: ObjCClass = ObjCRuntime.lookupClass("NSCursor", image: .appKit)
        let obj: ObjCObject = unsafe { ObjCRuntime.classObjectIfSupported(cls, selector: NativeKit.cursorSelector(cursor)) }
        if obj.isNull() {
            return false
        }
        unsafe { obj.callVoid("set") }
        true
    }

    /// Triggers tactile haptic feedback via image-verified AppKit `NSHapticFeedbackManager` (macOS).
    pub static fun performHaptic(_ style: HapticStyle) -> bool {
        if Target.os != .macOS {
            return false
        }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let cls: ObjCClass = ObjCRuntime.lookupClass("NSHapticFeedbackManager", image: .appKit)
        let performer: ObjCObject = unsafe { ObjCRuntime.classObjectIfSupported(cls, selector: "defaultPerformer") }
        if performer.isNull() {
            return false
        }
        unsafe { performer.callVoid2UInt(
                "performFeedbackPattern:performanceTime:",
                NativeKit.appKitHapticPattern(style),
                1
            ) }
        true
    }

    private static fun workspaceFlag(_ selector: Str) -> bool {
        if Target.os != .macOS {
            return false
        }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let cls: ObjCClass = ObjCRuntime.lookupClass("NSWorkspace", image: .appKit)
        let ws: ObjCObject = unsafe { ObjCRuntime.classObjectIfSupported(cls, selector: "sharedWorkspace") }
        unsafe { ws.callBool(selector) }
    }

    /// Queries macOS System Settings -> Accessibility -> Reduce Motion.
    pub static fun isReduceMotionEnabled() -> bool {
        NativeKit.workspaceFlag("accessibilityDisplayShouldReduceMotion")
    }

    /// Queries macOS System Settings -> Accessibility -> Reduce Transparency.
    pub static fun isReduceTransparencyEnabled() -> bool {
        NativeKit.workspaceFlag("accessibilityDisplayShouldReduceTransparency")
    }

    /// Queries macOS System Settings -> Accessibility -> Increase Contrast.
    pub static fun isIncreaseContrastEnabled() -> bool {
        NativeKit.workspaceFlag("accessibilityDisplayShouldIncreaseContrast")
    }

    /// Queries macOS System Settings -> Accessibility -> Differentiate Without Color.
    pub static fun isDifferentiateWithoutColorEnabled() -> bool {
        NativeKit.workspaceFlag("accessibilityDisplayShouldDifferentiateWithoutColor")
    }

    /// Queries the live Retina backing scale factor from `NSScreen.mainScreen` (`1.0..4.0`, default `2.0`).
    pub static fun mainDisplayScale() -> f32 {
        if Target.os != .macOS {
            return 2.0
        }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let cls: ObjCClass = ObjCRuntime.lookupClass("NSScreen", image: .appKit)
        let screen: ObjCObject = unsafe { ObjCRuntime.classObjectIfSupported(cls, selector: "mainScreen") }
        if screen.isNull() {
            return 2.0
        }
        if !unsafe { ObjCRuntime.verifyMethod(cls.rawAddress(), selector: "backingScaleFactor", isClassMethod: false, expectedArgs: 0, expectedReturn: 'd') } {
            return 2.0
        }
        let raw = unsafe { screen.callDouble("backingScaleFactor") } as f32
        FloatMath.clamp(FloatMath.sanitize(raw, fallback: 2.0), lower: 1.0, upper: 4.0)
    }

    /// Queries the live display maximum refresh rate (e.g., `120 Hz` ProMotion or `60 Hz`) from `NSScreen.mainScreen`.
    pub static fun mainDisplayRefreshRateHz() -> f32 {
        if Target.os != .macOS {
            return 60.0
        }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let cls: ObjCClass = ObjCRuntime.lookupClass("NSScreen", image: .appKit)
        let screen: ObjCObject = unsafe { ObjCRuntime.classObjectIfSupported(cls, selector: "mainScreen") }
        if screen.isNull() {
            return 60.0
        }
        if !unsafe { ObjCRuntime.verifyMethod(cls.rawAddress(), selector: "maximumFramesPerSecond", isClassMethod: false, expectedArgs: 0, expectedReturn: 'q') } {
            return 60.0
        }
        let hz: u64 = unsafe { screen.callUInt64("maximumFramesPerSecond") }
        let clamped: f32 = hz >= 24 && hz <= 240 ? (hz as f32) : 60.0
        clamped
    }

    /// Captures live system accessibility and display metrics into a strongly-typed `UIEnvironment`.
    pub static fun readEnvironment(
        colorScheme: ColorScheme = .dark,
        displayScale: f32 = 2.0,
        refreshRateHz: f32 = 60.0
    ) -> UIEnvironment {
        let base: UIEnvironment = switch Target.os {
            case .macOS { UIEnvironment.desktopDark().withColorScheme(colorScheme) }
            case .iOS { UIEnvironment.mobileDefault(colorScheme: colorScheme) }
            default { UIEnvironment.desktopDark().withColorScheme(colorScheme) }
        }
        base
            .withDisplay(scale: displayScale, refreshRateHz: refreshRateHz, gamut: .displayP3)
            .withAccessibility(
            reducedMotion: NativeKit.isReduceMotionEnabled(),
            reduceTransparency: NativeKit.isReduceTransparencyEnabled(),
            increaseContrast: NativeKit.isIncreaseContrastEnabled(),
            differentiateWithoutColor: NativeKit.isDifferentiateWithoutColorEnabled()
        )
    }

    /// Captures live system accessibility PLUS live `NSScreen` Retina scale & ProMotion refresh rate.
    pub static fun readLiveEnvironment(colorScheme: ColorScheme = .dark) -> UIEnvironment {
        NativeKit.readEnvironment(
            colorScheme: colorScheme,
            displayScale: NativeKit.mainDisplayScale(),
            refreshRateHz: NativeKit.mainDisplayRefreshRateHz()
        )
    }

    /// Copies UTF-8 text to the macOS general clipboard (`NSPasteboard.generalPasteboard`).
    pub static fun copyToClipboard(_ text: Str) -> bool {
        if Target.os != .macOS {
            return false
        }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let cls: ObjCClass = ObjCRuntime.lookupClass("NSPasteboard", image: .appKit)
        let pb: ObjCObject = unsafe { ObjCRuntime.classObjectIfSupported(cls, selector: "generalPasteboard") }
        if pb.isNull() {
            return false
        }
        let _chg: u64 = unsafe { pb.callUInt64("clearContents") }
        let nsText: ObjCObject = unsafe { ObjCRuntime.nsString(text) }
        let nsType: ObjCObject = unsafe { ObjCRuntime.nsString("public.utf8-plain-text") }
        if nsText.isNull() || nsType.isNull() {
            return false
        }
        unsafe { pb.callBool2("setString:forType:", nsText, nsType) }
    }
}

suite "NativeKit environment bridge" {
    test "readEnvironment preserves display scale/refresh and live display scale is clamped to [1.0, 4.0]" {
        let env: UIEnvironment = NativeKit.readEnvironment(colorScheme: .dark, displayScale: 2.0, refreshRateHz: 120.0)
        let liveScale: f32 = NativeKit.mainDisplayScale()
        let liveHz: f32 = NativeKit.mainDisplayRefreshRateHz()
        expect(env.displayScale == 2.0 && env.refreshRateHz == 120.0)
        expect(liveScale >= 1.0 && liveScale <= 4.0)
        expect(liveHz >= 24.0 && liveHz <= 240.0)
    }
}
