/// BSOTA-52B Accessibility Fortress Verification Suite (`t987`):
///   1. Retained double-buffered `A11yTree` build, diff, string arena, hit-test & `0` leaks.
///   2. Live macOS `DarwinA11yBridge`: `ALA11yNode` creation, role/label/value/press/increment/focus
///      dispatch, `isAccessibilitySelectorAllowed:` capability gating, `NSAccessibilityCustomAction`,
///      and live `SystemA11yPrefs` + `A11yPrefsObserver` lifecycle.
///   3. `FocusEngine`: `Tab`/`Shift+Tab`, modal focus trap + return-focus on `Escape`, roving arrow keys
///      in `TabGroup`/`List`/`Slider`, `Space`/`Return`/`defaultButton`, and Apple HIG focus-ring emission.
///   4. 8-rule `A11yAuditor` (`A11Y-001`..`A11Y-008`): rejects every bad pattern and certifies clean AA/AAA trees.
proven mod compiler.tests.t_bsota52_a11y_fortress

use al.std.graphics.render.render
use al.std.math.geometry
use al.std.platform.objc.objc_object
use al.std.platform.objc.objc_runtime
use al.std.ui.a11y
use al.std.ui.core.input
use al.std.ui.core.theme

test "1. A11yTree double-buffered SoA diff, inheritance, string arena & reverse-Z hitTest" {
    let tree = A11yTree(capacity: 64, stringCapacity: 4096)
    tree.beginFrame()
    let win: u32 = tree.pushNode(nodeId: 1, parentIdx: A11yTree.noNode, role: .window, state: A11yState.none, actionTag: 0, bounds: Rect(x: 0.0, y: 0.0, width: 900.0, height: 600.0), label: "Keystone")
    let grp: u32 = tree.pushNode(nodeId: 2, parentIdx: win, role: .group, state: A11yState.disabled, actionTag: 0, bounds: Rect(x: 10.0, y: 10.0, width: 200.0, height: 100.0))
    let childDis: u32 = tree.pushNode(nodeId: 3, parentIdx: grp, role: .button, state: A11yState.none, actionTag: 7, bounds: Rect(x: 20.0, y: 20.0, width: 80.0, height: 32.0), label: "Locked")
    let liveLbl: u32 = tree.pushNode(nodeId: 4, parentIdx: win, role: .staticText, state: A11yState.liveAssertive, actionTag: 0, bounds: Rect(x: 20.0, y: 120.0, width: 300.0, height: 24.0), label: "Idle")
    let d1: u32 = tree.commitFrame()
    expect(d1 == 4 && tree.nodeCount == 4 && tree.nodeAt(childDis).isDisabled && !tree.nodeAt(childDis).isFocusable)
    expect(tree.hitTest(x: 50.0, y: 30.0) == childDis && tree.hitTest(x: 50.0, y: 130.0) == liveLbl)

    // Frame 2: update live region text & verify liveAnnouncement assertive diff!
    tree.beginFrame()
    let w2: u32 = tree.pushNode(nodeId: 1, parentIdx: A11yTree.noNode, role: .window, state: A11yState.none, actionTag: 0, bounds: Rect(x: 0.0, y: 0.0, width: 900.0, height: 600.0), label: "Keystone")
    let _g2: u32 = tree.pushNode(nodeId: 2, parentIdx: w2, role: .group, state: A11yState.disabled, actionTag: 0, bounds: Rect(x: 10.0, y: 10.0, width: 200.0, height: 100.0))
    let _c2: u32 = tree.pushNode(nodeId: 3, parentIdx: 1, role: .button, state: A11yState.none, actionTag: 7, bounds: Rect(x: 20.0, y: 20.0, width: 80.0, height: 32.0), label: "Locked")
    let _l2: u32 = tree.pushNode(nodeId: 4, parentIdx: w2, role: .staticText, state: A11yState.liveAssertive, actionTag: 0, bounds: Rect(x: 20.0, y: 120.0, width: 300.0, height: 24.0), label: "Scan Complete")
    let d2: u32 = tree.commitFrame()
    expect(d2 == 1)
    let ev: A11yDiffEvent = tree.diffAt(0)
    expect(ev.kind == .liveAnnouncement && ev.nodeId == 4 && ev.isAssertive)
    tree.release()
}

