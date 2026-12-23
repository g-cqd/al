/// Shared AppKit `NSEvent` translation (`al.std.ui.window.appkit_events`) — primary type `AppKitEvents`.
///
/// Built on `al.std.platform.objc.objc_object` (`ObjCObject`) with strict `[event window] == nsWindow` and
/// half-open content-bounds filtering so out-of-window hover/clicks/scrolls never leak into UI.
///
/// ```al
/// var scratch = Span<u64>(stack: 16)
/// let ev: UIEvent = unsafe { AppKitEvents.translate(event: 0, nsWindow: 0, nsType: 99, scratch: scratch.rawPtr, size: Size(width: 400.0, height: 300.0)) }
/// ev.kind == EventKind.none
/// ```
proven mod al.std.ui.window.appkit_events

use al.std.math.geometry
use al.std.platform.objc.objc_object
use al.std.ui.core.input

/// Strict AppKit `NSEvent` translator shared by `NativeWindow` (Metal) and `CPUWindow` (CoreGraphics).
pub struct AppKitEvents: Sendable {
    private static fun inContent(_ x: f32, _ y: f32, _ size: Size) -> bool {
        x >= 0.0 && x < size.width && y >= 0.0 && y < size.height
    }

    private static fun clearHoverOnce(_ scratch: u64) -> UIEvent spec { effects unsafe } {
        var sc: *u64 = scratch
        if sc[10] != 0 {
            sc[10] = 0
            return UIEvent(kind: EventKind.pointerMoved, x: -1.0, y: -1.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
        }
        UIEvent.none()
    }

    private static fun translateForeignPointer(nsType: u64, scratch: u64) -> UIEvent spec { effects unsafe } {
        if nsType == 5 || nsType == 9 {
            return AppKitEvents.clearHoverOnce(scratch)
        }
        if nsType == 2 {
            var sc: *u64 = scratch
            sc[10] = 0
            return UIEvent(kind: EventKind.pointerUp, x: -1.0, y: -1.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
        }
        UIEvent.none()
    }

    private static fun translatePointer(
        ev: ObjCObject, win: ObjCObject, nsType: u64, scratch: u64, size: Size
    ) -> UIEvent spec { effects unsafe } {
        // AppKit sets [event window] == nil when mouse is outside our window and returns SCREEN coordinates.
        if win.isNull() || !ev.send0("window").equals(win) {
            return AppKitEvents.translateForeignPointer(nsType: nsType, scratch: scratch)
        }
        ev.callPoint("locationInWindow", scratch: scratch)
        let pt: *f64 = scratch
        var sc: *u64 = scratch
        let x = pt[0] as f32
        let y = pt[1] as f32
        let inside: bool = AppKitEvents.inContent(x, y, size)
        if nsType == 1 {
            if !inside {
                return UIEvent.none()
            }
            sc[10] = 1
            return UIEvent.fromAppKit(EventKind.pointerDown, x: x, y: y, windowHeight: size.height)
        }
        if nsType == 5 {
            if !inside {
                return AppKitEvents.clearHoverOnce(scratch)
            }
            sc[10] = 1
            return UIEvent.fromAppKit(EventKind.pointerMoved, x: x, y: y, windowHeight: size.height)
        }
        if nsType == 9 {
            return AppKitEvents.clearHoverOnce(scratch)
        }
        UIEvent.fromAppKit(nsType == 2 ? EventKind.pointerUp : EventKind.pointerMoved, x: x, y: y, windowHeight: size.height)
    }

    private static fun translateScroll(ev: ObjCObject, win: ObjCObject, scratch: u64, size: Size) -> UIEvent spec { effects unsafe } {
        if win.isNull() || !ev.send0("window").equals(win) {
            return UIEvent.none()
        }
        ev.callPoint("locationInWindow", scratch: scratch)
        let pt: *f64 = scratch
        let x = pt[0] as f32
        let ay = pt[1] as f32
        if !AppKitEvents.inContent(x, ay, size) {
            return UIEvent.none()
        }
        let rawY = ev.callDouble("scrollingDeltaY") as f32
        let precise: u32 = ev.callBool("hasPreciseScrollingDeltas") ? 1 : 0
        let phase = (ev.callUInt64("phase") & 63) as u32
        let mPhase = (ev.callUInt64("momentumPhase") & 63) as u32
        UIEvent.wheel(x: x, y: size.height - ay, deltaY: rawY, modifiers: precise | (phase << 1) | (mPhase << 7))
    }

    /// Translates one AppKit `NSEvent` into a `UIEvent`, rejecting out-of-window events.
    pub static fun translate(
        event: u64, nsWindow: u64, nsType: u64, scratch: u64, size: Size
    ) -> UIEvent spec { effects unsafe } {
        let ev = ObjCObject.fromRaw(event)
        let win = ObjCObject.fromRaw(nsWindow)
        if nsType == 1 || nsType == 2 || nsType == 5 || nsType == 6 || nsType == 9 {
            return AppKitEvents.translatePointer(ev: ev, win: win, nsType: nsType, scratch: scratch, size: size)
        }
        if nsType == 10 {
            return UIEvent.keyDown(ev.callUInt64("keyCode") as u32, modifiers: ev.callUInt64("modifierFlags") as u32)
        }
        if nsType == 22 {
            return AppKitEvents.translateScroll(ev: ev, win: win, scratch: scratch, size: size)
        }
        UIEvent.none()
    }
}

suite "AppKitEvents Foreign & Unknown Event Filtering" {
    test "translate safely ignores unknown event types and clears foreign hover with null window" {
        var scratch = Span<u64>(stack: 16)
        scratch[10] = 1
        let sz = Size(width: 400.0, height: 300.0)
        let ptr: u64 = scratch.rawPtr
        let evUnknown: UIEvent = unsafe { AppKitEvents.translate(event: 0, nsWindow: 0, nsType: 99, scratch: ptr, size: sz) }
        expect(evUnknown.kind == EventKind.none)
        let evCleared: UIEvent = unsafe { AppKitEvents.translate(event: 0, nsWindow: 0, nsType: 5, scratch: ptr, size: sz) }
        expect(evCleared.kind == EventKind.pointerMoved && scratch[10] == 0)
    }
}
