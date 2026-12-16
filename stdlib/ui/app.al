/// Zero-boilerplate declarative application runner (`al.std.ui.app`).
///
/// Abstracts 100% of native window creation, Metal pipeline management, pure-`al` CoreFont
/// (`SFNS.ttf` / `SFNSRounded.ttf` / `SFNSMono.ttf` / `InterVariable.ttf`) zero-copy `mmap`
/// + exact-Retina-pixel `R8` `FontAtlas` caching, tear-free `CAMetalLayer.presentsWithTransaction`
/// synchronous 120 Hz live window resize, `UIScene`, `DisplayList`, pointer hover/press/click
/// dispatch, keyboard shortcuts, animation pacing, `0.0%` idle CPU Mach waiting, and deterministic
/// `linear` teardown — inspired by SwiftUI `App`/`WindowGroup`, Coffee/Iced, and Zed GPUI!
///
/// Write a complete native GPU macOS app in ~15 lines:
/// ```al
/// var count: i64 = 0
/// UIApp.run(title: "Counter", width: 320.0, height: 220.0) {
///     VStack(spacing: 14.0) {
///         TextInt(count, size: 48.0).alignment(.center)
///         PrimaryButton("Increment") { count = count +% 1 }
///     }.padding(20.0)
/// }
/// ```
mod al.std.ui.app

use al.std.ui.arena
use al.std.ui.dsl
use al.std.ui.font
use al.std.ui.font_io
use al.std.ui.font_raster
use al.std.ui.geometry
use al.std.ui.input
use al.std.ui.paint
use al.std.ui.render
use al.std.ui.window

/// Internal event-dispatch and frame-presentation loops for `UIApp`.
struct UIAppLoop {
    fun dispatchPointer(
        event: UIEvent,
        scene: UIScene,
        mut hoveredID: u32,
        mut pressedID: u32,
        mut triggeredID: u32
    ) {
        if event.kind == EventKind.pointerMoved() {
            hoveredID = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
        } else if event.kind == EventKind.pointerDown() {
            pressedID = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
            hoveredID = pressedID
        } else if event.kind == EventKind.pointerUp() {
            let upHit: u32 = UISceneEngine.hitTest(scene, x: event.x, y: event.y)
            if pressedID != 0 && upHit == pressedID { triggeredID = pressedID }
            pressedID = 0
            hoveredID = upHit
        }
    }

    fun drainEvents(
        _ window: NativeWindow,
        _ scene: UIScene,
        firstEvent: UIEvent,
        mut hoveredID: u32,
        mut pressedID: u32,
        mut triggeredID: u32,
        mut needsDraw: bool,
        onKey: (u32, u32) -> bool
    ) -> bool {
        var event: UIEvent = firstEvent
        for _ in 0..32 {
            if event.kind == EventKind.none() { return true }
            needsDraw = true
            if event.kind == EventKind.windowClosed() { return false }
            if event.kind == EventKind.keyDown() {
                if !onKey(event.keyCode, event.modifiers) { return false }
            } else {
                UIAppLoop.dispatchPointer(event: event, scene: scene, mut hoveredID, mut pressedID, mut triggeredID)
            }
            event = window.pollEvent()
        }
        true
    }

    fun renderFrameWithAtlas(
        _ window: NativeWindow,
        _ scene: UIScene,
        _ dl: DisplayList,
        _ atlas: FontAtlas,
        hoveredID: u32,
        pressedID: u32,
        mut triggeredID: u32,
        synchronous: bool,
        _ body: () -> void
    ) {
        let size: Size = window.contentSize()
        scene.setFontAtlas(atlas, backingScale: window.backingScale())
        scene.setInteraction(hoveredID: hoveredID, pressedID: pressedID, triggeredID: triggeredID)
        let _n1: u32 = renderScene(scene, body)
        if triggeredID != 0 {
            triggeredID = 0
            scene.setInteraction(hoveredID: hoveredID, pressedID: pressedID, triggeredID: 0)
            let _n2: u32 = renderScene(scene, body)
        }
        let _laid: u32 = UISceneEngine.layout(scene, size: size)
        let _drawn: u32 = UISceneEngine.paint(scene, dl, size: size)
        window.syncFontAtlas(atlas)
        let _ok: bool = window.present(dl, synchronous: synchronous)
    }

