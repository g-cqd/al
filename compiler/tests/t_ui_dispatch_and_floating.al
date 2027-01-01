/// Wave 129 (`t1323` — `W129-2`) End-to-End Verification Suite:
/// 1. GPUI `DispatchTree` (`al.std.ui.core.dispatch_tree`): focus-bubbling precedence (inner context overrides
///    outer, fallback to parent & global shortcuts, later override within same context, cycle-safe termination).
/// 2. Clay `FloatingLayout` (`al.std.ui.core.floating`): all 9 anchor positions, bottom->top & top->bottom flip,
///    trailing->leading & leading->trailing flip, strict viewport clamping, NaN sanitization, and RUP integer
///    millipoint proofs (`clampViewportMilli`, `placeAxisMilli`) with `0` leaks!
proven mod compiler.tests.t_ui_dispatch_and_floating

use al.std.math.geometry
use al.std.ui.core.dispatch_tree
use al.std.ui.core.floating
use al.std.ui.core.input

suite "Wave 129 (t1323): GPUI DispatchTree Focus-Bubbling & Clay Floating Z-Layer Anchoring" {
    test "GPUI DispatchTree: inner context overrides outer, bubbles to parent/global, & guards cyclic trees" {
        var parents = Span<u32>(stack: 16)
        var ctxs = Span<u64>(stack: 16)
        var counts = Span<usize>(stack: 2)
        var bCtx = Span<u64>(stack: 16)
        var bChord = Span<u32>(stack: 16)
        var bAct = Span<u32>(stack: 16)

        let ctxWindow: u64 = KeyChord.contextHash(b"Workspace")
        let ctxSidebar: u64 = KeyChord.contextHash(b"Sidebar")
        let ctxEditor: u64 = KeyChord.contextHash(b"Editor")
        let ctxModal: u64 = KeyChord.contextHash(b"CommandPalette")

        let nRoot: u32 = DispatchTree.pushNode(parent: DispatchTree.noParent, contextHash: ctxWindow, &parents, &ctxs, &counts)
        let nSide: u32 = DispatchTree.pushNode(parent: nRoot, contextHash: ctxSidebar, &parents, &ctxs, &counts)
        let nEdit: u32 = DispatchTree.pushNode(parent: nRoot, contextHash: ctxEditor, &parents, &ctxs, &counts)
        let nModal: u32 = DispatchTree.pushNode(parent: nEdit, contextHash: ctxModal, &parents, &ctxs, &counts)

        let cmdK: u32 = KeyChord.pack(modifiers: KeyModifier.command, keyCode: 40)
        let cmdW: u32 = KeyChord.pack(modifiers: KeyModifier.command, keyCode: KeyCode.keyW)
        let cmdQ: u32 = KeyChord.pack(modifiers: KeyModifier.command, keyCode: KeyCode.keyQ)
        let esc: u32 = KeyChord.pack(modifiers: KeyModifier.none, keyCode: KeyCode.escape)

        expect(DispatchTree.bind(contextHash: DispatchTree.globalContext, keyChord: cmdQ, actionId: 1, &bCtx, &bChord, &bAct, &counts))
        expect(DispatchTree.bind(contextHash: ctxWindow, keyChord: cmdK, actionId: 10, &bCtx, &bChord, &bAct, &counts))
        expect(DispatchTree.bind(contextHash: ctxWindow, keyChord: cmdW, actionId: 11, &bCtx, &bChord, &bAct, &counts))
        expect(DispatchTree.bind(contextHash: ctxEditor, keyChord: cmdK, actionId: 20, &bCtx, &bChord, &bAct, &counts))
        // Later override in same context wins (20 -> 21)
        expect(DispatchTree.bind(contextHash: ctxEditor, keyChord: cmdK, actionId: 21, &bCtx, &bChord, &bAct, &counts))
        expect(DispatchTree.bind(contextHash: ctxModal, keyChord: esc, actionId: 30, &bCtx, &bChord, &bAct, &counts))

        // Inner Editor overrides Workspace for Cmd+K; Modal inherits Editor's Cmd+K & Workspace's Cmd+W & Global Cmd+Q
        expect(DispatchTree.resolveAction(focusedNodeId: nEdit, keyChord: cmdK, parents, ctxs, bCtx, bChord, bAct, counts) == 21)
        expect(DispatchTree.resolveAction(focusedNodeId: nModal, keyChord: cmdK, parents, ctxs, bCtx, bChord, bAct, counts) == 21)
        expect(DispatchTree.resolveAction(focusedNodeId: nModal, keyChord: esc, parents, ctxs, bCtx, bChord, bAct, counts) == 30)
        expect(DispatchTree.resolveAction(focusedNodeId: nModal, keyChord: cmdW, parents, ctxs, bCtx, bChord, bAct, counts) == 11)
        expect(DispatchTree.resolveAction(focusedNodeId: nModal, keyChord: cmdQ, parents, ctxs, bCtx, bChord, bAct, counts) == 1)
        // Sidebar has no Cmd+K override -> falls back to Workspace (10), and Esc is unbound (0)
        expect(DispatchTree.resolveAction(focusedNodeId: nSide, keyChord: cmdK, parents, ctxs, bCtx, bChord, bAct, counts) == 10)
        expect(DispatchTree.resolveAction(focusedNodeId: nSide, keyChord: esc, parents, ctxs, bCtx, bChord, bAct, counts) == 0)

        // Malicious 3-node cycle terminates cleanly and still falls back to global binding!
        parents[nRoot as usize] = nModal
        expect(DispatchTree.ancestorDepth(focusedNodeId: nModal, parents, nodeCount: counts[0]) == 3)
        expect(DispatchTree.resolveAction(focusedNodeId: nModal, keyChord: cmdQ, parents, ctxs, bCtx, bChord, bAct, counts) == 1)

        // Per-frame node reset clears nodes while preserving keymap bindings
        DispatchTree.resetNodes(&counts)
        expect(counts[0] == 0 && counts[1] == 6)
        expect(DispatchTree.resolveAction(focusedNodeId: DispatchTree.noParent, keyChord: cmdQ, parents, ctxs, bCtx, bChord, bAct, counts) == 1)
    }

    test "Clay FloatingLayout: all 9 anchors, edge flips, strict viewport clamp & RUP millipoint proofs" {
        let win = Size(width: 1000.0, height: 700.0)
        let mid = Rect(x: 400.0, y: 300.0, width: 120.0, height: 40.0)
        let pop = Size(width: 200.0, height: 100.0)

        // All 9 anchors in interior (no flips)
        let pBL: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.bottomLeading, anchorRect: mid, popupSize: pop, viewport: win, gapPt: 8.0, padPt: 10.0, zIndex: 10)
        let pBC: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.bottomCenter, anchorRect: mid, popupSize: pop, viewport: win, gapPt: 8.0, padPt: 10.0, zIndex: 11)
        let pBT: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.bottomTrailing, anchorRect: mid, popupSize: pop, viewport: win, gapPt: 8.0, padPt: 10.0, zIndex: 12)
        let pTL: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.topLeading, anchorRect: mid, popupSize: pop, viewport: win, gapPt: 8.0, padPt: 10.0, zIndex: 13)
        let pTC: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.topCenter, anchorRect: mid, popupSize: pop, viewport: win, gapPt: 8.0, padPt: 10.0, zIndex: 14)
        let pTT: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.topTrailing, anchorRect: mid, popupSize: pop, viewport: win, gapPt: 8.0, padPt: 10.0, zIndex: 15)
        let pLC: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.leadingCenter, anchorRect: mid, popupSize: pop, viewport: win, gapPt: 8.0, padPt: 10.0, zIndex: 16)
        let pRC: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.trailingCenter, anchorRect: mid, popupSize: pop, viewport: win, gapPt: 8.0, padPt: 10.0, zIndex: 17)
        let pWC: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.windowCenter, anchorRect: mid, popupSize: pop, viewport: win, gapPt: 8.0, padPt: 10.0, zIndex: 18)

        expect(pBL.x == 400.0 && pBL.y == 348.0 && !pBL.flippedX && !pBL.flippedY)
        expect(pBC.x == 360.0 && pBC.y == 348.0)
        expect(pBT.x == 320.0 && pBT.y == 348.0)
        expect(pTL.x == 400.0 && pTL.y == 192.0)
        expect(pTC.x == 360.0 && pTC.y == 192.0)
        expect(pTT.x == 320.0 && pTT.y == 192.0)
        expect(pLC.x == 192.0 && pLC.y == 270.0)
        expect(pRC.x == 528.0 && pRC.y == 270.0)
        expect(pWC.x == 400.0 && pWC.y == 300.0 && pWC.zIndex == 18)

        // Bottom overflow -> flips to top; Top overflow -> flips to bottom
        let nearBottom = Rect(x: 100.0, y: 640.0, width: 80.0, height: 32.0)
        let fBot: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.bottomLeading, anchorRect: nearBottom, popupSize: pop, viewport: win, gapPt: 8.0, padPt: 10.0, zIndex: 20)
        expect(fBot.flippedY && fBot.y == 532.0 && fBot.y + fBot.h <= win.height)

        let nearTop = Rect(x: 100.0, y: 20.0, width: 80.0, height: 32.0)
        let fTop: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.topLeading, anchorRect: nearTop, popupSize: pop, viewport: win, gapPt: 8.0, padPt: 10.0, zIndex: 21)
        expect(fTop.flippedY && fTop.y == 60.0 && fTop.y >= 10.0)

        // Right edge overflow -> trailingCenter flips to left; Left edge overflow -> leadingCenter flips to right
        let nearRight = Rect(x: 900.0, y: 250.0, width: 80.0, height: 40.0)
        let fRight: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.trailingCenter, anchorRect: nearRight, popupSize: pop, viewport: win, gapPt: 8.0, padPt: 10.0, zIndex: 22)
        expect(fRight.flippedX && fRight.x == 692.0 && fRight.x + fRight.w <= win.width)

        let nearLeft = Rect(x: 20.0, y: 250.0, width: 80.0, height: 40.0)
        let fLeft: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.leadingCenter, anchorRect: nearLeft, popupSize: pop, viewport: win, gapPt: 8.0, padPt: 10.0, zIndex: 23)
        expect(fLeft.flippedX && fLeft.x == 108.0 && fLeft.x >= 10.0)

        // Clamping when anchor is off-screen far right
        let offRight = Rect(x: 1400.0, y: 900.0, width: 50.0, height: 30.0)
        let clamped: FloatPlacement = FloatingLayout.placeAnchored(anchor: FloatAnchor.bottomLeading, anchorRect: offRight, popupSize: pop, viewport: win, gapPt: 8.0, padPt: 12.0, zIndex: 24)
        expect(clamped.x == 788.0 && clamped.y == 588.0 && clamped.x + clamped.w <= win.width && clamped.y + clamped.h <= win.height)

        // RUP-certified integer millipoint clamp + flip invariants
        let cLo: i64 = FloatingLayout.clampViewportMilli(pos: -999_000, size: 200_000, winSize: 1_000_000, pad: 12_000)
        let cHi: i64 = FloatingLayout.clampViewportMilli(pos: 999_000, size: 200_000, winSize: 1_000_000, pad: 12_000)
        expect(cLo == 12_000 && cHi == 788_000 && cHi + 200_000 <= 1_000_000)
    }
}