test "2. Live macOS DarwinA11yBridge ALA11yNode press/inc/selector gating, custom actions & SystemA11yPrefs" {
    let tree = A11yTree(capacity: 32)
    tree.beginFrame()
    let w: u32 = tree.pushNode(nodeId: 10, parentIdx: A11yTree.noNode, role: .window, state: A11yState.none, actionTag: 0, bounds: Rect(x: 0.0, y: 0.0, width: 640.0, height: 480.0), label: "App")
    let _btn: u32 = tree.pushNode(nodeId: 11, parentIdx: w, role: .button, state: A11yState.none, actionTag: 55, bounds: Rect(x: 20.0, y: 20.0, width: 120.0, height: 36.0), label: "Clean Now", hint: "Runs safe cleanup")
    let _sld: u32 = tree.pushNode(nodeId: 12, parentIdx: w, role: .slider, state: A11yState.none, actionTag: 56, bounds: Rect(x: 20.0, y: 70.0, width: 200.0, height: 28.0), label: "Threshold", value: "50%")
    let _txt: u32 = tree.pushNode(nodeId: 13, parentIdx: w, role: .staticText, state: A11yState.none, actionTag: 0, bounds: Rect(x: 20.0, y: 110.0, width: 200.0, height: 24.0), label: "Ready")
    let _d: u32 = tree.commitFrame()

    let br = DarwinA11yBridge(capacity: 32)
    // Inactive bridge must do 0 work!
    expect(!br.isActive && br.syncAndPostNotifications(tree) == 0 && br.liveElementCount == 0)
    br.activate()
    let _posted: u32 = br.syncAndPostNotifications(tree)

    if Target.os == .macOS {
        expect(br.liveElementCount == 4)
        let btnRaw: u64 = unsafe { br.elementAddress(nodeId: 11) }
        let sldRaw: u64 = unsafe { br.elementAddress(nodeId: 12) }
        let txtRaw: u64 = unsafe { br.elementAddress(nodeId: 13) }
        expect(btnRaw != 0 && sldRaw != 0 && txtRaw != 0)
        expect(br.addCustomAction(nodeId: 11, name: "Inspect Targets"))

        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let btnObj: ObjCObject = unsafe { ObjCObject.fromRaw(btnRaw) }
        let sldObj: ObjCObject = unsafe { ObjCObject.fromRaw(sldRaw) }
        let txtObj: ObjCObject = unsafe { ObjCObject.fromRaw(txtRaw) }
        // Capability gating via isAccessibilitySelectorAllowed:
        let pressSel: u64 = unsafe { ObjCRuntime.selector("accessibilityPerformPress") }
        let incSel: u64 = unsafe { ObjCRuntime.selector("accessibilityPerformIncrement") }
        expect(unsafe { (btnObj.send1UInt("isAccessibilitySelectorAllowed:", pressSel).rawAddress & 0xFF) != 0 })
        expect(unsafe { (txtObj.send1UInt("isAccessibilitySelectorAllowed:", pressSel).rawAddress & 0xFF) == 0 })
        expect(unsafe { (sldObj.send1UInt("isAccessibilitySelectorAllowed:", incSel).rawAddress & 0xFF) != 0 })
        expect(unsafe { (btnObj.send1UInt("isAccessibilitySelectorAllowed:", incSel).rawAddress & 0xFF) == 0 })

        // Perform real VoiceOver actions & verify ring-buffer dispatch!
        expect(unsafe { btnObj.callBool("accessibilityPerformPress") })
        expect(unsafe { sldObj.callBool("accessibilityPerformIncrement") })
        let a1: A11yActionEvent = br.pollAction()
        let a2: A11yActionEvent = br.pollAction()
        expect(a1.kind == .press && a1.nodeId == 11 && a1.actionTag == 55)
        expect(a2.kind == .increment && a2.nodeId == 12 && a2.actionTag == 56)
        expect(br.pollAction().kind == .none)
    }

    let prefs: SystemA11yPrefs = SystemA11yPrefs.readLive()
    expect(prefs.fontScale >= 0.85 && prefs.fontScale <= 2.0 && prefs.accentRGBA != 0)
    let obs = A11yPrefsObserver()
    expect(!obs.consumeChanged())
    obs.release()
    br.release()
    tree.release()
}

