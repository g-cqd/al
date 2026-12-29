/// Native macOS Apple Material & Liquid Glass Host (`al.std.ui.window.window_backdrop`, `BSOTA-52A`).
///
/// Built on `al.std.platform.objc.objc_runtime` (`Abysm`-grade image-verified class lookup, signature-verified
/// macOS 26 `NSGlassEffectView` setters, and linear `AutoreleaseScope`):
/// - Hosts the Metal canvas inside **`NSGlassEffectView.contentView = metalHostView`** per Apple WWDC25-310
///   (never behind content as a sibling view in `NSThemeFrame`).
/// - Uses **`NSVisualEffectView`** with `.behindWindow` (`0`) and `.followsWindowActiveState` (`0`) on macOS 15
///   or `.appleMaterial` mode, with zero private `CGSSetWindowBackgroundBlurRadius` calls for Apple materials.
/// - Honors live macOS Reduce Transparency (`accessibilityDisplayShouldReduceTransparency`) automatically.
///
/// ```al
/// let host = WindowBackdropHost()
/// unsafe { host.apply(WindowStyle.opaque(rgba: 0x1122_33FF), nsWindow: 0) }
/// let ok: bool = host.slots != 0
/// host.release()
/// ok
/// ```
proven mod al.std.ui.window.window_backdrop

use al.std.graphics.render.render
use al.std.graphics.render.window_style
use al.std.math.float_math
use al.std.platform.objc.objc_object
use al.std.platform.objc.objc_runtime

@target(darwin)
extern "C" {
    fun CGColorCreateSRGB(_ r: f64, _ g: f64, _ b: f64, _ a: f64) -> u64
    fun CGColorRelease(_ color: u64)
    fun CGSMainConnectionID() -> u32
    fun CGSSetWindowBackgroundBlurRadius(_ conn: u32, _ wid: u32, _ radius: i32) -> i32
}

/// User- and app-selectable native Apple window surface material (`BSOTA-52A`).
pub enum WindowMaterialMode: u8, Equatable, Sendable {
    /// Automatic Apple-best: macOS 26+ Liquid Glass, Standard Apple Material on macOS 15, Opaque under Reduce Transparency.
    case automatic = 0
    /// macOS 26+ Apple Liquid Glass (`NSGlassEffectView`), falling back to Apple Material on macOS 15 and Opaque under Reduce Transparency.
    case liquidGlass = 1
    /// Classic native macOS vibrancy (`NSVisualEffectView` `.behindWindow`), falling back to Opaque under Reduce Transparency.
    case appleMaterial = 2
    /// Solid opaque high-contrast surface (zero transparency, zero WindowServer blur passes).
    case opaque = 3

    /// Resolves `self` against host capabilities (`hasLiquidGlass` on macOS 26+) and live `reduceTransparency`.
    pub fun resolved(hasLiquidGlass: bool, reduceTransparency: bool) -> WindowMaterialMode
    spec { effects no_alloc, no_recursion } {
        if reduceTransparency || self == WindowMaterialMode.opaque { return WindowMaterialMode.opaque }
        if self == WindowMaterialMode.appleMaterial { return WindowMaterialMode.appleMaterial }
        hasLiquidGlass ? WindowMaterialMode.liquidGlass : WindowMaterialMode.appleMaterial
    }

    /// Builds a `WindowStyle` for `self` respecting macOS 26 Glass availability and live Reduce Transparency.
    pub fun toWindowStyle(
        hasLiquidGlass: bool, reduceTransparency: bool,
        clearGlass: bool = false, tintRGBA: u32 = 0, opaqueRGBA: u32 = 0x1013_1CFF
    ) -> WindowStyle {
        let eff: WindowMaterialMode = self.resolved(hasLiquidGlass: hasLiquidGlass, reduceTransparency: reduceTransparency)
        if eff == WindowMaterialMode.liquidGlass { return WindowStyle.liquidGlass(clear: clearGlass, tintRGBA: tintRGBA) }
        if eff == WindowMaterialMode.appleMaterial { return WindowStyle.material(MaterialThickness.regular, tintRGBA: tintRGBA) }
        WindowStyle.opaque(rgba: opaqueRGBA)
    }
}

