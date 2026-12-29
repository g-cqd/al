/// Live macOS System Accessibility Preferences & Adaptive Accent / Dynamic Type Observer
/// (`al.std.ui.a11y.sys_prefs`).
///
/// Reads and live-observes macOS `NSWorkspace` & `NSNotificationCenter` preferences without polling:
/// - `accessibilityDisplayShouldReduceTransparency` -> opaque high-legibility Apple material fallback
/// - `accessibilityDisplayShouldReduceMotion` -> instant / cross-dissolve transitions
/// - `accessibilityDisplayShouldIncreaseContrast` -> WCAG AAA (`>= 7:1`) High-Contrast palettes + `1.5 pt` borders
/// - `accessibilityDisplayShouldDifferentiateWithoutColor` -> explicit semantic glyph/shape indicators
/// - Live `NSColor.controlAccentColor` (sRGB), Dark/Light `NSAppearance`, and Dynamic Type font scaling (`0.85..2.0`)
///
/// Compiles cleanly to zero-Darwin-extern defaults on Linux (`x86_64`/`aarch64`) and `wasm32`.
///
/// ```al
/// let p: SystemA11yPrefs = SystemA11yPrefs.readLive()
/// p.fontScale >= 0.85 && p.fontScale <= 2.0 && p.accentRGBA != 0
/// ```
proven mod al.std.ui.a11y.sys_prefs

use al.std.core.protocols
use al.std.graphics.render.render
use al.std.math.float_math
use al.std.platform.objc.objc_object
use al.std.platform.objc.objc_runtime
use al.std.ui.core.theme
use al.std.ui.dsl.environment
use al.std.ui.motion.animation
use al.std.ui.motion.color_transition
use al.std.ui.motion.frame_pacer
use al.std.ui.motion.symbol_transition
use al.std.ui.window.platform_kit
use al.std.ui.window.window
use al.std.ui.window.window_backdrop

@target(darwin)
extern "C" {
    fun dlsym(_ handle: u64, _ symbol: u64) -> u64
    fun objc_allocateClassPair(_ superCls: u64, _ name: Str, _ extraBytes: usize) -> u64
    fun objc_registerClassPair(_ cls: u64)
    fun class_addMethod(_ cls: u64, _ sel: u64, _ imp: u64, _ types: Str) -> bool
    fun objc_setAssociatedObject(_ obj: u64, _ key: u64, _ val: u64, _ policy: u64)
    fun objc_getAssociatedObject(_ obj: u64, _ key: u64) -> u64
}

/// Immutable snapshot of all macOS system accessibility, appearance, accent, and text-scale preferences.
pub struct SystemA11yPrefs: Equatable, Sendable {
    pub let reduceTransparency: bool
    pub let reduceMotion: bool
    pub let increaseContrast: bool
    pub let differentiateWithoutColor: bool
    pub let isDarkMode: bool
    pub let accentRGBA: u32
    pub let fontScale: f32

    /// Platform-neutral default snapshot (`dark`, system blue accent, `1.0x` font scale).
    pub static var defaultDark: SystemA11yPrefs {
        SystemA11yPrefs(
            reduceTransparency: false, reduceMotion: false, increaseContrast: false,
            differentiateWithoutColor: false, isDarkMode: true, accentRGBA: 0x006E_E6FF, fontScale: 1.0
        )
    }

    /// Standard Apple appearance preset (`isDark: true` by default, standard motion/contrast).
    pub static fun standard(isDark: bool = true) -> SystemA11yPrefs spec { effects no_alloc, no_recursion } {
        SystemA11yPrefs(
            reduceTransparency: false, reduceMotion: false, increaseContrast: false,
            differentiateWithoutColor: false, isDarkMode: isDark,
            accentRGBA: isDark ? 0x006E_E6FF : 0x0066_D6FF, fontScale: 1.0
        )
    }

    /// Apple High-Contrast AAA accessibility preset (`increaseContrast` + `reduceTransparency` + `differentiateWithoutColor`).
    pub static fun highContrast(isDark: bool = true) -> SystemA11yPrefs spec { effects no_alloc, no_recursion } {
        SystemA11yPrefs(
            reduceTransparency: true, reduceMotion: false, increaseContrast: true,
            differentiateWithoutColor: true, isDarkMode: isDark,
            accentRGBA: isDark ? 0x40A8_FFFF : 0x0040_B8FF, fontScale: 1.0
        )
    }

