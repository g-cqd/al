/// Zero-Private-API Titlebar Safe-Area & macOS Screen-Sharing "Being Shared Content" Capsule Probe
/// (`al.std.ui.window.titlebar_probe`, `proven mod`, `BSOTA-52A`).
///
/// Measures live traffic-light & screen-sharing capsule bounding boxes using 100% public AppKit APIs
/// (`standardWindowButton(0).superview.subviews`, `contentLayoutRect`, `windowTitlebarLayoutDirection`,
/// `hasActiveWindowSharingSession`) with ZERO private class names and ZERO Darwin externs on Linux/WASM.
///
/// ```al
/// let sa: TitlebarSafeArea = TitlebarProbe.computeSafeArea(windowWidth: 1000.0, windowHeight: 700.0, layoutRectHeight: 668.0, leftMaxX: 168.0, rightMinX: 1000.0, maxWidgetBottom: 28.0, isRightToLeft: false, isFullScreen: false, hasSharingSession: false, isMacOS26: true)
/// sa.isBeingShared && sa.leadingInset >= 180.0
/// ```
proven mod al.std.ui.window.titlebar_probe

use al.std.math.float_math
use al.std.platform.objc.objc_object
use al.std.platform.objc.objc_runtime

@target(darwin)
extern "C" {
    fun objc_allocateClassPair(_ superCls: u64, _ name: Str, _ extraBytes: usize) -> u64
    fun objc_registerClassPair(_ cls: u64)
    fun class_addMethod(_ cls: u64, _ sel: u64, _ imp: u64, _ types: Str) -> bool
    fun CFRunLoopGetMain() -> u64
    fun CFRunLoopWakeUp(_ rl: u64)
}

/// Live titlebar safe-area geometry covering traffic lights, macOS 14/15/26 "Being Shared" capsule, RTL, and fullscreen.
pub struct TitlebarSafeArea: Equatable, Sendable {
    /// Vertical top chrome height in logical points (`0.0` in fullscreen).
    pub let topHeight: f32
    /// Safe leading horizontal inset (clearance past traffic lights or expanded "Being Shared" capsule).
    pub let leadingInset: f32
    /// Safe trailing horizontal inset (non-zero in RTL or when trailing titlebar controls exist).
    pub let trailingInset: f32
    /// Concentric window outer corner radius (`20.0` on macOS 26 Tahoe, `10.0` on macOS 15, `0.0` in fullscreen).
    pub let cornerRadius: f32
    /// `true` when `NSWindow.windowTitlebarLayoutDirection == RightToLeft`.
    pub let isRightToLeft: bool
    /// `true` when the window is in native macOS fullscreen (`styleMask & (1 << 14)`).
    pub let isFullScreen: bool
    /// `true` when macOS Screen Sharing / SharePlay / ScreenCaptureKit has expanded the "Being Shared" capsule.
    pub let isBeingShared: bool

    /// Default non-shared safe area for headless/fallback hosts.
    pub static fun standard(isMacOS26: bool = false) -> TitlebarSafeArea {
        TitlebarSafeArea(
            topHeight: isMacOS26 ? 36.0 : 28.0,
            leadingInset: isMacOS26 ? 94.0 : 88.0,
            trailingInset: 0.0,
            cornerRadius: isMacOS26 ? 20.0 : 10.0,
            isRightToLeft: false,
            isFullScreen: false,
            isBeingShared: false
        )
    }

    /// Zero-chrome fullscreen safe area.
    pub static fun fullScreen(isRightToLeft: bool = false, isBeingShared: bool = false) -> TitlebarSafeArea {
        TitlebarSafeArea(
            topHeight: 0.0,
            leadingInset: 0.0,
            trailingInset: 0.0,
            cornerRadius: 0.0,
            isRightToLeft: isRightToLeft,
            isFullScreen: true,
            isBeingShared: isBeingShared
        )
    }

    /// Returns `true` when pointer `(x, y)` lies inside the system traffic-light / sharing-capsule hit zone
    /// (apps should avoid initiating window drags or stealing clicks in this region).
    pub fun isPointInSystemControls(x: f32, y: f32, windowWidth: f32) -> bool {
        if self.isFullScreen || y < 0.0 || y >= self.topHeight { return false }
        let leadEnd: f32 = FloatMath.max(self.leadingInset - 8.0, 0.0)
        if !self.isRightToLeft { return x >= 0.0 && x < leadEnd }
        x > (windowWidth - leadEnd) && x <= windowWidth
    }