/// Semantic Apple macOS 26 backdrop preset configuration (`0` heap allocs, cross-platform testable).
pub struct BackdropConfig: Equatable, Sendable {
    /// Selected native surface mode (`.automatic`, `.liquidGlass`, `.appleMaterial`, `.opaque`).
    pub let mode: WindowMaterialMode
    /// System vibrancy thickness (`MaterialThickness.*`, used for `.appleMaterial`).
    pub let thickness: u32
    /// Uses macOS 26 Clear Glass variant when `true` and `mode == .liquidGlass`.
    pub let clearGlass: bool
    /// Optional RGBA8 glass/material tint (`0` = untinted system surface).
    pub let tintRGBA: u32
    /// Crisp opaque fallback RGBA8 used under macOS Reduce Transparency or `.opaque`.
    pub let opaqueRGBA: u32

    /// macOS 26 Liquid Glass preset (`.regular` or `.clear`, gracefully degrading on macOS 15 / Reduce Transparency).
    pub static fun liquidGlass(clear: bool = false, tintRGBA: u32 = 0, opaqueRGBA: u32 = 0x1013_1CFF) -> BackdropConfig spec { effects no_alloc, no_recursion } {
        BackdropConfig(mode: WindowMaterialMode.liquidGlass, thickness: MaterialThickness.regular, clearGlass: clear, tintRGBA: tintRGBA, opaqueRGBA: opaqueRGBA)
    }

    /// macOS HUD vibrancy material preset (`MaterialThickness.ultraThin` / `hudWindow`).
    pub static fun hudMaterial(tintRGBA: u32 = 0, opaqueRGBA: u32 = 0x1417_20FF) -> BackdropConfig spec { effects no_alloc, no_recursion } {
        BackdropConfig(mode: WindowMaterialMode.appleMaterial, thickness: MaterialThickness.ultraThin, clearGlass: false, tintRGBA: tintRGBA, opaqueRGBA: opaqueRGBA)
    }

    /// macOS Sidebar vibrancy material preset (`MaterialThickness.sidebar`).
    pub static fun sidebarMaterial(tintRGBA: u32 = 0, opaqueRGBA: u32 = 0x1619_22FF) -> BackdropConfig spec { effects no_alloc, no_recursion } {
        BackdropConfig(mode: WindowMaterialMode.appleMaterial, thickness: MaterialThickness.sidebar, clearGlass: false, tintRGBA: tintRGBA, opaqueRGBA: opaqueRGBA)
    }

    /// Solid opaque high-contrast surface preset (zero WindowServer blur passes).
    pub static fun opaque(rgba: u32 = 0x1013_1CFF) -> BackdropConfig spec { effects no_alloc, no_recursion } {
        BackdropConfig(mode: WindowMaterialMode.opaque, thickness: MaterialThickness.regular, clearGlass: false, tintRGBA: rgba, opaqueRGBA: rgba)
    }

    /// Degrades translucent glass/material presets to a crisp opaque surface when `reduceTransparency` is enabled.
    pub fun resolvedForAccessibility(reduceTransparency: bool, hasLiquidGlass: bool = true) -> BackdropConfig spec { effects no_alloc, no_recursion } {
        let effMode: WindowMaterialMode = self.mode.resolved(hasLiquidGlass: hasLiquidGlass, reduceTransparency: reduceTransparency)
        if effMode == WindowMaterialMode.opaque {
            return BackdropConfig(mode: WindowMaterialMode.opaque, thickness: self.thickness, clearGlass: false, tintRGBA: self.opaqueRGBA, opaqueRGBA: self.opaqueRGBA)
        }
        BackdropConfig(mode: effMode, thickness: self.thickness, clearGlass: effMode == WindowMaterialMode.liquidGlass && self.clearGlass, tintRGBA: self.tintRGBA, opaqueRGBA: self.opaqueRGBA)
    }