    /// Apple Reduce Motion accessibility preset (`reduceMotion: true` -> instant/cross-dissolve transitions).
    pub static fun reducedMotion(isDark: bool = true) -> SystemA11yPrefs spec { effects no_alloc, no_recursion } {
        SystemA11yPrefs(
            reduceTransparency: false, reduceMotion: true, increaseContrast: false,
            differentiateWithoutColor: false, isDarkMode: isDark,
            accentRGBA: isDark ? 0x006E_E6FF : 0x0066_D6FF, fontScale: 1.0
        )
    }

    /// Maximum Apple accessibility preset (Reduce Transparency + Reduce Motion + Increase Contrast + CVD glyphs + `1.25x` text).
    pub static fun maximumAccessibility(isDark: bool = true) -> SystemA11yPrefs spec { effects no_alloc, no_recursion } {
        SystemA11yPrefs(
            reduceTransparency: true, reduceMotion: true, increaseContrast: true,
            differentiateWithoutColor: true, isDarkMode: isDark,
            accentRGBA: isDark ? 0x40A8_FFFF : 0x0040_B8FF, fontScale: 1.25
        )
    }

    private static fun workspaceFlag(_ selector: Str) -> bool {
        if Target.os != .macOS { return false }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let cls: ObjCClass = ObjCRuntime.lookupClass("NSWorkspace", image: .appKit)
        let ws: ObjCObject = unsafe { ObjCRuntime.classObjectIfSupported(cls, selector: "sharedWorkspace") }
        unsafe { ws.callBool(selector) }
    }

    /// Reads the user's live macOS System Settings accent color (`NSColor.controlAccentColor` in sRGB).
    pub static fun readControlAccentColor(fallback: u32 = 0x006E_E6FF) -> u32 {
        if Target.os != .macOS { return fallback }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let colCls: ObjCClass = ObjCRuntime.lookupClass("NSColor", image: .appKit)
        let csCls: ObjCClass = ObjCRuntime.lookupClass("NSColorSpace", image: .appKit)
        if !colCls.isValid || !csCls.isValid { return fallback }
        let accent: ObjCObject = unsafe { colCls.send0("controlAccentColor") }
        let srgb: ObjCObject = unsafe { csCls.send0("sRGBColorSpace") }
        if accent.isNull || srgb.isNull { return fallback }
        let conv: ObjCObject = unsafe { accent.send1("colorUsingColorSpace:", srgb) }
        if conv.isNull { return fallback }
        let rf: f32 = FloatMath.clamp(FloatMath.sanitize(unsafe { conv.callDouble("redComponent") } as f32, fallback: 0.0), lower: 0.0, upper: 1.0)
        let gf: f32 = FloatMath.clamp(FloatMath.sanitize(unsafe { conv.callDouble("greenComponent") } as f32, fallback: 0.43), lower: 0.0, upper: 1.0)
        let bf: f32 = FloatMath.clamp(FloatMath.sanitize(unsafe { conv.callDouble("blueComponent") } as f32, fallback: 0.90), lower: 0.0, upper: 1.0)
        let r = FloatMath.roundToInt32(rf * 255.0) as u32
        let g = FloatMath.roundToInt32(gf * 255.0) as u32
        let b = FloatMath.roundToInt32(bf * 255.0) as u32
        ((r & 0xFF) << 24) | ((g & 0xFF) << 16) | ((b & 0xFF) << 8) | 0xFF
    }

    /// Reads whether macOS `AppleInterfaceStyle` is currently set to Dark mode via `NSUserDefaults`.
    pub static fun readIsDarkMode() -> bool {
        if Target.os != .macOS { return true }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let cls: ObjCClass = ObjCRuntime.lookupClass("NSUserDefaults", image: .foundation)
        let defs: ObjCObject = unsafe { ObjCRuntime.classObjectIfSupported(cls, selector: "standardUserDefaults") }
        if defs.isNull { return true }
        let key: ObjCObject = unsafe { ObjCRuntime.nsString("AppleInterfaceStyle") }
        let val: ObjCObject = key.isValid ? unsafe { defs.send1("stringForKey:", key) } : ObjCObject.null
        val.isValid
    }