    /// Extra leading offset required for a detail pane header when an expanded sharing capsule crosses `sidebarWidth`.
    pub fun detailHeaderLeadingOffset(sidebarWidth: f32) -> f32 {
        self.isFullScreen ? 0.0 : FloatMath.max(self.leadingInset - sidebarWidth, 0.0)
    }
}

/// Top-level Objective-C callback firing synchronous live-resize repaint AND waking `CFRunLoopGetMain` (`0.0%` idle CPU).
private fun alTitlebarWakeupDispatch(_ selfObj: u64, _ cmd: u64, _ notif: u64) {
    let _u0: u64 = selfObj
    let _u1: u64 = cmd
    let _u2: u64 = notif
    switch Target.os {
        case .macOS {
            unsafe { ObjCRuntime.invokeLiveResize() }
            let rl: u64 = unsafe { CFRunLoopGetMain() }
            if rl != 0 { unsafe { CFRunLoopWakeUp(rl) } }
        }
        default {}
    }
}

/// Zero-private-API AppKit titlebar & screen-sharing capsule measurement + notification observer helper.
pub struct TitlebarProbe: Sendable {
    /// Accumulates one visible titlebar subview rect `(rx, ry, rw, rh)` (AppKit bottom-up content coordinates)
    /// into `accum[0]=leftMaxX`, `accum[1]=rightMinX`, `accum[2]=maxWidgetBottom`, skipping full-width chrome (>60% width).
    pub static fun accumulateWidgetRect(
        windowWidth: f32, windowHeight: f32, rx: f32, ry: f32, rw: f32, rh: f32, accum: inout Span<f32>
    )
    spec { effects no_alloc, no_recursion; requires accum.count >= 3 } {
        if windowWidth <= 1.0 || windowHeight <= 1.0 || rw <= 1.0 || rw > windowWidth * 0.60 { return }
        let topY: f32 = windowHeight - (ry + rh)
        let bottomY: f32 = windowHeight - ry
        if topY > 72.0 || bottomY <= 0.0 { return }
        if bottomY > accum[2] { accum[2] = bottomY }
        let centerX: f32 = rx + rw * 0.5
        if centerX < windowWidth * 0.5 {
            let rEdge: f32 = rx + rw
            if rEdge > accum[0] { accum[0] = rEdge }
        } else if rx < accum[1] {
            accum[1] = rx
        }
    }

    /// Computes collision-free `TitlebarSafeArea` from measured titlebar metrics (pure, deterministic, cross-platform).
    /// Leading occupied span `> 96 pt` triggers `isBeingShared = true` even when `hasSharingSession` is unset.
    pub static fun computeSafeArea(
        windowWidth: f32, windowHeight: f32, layoutRectHeight: f32,
        leftMaxX: f32, rightMinX: f32, maxWidgetBottom: f32,
        isRightToLeft: bool, isFullScreen: bool, hasSharingSession: bool, isMacOS26: bool
    ) -> TitlebarSafeArea
    spec { effects no_alloc, no_recursion } {
        if isFullScreen {
            return TitlebarSafeArea.fullScreen(isRightToLeft: isRightToLeft, isBeingShared: hasSharingSession)
        }
        let w: f32 = FloatMath.max(FloatMath.sanitize(windowWidth, fallback: 800.0), 1.0)
        let h: f32 = FloatMath.max(FloatMath.sanitize(windowHeight, fallback: 600.0), 1.0)
        let rawTop: f32 = h - FloatMath.sanitize(layoutRectHeight, fallback: h - 32.0)
        let baseTopH: f32 = FloatMath.clamp(rawTop, lower: 28.0, upper: 64.0)
        let leftSpan: f32 = FloatMath.clamp(FloatMath.sanitize(leftMaxX, fallback: 0.0), lower: 0.0, upper: w)
        let rightSpan: f32 = FloatMath.clamp(w - FloatMath.sanitize(rightMinX, fallback: w), lower: 0.0, upper: w)
        let occLead: f32 = isRightToLeft ? rightSpan : leftSpan
        let occTrail: f32 = isRightToLeft ? leftSpan : rightSpan
        let isShared: bool = hasSharingSession || (occLead > 96.0)
        let leadInset: f32 = occLead > 0.0 ? (occLead + 12.0) : (isMacOS26 ? 94.0 : 88.0)
        let trailInset: f32 = occTrail > 0.0 ? (occTrail + 12.0) : 0.0
        let widBot: f32 = FloatMath.max(FloatMath.sanitize(maxWidgetBottom, fallback: 0.0), 0.0)
        let topH: f32 = FloatMath.max(baseTopH, widBot > 0.0 ? (widBot + 8.0) : baseTopH)
        TitlebarSafeArea(
            topHeight: topH,
            leadingInset: leadInset,
            trailingInset: trailInset,
            cornerRadius: isMacOS26 ? 20.0 : 10.0,
            isRightToLeft: isRightToLeft,
            isFullScreen: false,
            isBeingShared: isShared
        )
    }

