/// UI Track T1 (`t1315`) — Verification Suite for Coffee-Ergonomic Fluent `View` Modifiers,
/// Context-Auto Controls (`UIContext.current()` zero-prop-drilling), Apple SF Symbol `Label`
/// (`ViewFlags.sfSymbol` + `SFSymbolDraw`), and BloodKit Pointer Drag Capture (`proven mod`, `0` leaks).
proven mod compiler.tests.t_ui_fluent_dsl_ergonomics

use al.std.graphics.render.render
use al.std.math.geometry
use al.std.ui.controls.components
use al.std.ui.controls.controls
use al.std.ui.controls.text_field
use al.std.ui.core.arena
use al.std.ui.core.engine
use al.std.ui.core.input
use al.std.ui.dsl.dsl
use al.std.ui.dsl.environment
use al.std.ui.dsl.ui_builder
use al.std.ui.dsl.view

suite "UI Track T1 — Coffee-Ergonomic Fluent View DSL, Context-Auto Controls, SF Symbol Label & BloodKit Drag Capture" {
    test "1. Fluent View modifiers: .when, .paddingH/.paddingV, .minFrame/.maxFrame, .fillWidth, .justify, .glassRim, .truncate, .tooltip, .cursor, .titlebarDrag, .passthrough, .onHover/.onRightClick/.onKey" {
        let scene = UIScene(capacity: 64)
        defer { scene.release() }
        var cardV = View(index: 0xFFFF_FFFF, generation: 0)
        var textV = View(index: 0xFFFF_FFFF, generation: 0)
        var passV = View(index: 0xFFFF_FFFF, generation: 0)
        var evV = View(index: 0xFFFF_FFFF, generation: 0)
        let n: u32 = renderScene(scene) {
            Column(spacing: 8.0, justify: .spaceBetween) {
                cardV = Row(spacing: 6.0, justify: .center) {
                    textV = Text("Long truncated heading").font(size: 14.0).truncate().tooltip("Full heading").cursor(.iBeam)
                    passV = Text("Overlay hint").passthrough().titlebarDrag()
                    evV = Text("Action").onHover(601).onRightClick(602).onKey(49)
                }
                    .paddingH(16.0)
                    .paddingV(10.0)
                    .minFrame(width: 120.0, height: 32.0)
                    .maxFrame(width: 100.0, height: 48.0)
                    .fillWidth()
                    .glassRim(top: 0xFFFF_FF44, bottom: 0x0000_0033, width: 1.25)
                    .when(true, opacity: 0.9)
                    .when(false, opacity: 0.1)
            }
        }
        expect(n >= 5)
        let h: u64 = unsafe { scene.headerAddress() }
        expect(unsafe { UISceneStore.loadF32(h, cardV.index, UIColumn.padH) } == 16.0)
        expect(unsafe { UISceneStore.loadF32(h, cardV.index, UIColumn.padV) } == 10.0)
        expect(unsafe { UISceneStore.loadF32(h, cardV.index, UIColumn.fixedWidth) } == 100.0)
        expect(unsafe { UISceneStore.loadF32(h, cardV.index, UIColumn.fixedHeight) } == 32.0)
        expect(unsafe { UISceneStore.loadF32(h, cardV.index, UIColumn.opacity) } == 0.9)
        let cardFl: u32 = unsafe { UISceneStore.loadU32(h, cardV.index, UIColumn.flags) }
        let textFl: u32 = unsafe { UISceneStore.loadU32(h, textV.index, UIColumn.flags) }
        let passFl: u32 = unsafe { UISceneStore.loadU32(h, passV.index, UIColumn.flags) }
        let evFl: u32 = unsafe { UISceneStore.loadU32(h, evV.index, UIColumn.flags) }
        expect((cardFl & ViewFlags.glassRim) != 0 && ((cardFl >> ViewFlags.justifyShift) & 3) == 1)
        expect((textFl & ViewFlags.truncate) != 0 && (textFl & 128) == 0 && (textFl & ViewFlags.hasTooltip) != 0)
        expect(((textFl >> ViewFlags.cursorShift) & 7) == 2)
        expect((passFl & ViewFlags.passthrough) != 0 && (passFl & 2) != 0 && (passFl & ViewFlags.titlebarDrag) != 0)
        expect((evFl & ViewFlags.hasHover) != 0 && (evFl & ViewFlags.hasRightClick) != 0 && (evFl & ViewFlags.hasKeyChord) != 0)
    }

    test "2. Context-auto zero-prop-drilling controls & SF Symbol Label (ViewFlags.sfSymbol + SFSymbolDraw cacheKey)" {
        let scene = UIScene(capacity: 256)
        let dl = DisplayList(capacity: 512)
        let qBuf = TextBuffer(capacity: 64)
        defer {
            scene.release()
            dl.release()
            qBuf.release()
        }
        let ctx: UIContext = UIContext.defaultDark(width: 640.0, height: 420.0).controlSize(.small)
        var darkOn = true
        var volume: f32 = 0.4
        var seg: u32 = 1
        var saves: u32 = 0
        var showSheet = false
        let tabs: Span<Str> = ["General", "Display", "Audio"]
        let n: u32 = renderScene(scene) {
            UIContext.withContext(ctx) {
                Column(spacing: 10.0) {
                    AutoSection("PREFERENCES", footer: "Zero prop-drilling via UIContext.current()") {
                        AutoLabel("Sound & Haptics", systemImage: "speaker.wave.2.fill")
                        AutoToggle("Dark Mode", &darkOn, id: 701)
                        AutoSlider("Volume", &volume, min: 0.0, max: 1.0, step: 0.1, baseId: 720)
                        AutoSegmentedControl(&seg, tabs, baseId: 740)
                        AutoSearchField("Search settings...", qBuf, id: 760)
                    }
                    AutoForm {
                        AutoLabeledContent("Control Size", value: "Small (22 pt)", monospaced: true)
                        AutoBanner("Zero-alloc UIContext active")
                    }
                    Row(spacing: 8.0, justify: .end) {
                        AutoButtonSecondary("Cancel", id: 780) {}
                        AutoButtonDestructive("Reset", id: 781) {}
                        GlassButton("Sheet", id: 782) { showSheet = true }
                        AutoButtonPrimary("Save", id: 783) { saves +%= 1 }
                    }
                    AutoSheet(isPresented: showSheet, title: "Confirm", onDismiss: { showSheet = false }) {
                        Text("Saved")
                    }
                }.padding(12.0)
            }
        }
        let laid: u32 = UISceneEngine.layout(scene, size: Size(width: 640.0, height: 420.0))
        let drawn: u32 = UISceneEngine.paint(scene, dl, size: Size(width: 640.0, height: 420.0))
        expect(n > 30 && laid == n && drawn > 10)

        // Verify Label emitted a node tagged with ViewFlags.sfSymbol and disjoint SFSymbolDraw cache keys
        let h: u64 = unsafe { scene.headerAddress() }
        var symNodes: u32 = 0
        for i in 0..(n as usize) {
            if (unsafe { UISceneStore.loadU32(h, i as u32, UIColumn.flags) } & ViewFlags.sfSymbol) != 0 { symNodes +%= 1 }
        }
        expect(symNodes >= 1)
        let k1: u32 = labelSymbolCacheKey("speaker.wave.2.fill", pointSize: 14.0)
        let k2: u32 = labelSymbolCacheKey("shield.lefthalf.filled", pointSize: 14.0)
        expect((k1 & 0xC000_0000) == 0xC000_0000 && k1 != k2)

        // Verify AutoButtonPrimary & AutoToggle fire cleanly under UIContext without explicit theme/styleEnv args
        scene.setInteraction(hoveredID: 783, pressedID: 0, triggeredID: 783)
        _ = renderScene(scene) { UIContext.withContext(ctx) { AutoButtonPrimary("Save", id: 783) { saves +%= 1 } } }
        scene.setInteraction(hoveredID: 701, pressedID: 0, triggeredID: 701)
        _ = renderScene(scene) { UIContext.withContext(ctx) { AutoToggle("Dark Mode", &darkOn, id: 701) } }
        expect(saves == 1 && !darkOn)
    }

    test "3. BloodKit pointer drag capture stays locked on Slider/SplitPane after leaving bounds & syncs with UISceneCapture" {
        let scene = UIScene(capacity: 32)
        defer { scene.release() }
        var cap = PointerCaptureState.idle()
        let evDown: UIEvent = UIEvent.pointer(EventKind.pointerDown, x: 120.0, y: 24.0)
        let t0: u32 = cap.dispatchInBounds(evDown, hitNodeID: 520, boundsX: 100.0, boundsY: 16.0, boundsW: 200.0, boundsH: 20.0)
        UISceneCapture.sync(scene, cap)
        expect(t0 == 520 && cap.isCaptured && UISceneCapture.heldID(scene) == 520 && UISceneCapture.hotID(scene) == 520)

        // Pointer leaves slider bounding box (hitNodeID == 0, y = 260) — drag capture stays locked on 520!
        let evDrag: UIEvent = UIEvent.pointer(EventKind.pointerMoved, x: 260.0, y: 260.0)
        let t1: u32 = cap.dispatch(evDrag, hitNodeID: 0)
        UISceneCapture.sync(scene, cap)
        expect(t1 == 520 && cap.isDragging && UISceneCapture.heldID(scene) == 520 && UISceneCapture.hotID(scene) == 0)
        expect(cap.dragDeltaX == 140.0 && cap.normalizedX() > 0.79 && cap.normalizedX() < 0.81)

        // Inside renderScene, View.isHeld reflects the active BloodKit capture slot cleanly!
        var heldSeen = false
        _ = renderScene(scene) {
            let b: View = Button("Thumb", id: 520) {}
            heldSeen = b.isHeld
        }
        expect(heldSeen)

        // Pointer up releases capture cleanly even when outside the control
        let evUp: UIEvent = UIEvent.pointer(EventKind.pointerUp, x: 310.0, y: 260.0)
        let released: u32 = cap.dispatch(evUp, hitNodeID: 0)
        UISceneCapture.sync(scene, cap)
        expect(released == 520 && !cap.isCaptured && !cap.isDragging && UISceneCapture.heldID(scene) == 0 && cap.normalizedX() == 1.0)
    }
}
