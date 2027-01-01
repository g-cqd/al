/// Wave 129 (`t1326`): End-to-End Verification for UTF-8 Grapheme/Codepoint Caret, Selection,
/// Bounded 64 KiB Clipboard, BiDi Sanitization, IME Marked-Text Composition (`TextEditBuffer`),
/// and Multi-Window `WindowRegistry` Routing & Capture-Shield Lifecycle (`0` leaks).
proven mod t_ui_text_edit_and_multiwindow

use al.std.ui.controls.text_edit
use al.std.ui.window.window_manager

fun spanEq(_ a: Span<u8>, aLen: usize, _ b: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if aLen != b.count { return false }
    for i in 0..aLen {
        if a[i] != b[i] { return false }
    }
    true
}

suite "W129-5: UTF-8 TextEditBuffer, Bounded Clipboard, IME & Multi-Window WindowRegistry" {
    test "UTF-8 caret navigation, selection, copySelectionInto & delete never split multi-byte scalars" {
        let ed = TextEditBuffer(capacity: 256)
        defer { ed.release() }

        // "héllo 🚀" = 'h'(1) + 'é'(2) + 'l'(1) + 'l'(1) + 'o'(1) + ' '(1) + '🚀'(4) = 11 UTF-8 bytes
        let inserted: u32 = ed.insertBytes("héllo 🚀")
        expect(inserted == 11 && ed.byteLen == 11 && ed.caretByte == 11)

        // Move left across 4-byte emoji 🚀 -> byte 7 (never 10/9/8!)
        ed.moveLeft()
        expect(ed.caretByte == 7 && ed.anchorByte == 7)

        // Shift+Right selects the entire 4-byte emoji 🚀 -> [7, 11)
        ed.moveRight(extendSelection: true)
        expect(ed.selStart() == 7 && ed.selEnd() == 11 && ed.hasSelection)
        var clip = Span<u8>(stack: 32)
        let copied: usize = ed.copySelectionInto(&clip)
        expect(spanEq(clip, aLen: copied, "🚀"))

        // Delete selection removes entire 🚀 cleanly -> "héllo " (7 bytes)
        expect(ed.deleteSelection() && ed.byteLen == 7 && ed.caretByte == 7)

        // Move word left -> jumps over "héllo " to byte 0!
        ed.moveWordLeft()
        expect(ed.caretByte == 0)

        // Move right across 'h' (1) then 'é' (2) -> byte 3 (never lands mid-'é'!)
        ed.moveRight()
        expect(ed.caretByte == 1)
        ed.moveRight()
        expect(ed.caretByte == 3)

        // Delete backward removes entire 2-byte 'é' -> "hllo " (5 bytes)
        expect(ed.deleteBackward() && ed.byteLen == 5 && ed.caretByte == 1)
        var all = Span<u8>(stack: 32)
        let allLen: usize = ed.copyAllInto(&all)
        expect(spanEq(all, aLen: allLen, "hllo "))

        // Word-right, home, end, selectAll
        ed.moveWordRight()
        expect(ed.caretByte == 4)
        ed.home()
        expect(ed.caretByte == 0)
        ed.end(extendSelection: true)
        expect(ed.selStart() == 0 && ed.selEnd() == 5)
        ed.selectAll()
        expect(ed.selStart() == 0 && ed.selEnd() == 5)
    }

    test "64 KiB bounded paste cap & BiDi/control sanitization protect buffer integrity" {
        // RUP-certified helper bounds
        expect(TextEditMath.clampedPasteBytes(requested: 100_000, maxPaste: 65_536) == 65_536)
        expect(TextEditMath.clampedPasteBytes(requested: 128, maxPaste: 65_536) == 128)
        expect(TextEditMath.selStart(anchor: 9, caret: 3, byteLen: 12) == 3)
        expect(TextEditMath.selEnd(anchor: 9, caret: 3, byteLen: 12) == 9)

        // BiDi Trojan-Source RLO (U+202E = E2 80 AE) & ASCII control (0x07 BEL) stripped when sanitize: true
        var hostile = Span<u8>(stack: 8)
        hostile[0] = 'O'
        hostile[1] = 0xE2
        hostile[2] = 0x80
        hostile[3] = 0xAE
        hostile[4] = 0x07
        hostile[5] = 'K'
        let ed = TextEditBuffer(capacity: 64)
        defer { ed.release() }
        let kept: u32 = ed.insertBytes(hostile[0..6], sanitize: true)
        expect(kept == 2 && ed.byteLen == 2)
        var out = Span<u8>(stack: 16)
        let n: usize = ed.copyAllInto(&out)
        expect(spanEq(out, aLen: n, "OK"))

        // Bounded capacity never splits a trailing 4-byte emoji when only 2 bytes remain
        let tight = TextEditBuffer(capacity: 16)
        defer { tight.release() }
        expect(tight.insertBytes("0123456789abcd") == 14)
        expect(tight.insertBytes("🚀") == 0 && tight.byteLen == 14)
    }

    test "IME marked-text composition set/update/commit/cancel round-trip on multi-byte CJK" {
        let ed = TextEditBuffer(capacity: 128)
        defer { ed.release() }
        expect(ed.insertBytes("Hi ") == 3)

        // Start IME composition with CJK "に" (3 bytes), then update to "日本" (6 bytes)
        expect(ed.setMarkedText("に", selectedOffset: 3) == 3)
        let st1: ImeComposition = ed.imeState()
        expect(st1.active && st1.markedStart == 3 && st1.markedLen == 3 && ed.byteLen == 6)

        expect(ed.setMarkedText("日本", selectedOffset: 6) == 6)
        let st2: ImeComposition = ed.imeState()
        expect(st2.active && st2.markedStart == 3 && st2.markedLen == 6 && ed.byteLen == 9)

        // Commit keeps "Hi 日本"
        expect(ed.commitMarkedText() == 6 && !ed.imeState().active && ed.byteLen == 9)
        var out1 = Span<u8>(stack: 32)
        let n1: usize = ed.copyAllInto(&out1)
        expect(spanEq(out1, aLen: n1, "Hi 日本"))

        // Start another composition and cancel -> restores exact pre-composition buffer & caret!
        expect(ed.setMarkedText("語") == 3 && ed.byteLen == 12 && ed.imeState().active)
        expect(ed.cancelMarkedText() && !ed.imeState().active && ed.byteLen == 9 && ed.caretByte == 9)
        var out2 = Span<u8>(stack: 32)
        let n2: usize = ed.copyAllInto(&out2)
        expect(spanEq(out2, aLen: n2, "Hi 日本"))
    }

    test "WindowRegistry multi-window lifecycle, modal-first key routing, 32-slot cap & captureShield" {
        let reg = WindowRegistry()
        defer { reg.release() }
        expect(reg.isEmpty && reg.activeWindowId() == 0 && !reg.hasCaptureShieldActive())

        // Register main window + inspector window
        expect(reg.registerWindow(windowId: 10, titleHash: WindowRegistry.hashTitle("Main"), width: 1440.0, height: 900.0, scale: 2.0))
        expect(reg.registerWindow(windowId: 20, titleHash: WindowRegistry.hashTitle("Inspector"), width: 380.0, height: 640.0, scale: 2.0))
        expect(reg.count == 2 && reg.activeWindowId() == 20 && reg.routeKeyEvent(targetId: 10) == 20)

        // Duplicate windowId or windowId == 0 rejected
        expect(!reg.registerWindow(windowId: 10, titleHash: 0, width: 100.0, height: 100.0))
        expect(!reg.registerWindow(windowId: 0, titleHash: 0, width: 100.0, height: 100.0))

        // Focus back to Main (10)
        expect(reg.setFocused(windowId: 10) && reg.activeWindowId() == 10 && reg.routeKeyEvent(targetId: 20) == 10)

        // Open a Modal Sheet (30) with captureShield enabled -> captures ALL key routing regardless of targetId!
        expect(reg.registerWindow(
            windowId: 30, titleHash: WindowRegistry.hashTitle("Vault Auth"),
            width: 420.0, height: 280.0, scale: 2.0, isVisible: true, isModal: true, captureShield: true
        ))
        expect(reg.activeWindowId() == 30)
        expect(reg.routeKeyEvent(targetId: 10) == 30)
        expect(reg.routeKeyEvent(targetId: 20) == 30)
        expect(reg.hasCaptureShieldActive())

        let modalSlot: WindowSlot = reg.getWindow(windowId: 30)
        expect(modalSlot.windowId == 30 && modalSlot.isModal && modalSlot.isFocused && modalSlot.captureShield)

        // Closing modal promotes topmost remaining window (10) & clears captureShield!
        expect(reg.closeWindow(windowId: 30))
        expect(reg.count == 2 && reg.activeWindowId() == 10 && reg.routeKeyEvent(targetId: 10) == 10)
        expect(!reg.hasCaptureShieldActive())

        // Toggle captureShield on Main (10)
        expect(reg.setCaptureShield(windowId: 10, enabled: true) && reg.hasCaptureShieldActive())
        expect(reg.setCaptureShield(windowId: 10, enabled: false) && !reg.hasCaptureShieldActive())

        // Fill remaining 30 slots up to maxWindows == 32; 33rd rejected cleanly!
        for k in 0..30 {
            expect(reg.registerWindow(windowId: 100 +% (k as u32), titleHash: k as u64, width: 320.0, height: 240.0))
        }
        expect(reg.count == 32)
        expect(!reg.registerWindow(windowId: 999, titleHash: 0, width: 320.0, height: 240.0))
    }
}
