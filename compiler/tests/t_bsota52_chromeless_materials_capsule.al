/// Verification suite for Wave 68 (`t986` — BSOTA-52A):
/// Chromeless Apple Glass / Standard Apple Material windows, `WindowMaterialMode` + Reduce Transparency
/// fallback, `WindowChromeStyle.chromeless`, `TitlebarProbe` zero-private-API traffic-light & macOS
/// "Being Shared Content" capsule detection, RTL mirroring, fullscreen clearance, and `NativeWindow` safety (`0` leaks).
proven mod compiler.tests.t_bsota52_chromeless_materials_capsule

use al.std.graphics.render.render
use al.std.graphics.render.window_style
use al.std.ui.window.platform_kit
use al.std.ui.window.titlebar_probe
use al.std.ui.window.window
use al.std.ui.window.window_backdrop

suite "BSOTA-52A: Chromeless Apple Materials, Traffic Lights & Being Shared Capsule (t986)" {
    test "WindowMaterialMode & WindowChromeStyle resolve Glass/Material/Opaque and Reduce Transparency cleanly" {
        // Chromeless vs standard chrome masks & separator policy:
        expect(PlatformKit.appKitStyleMask(.chromeless, resizable: true) == 32_783)
        expect(PlatformKit.appKitStyleMask(.chromeless, resizable: false) == 32_775)
        expect(PlatformKit.appKitStyleMask(.standard, resizable: true) == 15)
        expect(PlatformKit.usesTransparentTitlebar(.chromeless) && PlatformKit.usesNoTitlebarSeparator(.chromeless))
        expect(!PlatformKit.usesTransparentTitlebar(.standard) && !PlatformKit.usesNoTitlebarSeparator(.standard))
        // Automatic: Glass on macOS 26, Apple Material on macOS 15, Opaque under Reduce Transparency:
        expect(PlatformKit.resolveMaterialMode(WindowMaterialMode.automatic, hasLiquidGlass: true, reduceTransparency: false) == WindowMaterialMode.liquidGlass)
        expect(PlatformKit.resolveMaterialMode(WindowMaterialMode.automatic, hasLiquidGlass: false, reduceTransparency: false) == WindowMaterialMode.appleMaterial)
        expect(PlatformKit.resolveMaterialMode(WindowMaterialMode.automatic, hasLiquidGlass: true, reduceTransparency: true) == WindowMaterialMode.opaque)
        // Explicit Liquid Glass falls back to Apple Material on macOS 15 and Opaque under Reduce Transparency:
        expect(PlatformKit.resolveMaterialMode(WindowMaterialMode.liquidGlass, hasLiquidGlass: true, reduceTransparency: false) == WindowMaterialMode.liquidGlass)
        expect(PlatformKit.resolveMaterialMode(WindowMaterialMode.liquidGlass, hasLiquidGlass: false, reduceTransparency: false) == WindowMaterialMode.appleMaterial)
        expect(PlatformKit.resolveMaterialMode(WindowMaterialMode.liquidGlass, hasLiquidGlass: true, reduceTransparency: true) == WindowMaterialMode.opaque)
        // Explicit Apple Material stays Apple Material even on macOS 26, Opaque under Reduce Transparency:
        expect(PlatformKit.resolveMaterialMode(WindowMaterialMode.appleMaterial, hasLiquidGlass: true, reduceTransparency: false) == WindowMaterialMode.appleMaterial)
        expect(PlatformKit.resolveMaterialMode(WindowMaterialMode.appleMaterial, hasLiquidGlass: true, reduceTransparency: true) == WindowMaterialMode.opaque)
        expect(PlatformKit.resolveMaterialMode(WindowMaterialMode.opaque, hasLiquidGlass: true, reduceTransparency: false) == WindowMaterialMode.opaque)
        // WindowStyle synthesis matches resolved modes:
        let sGlass: WindowStyle = PlatformKit.windowStyleForMaterialMode(WindowMaterialMode.automatic, hasLiquidGlass: true, reduceTransparency: false, clearGlass: true)
        let sMat: WindowStyle = PlatformKit.windowStyleForMaterialMode(WindowMaterialMode.automatic, hasLiquidGlass: false, reduceTransparency: false)
        let sOpq: WindowStyle = PlatformKit.windowStyleForMaterialMode(WindowMaterialMode.liquidGlass, hasLiquidGlass: true, reduceTransparency: true, opaqueRGBA: 0x1214_18FF)
        expect(sGlass.kind == WindowMaterialKind.liquidGlass && sGlass.clearGlass && !sGlass.isOpaque)
        expect(sMat.kind == WindowMaterialKind.systemMaterial && sMat.thickness == MaterialThickness.regular && !sMat.isOpaque)
        expect(sOpq.kind == WindowMaterialKind.opaque && sOpq.isOpaque && sOpq.tintRGBA == 0x1214_18FF)
    }

    test "TitlebarProbe subview accumulator & safe-area math handle traffic lights, Being Shared capsule, RTL & fullscreen" {
        // 1. Normal macOS 26 traffic lights (Close 14..26, Min 34..46, Zoom 54..66, plus full-width 1000pt background skipped!):
        var acc = Span<f32>(stack: 3)
        acc[0] = 0.0
        acc[1] = 1000.0
        acc[2] = 0.0
        TitlebarProbe.accumulateWidgetRect(windowWidth: 1000.0, windowHeight: 700.0, rx: 0.0, ry: 668.0, rw: 1000.0, rh: 32.0, &acc) // >60% width -> ignored!
        TitlebarProbe.accumulateWidgetRect(windowWidth: 1000.0, windowHeight: 700.0, rx: 14.0, ry: 675.0, rw: 12.0, rh: 12.0, &acc)
        TitlebarProbe.accumulateWidgetRect(windowWidth: 1000.0, windowHeight: 700.0, rx: 34.0, ry: 675.0, rw: 12.0, rh: 12.0, &acc)
        TitlebarProbe.accumulateWidgetRect(windowWidth: 1000.0, windowHeight: 700.0, rx: 58.0, ry: 675.0, rw: 12.0, rh: 12.0, &acc)
        let normal: TitlebarSafeArea = TitlebarProbe.computeSafeArea(windowWidth: 1000.0, windowHeight: 700.0, layoutRectHeight: 668.0, leftMaxX: acc[0], rightMinX: acc[1], maxWidgetBottom: acc[2], isRightToLeft: false, isFullScreen: false, hasSharingSession: false, isMacOS26: true)
        expect(!normal.isBeingShared && !normal.isFullScreen && !normal.isRightToLeft)
        expect(normal.leadingInset == 82.0 && normal.trailingInset == 0.0 && normal.topHeight == 33.0 && normal.cornerRadius == 20.0)
        expect(normal.isPointInSystemControls(x: 20.0, y: 18.0, windowWidth: 1000.0) && !normal.isPointInSystemControls(x: 250.0, y: 18.0, windowWidth: 1000.0))
        expect(normal.detailHeaderLeadingOffset(sidebarWidth: 220.0) == 0.0)

        // 2. Expanded macOS "Being Shared Content" capsule (occupies x = 14..168 -> >96pt triggers isBeingShared = true!):
        TitlebarProbe.accumulateWidgetRect(windowWidth: 1000.0, windowHeight: 700.0, rx: 80.0, ry: 670.0, rw: 88.0, rh: 24.0, &acc)
        let shared: TitlebarSafeArea = TitlebarProbe.computeSafeArea(windowWidth: 1000.0, windowHeight: 700.0, layoutRectHeight: 668.0, leftMaxX: acc[0], rightMinX: acc[1], maxWidgetBottom: acc[2], isRightToLeft: false, isFullScreen: false, hasSharingSession: false, isMacOS26: true)
        expect(shared.isBeingShared && shared.leadingInset == 180.0 && shared.topHeight == 38.0)
        expect(shared.isPointInSystemControls(x: 150.0, y: 18.0, windowWidth: 1000.0))
        expect(shared.detailHeaderLeadingOffset(sidebarWidth: 160.0) == 20.0)

        // 3. RTL locale mirrors capsule to right edge (x = 832..986 -> occupiedLeading = 168 -> leadingInset = 180!):
        var rtlAcc = Span<f32>(stack: 3)
        rtlAcc[0] = 0.0
        rtlAcc[1] = 1000.0
        rtlAcc[2] = 0.0
        TitlebarProbe.accumulateWidgetRect(windowWidth: 1000.0, windowHeight: 700.0, rx: 832.0, ry: 672.0, rw: 154.0, rh: 20.0, &rtlAcc)
        let rtl: TitlebarSafeArea = TitlebarProbe.computeSafeArea(windowWidth: 1000.0, windowHeight: 700.0, layoutRectHeight: 668.0, leftMaxX: rtlAcc[0], rightMinX: rtlAcc[1], maxWidgetBottom: rtlAcc[2], isRightToLeft: true, isFullScreen: false, hasSharingSession: false, isMacOS26: false)
        expect(rtl.isRightToLeft && rtl.isBeingShared && rtl.leadingInset == 180.0 && rtl.trailingInset == 0.0 && rtl.cornerRadius == 10.0)
        expect(rtl.isPointInSystemControls(x: 900.0, y: 16.0, windowWidth: 1000.0) && !rtl.isPointInSystemControls(x: 20.0, y: 16.0, windowWidth: 1000.0))

        // 4. Native fullscreen zeroes topHeight, leadingInset, trailingInset, cornerRadius:
        let fs: TitlebarSafeArea = TitlebarProbe.computeSafeArea(windowWidth: 1000.0, windowHeight: 700.0, layoutRectHeight: 700.0, leftMaxX: 168.0, rightMinX: 1000.0, maxWidgetBottom: 30.0, isRightToLeft: false, isFullScreen: true, hasSharingSession: true, isMacOS26: true)
        expect(fs.isFullScreen && fs.topHeight == 0.0 && fs.leadingInset == 0.0 && fs.cornerRadius == 0.0 && fs.isBeingShared)
        expect(!fs.isPointInSystemControls(x: 20.0, y: 12.0, windowWidth: 1000.0) && fs.detailHeaderLeadingOffset(sidebarWidth: 160.0) == 0.0)
    }

    test "WindowBackdropHost & NativeWindow invalid/headless chromeless APIs fail closed with 0 leaks" {
        let host = WindowBackdropHost()
        defer { host.release() }
        let m1: WindowMaterialMode = unsafe { host.applyMode(WindowMaterialMode.automatic, nsWindow: 0) }
        let m2: WindowMaterialMode = unsafe { host.applyMode(WindowMaterialMode.opaque, nsWindow: 0) }
        expect((m1 == WindowMaterialMode.liquidGlass || m1 == WindowMaterialMode.appleMaterial || m1 == WindowMaterialMode.opaque) && m2 == WindowMaterialMode.opaque)
        let win: NativeWindow = NativeWindow.invalid()
        let sa: TitlebarSafeArea = win.titlebarSafeArea()
        let wm: WindowMaterialMode = win.setMaterialMode(WindowMaterialMode.automatic)
        let dragged: bool = win.beginWindowDrag()
        var dl = DisplayList(capacity: 16)
        let presented: bool = win.presentTransparent(dl)
        dl.release()
        win.close()
        expect(!sa.isFullScreen && sa.leadingInset >= 88.0 && wm == WindowMaterialMode.opaque && !dragged && !presented)
    }
}
