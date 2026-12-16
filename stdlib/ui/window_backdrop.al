/// Native macOS Window Backdrop & Hardware WindowServer Blur Host (`al.std.ui.window_backdrop`) —
/// sidesteps slow `CABackdropLayer`/`CAFilter` captures by using ONLY zero-overhead WindowServer primitives:
/// - `NSVisualEffectView` (`.behindWindow`, `ultraThin..ultraThick`),
/// - macOS 26 `NSGlassEffectView` Liquid Glass (`.regular` / `.clear`),
/// - Direct CoreGraphics WindowServer blur (`CGSSetWindowBackgroundBlurRadius`, 0..100pt, 0ms app overhead!).
mod al.std.ui.window_backdrop

use al.std.ui.float_math
use al.std.ui.render
use al.std.ui.window_style

native fun CGColorCreateSRGB(_ r: f64, _ g: f64, _ b: f64, _ a: f64) -> u64
native fun CGColorRelease(_ color: u64) -> void
native fun CGSMainConnectionID() -> u32
native fun CGSSetWindowBackgroundBlurRadius(_ conn: u32, _ wid: u32, _ radius: i32) -> i32

/// Linear handle tracking installed macOS behind-window backdrop subviews (`NSVisualEffectView` / `NSGlassEffectView` /
/// tint overlay) + hardware WindowServer blur radius for any `NSWindow` (Metal `NativeWindow` OR CPU `CPUWindow`).
pub linear struct WindowBackdropHost {
    let slots: u64

    /// Allocates an empty backdrop tracker (`slots`: `0=backdropView, 1=tintView`).
    pub init() { Self(slots: allocateZeroed(4, stride: 8)) }

    private fun removeInstalled(self) spec { effects unsafe } {
        if self.slots == 0 { return }
        for i in 0..2 {
            let v: u64 = UnsafeRawBuffer.load<u64>(self.slots, at: i as u64)
            if v != 0 {
                ObjC.void0(v, "removeFromSuperview")
                ObjC.void0(v, "release")
                UnsafeRawBuffer.store<u64>(self.slots, at: i as u64, 0)
            }
        }
    }

    /// Removes any installed backdrop views and releases tracking storage.
    pub fun release(move self) {
        if self.slots != 0 {
            self.removeInstalled()
            UnsafeRawBuffer.free(self.slots)
        }
    }

    private fun makeCGColor(_ rgba: u32) -> u64 spec { effects unsafe } {
        let r: f64 = (((rgba >> 24) & 255) as f64) / 255.0
        let g: f64 = (((rgba >> 16) & 255) as f64) / 255.0
        let b: f64 = (((rgba >> 8) & 255) as f64) / 255.0
        let a: f64 = ((rgba & 255) as f64) / 255.0
        CGColorCreateSRGB(r, g, b, a)
    }

    private fun makeNSColor(_ rgba: u32) -> u64 spec { effects unsafe } {
        let cg: u64 = WindowBackdropHost.makeCGColor(rgba)
        if cg == 0 { return 0 }
        let col: u64 = ObjC.msg1(ObjC.cls("NSColor"), "colorWithCGColor:", cg)
        CGColorRelease(cg)
        col
    }

    private fun allocView(_ className: Str, w: f64, h: f64) -> u64 spec { effects unsafe } {
        let cls: u64 = ObjC.cls(className)
        if cls == 0 { return 0 }
        let v: u64 = ObjC.msg0(ObjC.msg0(cls, "alloc"), "init")
        if v == 0 { return 0 }
        ObjC.voidFloat4(v, "setFrame:", 0.0, 0.0, w, h)
        ObjC.void1(v, "setAutoresizingMask:", 18)
        v
    }

    private fun makeVisualEffectView(thickness: u32, w: f64, h: f64) -> u64 spec { effects unsafe } {
        let v: u64 = WindowBackdropHost.allocView("NSVisualEffectView", w: w, h: h)
        if v == 0 { return 0 }
        ObjC.void1(v, "setMaterial:", thickness as u64)
        ObjC.void1(v, "setBlendingMode:", 0)
        ObjC.void1(v, "setState:", 1)
        v
    }

    private fun makeGlassEffectView(clear: bool, tintRGBA: u32, w: f64, h: f64) -> u64 spec { effects unsafe } {
        let v: u64 = WindowBackdropHost.allocView("NSGlassEffectView", w: w, h: h)
        if v == 0 { return WindowBackdropHost.makeVisualEffectView(thickness: MaterialThickness.ultraThin(), w: w, h: h) }
        ObjC.void1(v, "setStyle:", clear ? 1 : 0)
        if (tintRGBA & 255) > 0 {
            let col: u64 = WindowBackdropHost.makeNSColor(tintRGBA)
            if col != 0 { ObjC.void1(v, "setTintColor:", col) }
        }
        v
    }

    private fun makeTintView(tintRGBA: u32, w: f64, h: f64) -> u64 spec { effects unsafe } {
        if (tintRGBA & 255) == 0 { return 0 }
        let view: u64 = WindowBackdropHost.allocView("NSView", w: w, h: h)
        if view == 0 { return 0 }
        ObjC.void1(view, "setWantsLayer:", 1)
        let layer: u64 = ObjC.msg0(view, "layer")
        let cg: u64 = WindowBackdropHost.makeCGColor(tintRGBA)
        if layer != 0 && cg != 0 { ObjC.void1(layer, "setBackgroundColor:", cg) }
        if cg != 0 { CGColorRelease(cg) }
        view
    }

    private fun attachBelow(self, slot: u64, view: u64, frameView: u64, content: u64) spec { effects unsafe } {
        if view == 0 { return }
        ObjC.void3(frameView, "addSubview:positioned:relativeTo:", view, 0xFFFF_FFFF_FFFF_FFFF, content)
        UnsafeRawBuffer.store<u64>(self.slots, at: slot, view)
    }

    private fun setHardwareWindowBlur(nsWindow: u64, radius: f32) spec { effects unsafe } {
        let winNum: u64 = ObjC.msg0(nsWindow, "windowNumber")
        if winNum == 0 || winNum > 0xFFFF_FFFF { return }
        let r: i32 = FloatMath.roundToInt32(FloatMath.clamp(FloatMath.sanitize(radius, fallback: 0.0), lower: 0.0, upper: 100.0))
        let _rc: i32 = CGSSetWindowBackgroundBlurRadius(CGSMainConnectionID(), winNum as u32, r)
    }

    private fun installBackdropViews(self, _ style: WindowStyle, frameView: u64, content: u64, bw: f64, bh: f64) spec { effects unsafe } {
        var baseView: u64 = 0
        if style.kind == WindowMaterialKind.systemMaterial() {
            baseView = WindowBackdropHost.makeVisualEffectView(thickness: style.thickness, w: bw, h: bh)
        } else if style.kind == WindowMaterialKind.liquidGlass() {
            baseView = WindowBackdropHost.makeGlassEffectView(clear: style.clearGlass, tintRGBA: style.tintRGBA, w: bw, h: bh)
        }
        self.attachBelow(slot: 0, view: baseView, frameView: frameView, content: content)
        if style.kind != WindowMaterialKind.liquidGlass() && (style.tintRGBA & 255) > 0 {
            self.attachBelow(slot: 1, view: WindowBackdropHost.makeTintView(tintRGBA: style.tintRGBA, w: bw, h: bh), frameView: frameView, content: content)
        }
    }

    private fun installIfTransparent(self, _ style: WindowStyle, content: u64) spec { effects unsafe } {
        let frameView: u64 = content != 0 ? ObjC.msg0(content, "superview") : 0
        if frameView == 0 { return }
        let rectScratch: u64 = allocateZeroed(4, stride: 8)
        defer { UnsafeRawBuffer.free(rectScratch) }
        ObjC.msgRect0(frameView, "bounds", rectScratch)
        self.installBackdropViews(
            style, frameView: frameView, content: content,
            bw: UnsafeRawBuffer.load<f64>(rectScratch, at: 2),
            bh: UnsafeRawBuffer.load<f64>(rectScratch, at: 3)
        )
    }

    /// Applies `style` to live macOS `nsWindow` using native WindowServer hardware blur & materials (zero `CABackdropLayer` overhead!).
    pub fun apply(self, _ style: WindowStyle, nsWindow: u64, contentLayer: u64 = 0) spec { effects unsafe } {
        if self.slots == 0 || nsWindow == 0 { return }
        let pool: u64 = ObjC.autoreleasePush()
        defer { ObjC.autoreleasePop(pool) }
        self.removeInstalled()
        let content: u64 = ObjC.msg0(nsWindow, "contentView")
        let opaque: bool = style.isOpaque()
        ObjC.void1(nsWindow, "setOpaque:", opaque ? 1 : 0)
        if contentLayer != 0 { ObjC.void1(contentLayer, "setOpaque:", opaque ? 1 : 0) }
        let bgCol: u64 = opaque ? WindowBackdropHost.makeNSColor(style.tintRGBA) : ObjC.msg0(ObjC.cls("NSColor"), "clearColor")
        if bgCol != 0 { ObjC.void1(nsWindow, "setBackgroundColor:", bgCol) }
        WindowBackdropHost.setHardwareWindowBlur(nsWindow: nsWindow, radius: opaque ? 0.0 as f32 : style.blurRadius)
        if !opaque { self.installIfTransparent(style, content: content) }
        ObjC.void0(nsWindow, "invalidateShadow")
    }
}