    private static fun viewOriginInWindow(view: ObjCObject, outOrigin: inout Span<f64>) spec { effects unsafe } {
        outOrigin[0] = 0.0
        outOrigin[1] = 0.0
        var cur: ObjCObject = view
        var fr = Span<f64>(stack: 4)
        var pf = Span<f64>(stack: 4)
        for _hop in 0..4 {
            if cur.isNull { break }
            let par: ObjCObject = cur.send0("superview")
            if par.isNull { break }
            cur.callRect("frame", scratch: fr.rawPtr as u64)
            let dx: f64 = fr[0]
            var dy: f64 = fr[1]
            if par.callBool("isFlipped") {
                par.callRect("bounds", scratch: pf.rawPtr as u64)
                dy = pf[3] - (fr[1] + fr[3])
            }
            outOrigin[0] = outOrigin[0] + dx
            outOrigin[1] = outOrigin[1] + dy
            cur = par
        }
    }

    private static fun scanTitlebarSubviews(
        titlebarView: ObjCObject, winW: f32, winH: f32, accum: inout Span<f32>
    ) spec { effects unsafe } {
        if titlebarView.isNull { return }
        var tbOrig = Span<f64>(stack: 2)
        TitlebarProbe.viewOriginInWindow(view: titlebarView, &tbOrig)
        let tbFlipped: bool = titlebarView.callBool("isFlipped")
        var tbBounds = Span<f64>(stack: 4)
        titlebarView.callRect("bounds", scratch: tbBounds.rawPtr as u64)
        let subs: ObjCObject = titlebarView.send0("subviews")
        if subs.isNull { return }
        let rawCnt: u64 = subs.callUInt64("count")
        let cnt: usize = rawCnt <= 32 ? (rawCnt as usize) : 32
        var sf = Span<f64>(stack: 4)
        for idx in 0..cnt {
            let sub: ObjCObject = subs.send1UInt("objectAtIndex:", idx as u64)
            if sub.isNull || sub.callBool("isHidden") || sub.callDouble("alphaValue") <= 0.01 { continue }
            sub.callRect("frame", scratch: sf.rawPtr as u64)
            let sx: f64 = tbOrig[0] + sf[0]
            let sy: f64 = tbOrig[1] + (tbFlipped ? (tbBounds[3] - (sf[1] + sf[3])) : sf[1])
            TitlebarProbe.accumulateWidgetRect(
                windowWidth: winW, windowHeight: winH,
                rx: sx as f32, ry: sy as f32, rw: sf[2] as f32, rh: sf[3] as f32, &accum
            )
        }
    }

    private static fun hasActiveSharing(win: ObjCObject) -> bool spec { effects unsafe } {
        let cls: u64 = ObjCRuntime.lookupClass("NSWindow", image: .appKit).rawAddress
        ObjCRuntime.verifyMethod(cls, selector: "hasActiveWindowSharingSession", isClassMethod: false, expectedArgs: 0, expectedReturn: 'B')
            && win.callBool("hasActiveWindowSharingSession")
    }

