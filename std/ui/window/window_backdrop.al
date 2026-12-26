/// Native macOS Window Backdrop & Hardware WindowServer Blur Host (`al.std.ui.window.window_backdrop`) —
/// built on `al.std.platform.objc.objc_runtime` (`Abysm`-grade image-verified class lookup, signature-verified
/// macOS 26 `NSGlassEffectView` setters, and linear `AutoreleaseScope`).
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

target(darwin) native fun CGColorCreateSRGB(_ r: f64, _ g: f64, _ b: f64, _ a: f64) -> u64
target(darwin) native fun CGColorRelease(_ color: u64)
target(darwin) native fun CGSMainConnectionID() -> u32
target(darwin) native fun CGSSetWindowBackgroundBlurRadius(_ conn: u32, _ wid: u32, _ radius: i32) -> i32

/// Linear handle tracking installed macOS behind-window backdrop subviews (`NSVisualEffectView` /
/// `NSGlassEffectView` / tint overlay) + hardware WindowServer blur radius for any `NSWindow`.
pub linear struct WindowBackdropHost {
    let slots: u64

    /// Allocates an empty backdrop tracker (`slots`: `0=backdropView, 1=tintView`).
    pub init() {
        Self(slots: unsafe { allocateZeroed(4, stride: 8) })
    }

    private fun removeInstalled() spec { effects unsafe } {
        if self.slots == 0 {
            return
        }
        var sp: *u64 = self.slots
        for i in 0..2 {
            let v = ObjCObject.fromRaw(sp[i])
            if v.isValid {
                v.callVoid("removeFromSuperview")
                v.releaseObject()
                sp[i] = 0
            }
        }
    }

    /// Removes any installed backdrop views and releases tracking storage.
    pub consuming fun release() {
        if self.slots != 0 {
            unsafe { self.removeInstalled() }
            unsafe { UnsafeRawBuffer.free(self.slots) }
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
        if v.isNull {
            return ObjCObject.null
        }
        unsafe { v.callVoidRect("setFrame:", 0.0, 0.0, w, h) }
        unsafe { v.callVoidUInt("setAutoresizingMask:", 18) }
        v
    }

    private static fun makeVisualEffectView(thickness: u32, w: f64, h: f64) -> ObjCObject {
        let v: ObjCObject = WindowBackdropHost.allocAppKitView("NSVisualEffectView", w: w, h: h)
        if v.isNull {
            return ObjCObject.null
        }
        let _m: bool = unsafe { ObjCRuntime.setUIntIfSupported(v, selector: "setMaterial:", value: thickness as u64) }
        let _b: bool = unsafe { ObjCRuntime.setUIntIfSupported(v, selector: "setBlendingMode:", value: 0) }
        let _s: bool = unsafe { ObjCRuntime.setUIntIfSupported(v, selector: "setState:", value: 1) }
        v
    }

    private static fun makeGlassEffectView(clear: bool, tintRGBA: u32, w: f64, h: f64) -> ObjCObject spec { effects unsafe } {
        let v: ObjCObject = WindowBackdropHost.allocAppKitView("NSGlassEffectView", w: w, h: h)
        if v.isNull {
            return WindowBackdropHost.makeVisualEffectView(thickness: MaterialThickness.ultraThin, w: w, h: h)
        }
        let _st: bool = ObjCRuntime.setUIntIfSupported(v, selector: "setStyle:", value: clear ? 1 : 0)
        if (tintRGBA & 255) > 0 {
            let col: ObjCObject = WindowBackdropHost.makeNSColor(tintRGBA)
            if col.isValid {
                let _t: bool = ObjCRuntime.setObjectIfSupported(v, selector: "setTintColor:", value: col)
            }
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

    private fun attachBelow(slot: u64, view: ObjCObject, frameView: ObjCObject, content: ObjCObject) spec { effects unsafe } {
        if view.isNull {
            return
        }
        frameView.callVoid3("addSubview:positioned:relativeTo:", view, 0xFFFF_FFFF_FFFF_FFFF, content)
        var sp: *u64 = self.slots
        sp[slot] = view.rawAddress
    }

    private static fun setHardwareWindowBlur(win: ObjCObject, radius: f32) spec { effects unsafe } {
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

    private fun installBackdropViews(_ style: WindowStyle, frameView: ObjCObject, content: ObjCObject, bw: f64, bh: f64) spec { effects unsafe } {
        var baseView = ObjCObject.null
        if style.kind == WindowMaterialKind.systemMaterial {
            baseView = WindowBackdropHost.makeVisualEffectView(thickness: style.thickness, w: bw, h: bh)
        } else if style.kind == WindowMaterialKind.liquidGlass {
            baseView = WindowBackdropHost.makeGlassEffectView(clear: style.clearGlass, tintRGBA: style.tintRGBA, w: bw, h: bh)
        }
        self.attachBelow(slot: 0, view: baseView, frameView: frameView, content: content)
        if style.kind != WindowMaterialKind.liquidGlass && style.kind != WindowMaterialKind.opaque {
            let tint: ObjCObject = WindowBackdropHost.makeTintView(tintRGBA: style.tintRGBA, w: bw, h: bh)
            self.attachBelow(slot: 1, view: tint, frameView: frameView, content: content)
        }
    }

    private fun installIfTransparent(_ style: WindowStyle, content: ObjCObject) spec { effects unsafe } {
        let frameView: ObjCObject = content.send0("superview")
        if frameView.isNull {
            return
        }
        let rectScratch: u64 = allocateZeroed(4, stride: 8)
        defer {
            UnsafeRawBuffer.free(rectScratch)
        }
        frameView.callRect("bounds", scratch: rectScratch)
        let rf: *f64 = rectScratch
        self.installBackdropViews(
            style,
            frameView: frameView,
            content: content,
            bw: rf[2],
            bh: rf[3]
        )
    }

    /// Applies `style` to live macOS `nsWindow` using native WindowServer hardware blur & materials.
    pub fun apply(_ style: WindowStyle, nsWindow: u64, contentLayer: u64 = 0) spec { effects unsafe } {
        let win = ObjCObject.fromRaw(nsWindow)
        if self.slots == 0 || win.isNull {
            return
        }
        let _pool = AutoreleaseScope.push()
        self.removeInstalled()
        let content: ObjCObject = win.send0("contentView")
        let opaque: bool = style.isOpaque
        win.callVoidUInt("setOpaque:", opaque ? 1 : 0)
        let layer = ObjCObject.fromRaw(contentLayer)
        if layer.isValid {
            layer.callVoidUInt("setOpaque:", opaque ? 1 : 0)
        }
        let colorCls: ObjCClass = ObjCRuntime.lookupClass("NSColor", image: .appKit)
        let bgColor: ObjCObject = opaque
        ? WindowBackdropHost.makeNSColor(style.tintRGBA)
        : ObjCRuntime.classObjectIfSupported(colorCls, selector: "clearColor")
        if bgColor.isValid {
            win.callVoidObject("setBackgroundColor:", bgColor)
        }
        WindowBackdropHost.setHardwareWindowBlur(win: win, radius: opaque ? (0.0 as f32) : style.blurRadius)
        if !opaque {
            self.installIfTransparent(style, content: content)
        }
        win.callVoid("invalidateShadow")
    }
}

suite "WindowBackdropHost null-window fail-closed safety" {
    test "apply on nsWindow == 0 is a safe no-op and release cleans up cleanly" {
        let host = WindowBackdropHost()
        defer {
            host.release()
        }
        unsafe { host.apply(WindowStyle.opaque(rgba: 0x1122_33FF), nsWindow: 0) }
        expect(host.slots != 0)
    }
}
