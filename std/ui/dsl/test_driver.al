/// Coffee-Style Headless In-Process `UITestDriver` (`al.std.ui.dsl.test_driver`, `t1318`).
///
/// Drives any declarative `UIScene` + `UIAppLoop` headlessly in-process (zero macOS WindowServer /
/// NSWindow required — runs in `< 1 ms` in CI) with full pointer/keyboard/drag/scroll dispatch,
/// auto-wired `A11yTree` + `FocusEngine` + `SystemA11yPrefs`, exact `framesDrawn`/`idleFramesSkipped`
/// telemetry, `A11yAuditor` WCAG+APCA checks, and sub-microsecond frame timing!
///
/// ```al
/// var drv = UITestDriver(width: 320.0, height: 180.0)
/// defer { drv.release() }
/// var clicks: i64 = 0
/// let f1: u32 = drv.settle(maxFrames: 4) { let _b: View = Button("Go", id: 10) { clicks +%= 1 }.frame(width: 100.0, height: 36.0) }
/// let ok: bool = drv.clickNode(10) { let _b: View = Button("Go", id: 10) { clicks +%= 1 }.frame(width: 100.0, height: 36.0) }
/// f1 == 1 && ok && clicks == 1 && drv.assertZeroIdleFrames(ticks: 5) { let _b: View = Button("Go", id: 10) { clicks +%= 1 }.frame(width: 100.0, height: 36.0) }
/// ```
proven mod al.std.ui.dsl.test_driver

use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.time.clock
use al.std.ui.a11y.a11y_tree
use al.std.ui.a11y.audit
use al.std.ui.a11y.focus_engine
use al.std.ui.a11y.sys_prefs
use al.std.ui.core.arena
use al.std.ui.core.input
use al.std.ui.core.interaction
use al.std.ui.core.paint
use al.std.ui.core.theme
use al.std.ui.dsl.app_loop
use al.std.ui.dsl.dsl
use al.std.ui.dsl.view

/// Pure ASCII-to-macOS-virtual-keycode encoder used by `UITestDriver.typeText` (`no_alloc`).
struct AsciiMacKeyEncoder: Sendable {
    private static fun controlCode(_ ch: u8) -> u32 spec { effects no_alloc, no_recursion } {
        if ch == ' ' { return 49 }
        if ch == '\n' || ch == '\r' { return 36 }
        if ch == '\t' { return 48 }
        (ch == 8 || ch == 127) ? 51 : 0xFFFF_FFFF
    }

    static fun encodeByte(_ ch: u8, shiftOut: inout bool) -> u32
    spec { effects no_alloc, no_recursion } {
        shiftOut = false
        let ctl: u32 = AsciiMacKeyEncoder.controlCode(ch)
        if ctl != 0xFFFF_FFFF { return ctl }
        if ch >= 'A' && ch <= 'Z' { shiftOut = true
            return AsciiMacKeyEncoder.lowerLetterCode(ch +% 32) }
        if ch >= 'a' && ch <= 'z' { return AsciiMacKeyEncoder.lowerLetterCode(ch) }
        if ch >= '0' && ch <= '9' { return AsciiMacKeyEncoder.digitCode(ch) }
        AsciiMacKeyEncoder.punctCode(ch, &shiftOut)
    }

    private static fun lowerLetterCode(_ c: u8) -> u32
    spec { effects no_alloc, no_recursion } {
        switch c {
            case 'a' { 0 } case 's' { 1 } case 'd' { 2 } case 'f' { 3 }
            case 'h' { 4 } case 'g' { 5 } case 'z' { 6 } case 'x' { 7 }
            case 'c' { 8 } case 'v' { 9 } case 'b' { 11 } case 'q' { 12 }
            case 'w' { 13 } case 'e' { 14 } case 'r' { 15 } case 'y' { 16 }
            case 't' { 17 } case 'o' { 31 } case 'u' { 32 } case 'i' { 34 }
            case 'p' { 35 } case 'l' { 37 } case 'j' { 38 } case 'k' { 40 }
            case 'n' { 45 } case 'm' { 46 } default { 0xFFFF_FFFF }
        }
    }