    /// Measures live macOS `NSWindow` titlebar safe area (traffic lights + "Being Shared" capsule + RTL + fullscreen).
    pub static fun measure(nsWindow: u64, contentView: u64 = 0) -> TitlebarSafeArea {
        switch Target.os {
            case .macOS {
                let win: ObjCObject = unsafe { ObjCObject.fromRaw(nsWindow) }
                if win.isNull { return TitlebarSafeArea.standard(isMacOS26: false) }
                let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
                let isFs: bool = (unsafe { win.callUInt64("styleMask") } & 16_384) != 0
                let rtl: bool = unsafe { win.callUInt64("windowTitlebarLayoutDirection") } == 1
                let hasShare: bool = unsafe { TitlebarProbe.hasActiveSharing(win: win) }
                if isFs { return TitlebarSafeArea.fullScreen(isRightToLeft: rtl, isBeingShared: hasShare) }
                let is26: bool = ObjCRuntime.lookupClass("NSGlassEffectView", image: .appKit).isValid
                let cv: ObjCObject = contentView != 0 ? unsafe { ObjCObject.fromRaw(contentView) } : unsafe { win.send0("contentView") }
                var cb = Span<f64>(stack: 4)
                var lr = Span<f64>(stack: 4)
                if cv.isValid { unsafe { cv.callRect("bounds", scratch: cb.rawPtr as u64) } }
                unsafe { win.callRect("contentLayoutRect", scratch: lr.rawPtr as u64) }
                let winW: f32 = cb[2] > 1.0 ? (cb[2] as f32) : 800.0
                let winH: f32 = cb[3] > 1.0 ? (cb[3] as f32) : 600.0
                var accum = Span<f32>(stack: 3)
                accum[0] = 0.0
                accum[1] = winW
                accum[2] = 0.0
                let closeBtn: ObjCObject = unsafe { win.send1UInt("standardWindowButton:", 0) }
                if closeBtn.isValid { unsafe { TitlebarProbe.scanTitlebarSubviews(titlebarView: closeBtn.send0("superview"), winW: winW, winH: winH, &accum) } }
                TitlebarProbe.computeSafeArea(windowWidth: winW, windowHeight: winH, layoutRectHeight: lr[3] as f32, leftMaxX: accum[0], rightMinX: accum[1], maxWidgetBottom: accum[2], isRightToLeft: rtl, isFullScreen: false, hasSharingSession: hasShare, isMacOS26: is26)
            }
            default { TitlebarSafeArea.standard(isMacOS26: false) }
        }
    }

    private static fun ensureObserverClass() -> u64 spec { effects unsafe } {
        switch Target.os {
            case .macOS {
                let existing: ObjCClass = ObjCRuntime.lookupClass("ALTitlebarWakeupObserver", image: .any)
                if existing.isValid { return existing.rawAddress }
                let nsObj: ObjCClass = ObjCRuntime.lookupClass("NSObject", image: .any)
                if !nsObj.isValid { return 0 }
                let cls: u64 = objc_allocateClassPair(nsObj.rawAddress, "ALTitlebarWakeupObserver", 0)
                if cls == 0 { return 0 }
                let sel: u64 = ObjCRuntime.selector("alTitlebarDidChange:")
                if sel != 0 { let _ok: bool = class_addMethod(cls, sel, alTitlebarWakeupDispatch as u64, "v@:@") }
                objc_registerClassPair(cls)
                cls
            }
            default { 0 }
        }
    }

    /// Attaches zero-polling macOS observers for Reduce Transparency, titlebar frame (sharing capsule), and fullscreen transitions.
    pub static fun attachWakeupObserver(nsWindow: u64) -> u64 spec { effects unsafe } {
        switch Target.os {
            case .macOS {
                let win: ObjCObject = ObjCObject.fromRaw(nsWindow)
                if win.isNull { return 0 }
                let _pool = AutoreleaseScope.push()
                let clsRaw: u64 = TitlebarProbe.ensureObserverClass()
                if clsRaw == 0 { return 0 }
                let obs: ObjCObject = ObjCClass.fromRaw(clsRaw).allocInit()
                let sel: u64 = ObjCRuntime.selector("alTitlebarDidChange:")
                if obs.isNull || sel == 0 { obs.releaseObject()
                    return 0 }
                let ncCls: ObjCClass = ObjCRuntime.lookupClass("NSNotificationCenter", image: .foundation)
                let nc: ObjCObject = ObjCRuntime.classObjectIfSupported(ncCls, selector: "defaultCenter")
                let wsCls: ObjCClass = ObjCRuntime.lookupClass("NSWorkspace", image: .appKit)
                let ws: ObjCObject = ObjCRuntime.classObjectIfSupported(wsCls, selector: "sharedWorkspace")
                let wsNc: ObjCObject = ws.send0("notificationCenter")
                let _r0: ObjCObject = wsNc.send4UInt("addObserver:selector:name:object:", obs.rawAddress, sel, ObjCRuntime.nsString("NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification").rawAddress, 0)
                let _r1: ObjCObject = nc.send4UInt("addObserver:selector:name:object:", obs.rawAddress, sel, ObjCRuntime.nsString("NSWindowDidEnterFullScreenNotification").rawAddress, win.rawAddress)
                let _r2: ObjCObject = nc.send4UInt("addObserver:selector:name:object:", obs.rawAddress, sel, ObjCRuntime.nsString("NSWindowDidExitFullScreenNotification").rawAddress, win.rawAddress)
                let _r4: ObjCObject = nc.send4UInt("addObserver:selector:name:object:", obs.rawAddress, sel, ObjCRuntime.nsString("NSWindowDidResizeNotification").rawAddress, win.rawAddress)
                let _r5: ObjCObject = nc.send4UInt("addObserver:selector:name:object:", obs.rawAddress, sel, ObjCRuntime.nsString("NSWindowDidEndLiveResizeNotification").rawAddress, win.rawAddress)
                let closeBtn: ObjCObject = win.send1UInt("standardWindowButton:", 0)
                let tb: ObjCObject = closeBtn.send0("superview")
                if tb.isValid {
                    tb.callVoidUInt("setPostsFrameChangedNotifications:", 1)
                    let _r3: ObjCObject = nc.send4UInt("addObserver:selector:name:object:", obs.rawAddress, sel, ObjCRuntime.nsString("NSViewFrameDidChangeNotification").rawAddress, tb.rawAddress)
                }
                obs.rawAddress
            }
            default { 0 }
        }
    }