    /// Converts this `BackdropConfig` into a concrete `WindowStyle` ready for `WindowBackdropHost.apply`.
    pub fun toWindowStyle(reduceTransparency: bool = false, hasLiquidGlass: bool = true) -> WindowStyle {
        let eff: BackdropConfig = self.resolvedForAccessibility(reduceTransparency: reduceTransparency, hasLiquidGlass: hasLiquidGlass)
        if eff.mode == WindowMaterialMode.liquidGlass { return WindowStyle.liquidGlass(clear: eff.clearGlass, tintRGBA: eff.tintRGBA) }
        if eff.mode == WindowMaterialMode.appleMaterial { return WindowStyle.material(eff.thickness, tintRGBA: eff.tintRGBA) }
        WindowStyle.opaque(rgba: eff.opaqueRGBA)
    }
}

/// Linear handle managing native macOS `NSGlassEffectView` / `NSVisualEffectView` hosting for any `NSWindow`.
pub linear struct WindowBackdropHost {
    let slots: u64

    /// Allocates an empty backdrop tracker (`slots`: `0=backdropView, 1=tintView, 2=metalHostView, 3=nsWindow`).
    pub init() {
        Self(slots: unsafe { allocateZeroed(4, stride: 8) })
    }

    /// Reconstitutes a `WindowBackdropHost` handle from a raw slot pointer stored in `NativeWindow.scratch`.
    pub static fun fromRawSlots(_ rawSlots: u64) -> WindowBackdropHost {
        Self(slots: rawSlots)
    }

    /// Consumes `self` and transfers raw slot pointer ownership to the caller (paired with `fromRawSlots` + `release`).
    pub consuming fun intoRawSlots() -> u64 {
        self.slots
    }

    /// Returns `true` when running on macOS 26+ with verified AppKit `NSGlassEffectView` support.
    pub static fun hasNativeLiquidGlass() -> bool {
        switch Target.os {
            case .macOS { ObjCRuntime.lookupClass("NSGlassEffectView", image: .appKit).isValid }
            default { false }
        }
    }

    /// Queries live macOS System Settings -> Accessibility -> Reduce Transparency (`false` on non-macOS).
    pub static fun isReduceTransparencyEnabled() -> bool {
        switch Target.os {
            case .macOS {
                let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
                let cls: ObjCClass = ObjCRuntime.lookupClass("NSWorkspace", image: .appKit)
                let ws: ObjCObject = unsafe { ObjCRuntime.classObjectIfSupported(cls, selector: "sharedWorkspace") }
                unsafe { ws.callBool("accessibilityDisplayShouldReduceTransparency") }
            }
            default { false }
        }
    }

    private fun detachHostedContent() spec { effects unsafe } {
        if self.slots == 0 { return }
        var sp: *u64 = self.slots
        let bd: ObjCObject = ObjCObject.fromRaw(sp[0])
        let tint: ObjCObject = ObjCObject.fromRaw(sp[1])
        let hostView: ObjCObject = ObjCObject.fromRaw(sp[2])
        let win: ObjCObject = ObjCObject.fromRaw(sp[3])
        if tint.isValid {
            tint.callVoid("removeFromSuperview")
            tint.releaseObject()
            sp[1] = 0
        }
        if bd.isValid {
            let _clr: bool = ObjCRuntime.setObjectIfSupported(bd, selector: "setContentView:", value: ObjCObject.null)
            if hostView.isValid {
                hostView.callVoid("removeFromSuperview")
                if win.isValid { win.callVoidObject("setContentView:", hostView) }
            }
            bd.callVoid("removeFromSuperview")
            bd.releaseObject()
            sp[0] = 0
        }
    }

    /// Removes any installed backdrop views, restores the original Metal content view, and frees tracker storage.
    pub consuming fun release() {
        if self.slots != 0 {
            unsafe {
                self.detachHostedContent()
                var sp: *u64 = self.slots
                ObjCObject.fromRaw(sp[2]).releaseObject()
                sp[2] = 0
                sp[3] = 0
                UnsafeRawBuffer.free(self.slots)
            }
        }
    }

    private static fun makeCGColor(_ rgba: u32) -> u64 spec { effects unsafe } {
        switch Target.os {
            case .macOS, .iOS {
                let r: f64 = (((rgba >> 24) & 255) as f64) / 255.0
                let g: f64 = (((rgba >> 16) & 255) as f64) / 255.0
                let b: f64 = (((rgba >> 8) & 255) as f64) / 255.0
                let a: f64 = ((rgba & 255) as f64) / 255.0
                CGColorCreateSRGB(r, g, b, a)
            }
            default { 0 }
        }
    }

    private static fun makeNSColor(_ rgba: u32) -> ObjCObject spec { effects unsafe } {
        switch Target.os {
            case .macOS, .iOS {
                let cg: u64 = WindowBackdropHost.makeCGColor(rgba)
                if cg == 0 { return ObjCObject.null }
                let cls: ObjCClass = ObjCRuntime.lookupClass("NSColor", image: .appKit)
                let col: ObjCObject = cls.send1UInt("colorWithCGColor:", cg)
                CGColorRelease(cg)
                col
            }
            default { ObjCObject.null }
        }
    }

    private static fun allocAppKitView(_ className: Str, w: f64, h: f64) -> ObjCObject {
        let cls: ObjCClass = ObjCRuntime.lookupClass(className, image: .appKit)
        let v: ObjCObject = unsafe { cls.allocInit() }
        if v.isNull { return ObjCObject.null }
        unsafe { v.callVoidRect("setFrame:", 0.0, 0.0, w, h) }
        unsafe { v.callVoidUInt("setAutoresizingMask:", 18) }
        v
    }

    private static fun makeVisualEffectView(thickness: u32, w: f64, h: f64) -> ObjCObject {
        let v: ObjCObject = WindowBackdropHost.allocAppKitView("NSVisualEffectView", w: w, h: h)
        if v.isNull { return ObjCObject.null }
        let _m: bool = unsafe { ObjCRuntime.setUIntIfSupported(v, selector: "setMaterial:", value: thickness as u64) }
        let _b: bool = unsafe { ObjCRuntime.setUIntIfSupported(v, selector: "setBlendingMode:", value: 0) }
        // NSVisualEffectStateFollowsWindowActiveState (0) — dims unfocused windows natively like macOS apps!
        let _s: bool = unsafe { ObjCRuntime.setUIntIfSupported(v, selector: "setState:", value: 0) }
        v
    }

    private static fun makeGlassEffectView(clear: bool, tintRGBA: u32, w: f64, h: f64) -> ObjCObject spec { effects unsafe } {
        let v: ObjCObject = WindowBackdropHost.allocAppKitView("NSGlassEffectView", w: w, h: h)
        if v.isNull { return WindowBackdropHost.makeVisualEffectView(thickness: MaterialThickness.regular, w: w, h: h) }
        let _st: bool = ObjCRuntime.setUIntIfSupported(v, selector: "setStyle:", value: clear ? 1 : 0)
        if (tintRGBA & 255) > 0 {
            let col: ObjCObject = WindowBackdropHost.makeNSColor(tintRGBA)
            if col.isValid { let _t: bool = ObjCRuntime.setObjectIfSupported(v, selector: "setTintColor:", value: col) }
        }
        v
    }

    private static fun makeTintView(tintRGBA: u32, w: f64, h: f64) -> ObjCObject spec { effects unsafe } {
        switch Target.os {
            case .macOS, .iOS {
                if (tintRGBA & 255) == 0 { return ObjCObject.null }
                let view: ObjCObject = WindowBackdropHost.allocAppKitView("NSView", w: w, h: h)
                if view.isNull { return ObjCObject.null }
                view.callVoidUInt("setWantsLayer:", 1)
                let layer: ObjCObject = view.send0("layer")
                let cg: u64 = WindowBackdropHost.makeCGColor(tintRGBA)
                if layer.isValid && cg != 0 { layer.callVoidUInt("setBackgroundColor:", cg) }
                if cg != 0 { CGColorRelease(cg) }
                view
            }
            default { ObjCObject.null }
        }
    }

    private static fun setLegacyTranslucentBlur(win: ObjCObject, radius: f32) spec { effects unsafe } {
        switch Target.os {
            case .macOS, .iOS {
                let winNum: u64 = win.callUInt64("windowNumber")
                if winNum == 0 || winNum > 0xFFFF_FFFF { return }
                let r: i32 = FloatMath.roundToInt32(FloatMath.clamp(FloatMath.sanitize(radius, fallback: 0.0), lower: 0.0, upper: 100.0))
                let _rc: i32 = CGSSetWindowBackgroundBlurRadius(CGSMainConnectionID(), winNum as u32, r)
            }
            default {}
        }
    }

    private fun resolveMetalHostView(win: ObjCObject, explicitMetalView: u64) -> ObjCObject spec { effects unsafe } {
        var sp: *u64 = self.slots
        if sp[2] != 0 { return ObjCObject.fromRaw(sp[2]) }
        let v: ObjCObject = explicitMetalView != 0 ? ObjCObject.fromRaw(explicitMetalView) : win.send0("contentView")
        if v.isValid {
            let _ret: ObjCObject = v.retainObject()
            sp[2] = v.rawAddress
        }
        v
    }

    /// Hosts `metalView` inside `NSGlassEffectView.contentView` (WWDC25-310) or `NSVisualEffectView` subview.
    private fun mountMaterialHierarchy(_ style: WindowStyle, win: ObjCObject, metalView: ObjCObject) spec { effects unsafe } {
        if metalView.isNull { return }
        var rect = Span<f64>(stack: 4)
        metalView.callRect("bounds", scratch: rect.rawPtr as u64)
        let bw: f64 = rect[2] > 1.0 ? rect[2] : 800.0
        let bh: f64 = rect[3] > 1.0 ? rect[3] : 600.0
        let isGlass: bool = style.kind == WindowMaterialKind.liquidGlass
        let baseView: ObjCObject = isGlass
            ? WindowBackdropHost.makeGlassEffectView(clear: style.clearGlass, tintRGBA: style.tintRGBA, w: bw, h: bh)
            : WindowBackdropHost.makeVisualEffectView(thickness: style.thickness, w: bw, h: bh)
        if baseView.isNull { return }
        metalView.callVoid("removeFromSuperview")
        metalView.callVoidRect("setFrame:", 0.0, 0.0, bw, bh)
        metalView.callVoidUInt("setAutoresizingMask:", 18)
        let hostedViaProp: bool = isGlass && ObjCRuntime.setObjectIfSupported(baseView, selector: "setContentView:", value: metalView)
        if !hostedViaProp {
            if style.kind == WindowMaterialKind.systemMaterial && (style.tintRGBA & 255) > 0 {
                let tint: ObjCObject = WindowBackdropHost.makeTintView(tintRGBA: style.tintRGBA, w: bw, h: bh)
                if tint.isValid {
                    baseView.callVoidObject("addSubview:", tint)
                    var spT: *u64 = self.slots
                    spT[1] = tint.rawAddress
                }
            }
            baseView.callVoidObject("addSubview:", metalView)
        }
        win.callVoidObject("setContentView:", baseView)
        var sp: *u64 = self.slots
        sp[0] = baseView.rawAddress
    }

    /// Applies `style` to live macOS `nsWindow` using Apple-sanctioned `NSGlassEffectView.contentView` / `NSVisualEffectView` hosting.
    pub fun apply(_ style: WindowStyle, nsWindow: u64, contentLayer: u64 = 0, metalView: u64 = 0) spec { effects unsafe } {
        let win: ObjCObject = ObjCObject.fromRaw(nsWindow)
        if self.slots == 0 || win.isNull { return }
        let _pool: AutoreleaseScope = AutoreleaseScope.push()
        var sp: *u64 = self.slots
        sp[3] = nsWindow
        let hostView: ObjCObject = self.resolveMetalHostView(win: win, explicitMetalView: metalView)
        self.detachHostedContent()
        let opaque: bool = style.isOpaque
        win.callVoidUInt("setOpaque:", opaque ? 1 : 0)
        let layer: ObjCObject = ObjCObject.fromRaw(contentLayer)
        if layer.isValid { layer.callVoidUInt("setOpaque:", opaque ? 1 : 0) }
        self.applyBackgroundAndHierarchy(style, win: win, hostView: hostView, opaque: opaque)
        win.callVoid("invalidateShadow")
    }

    private fun applyBackgroundAndHierarchy(_ style: WindowStyle, win: ObjCObject, hostView: ObjCObject, opaque: bool) spec { effects unsafe } {
        let colorCls: ObjCClass = ObjCRuntime.lookupClass("NSColor", image: .appKit)
        let bgColor: ObjCObject = opaque
            ? WindowBackdropHost.makeNSColor(style.tintRGBA)
            : ObjCRuntime.classObjectIfSupported(colorCls, selector: "clearColor")
        if bgColor.isValid { win.callVoidObject("setBackgroundColor:", bgColor) }
        if opaque { return }
        if style.kind == WindowMaterialKind.liquidGlass || style.kind == WindowMaterialKind.systemMaterial {
            self.mountMaterialHierarchy(style, win: win, metalView: hostView)
            return
        }
        if style.kind == WindowMaterialKind.translucentColor && style.blurRadius > 0.0 {
            WindowBackdropHost.setLegacyTranslucentBlur(win: win, radius: style.blurRadius)
        }
        if style.kind == WindowMaterialKind.translucentColor && hostView.isValid {
            self.mountTranslucentTint(tintRGBA: style.tintRGBA, hostView: hostView)
        }
    }

    private fun mountTranslucentTint(tintRGBA: u32, hostView: ObjCObject) spec { effects unsafe } {
        let tint: ObjCObject = WindowBackdropHost.makeTintView(tintRGBA: tintRGBA, w: 800.0, h: 600.0)
        let frameView: ObjCObject = hostView.send0("superview")
        if tint.isValid && frameView.isValid {
            frameView.callVoid3("addSubview:positioned:relativeTo:", tint, 0xFFFF_FFFF_FFFF_FFFF, hostView)
            var sp: *u64 = self.slots
            sp[1] = tint.rawAddress
        }
    }

    /// Resolves `mode` against macOS 26 Liquid Glass availability & live Reduce Transparency, applies it, and returns effective mode.
    pub fun applyMode(
        _ mode: WindowMaterialMode, nsWindow: u64, contentLayer: u64 = 0, metalView: u64 = 0,
        clearGlass: bool = false, tintRGBA: u32 = 0, opaqueRGBA: u32 = 0x1013_1CFF
    ) -> WindowMaterialMode spec { effects unsafe } {
        let hasGlass: bool = WindowBackdropHost.hasNativeLiquidGlass()
        let reduceTr: bool = WindowBackdropHost.isReduceTransparencyEnabled()
        let eff: WindowMaterialMode = mode.resolved(hasLiquidGlass: hasGlass, reduceTransparency: reduceTr)
        let style: WindowStyle = eff.toWindowStyle(
            hasLiquidGlass: hasGlass, reduceTransparency: reduceTr,
            clearGlass: clearGlass, tintRGBA: tintRGBA, opaqueRGBA: opaqueRGBA
        )
        self.apply(style, nsWindow: nsWindow, contentLayer: contentLayer, metalView: metalView)
        eff
    }
}

suite "WindowBackdropHost null-window fail-closed safety & material mode resolution" {
    test "apply and applyMode on nsWindow == 0 are safe no-ops and release cleans up with 0 leaks" {
        let host = WindowBackdropHost()
        defer { host.release() }
        unsafe { host.apply(WindowStyle.opaque(rgba: 0x1122_33FF), nsWindow: 0) }
        let m: WindowMaterialMode = unsafe { host.applyMode(WindowMaterialMode.opaque, nsWindow: 0) }
        expect(host.slots != 0 && m == WindowMaterialMode.opaque)
    }
}