    /// Queries the macOS system body font scale relative to Apple HIG `13.0 pt` baseline (`0.85..2.0`).
    pub static fun readSystemFontScale() -> f32 {
        if Target.os != .macOS { return 1.0 }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let cls: ObjCClass = ObjCRuntime.lookupClass("NSFont", image: .appKit)
        if !cls.isValid { return 1.0 }
        let sz = unsafe { ObjCObject.fromRaw(cls.rawAddress).callDouble("systemFontSize") } as f32
        let ratio: f32 = sz > 6.0 ? (sz / 13.0) : 1.0
        FloatMath.clamp(FloatMath.sanitize(ratio, fallback: 1.0), lower: 0.85, upper: 2.0)
    }

    /// Captures all live macOS accessibility, appearance, accent, and font-scale preferences atomically.
    pub static fun readLive() -> SystemA11yPrefs {
        let dark: bool = SystemA11yPrefs.readIsDarkMode()
        SystemA11yPrefs(
            reduceTransparency: SystemA11yPrefs.workspaceFlag("accessibilityDisplayShouldReduceTransparency"),
            reduceMotion: SystemA11yPrefs.workspaceFlag("accessibilityDisplayShouldReduceMotion"),
            increaseContrast: SystemA11yPrefs.workspaceFlag("accessibilityDisplayShouldIncreaseContrast"),
            differentiateWithoutColor: SystemA11yPrefs.workspaceFlag("accessibilityDisplayShouldDifferentiateWithoutColor"),
            isDarkMode: dark,
            accentRGBA: SystemA11yPrefs.readControlAccentColor(fallback: dark ? 0x006E_E6FF : 0x0066_D6FF),
            fontScale: SystemA11yPrefs.readSystemFontScale()
        )
    }

    /// Applies these live system preferences onto a `UIEnvironment`.
    pub fun applyToEnvironment(_ base: UIEnvironment) -> UIEnvironment {
        base
            .withColorScheme(self.isDarkMode ? .dark : .light)
            .withAccessibility(
                reducedMotion: self.reduceMotion,
                reduceTransparency: self.reduceTransparency,
                increaseContrast: self.increaseContrast,
                differentiateWithoutColor: self.differentiateWithoutColor
            )
    }

    /// Resolves a WCAG 2.2 AA (or `>= 7.75:1` WCAG AAA when `increaseContrast == true`) `UITheme`
    /// respecting `reduceTransparency` (falling back Glass -> Material) and `increaseContrast`.
    pub fun resolveTheme(preferGlass: bool = true) -> UITheme {
        let matKind: u32 = (preferGlass && !self.reduceTransparency) ? ThemeMaterialKind.glass : ThemeMaterialKind.material
        UITheme.resolve(isDark: self.isDarkMode, materialKind: matKind, highContrast: self.increaseContrast)
    }

    /// Mathematically verified `>= 8.6:1` WCAG AAA High-Contrast Dark palette (delegates to `UITheme.highContrastDark()`).
    pub static fun highContrastDark() -> UITheme { UITheme.highContrastDark() }

    /// Mathematically verified `>= 7.75:1` WCAG AAA High-Contrast Light palette (delegates to `UITheme.highContrastLight()`).
    pub static fun highContrastLight() -> UITheme { UITheme.highContrastLight() }

    /// Adapts `accentRGBA` to guarantee WCAG 2.2 AA (`4.5:1`) or AAA (`7.0:1`) contrast against `surfaceRGBA`.
    pub fun safeAccent(on surfaceRGBA: u32) -> u32 {
        ContrastAdaptiveColor.ensureWCAG(
            foregroundRGBA: self.accentRGBA,
            backgroundRGBA: surfaceRGBA,
            minRatio: self.increaseContrast ? 7.0 : 4.5
        )
    }

    /// One-call resolution of an Apple `BackdropConfig` against `self.reduceTransparency` & host Glass availability.
    pub fun resolveBackdrop(_ cfg: BackdropConfig, hasLiquidGlass: bool = true) -> BackdropConfig spec { effects no_alloc, no_recursion } {
        cfg.resolvedForAccessibility(reduceTransparency: self.reduceTransparency, hasLiquidGlass: hasLiquidGlass)
    }

    /// One-call resolution of SwiftUI/Loom `SpringParameters` against `self.reduceMotion`.
    pub fun resolveSpring(_ s: SpringParameters) -> SpringParameters {
        s.resolvedForAccessibility(reduceMotion: self.reduceMotion)
    }