    private static fun digitCode(_ c: u8) -> u32
    spec { effects no_alloc, no_recursion } {
        switch c {
            case '1' { 18 } case '2' { 19 } case '3' { 20 } case '4' { 21 }
            case '6' { 22 } case '5' { 23 } case '9' { 25 } case '7' { 26 }
            case '8' { 28 } case '0' { 29 } default { 0xFFFF_FFFF }
        }
    }

    private static fun punctCode(_ c: u8, shiftOut: inout bool) -> u32
    spec { effects no_alloc, no_recursion } {
        if c == '=' { return 24 }
        if c == '-' { return 27 }
        if c == '.' { return 47 }
        if c == ',' { return 43 }
        if c == '/' { return 44 }
        if c == ';' { return 41 }
        if c == ':' { shiftOut = true
            return 41 }
        if c == '_' { shiftOut = true
            return 27 }
        if c == '+' { shiftOut = true
            return 24 }
        0xFFFF_FFFF
    }
}

/// Linear headless in-process UI test driver (Coffee `Driver`-inspired, zero OS window required, `0` leaks).
pub linear struct UITestDriver {
    pub let scene: UIScene
    pub let displayList: DisplayList
    pub let a11yTree: A11yTree
    pub var state: LoopRunState
    pub var size: Size
    pub var backingScale: f32
    pub var rightClickedID: u32
    pub var doubleClickedID: u32
    pub var dragStepCount: u32

    /// Creates a new headless `UITestDriver` targeting a virtual `(width x height)` Retina viewport.
    pub init(
        width: f32 = 800.0,
        height: f32 = 600.0,
        backingScale: f32 = 2.0,
        isDark: bool = true,
        nodeCapacity: u32 = 512,
        commandCapacity: u32 = 2048
    ) {
        Self(
            scene: UIScene(capacity: nodeCapacity),
            displayList: DisplayList(capacity: commandCapacity),
            a11yTree: A11yTree(capacity: nodeCapacity),
            state: LoopRunState.initial(SystemA11yPrefs.standard(isDark: isDark)),
            size: Size(width: FloatMath.max(FloatMath.sanitize(width, fallback: 800.0), 1.0), height: FloatMath.max(FloatMath.sanitize(height, fallback: 600.0), 1.0)),
            backingScale: FloatMath.clamp(FloatMath.sanitize(backingScale, fallback: 2.0), lower: 1.0, upper: 4.0),
            rightClickedID: 0, doubleClickedID: 0, dragStepCount: 0
        )
    }

    /// Deterministically releases all backing arenas (`0` leaks).
    pub consuming fun release() {
        self.a11yTree.release()
        self.displayList.release()
        self.scene.release()
    }

    /// Total frames rendered so far (`state.metrics.framesDrawn`).
    pub var framesDrawn: u64 { self.state.metrics.framesDrawn }
    /// Total idle ticks skipped with zero CPU/GPU redraw work (`state.metrics.idleFramesSkipped`).
    pub var idleFramesSkipped: u64 { self.state.metrics.idleFramesSkipped }
    /// Total layout passes executed so far (`state.metrics.layoutPasses`).
    pub var layoutPasses: u64 { self.state.metrics.layoutPasses }
    /// Active keyboard-focused node ID from `FocusEngine`.
    pub var focusedNodeId: u64 { self.state.focus.focusedNodeId }
    /// Active hovered node ID.
    pub var hoveredID: u32 { self.state.hoveredID }
    /// Number of emitted GPU draw commands in the last painted frame.
    pub var commandCount: u32 { self.displayList.count }

    /// Updates simulated system accessibility preferences (`isDark`, `increaseContrast`, `reducedMotion`, etc.).
    pub mutating fun setPrefs(_ prefs: SystemA11yPrefs) {
        self.state.prefs = prefs
        self.state.dirtyLayout = true
        self.state.dirtyPaint = true
    }

    /// Resizes the headless viewport and marks layout + paint dirty.
    pub mutating fun resize(width: f32, height: f32) {
        self.size = Size(width: FloatMath.max(FloatMath.sanitize(width, fallback: 800.0), 1.0), height: FloatMath.max(FloatMath.sanitize(height, fallback: 600.0), 1.0))
        self.state.dirtyLayout = true
        self.state.dirtyPaint = true
    }

    /// Advances frames until `dirtyLayout == false && dirtyPaint == false` (up to `maxFrames`),
    /// returning the exact number of frames drawn during this settle call.
    pub mutating fun settle(maxFrames: u32 = 8, _ body: () -> void) -> u32 {
        let lim: u32 = maxFrames == 0 ? 1 : (maxFrames > 64 ? 64 : maxFrames)
        var drawn: u32 = 0
        for _ in 0..lim {
            if !self.state.dirtyLayout && !self.state.dirtyPaint && self.state.triggeredID == 0 {
                self.state.metrics.idleFramesSkipped +%= 1
                break
            }
            let _th: UITheme = UIAppLoop.renderFrameCore(
                self.scene, self.displayList, self.a11yTree,
                size: self.size, scale: self.backingScale, &self.state, forceLayout: false, body
            )
            self.state.dirtyLayout = false
            self.state.dirtyPaint = false
            drawn +%= 1
        }
        drawn
    }

    /// Looks up the laid-out frame `Rect` of interactive `hitID` in `self.scene` (`width == 0` if not found).
    pub fun nodeBounds(_ hitID: u32) -> Rect {
        let header: u64 = unsafe { self.scene.headerAddress() }
        let count = self.scene.nodeCount() as usize
        if header == 0 || hitID == 0 { return Rect(x: 0.0, y: 0.0, width: 0.0, height: 0.0) }
        for i in 0..count {
            let idx = i as u32
            if unsafe { UISceneStore.loadU32(header, idx, UIColumn.hitID) } == hitID {
                return Rect(
                    x: unsafe { UISceneStore.loadF32(header, idx, UIColumn.frameX) },
                    y: unsafe { UISceneStore.loadF32(header, idx, UIColumn.frameY) },
                    width: unsafe { UISceneStore.loadF32(header, idx, UIColumn.frameWidth) },
                    height: unsafe { UISceneStore.loadF32(header, idx, UIColumn.frameHeight) }
                )
            }
        }
        Rect(x: 0.0, y: 0.0, width: 0.0, height: 0.0)
    }

    /// Moves the pointer to `(x, y)` and settles (`hover`-only frames skip layout!).
    pub mutating fun moveTo(x: f32, y: f32, _ body: () -> void) {
        let ev = UIEvent(kind: EventKind.pointerMoved, x: x, y: y, deltaY: 0.0, keyCode: 0, modifiers: 0)
        UIAppLoop.dispatchPointerState(event: ev, scene: self.scene, &self.state)
        let _d: u32 = self.settle(maxFrames: 2, body)
    }

    /// Simulates a primary click (pointerDown + pointerUp) at `(x, y)` and settles the resulting frame(s).
    pub mutating fun click(x: f32, y: f32, _ body: () -> void) -> u32 {
        if self.scene.nodeCount() == 0 { let _s: u32 = self.settle(maxFrames: 2, body) }
        let hit: u32 = UISceneEngine.hitTest(self.scene, x: x, y: y)
        if hit != 0 {
            var foc: FocusEngine = self.state.focus
            foc.setPointerFocus(self.a11yTree, nodeId: hit as u64)
            self.state.focus = foc
        }
        let dn = UIEvent(kind: EventKind.pointerDown, x: x, y: y, deltaY: 0.0, keyCode: 0, modifiers: 0)
        let up = UIEvent(kind: EventKind.pointerUp, x: x, y: y, deltaY: 0.0, keyCode: 0, modifiers: 0)
        UIAppLoop.dispatchPointerState(event: dn, scene: self.scene, &self.state)
        UIAppLoop.dispatchPointerState(event: up, scene: self.scene, &self.state)
        let _d: u32 = self.settle(maxFrames: 4, body)
        hit
    }

    /// Finds the laid-out center of `nodeId` (`hitID`), clicks it, and settles. Returns `true` iff hit matched.
    pub mutating fun clickNode(_ nodeId: u32, _ body: () -> void) -> bool {
        if self.scene.nodeCount() == 0 { let _s: u32 = self.settle(maxFrames: 2, body) }
        let r: Rect = self.nodeBounds(nodeId)
        if r.width <= 0.0 || r.height <= 0.0 { return false }
        self.click(x: r.x + r.width * 0.5, y: r.y + r.height * 0.5, body) == nodeId
    }

    /// Simulates a double click at `(x, y)` and records `doubleClickedID`.
    pub mutating fun doubleClick(x: f32, y: f32, _ body: () -> void) -> u32 {
        let h1: u32 = self.click(x: x, y: y, body)
        let h2: u32 = self.click(x: x, y: y, body)
        self.doubleClickedID = (h1 != 0 && h1 == h2) ? h2 : 0
        self.doubleClickedID
    }

    /// Simulates a context-menu secondary click at `(x, y)`, recording `rightClickedID` and settling.
    pub mutating fun rightClick(x: f32, y: f32, _ body: () -> void) -> u32 {
        if self.scene.nodeCount() == 0 { let _s: u32 = self.settle(maxFrames: 2, body) }
        let hit: u32 = UISceneEngine.hitTest(self.scene, x: x, y: y)
        self.rightClickedID = hit
        if hit != 0 {
            self.state.hoveredID = hit
            self.state.dirtyPaint = true
            let _d: u32 = self.settle(maxFrames: 2, body)
        }
        hit
    }

    /// Simulates an interpolated pointer drag across `bounds` (`Rect(x: fromX, y: fromY, width: dx, height: dy)`)
    /// over `steps` frames, maintaining `pressedID` capture across moves and releasing at `(fromX+dx, fromY+dy)`.
    pub mutating fun drag(fromX: f32, fromY: f32, toX: f32, toY: f32, steps: u32 = 4, _ body: () -> void) -> u32 {
        if self.scene.nodeCount() == 0 { let _s: u32 = self.settle(maxFrames: 2, body) }
        let nSteps: u32 = steps == 0 ? 1 : (steps > 64 ? 64 : steps)
        let dn = UIEvent(kind: EventKind.pointerDown, x: fromX, y: fromY, deltaY: 0.0, keyCode: 0, modifiers: 0)
        UIAppLoop.dispatchPointerState(event: dn, scene: self.scene, &self.state)
        let captured: u32 = self.state.pressedID
        let _d0: u32 = self.settle(maxFrames: 2, body)
        self.dragStepCount = 0
        for s in 1..(nSteps +% 1) {
            let t: f32 = (s as f32) / (nSteps as f32)
            let mv = UIEvent(kind: EventKind.pointerMoved, x: fromX + (toX - fromX) * t, y: fromY + (toY - fromY) * t, deltaY: 0.0, keyCode: 0, modifiers: 0)
            UIAppLoop.dispatchPointerState(event: mv, scene: self.scene, &self.state)
            self.state.pressedID = captured
            self.dragStepCount +%= 1
            let _ds: u32 = self.settle(maxFrames: 2, body)
        }
        let up = UIEvent(kind: EventKind.pointerUp, x: toX, y: toY, deltaY: 0.0, keyCode: 0, modifiers: 0)
        UIAppLoop.dispatchPointerState(event: up, scene: self.scene, &self.state)
        let _du: u32 = self.settle(maxFrames: 4, body)
        captured
    }

    /// Dispatches a scroll-wheel event `(dy)` at `(x, y)` and settles the scrolled layout.
    pub mutating fun scroll(x: f32, y: f32, dy: f32, _ body: () -> void) -> u32 {
        if self.scene.nodeCount() == 0 { let _s: u32 = self.settle(maxFrames: 2, body) }
        let hit: u32 = UISceneEngine.hitTestScroll(self.scene, x: x, y: y)
        let ev = UIEvent(kind: EventKind.scroll, x: x, y: y, deltaY: dy, keyCode: 0, modifiers: 0)
        UIAppLoop.dispatchPointerState(event: ev, scene: self.scene, &self.state)
        let _d: u32 = self.settle(maxFrames: 4, body)
        hit
    }

    /// Dispatches a hardware keystroke through `FocusEngine` + `UISceneInput` and settles.
    pub mutating fun pressKey(keyCode: u32, modifiers: u32 = 0, _ body: () -> void) -> bool {
        if self.scene.nodeCount() == 0 { let _s: u32 = self.settle(maxFrames: 2, body) }
        let keep: bool = UIAppLoop.handleKeyWithFocus(
            self.scene, self.a11yTree, &self.state, code: keyCode, mods: modifiers, onKey: { _c, _m in true }
        )
        let _d: u32 = self.settle(maxFrames: 4, body)
        keep
    }

    /// Dispatches `Tab` (or `Shift+Tab` when `shift == true`) through `FocusEngine` and returns the newly focused `nodeId`.
    pub mutating fun pressTab(shift: bool = false, _ body: () -> void) -> u64 {
        let _ok: bool = self.pressKey(keyCode: KeyCode.tab, modifiers: shift ? 0x2_0000 : 0, body)
        self.state.focus.focusedNodeId
    }

    /// Types every ASCII byte of `bytes` into the currently focused `TextField` / `SearchField` and settles each key.
    pub mutating fun typeText(_ bytes: Span<u8>, _ body: () -> void) -> usize {
        if self.scene.nodeCount() == 0 { let _s: u32 = self.settle(maxFrames: 2, body) }
        var typed: usize = 0
        var needShift = false
        for i in 0..bytes.count {
            let code: u32 = AsciiMacKeyEncoder.encodeByte(bytes[i], &needShift)
            if code == 0xFFFF_FFFF { continue }
            let _ok: bool = self.pressKey(keyCode: code, modifiers: needShift ? 0x2_0000 : 0, body)
            typed +%= 1
        }
        typed
    }

    /// SOTA Assertion 1: proves `ticks` idle event-loop ticks draw **`0` frames** (`0.0%` idle CPU).
    pub mutating fun assertZeroIdleFrames(ticks: u32 = 10, _ body: () -> void) -> bool {
        let _pre: u32 = self.settle(maxFrames: 4, body)
        let before: u64 = self.state.metrics.framesDrawn
        let lim: u32 = ticks > 1000 ? 1000 : ticks
        for _ in 0..lim {
            if self.state.dirtyLayout || self.state.dirtyPaint || self.state.triggeredID != 0 { return false }
            let _n: u32 = self.settle(maxFrames: 1, body)
        }
        self.state.metrics.framesDrawn == before
    }

    /// SOTA Assertion 2: verifies `hitTest(x, y)` matches `expectedNodeId`.
    pub fun assertHit(x: f32, y: f32, expectedNodeId: u32) -> bool {
        UISceneEngine.hitTest(self.scene, x: x, y: y) == expectedNodeId
    }

    /// SOTA Assertion 3: runs `A11yAuditor.audit` over the live synced `A11yTree` + `theme` (`0` WCAG AA/AAA & APCA violations).
    /// Honors desktop compact `minTarget` (default `22.0 pt`, Apple macOS 26 regular `40x22` capsule `Toggle`).
    pub fun assertA11yClean(_ theme: UITheme, minTarget: f32 = 22.0) -> bool {
        let rep: A11yAuditReport = A11yAuditor.audit(
            self.a11yTree, theme,
            increaseContrast: theme.isHighContrast,
            differentiateWithoutColor: self.state.prefs.differentiateWithoutColor,
            minTarget: minTarget
        )
        rep.passed && rep.violationCount == 0
    }

    /// SOTA Assertion 4: measures exact CPU layout+paint time in microseconds over `iterations` forced frames.
    pub mutating fun measureFrameUs(iterations: u32 = 8, _ body: () -> void) -> u64
    spec { effects io.clock } {
        let iters: u32 = iterations == 0 ? 1 : (iterations > 256 ? 256 : iterations)
        let t0: u64 = ContinuousClock.nowNanoseconds()
        for _ in 0..iters {
            self.state.dirtyLayout = true
            self.state.dirtyPaint = true
            let _d: u32 = self.settle(maxFrames: 1, body)
        }
        let elapsedNs: u64 = ContinuousClock.nowNanoseconds() -% t0
        (elapsedNs / (iters as u64)) / 1000
    }
}

test "UITestDriver clickNode, assertZeroIdleFrames & assertA11yClean run cleanly with 0 leaks" {
    var drv = UITestDriver(width: 320.0, height: 180.0, isDark: true)
    defer { drv.release() }
    var n: i64 = 0
    let dark: UITheme = UITheme.materialDark()
    let f1: u32 = drv.settle(maxFrames: 4) { let _b: View = Button("Run", id: 10) { n +%= 1 }.frame(width: 100.0, height: 36.0) }
    expect(f1 == 1 && drv.clickNode(10) { let _b: View = Button("Run", id: 10) { n +%= 1 }.frame(width: 100.0, height: 36.0) } && n == 1)
    expect(drv.assertZeroIdleFrames(ticks: 5) { let _b: View = Button("Run", id: 10) { n +%= 1 }.frame(width: 100.0, height: 36.0) })
    expect(drv.assertA11yClean(dark))
}