    /// Detaches and releases an observer previously created by `attachWakeupObserver`.
    pub static fun detachWakeupObserver(_ rawObserver: u64) spec { effects unsafe } {
        switch Target.os {
            case .macOS {
                let obs: ObjCObject = ObjCObject.fromRaw(rawObserver)
                if obs.isNull { return }
                let _pool = AutoreleaseScope.push()
                let ncCls: ObjCClass = ObjCRuntime.lookupClass("NSNotificationCenter", image: .foundation)
                let nc: ObjCObject = ObjCRuntime.classObjectIfSupported(ncCls, selector: "defaultCenter")
                let wsCls: ObjCClass = ObjCRuntime.lookupClass("NSWorkspace", image: .appKit)
                let ws: ObjCObject = ObjCRuntime.classObjectIfSupported(wsCls, selector: "sharedWorkspace")
                nc.callVoidObject("removeObserver:", obs)
                ws.send0("notificationCenter").callVoidObject("removeObserver:", obs)
                obs.releaseObject()
            }
            default {}
        }
    }
}

suite "TitlebarProbe pure geometry & Sharing Capsule detection" {
    test "detects normal traffic lights (~82pt), expanded Being Shared capsule (168pt), RTL mirror & fullscreen" {
        let normal: TitlebarSafeArea = TitlebarProbe.computeSafeArea(windowWidth: 1000.0, windowHeight: 700.0, layoutRectHeight: 668.0, leftMaxX: 70.0, rightMinX: 1000.0, maxWidgetBottom: 24.0, isRightToLeft: false, isFullScreen: false, hasSharingSession: false, isMacOS26: true)
        expect(!normal.isBeingShared && !normal.isFullScreen && normal.leadingInset == 82.0 && normal.cornerRadius == 20.0 && normal.topHeight == 32.0)
        let shared: TitlebarSafeArea = TitlebarProbe.computeSafeArea(windowWidth: 1000.0, windowHeight: 700.0, layoutRectHeight: 668.0, leftMaxX: 168.0, rightMinX: 1000.0, maxWidgetBottom: 30.0, isRightToLeft: false, isFullScreen: false, hasSharingSession: false, isMacOS26: true)
        expect(shared.isBeingShared && shared.leadingInset == 180.0 && shared.topHeight == 38.0 && shared.detailHeaderLeadingOffset(sidebarWidth: 160.0) == 20.0)
        let rtl: TitlebarSafeArea = TitlebarProbe.computeSafeArea(windowWidth: 1000.0, windowHeight: 700.0, layoutRectHeight: 668.0, leftMaxX: 0.0, rightMinX: 830.0, maxWidgetBottom: 28.0, isRightToLeft: true, isFullScreen: false, hasSharingSession: false, isMacOS26: false)
        expect(rtl.isRightToLeft && rtl.isBeingShared && rtl.leadingInset == 182.0 && rtl.cornerRadius == 10.0)
        let fs: TitlebarSafeArea = TitlebarProbe.computeSafeArea(windowWidth: 1000.0, windowHeight: 700.0, layoutRectHeight: 700.0, leftMaxX: 80.0, rightMinX: 1000.0, maxWidgetBottom: 28.0, isRightToLeft: false, isFullScreen: true, hasSharingSession: true, isMacOS26: true)
        expect(fs.isFullScreen && fs.topHeight == 0.0 && fs.leadingInset == 0.0 && fs.cornerRadius == 0.0 && fs.isBeingShared)
    }
}
