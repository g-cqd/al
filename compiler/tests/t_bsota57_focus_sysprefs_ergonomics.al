/// End-to-End Cross-Platform Regression Suite — `BSOTA-57 W87-C` (`t1083`):
/// Unified Apple `SystemA11yPrefs` Presets + One-Call Resolution Bridge (`BackdropConfig`, `SpringParameters`,
/// `SymbolTransition`, `FramePacer`) & `FocusEngine` Tab / Shift+Tab / `focusFirst` / `focusLast` / Modal Trap (`0` leaks).
proven mod compiler.tests.t_bsota57_focus_sysprefs_ergonomics

use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.a11y.a11y_tree
use al.std.ui.a11y.focus_engine
use al.std.ui.a11y.sys_prefs
use al.std.ui.motion.animation
use al.std.ui.motion.frame_pacer
use al.std.ui.motion.symbol_transition
use al.std.ui.window.window_backdrop

test "t1083 #1: SystemA11yPrefs presets & one-call resolution across Backdrop, Spring, SymbolTransition & FramePacer" {
    let stdP: SystemA11yPrefs = SystemA11yPrefs.standard(isDark: true)
    let hcP: SystemA11yPrefs = SystemA11yPrefs.highContrast(isDark: false)
    let rmP: SystemA11yPrefs = SystemA11yPrefs.reducedMotion(isDark: true)
    let maxP: SystemA11yPrefs = SystemA11yPrefs.maximumAccessibility(isDark: true)

    expect(!stdP.increaseContrast && !stdP.reduceMotion && !stdP.reduceTransparency)
    expect(hcP.increaseContrast && hcP.reduceTransparency && hcP.differentiateWithoutColor && !hcP.isDarkMode)
    expect(rmP.reduceMotion && !rmP.reduceTransparency)
    expect(maxP.reduceTransparency && maxP.reduceMotion && maxP.increaseContrast && maxP.differentiateWithoutColor && maxP.fontScale == 1.25)

    // One-call BackdropConfig resolution
    let glass = BackdropConfig.liquidGlass(clear: true, opaqueRGBA: 0x1114_1CFF)
    expect(stdP.resolveBackdrop(glass).mode == WindowMaterialMode.liquidGlass)
    expect(hcP.resolveBackdrop(glass).mode == WindowMaterialMode.opaque)
    expect(maxP.resolveBackdrop(glass).mode == WindowMaterialMode.opaque)

    // One-call SpringParameters resolution
    let bouncy = SpringParameters.bouncy()
    expect(stdP.resolveSpring(bouncy).regime() == 0)
    expect(rmP.resolveSpring(bouncy).regime() == 1 && maxP.resolveSpring(bouncy).regime() == 1)

    // One-call SymbolTransition resolution
    let sym = SymbolTransition(effect: SymbolEffectKind.magicReplace, scope: SymbolTransitionScope.byLayer())
    let symStd: SymbolTransition = stdP.resolveSymbolTransition(sym)
    let symMax: SymbolTransition = maxP.resolveSymbolTransition(sym)
    expect(!symStd.reducedMotion && symStd.effect == SymbolEffectKind.magicReplace)
    expect(symMax.reducedMotion && symMax.effect == SymbolEffectKind.replace && symMax.scope == SymbolTransitionScope.wholeSymbol())

    // One-call FramePacer resolution
    let fpPro: FramePacer = stdP.resolveFramePacer(proMotion: true)
    let fpRm: FramePacer = rmP.resolveFramePacer(proMotion: true)
    let fpLow: FramePacer = maxP.resolveFramePacer(proMotion: true, lowPower: true)
    expect(FloatMath.isApproximatelyEqual(fpPro.activeTargetHz, 120.0, tolerance: 0.1))
    expect(FloatMath.isApproximatelyEqual(fpRm.activeTargetHz, 60.0, tolerance: 0.1))
    expect(FloatMath.isApproximatelyEqual(fpLow.activeTargetHz, 30.0, tolerance: 0.1))
}

