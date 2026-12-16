/// Shared macOS AppKit `NSEvent` translator with strict window-identity & content-bounds filtering
/// (`al.std.ui.appkit_events`, shared by `NativeWindow` and `CPUWindow`).
mod al.std.ui.appkit_events

use al.std.ui.geometry
use al.std.ui.input

/// Translates AppKit `NSEvent` pointers into `UIEvent` while strictly ignoring events outside `nsWindow`'s content area.
pub struct AppKitEvents {
    private fun inContent(_ x: f32, _ y: f32, _ size: Size) -> bool {
        x >= 0.0 && x < size.width && y >= 0.0 && y < size.height
    }

    private fun clearHoverOnce(_ scratch: u64) -> UIEvent spec { effects unsafe } {
        if UnsafeRawBuffer.load<u64>(scratch, at: 10) != 0 {
            UnsafeRawBuffer.store<u64>(scratch, at: 10, 0)
            return UIEvent(kind: EventKind.pointerMoved(), x: -1.0, y: -1.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
        }
        UIEvent.none()
    }

    private fun translateForeignPointer(nsType: u64, scratch: u64) -> UIEvent spec { effects unsafe } {
        if nsType == 5 || nsType == 9 { return AppKitEvents.clearHoverOnce(scratch) }
        if nsType == 2 {
            UnsafeRawBuffer.store<u64>(scratch, at: 10, 0)
            return UIEvent(kind: EventKind.pointerUp(), x: -1.0, y: -1.0, deltaY: 0.0, keyCode: 0, modifiers: 0)
        }
        UIEvent.none()
    }

    private fun translatePointer(
        event: u64, nsWindow: u64, nsType: u64, scratch: u64, size: Size
    ) -> UIEvent spec { effects unsafe } {
        // AppKit sets [event window] == nil when mouse is outside our window and returns SCREEN coordinates!
        if nsWindow == 0 || ObjC.msg0(event, "window") != nsWindow {
            return AppKitEvents.translateForeignPointer(nsType: nsType, scratch: scratch)
        }
        ObjC.msgPoint0(event, "locationInWindow", scratch)
        let x: f32 = UnsafeRawBuffer.load<f64>(scratch, at: 0) as f32
        let y: f32 = UnsafeRawBuffer.load<f64>(scratch, at: 1) as f32
        let inside: bool = AppKitEvents.inContent(x, y, size)
        if nsType == 1 {
            if !inside { return UIEvent.none() }
            UnsafeRawBuffer.store<u64>(scratch, at: 10, 1)
            return UIEvent.fromAppKit(EventKind.pointerDown(), x: x, y: y, windowHeight: size.height)
        }
        if nsType == 5 {
            if !inside { return AppKitEvents.clearHoverOnce(scratch) }
            UnsafeRawBuffer.store<u64>(scratch, at: 10, 1)
            return UIEvent.fromAppKit(EventKind.pointerMoved(), x: x, y: y, windowHeight: size.height)
        }
        if nsType == 9 { return AppKitEvents.clearHoverOnce(scratch) }
        UIEvent.fromAppKit(nsType == 2 ? EventKind.pointerUp() : EventKind.pointerMoved(), x: x, y: y, windowHeight: size.height)
    }

    private fun translateScroll(event: u64, nsWindow: u64, scratch: u64, size: Size) -> UIEvent spec { effects unsafe } {
        if nsWindow == 0 || ObjC.msg0(event, "window") != nsWindow { return UIEvent.none() }
        ObjC.msgPoint0(event, "locationInWindow", scratch)
        let x: f32 = UnsafeRawBuffer.load<f64>(scratch, at: 0) as f32
        let ay: f32 = UnsafeRawBuffer.load<f64>(scratch, at: 1) as f32
        if !AppKitEvents.inContent(x, ay, size) { return UIEvent.none() }
        let precise: u32 = (ObjC.msg0(event, "hasPreciseScrollingDeltas") & 255) != 0 ? 1 : 0
        let mods: u32 = precise
            | (((ObjC.msg0(event, "phase") & 63) as u32) << 1)
            | (((ObjC.msg0(event, "momentumPhase") & 63) as u32) << 7)
        UIEvent.wheel(x: x, y: size.height - ay, deltaY: ObjC.msgFloat0(event, "scrollingDeltaY") as f32, modifiers: mods)
    }

    /// Translates one AppKit `NSEvent` targeting `nsWindow` into a `UIEvent` (drops out-of-window hover/clicks/scrolls).
    pub fun translate(event: u64, nsWindow: u64, nsType: u64, scratch: u64, size: Size) -> UIEvent spec { effects unsafe } {
        if nsType == 1 || nsType == 2 || nsType == 5 || nsType == 6 || nsType == 9 {
            return AppKitEvents.translatePointer(event: event, nsWindow: nsWindow, nsType: nsType, scratch: scratch, size: size)
        }
        if nsType == 10 {
            if nsWindow != 0 && ObjC.msg0(event, "window") != nsWindow { return UIEvent.none() }
            return UIEvent.keyDown(ObjC.msg0(event, "keyCode") as u32, modifiers: ObjC.msg0(event, "modifierFlags") as u32)
        }
        if nsType == 22 { return AppKitEvents.translateScroll(event: event, nsWindow: nsWindow, scratch: scratch, size: size) }
        UIEvent.none()
    }
}