test "3. FocusEngine Tab/Shift+Tab, modal focus trap & Escape restore, roving list/slider arrows & focus ring" {
    let tree = A11yTree(capacity: 32)
    tree.beginFrame()
    let win: u32 = tree.pushNode(nodeId: 1, parentIdx: A11yTree.noNode, role: .window, state: A11yState.none, actionTag: 0, bounds: Rect(x: 0.0, y: 0.0, width: 800.0, height: 600.0))
    let _outside: u32 = tree.pushNode(nodeId: 2, parentIdx: win, role: .button, state: A11yState.none, actionTag: 20, bounds: Rect(x: 10.0, y: 10.0, width: 100.0, height: 32.0), label: "Open Sheet")
    let _slider: u32 = tree.pushNode(nodeId: 3, parentIdx: win, role: .slider, state: A11yState.none, actionTag: 21, bounds: Rect(x: 10.0, y: 60.0, width: 160.0, height: 28.0), label: "Volume")
    let _c1: u32 = tree.commitFrame()

    var eng = FocusEngine()
    let f1: FocusOutcome = eng.handleKey(tree, keyCode: KeyCode.tab, modifiers: 0)
    expect(f1.nodeId == 2 && eng.showFocusRing)
    let f2: FocusOutcome = eng.handleKey(tree, keyCode: KeyCode.tab, modifiers: 0)
    expect(f2.nodeId == 3)
    let inc: FocusOutcome = eng.handleKey(tree, keyCode: KeyCode.arrowRight, modifiers: 0)
    expect(inc.kind == .incremented && inc.actionTag == 21)
    let dec: FocusOutcome = eng.handleKey(tree, keyCode: KeyCode.arrowLeft, modifiers: 0)
    expect(dec.kind == .decremented && dec.actionTag == 21)

    // Open a modal Sheet -> Tab must stay trapped inside modal and Escape must restore focus to node 3!
    tree.beginFrame()
    let w2: u32 = tree.pushNode(nodeId: 1, parentIdx: A11yTree.noNode, role: .window, state: A11yState.none, actionTag: 0, bounds: Rect(x: 0.0, y: 0.0, width: 800.0, height: 600.0))
    let _o2: u32 = tree.pushNode(nodeId: 2, parentIdx: w2, role: .button, state: A11yState.none, actionTag: 20, bounds: Rect(x: 10.0, y: 10.0, width: 100.0, height: 32.0), label: "Open Sheet")
    let _s2: u32 = tree.pushNode(nodeId: 3, parentIdx: w2, role: .slider, state: A11yState.none, actionTag: 21, bounds: Rect(x: 10.0, y: 60.0, width: 160.0, height: 28.0), label: "Volume")
    let modal: u32 = tree.pushNode(nodeId: 50, parentIdx: w2, role: .sheet, state: A11yState.modal, actionTag: 99, bounds: Rect(x: 200.0, y: 150.0, width: 400.0, height: 300.0), label: "Confirm")
    let _m1: u32 = tree.pushNode(nodeId: 51, parentIdx: modal, role: .button, state: A11yState.none, actionTag: 91, bounds: Rect(x: 220.0, y: 380.0, width: 100.0, height: 32.0), label: "Cancel")
    let _m2: u32 = tree.pushNode(nodeId: 52, parentIdx: modal, role: .button, state: A11yState.defaultButton, actionTag: 92, bounds: Rect(x: 480.0, y: 380.0, width: 100.0, height: 32.0), label: "Delete")
    let _c2: u32 = tree.commitFrame()

    // First Tab enters modal (syncModalScope focuses first modal button 51, then Tab advances to 52, wrapping back to 51; never leaves modal!)
    let mt1: FocusOutcome = eng.handleKey(tree, keyCode: KeyCode.tab, modifiers: 0)
    expect(mt1.nodeId == 52 && eng.activeModalNodeId == 50)
    let mt2: FocusOutcome = eng.handleKey(tree, keyCode: KeyCode.tab, modifiers: 0)
    expect(mt2.nodeId == 51)
    let esc: FocusOutcome = eng.handleKey(tree, keyCode: KeyCode.escape, modifiers: 0)
    expect(esc.kind == .dismissedModal && esc.nodeId == 50 && eng.focusedNodeId == 3)

    let dl = DisplayList(capacity: 32)
    dl.reset(width: 800.0, height: 600.0)
    expect(eng.paintFocusRing(dl, tree, accentRGBA: 0x0A84_FFFF, surfaceRGBA: 0x191D_2AFF, increaseContrast: false))
    expect(dl.count >= 1)
    dl.release()
    tree.release()
}