    /// One-call resolution of SF `SymbolTransition` against `self.reduceMotion`.
    pub fun resolveSymbolTransition(_ t: SymbolTransition) -> SymbolTransition {
        t.resolvedForAccessibility(reduceMotion: self.reduceMotion)
    }

    /// One-call resolution of an Apple `FramePacer` against `lowPower` / `proMotion` (and `self.reduceMotion` capping to calm cadence).
    pub fun resolveFramePacer(proMotion: bool = true, lowPower: bool = false) -> FramePacer {
        FramePacer.resolvedForAccessibility(lowPower: lowPower, proMotion: proMotion && !self.reduceMotion)
    }

    /// Explicit semantic status glyph for `differentiateWithoutColor` mode (WCAG 1.4.1).
    pub static fun statusGlyph(kind: u32, differentiateWithoutColor: bool) -> Str {
        if !differentiateWithoutColor { return "" }
        switch kind {
            case 1 { "[OK] " }
            case 2 { "[!] " }
            case 3 { "[X] " }
            default { "[i] " }
        }
    }
}

/// Internal observer-class registration helper for `A11yPrefsObserver`.
struct PrefsObserverImpl {
    static fun keyDirty() -> u64 { ("__al_a11y_prefs_dirty_key" as *u8) as u64 }

    static fun appKitNotif(_ symName: Str) -> ObjCObject spec { effects unsafe } {
        switch Target.os {
            case .macOS {
                let p: u64 = dlsym(0xFFFF_FFFF_FFFF_FFFE, symName as u64)
                p == 0 ? ObjCObject.null : ObjCObject.fromRaw((p as *u64)[0])
            }
            default { ObjCObject.null }
        }
    }

    static fun ensureObserverClass() -> u64 spec { effects unsafe } {
        switch Target.os {
            case .macOS {
                let existing: ObjCClass = ObjCRuntime.lookupClass("ALA11yPrefsObserver", image: .any)
                if existing.isValid { return existing.rawAddress }
                let nsObj: ObjCClass = ObjCRuntime.lookupClass("NSObject", image: .any)
                if !nsObj.isValid { return 0 }
                let cls: u64 = objc_allocateClassPair(nsObj.rawAddress, "ALA11yPrefsObserver", 0)
                if cls == 0 { return 0 }
                let _ok: bool = class_addMethod(cls, ObjCRuntime.selector("alPrefsDidChange:"), alA11yPrefsNotify as u64, "v@:@")
                objc_registerClassPair(cls)
                cls
            }
            default { 0 }
        }
    }
}