    fun renderFrameBitmap(
        _ window: NativeWindow,
        _ scene: UIScene,
        _ dl: DisplayList,
        hoveredID: u32,
        pressedID: u32,
        mut triggeredID: u32,
        synchronous: bool,
        _ body: () -> void
    ) {
        let size: Size = window.contentSize()
        scene.setInteraction(hoveredID: hoveredID, pressedID: pressedID, triggeredID: triggeredID)
        let _n1: u32 = renderScene(scene, body)
        if triggeredID != 0 {
            triggeredID = 0
            scene.setInteraction(hoveredID: hoveredID, pressedID: pressedID, triggeredID: 0)
            let _n2: u32 = renderScene(scene, body)
        }
        let _laid: u32 = UISceneEngine.layout(scene, size: size)
        let _drawn: u32 = UISceneEngine.paint(scene, dl, size: size)
        let _ok: bool = window.present(dl, synchronous: synchronous)
    }

    fun runWithAtlas(
        _ window: NativeWindow,
        _ scene: UIScene,
        _ dl: DisplayList,
        _ atlas: FontAtlas,
        onKey: (u32, u32) -> bool,
        onTick: (f32) -> bool,
        _ body: () -> void
    ) -> i32
    spec { effects io<window> } {
        var hoveredID: u32 = 0
        var pressedID: u32 = 0
        var triggeredID: u32 = 0
        var running: bool = true
        var animating: bool = false
        var needsDraw: bool = true
        for running && window.isOpen() limit 3_600_000 {
            let first: UIEvent = window.waitEventLive(timeoutSeconds: animating ? 0.008 : 0.25) {
                UIAppLoop.renderFrameWithAtlas(
                    window, scene, dl, atlas,
                    hoveredID: hoveredID, pressedID: pressedID, mut triggeredID, synchronous: true, body
                )
            }
            running = UIAppLoop.drainEvents(
                window, scene, firstEvent: first, mut hoveredID, mut pressedID, mut triggeredID, mut needsDraw,
                onKey: onKey
            )
            if running && (animating || needsDraw) {
                animating = onTick(0.016)
                UIAppLoop.renderFrameWithAtlas(
                    window, scene, dl, atlas,
                    hoveredID: hoveredID, pressedID: pressedID, mut triggeredID, synchronous: false, body
                )
                needsDraw = false
            }
        }
        0
    }

    fun runBitmap(
        _ window: NativeWindow,
        _ scene: UIScene,
        _ dl: DisplayList,
        onKey: (u32, u32) -> bool,
        onTick: (f32) -> bool,
        _ body: () -> void
    ) -> i32
    spec { effects io<window> } {
        var hoveredID: u32 = 0
        var pressedID: u32 = 0
        var triggeredID: u32 = 0
        var running: bool = true
        var animating: bool = false
        var needsDraw: bool = true
        for running && window.isOpen() limit 3_600_000 {
            let first: UIEvent = window.waitEventLive(timeoutSeconds: animating ? 0.008 : 0.25) {
                UIAppLoop.renderFrameBitmap(
                    window, scene, dl,
                    hoveredID: hoveredID, pressedID: pressedID, mut triggeredID, synchronous: true, body
                )
            }
            running = UIAppLoop.drainEvents(
                window, scene, firstEvent: first, mut hoveredID, mut pressedID, mut triggeredID, mut needsDraw,
                onKey: onKey
            )
            if running && (animating || needsDraw) {
                animating = onTick(0.016)
                UIAppLoop.renderFrameBitmap(
                    window, scene, dl,
                    hoveredID: hoveredID, pressedID: pressedID, mut triggeredID, synchronous: false, body
                )
                needsDraw = false
            }
        }
        0
    }
}

/// Declarative native application host (`UIApp`).
pub struct UIApp {
    /// Checks standard macOS quit shortcuts (`Cmd+Q`, `Cmd+W`, or `Esc` when `escapeQuits` is true).
    pub fun isQuitKey(keyCode: u32, modifiers: u32, escapeQuits: bool = true) -> bool {
        let cmd: bool = (modifiers & 0x10_0000) != 0
        if cmd && (keyCode == 12 || keyCode == 13) { return true }
        escapeQuits && keyCode == 53
    }

    /// Runs a declarative GPU window app with SF Pro Retina typography, tear-free live resize,
    /// automatic hover/press/click handling, and `0.0%` idle CPU.
    pub fun run(
        title: Str,
        width: f32 = 640.0,
        height: f32 = 480.0,
        font: FontFamily = .system,
        nodeCapacity: u32 = 512,
        commandCapacity: u32 = 2048,
        _ body: () -> void
    ) -> i32
    spec { effects io<window> } {
        UIApp.runInteractive(
            title: title,
            width: width,
            height: height,
            font: font,
            nodeCapacity: nodeCapacity,
            commandCapacity: commandCapacity,
            onKey: { code, mods in !UIApp.isQuitKey(keyCode: code as u32, modifiers: mods as u32) },
            onTick: { _dt in false },
            body
        )
    }