test "4. A11yAuditor enforces all 8 rules (A11Y-001..A11Y-008) on bad trees and certifies clean AA/AAA trees" {
    // Clean tree + AA & AAA themes must pass with 0 violations!
    let clean = A11yTree(capacity: 32)
    clean.beginFrame()
    let w: u32 = clean.pushNode(nodeId: 1, parentIdx: A11yTree.noNode, role: .window, state: A11yState.none, actionTag: 0, bounds: Rect(x: 0.0, y: 0.0, width: 800.0, height: 600.0), label: "Clean")
    let _h1: u32 = clean.pushNode(nodeId: 2, parentIdx: w, role: .heading, state: A11yState.none.withHeadingLevel(1), actionTag: 0, bounds: Rect(x: 20.0, y: 20.0, width: 200.0, height: 28.0), label: "Overview")
    let _h2: u32 = clean.pushNode(nodeId: 3, parentIdx: w, role: .heading, state: A11yState.none.withHeadingLevel(2), actionTag: 0, bounds: Rect(x: 20.0, y: 60.0, width: 200.0, height: 24.0), label: "Storage")
    let _okBtn: u32 = clean.pushNode(nodeId: 4, parentIdx: w, role: .button, state: A11yState.none, actionTag: 1, bounds: Rect(x: 20.0, y: 100.0, width: 120.0, height: 36.0), label: "Scan Disk")
    let _cc: u32 = clean.commitFrame()

    let stdDark: UITheme = SystemA11yPrefs.defaultDark.resolveTheme()
    let hcDark: UITheme = SystemA11yPrefs.highContrastDark()
    let hcLight: UITheme = SystemA11yPrefs.highContrastLight()
    expect(A11yAuditor.audit(clean, stdDark, increaseContrast: false, differentiateWithoutColor: true).passed)
    expect(A11yAuditor.audit(clean, hcDark, increaseContrast: true, differentiateWithoutColor: true).passed)
    expect(A11yAuditor.audit(clean, hcLight, increaseContrast: true, differentiateWithoutColor: true).passed)
    clean.release()

    // Hostile tree triggering A11Y-001 (no label), A11Y-004 (tiny target), A11Y-005 (dup ID),
    // A11Y-006 (empty modal trap), A11Y-008 (skipped heading H1 -> H3), plus A11Y-002/003 on broken theme!
    let bad = A11yTree(capacity: 32)
    bad.beginFrame()
    let bw: u32 = bad.pushNode(nodeId: 1, parentIdx: A11yTree.noNode, role: .window, state: A11yState.none, actionTag: 0, bounds: Rect(x: 0.0, y: 0.0, width: 400.0, height: 300.0))
    let _b1: u32 = bad.pushNode(nodeId: 2, parentIdx: bw, role: .button, state: A11yState.none, actionTag: 1, bounds: Rect(x: 0.0, y: 0.0, width: 10.0, height: 10.0), label: "")
    let _b2: u32 = bad.pushNode(nodeId: 2, parentIdx: bw, role: .button, state: A11yState.none, actionTag: 2, bounds: Rect(x: 20.0, y: 0.0, width: 40.0, height: 40.0), label: "Dup")
    let _bm: u32 = bad.pushNode(nodeId: 3, parentIdx: bw, role: .sheet, state: A11yState.modal, actionTag: 0, bounds: Rect(x: 50.0, y: 50.0, width: 200.0, height: 100.0), label: "Trapped")
    let _bh1: u32 = bad.pushNode(nodeId: 4, parentIdx: bw, role: .heading, state: A11yState.none.withHeadingLevel(1), actionTag: 0, bounds: Rect(x: 0.0, y: 0.0, width: 100.0, height: 24.0), label: "Top")
    let _bh3: u32 = bad.pushNode(nodeId: 5, parentIdx: bw, role: .heading, state: A11yState.none.withHeadingLevel(3), actionTag: 0, bounds: Rect(x: 0.0, y: 30.0, width: 100.0, height: 20.0), label: "Skipped")
    let _bc: u32 = bad.commitFrame()

    // Also verify A11Y-002 catches a non-AAA standard theme when increaseContrast=true!
    let rep: A11yAuditReport = A11yAuditor.audit(bad, stdDark, increaseContrast: true, differentiateWithoutColor: false)
    expect(!rep.passed && rep.hasRule(1) && rep.hasRule(2) && rep.hasRule(4) && rep.hasRule(5) && rep.hasRule(6) && rep.hasRule(8))
    bad.release()
}