test "t1083 #2: FocusEngine focusFirst/focusLast, isFocused, handleTabKey wrap-around & modal Sheet focus trap (0 leaks)" {
    let tree = A11yTree(capacity: 32)
    defer { tree.release() }

    // Window with 3 focusable controls (ids 10, 11, 12)
    tree.beginFrame()
    let win: u32 = tree.pushNode(nodeId: 1, parentIdx: A11yTree.noNode, role: .window, state: A11yState.none, actionTag: 0, bounds: Rect(x: 0.0, y: 0.0, width: 640.0, height: 480.0))
    _ = tree.pushNode(nodeId: 10, parentIdx: win, role: .button, state: A11yState.none, actionTag: 100, bounds: Rect(x: 16.0, y: 16.0, width: 80.0, height: 28.0), label: "First")
    _ = tree.pushNode(nodeId: 11, parentIdx: win, role: .button, state: A11yState.none, actionTag: 101, bounds: Rect(x: 104.0, y: 16.0, width: 80.0, height: 28.0), label: "Middle")
    _ = tree.pushNode(nodeId: 12, parentIdx: win, role: .button, state: A11yState.none, actionTag: 102, bounds: Rect(x: 192.0, y: 16.0, width: 80.0, height: 28.0), label: "Last")
    _ = tree.commitFrame()

    var eng = FocusEngine()
    expect(!eng.isFocused(nodeId: 10))
    let fFirst: FocusOutcome = eng.focusFirst(tree)
    expect(fFirst.kind == .focusMoved && eng.isFocused(nodeId: 10) && eng.showFocusRing)
    let fNext: FocusOutcome = eng.handleTabKey(tree, shiftHeld: false)
    expect(fNext.kind == .focusMoved && eng.isFocused(nodeId: 11))
    let fLast: FocusOutcome = eng.focusLast(tree)
    expect(fLast.kind == .focusMoved && eng.isFocused(nodeId: 12))
    // Forward wrap-around: 12 -> 10; Reverse Shift+Tab wrap-around: 10 -> 12
    let fWrapFwd: FocusOutcome = eng.handleTabKey(tree, shiftHeld: false)
    expect(fWrapFwd.kind == .focusMoved && eng.isFocused(nodeId: 10))
    let fWrapBack: FocusOutcome = eng.handleTabKey(tree, shiftHeld: true)
    expect(fWrapBack.kind == .focusMoved && eng.isFocused(nodeId: 12))

    // Present a modal Sheet with 2 buttons (ids 21, 22): focus MUST trap strictly inside modal & restore id=12 on Escape!
    tree.beginFrame()
    let win2: u32 = tree.pushNode(nodeId: 1, parentIdx: A11yTree.noNode, role: .window, state: A11yState.none, actionTag: 0, bounds: Rect(x: 0.0, y: 0.0, width: 640.0, height: 480.0))
    _ = tree.pushNode(nodeId: 12, parentIdx: win2, role: .button, state: A11yState.none, actionTag: 102, bounds: Rect(x: 192.0, y: 16.0, width: 80.0, height: 28.0), label: "Last")
    let sheet: u32 = tree.pushNode(nodeId: 20, parentIdx: win2, role: .sheet, state: A11yState.modal, actionTag: 200, bounds: Rect(x: 120.0, y: 80.0, width: 320.0, height: 220.0), label: "Confirm")
    _ = tree.pushNode(nodeId: 21, parentIdx: sheet, role: .button, state: A11yState.none, actionTag: 201, bounds: Rect(x: 140.0, y: 240.0, width: 80.0, height: 28.0), label: "Cancel")
    _ = tree.pushNode(nodeId: 22, parentIdx: sheet, role: .button, state: A11yState.defaultButton, actionTag: 202, bounds: Rect(x: 240.0, y: 240.0, width: 80.0, height: 28.0), label: "Confirm")
    _ = tree.commitFrame()

    eng.syncModalScope(tree)
    expect(eng.isFocused(nodeId: 21))
    _ = eng.handleTabKey(tree, shiftHeld: false)
    expect(eng.isFocused(nodeId: 22))
    _ = eng.handleTabKey(tree, shiftHeld: false)
    expect(eng.isFocused(nodeId: 21))
    let dismissed: FocusOutcome = eng.handleKey(tree, keyCode: 53, modifiers: 0)
    expect(dismissed.kind == .dismissedModal && eng.isFocused(nodeId: 12))
}