/// Linear live macOS `NSWorkspace` / `NSNotificationCenter` observer (`0.0%` idle CPU, `0` leaks).
pub linear struct A11yPrefsObserver: Releasable {
    let observerObj: ObjCObject
    let dirtySlot: u64

    /// Installs live observers for `NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification` & `NSSystemColorsDidChangeNotification`.
    pub init() {
        let slot: u64 = unsafe { allocateZeroed(2, stride: 8) }
        var obs = ObjCObject.null
        if Target.os == .macOS && slot != 0 {
            let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
            let cls: u64 = unsafe { PrefsObserverImpl.ensureObserverClass() }
            if cls != 0 {
                obs = unsafe { ObjCClass.fromRaw(cls).allocInit() }
                let numCls: ObjCClass = ObjCRuntime.lookupClass("NSNumber", image: .foundation)
                let boxed: ObjCObject = numCls.isValid ? unsafe { numCls.send1UInt("numberWithUnsignedLongLong:", slot) } : ObjCObject.null
                if obs.isValid && boxed.isValid {
                    switch Target.os {
                        case .macOS { unsafe { objc_setAssociatedObject(obs.rawAddress, PrefsObserverImpl.keyDirty(), boxed.rawAddress, 1) } }
                        default {}
                    }
                    let sel: u64 = unsafe { ObjCRuntime.selector("alPrefsDidChange:") }
                    let wsCls: ObjCClass = ObjCRuntime.lookupClass("NSWorkspace", image: .appKit)
                    let ws: ObjCObject = unsafe { ObjCRuntime.classObjectIfSupported(wsCls, selector: "sharedWorkspace") }
                    let wsNc: ObjCObject = ws.isValid ? unsafe { ws.send0("notificationCenter") } : ObjCObject.null
                    let dispNotif: ObjCObject = unsafe { PrefsObserverImpl.appKitNotif("NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification") }
                    if wsNc.isValid && dispNotif.isValid {
                        let _r1: ObjCObject = unsafe { wsNc.send4UInt("addObserver:selector:name:object:", obs.rawAddress, sel, dispNotif.rawAddress, 0) }
                    }
                    let ncCls: ObjCClass = ObjCRuntime.lookupClass("NSNotificationCenter", image: .foundation)
                    let defNc: ObjCObject = unsafe { ObjCRuntime.classObjectIfSupported(ncCls, selector: "defaultCenter") }
                    let colNotif: ObjCObject = unsafe { PrefsObserverImpl.appKitNotif("NSSystemColorsDidChangeNotification") }
                    if defNc.isValid && colNotif.isValid {
                        let _r2: ObjCObject = unsafe { defNc.send4UInt("addObserver:selector:name:object:", obs.rawAddress, sel, colNotif.rawAddress, 0) }
                    }
                }
            }
        }
        Self(observerObj: obs, dirtySlot: slot)
    }

    /// Returns `true` and clears the dirty flag when macOS system accessibility/color settings changed.
    pub fun consumeChanged() -> bool {
        if self.dirtySlot == 0 { return false }
        unsafe {
            var sp: *u64 = self.dirtySlot
            let changed: bool = sp[0] != 0
            if changed { sp[0] = 0 }
            changed
        }
    }

    /// Unregisters all `NSNotificationCenter` observers and releases storage cleanly (`0` leaks).
    pub consuming fun release() {
        if Target.os == .macOS && self.observerObj.isValid {
            let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
            let wsCls: ObjCClass = ObjCRuntime.lookupClass("NSWorkspace", image: .appKit)
            let ws: ObjCObject = unsafe { ObjCRuntime.classObjectIfSupported(wsCls, selector: "sharedWorkspace") }
            let wsNc: ObjCObject = ws.isValid ? unsafe { ws.send0("notificationCenter") } : ObjCObject.null
            if wsNc.isValid { unsafe { wsNc.callVoidObject("removeObserver:", self.observerObj) } }
            let ncCls: ObjCClass = ObjCRuntime.lookupClass("NSNotificationCenter", image: .foundation)
            let defNc: ObjCObject = unsafe { ObjCRuntime.classObjectIfSupported(ncCls, selector: "defaultCenter") }
            if defNc.isValid { unsafe { defNc.callVoidObject("removeObserver:", self.observerObj) } }
            switch Target.os {
                case .macOS {
                    unsafe {
                        objc_setAssociatedObject(self.observerObj.rawAddress, PrefsObserverImpl.keyDirty(), 0, 1)
                        self.observerObj.releaseObject()
                    }
                }
                default {}
            }
        }
        if self.dirtySlot != 0 { unsafe { UnsafeRawBuffer.free(self.dirtySlot) } }
    }
}

/// Internal Objective-C IMP callback for `-[ALA11yPrefsObserver alPrefsDidChange:]`.
@export("C")
pub fun alA11yPrefsNotify(_ selfObj: u64, _ sel: u64, _ notif: u64) {
    let _u: u64 = sel ^ notif
    if selfObj == 0 { return }
    switch Target.os {
        case .macOS {
            let boxed: ObjCObject = unsafe { ObjCObject.fromRaw(objc_getAssociatedObject(selfObj, PrefsObserverImpl.keyDirty())) }
            if boxed.isNull { return }
            let slot: u64 = unsafe { boxed.callUInt64("unsignedLongLongValue") }
            if slot != 0 {
                unsafe {
                    var sp: *u64 = slot
                    sp[0] = 1
                }
            }
            let _w: bool = NativeWindow.postWakeupEvent()
        }
        default {}
    }
}

suite "SystemA11yPrefs live read & observer lifecycle" {
    test "readLive returns valid scale/accent and observer releases cleanly" {
        let p: SystemA11yPrefs = SystemA11yPrefs.readLive()
        expect(p.fontScale >= 0.85 && p.fontScale <= 2.0 && p.accentRGBA != 0)
        let hcD: UITheme = SystemA11yPrefs.highContrastDark()
        let hcL: UITheme = SystemA11yPrefs.highContrastLight()
        expect(hcD.isDark && !hcL.isDark && hcD.accentText == 0x0000_00FF && hcL.accentText == 0xFFFF_FFFF)
        let obs = A11yPrefsObserver()
        expect(!obs.consumeChanged())
        obs.release()
    }
}