    /// Runs a declarative GPU window app with custom keyboard (`onKey`) and animation (`onTick`) hooks.
    ///
    /// - Automatically maps `font` (default `.system` = SF Pro) via zero-copy `mmap` and attaches a
    ///   dynamic `1024x1024` `R8` Retina `FontAtlas`; falls back cleanly to built-in glyphs if absent.
    /// - `onKey(keyCode, modifiers) -> bool`: return `false` to exit the app cleanly.
    /// - `onTick(dtSeconds) -> bool`: return `true` while an animation is active (120 Hz pacing),
    ///   or `false` once settled so the app sleeps at `0.0%` CPU in the OS event loop.
    pub fun runInteractive(
        title: Str,
        width: f32 = 640.0,
        height: f32 = 480.0,
        font: FontFamily = .system,
        nodeCapacity: u32 = 512,
        commandCapacity: u32 = 2048,
        onKey: (u32, u32) -> bool,
        onTick: (f32) -> bool,
        _ body: () -> void
    ) -> i32
    spec { effects io<window> } {
        let window: NativeWindow = NativeWindow.open(
            title: title, width: width, height: height, maxCommands: commandCapacity
        )
        let scene: UIScene = UIScene(capacity: nodeCapacity)
        let dl: DisplayList = DisplayList(capacity: commandCapacity)
        defer {
            dl.release()
            scene.release()
            window.close()
        }
        if !window.isValid() { return 1 }
        do {
            let fontData: FontData = try FontCatalog.load(font)
            defer { fontData.release() }
            let fontFace: FontFace = try FontFace.parse(fontData)
            let fontAtlas: FontAtlas = FontAtlas(fontFace, width: 1024, height: 1024)
            defer { fontAtlas.release() }
            let _bound: bool = window.setFontAtlas(fontAtlas)
            scene.setFontAtlas(fontAtlas, backingScale: window.backingScale())
            return UIAppLoop.runWithAtlas(window, scene, dl, fontAtlas, onKey: onKey, onTick: onTick, body)
        } catch _ {
            return UIAppLoop.runBitmap(window, scene, dl, onKey: onKey, onTick: onTick, body)
        }
    }

    /// Headless declarative test harness: builds, lays out, optionally simulates a click at `(clickX, clickY)`,
    /// re-renders, paints into a `DisplayList`, and returns the emitted draw command count (`0` window needed).
    pub fun renderHeadless(
        width: f32,
        height: f32,
        clickX: f32 = -1.0,
        clickY: f32 = -1.0,
        _ body: () -> void
    ) -> u32 {
        let scene: UIScene = UIScene(capacity: 512)
        let dl: DisplayList = DisplayList(capacity: 1024)
        defer {
            dl.release()
            scene.release()
        }
        let size: Size = Size(width: width, height: height)
        let _n1: u32 = renderScene(scene, body)
        let _l1: u32 = UISceneEngine.layout(scene, size: size)
        if clickX >= 0.0 && clickY >= 0.0 {
            let hit: u32 = UISceneEngine.hitTest(scene, x: clickX, y: clickY)
            if hit != 0 {
                scene.setInteraction(hoveredID: hit, pressedID: 0, triggeredID: hit)
                let _n2: u32 = renderScene(scene, body)
                scene.setInteraction(hoveredID: hit, pressedID: 0, triggeredID: 0)
                let _n3: u32 = renderScene(scene, body)
                let _l2: u32 = UISceneEngine.layout(scene, size: size)
            }
        }
        let _drawn: u32 = UISceneEngine.paint(scene, dl, size: size)
        dl.count()
    }
}

suite "al.std.ui.app zero-boilerplate declarative app host" {
    test "UIApp.renderHeadless builds, lays out, dispatches synthetic click, and paints a counter app" {
        var count: i64 = 0
        let cmds: u32 = UIApp.renderHeadless(width: 240.0, height: 120.0, clickX: 120.0, clickY: 60.0) {
            VStack(spacing: 8.0) {
                Button("Tap") { count = count +% 1 }
                    .font(size: 16.0)
                    .flex(1.0)
                    .background(0x0A84_FFFF, cornerRadius: 12.0)
            }.padding(10.0)
        }
        count == 1 && cmds >= 2 && UIApp.isQuitKey(keyCode: 12, modifiers: 0x10_0000)
            && !UIApp.isQuitKey(keyCode: 18, modifiers: 0)
    }
}
