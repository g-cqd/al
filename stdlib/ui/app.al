/// Zero-boilerplate declarative application runner (`al.std.ui.app`).
///
/// Abstracts 100% of native window creation, Metal pipeline management, pure-`al` CoreFont
/// (`SFNS.ttf` / `SFNSRounded.ttf` / `SFNSMono.ttf` / `InterVariable.ttf`) zero-copy `mmap`
/// + exact-Retina-pixel 4-bin subpixel `R8` `FontAtlas` caching, tear-free
/// `CAMetalLayer.presentsWithTransaction` synchronous 120 Hz live window resize, RenderBox-style
/// `DisplayList` fingerprint frame skipping, hover-change coalescing, automatic `TextField` focus
/// + keyboard routing, `ScrollView` trackpad/wheel routing, `0.0%` idle CPU Mach waiting, and
/// deterministic `linear` teardown!
mod al.std.ui.app

use al.std.ui.app_loop
use al.std.ui.arena
use al.std.ui.dsl
use al.std.ui.font
use al.std.ui.font_io
use al.std.ui.font_raster
use al.std.ui.geometry
use al.std.ui.paint
use al.std.ui.platform
use al.std.ui.render
use al.std.ui.window

/// Declarative native application host (`UIApp`).
pub struct UIApp {
    /// Checks standard macOS quit shortcuts (`Cmd+Q`, `Cmd+W`, or `Esc` when `escapeQuits` is true).
    pub fun isQuitKey(keyCode: u32, modifiers: u32, escapeQuits: bool = true) -> bool {
        let cmd: bool = (modifiers & 0x10_0000) != 0
        if cmd && (keyCode == 12 || keyCode == 13) { return true }
        escapeQuits && keyCode == 53
    }

    /// Runs a declarative GPU window app configured via `title` and a `WindowSpec`.
    pub fun runSpec(title: Str, _ spec: WindowSpec, _ body: () -> void) -> i32
    spec { effects io<window> } {
        let escQuits: bool = spec.escapeQuits
        UIApp.runInteractive(
            title: title,
            width: spec.width,
            height: spec.height,
            font: spec.font,
            nodeCapacity: spec.nodeCapacity,
            commandCapacity: spec.commandCapacity,
            onKey: { code, mods in
                !UIApp.isQuitKey(keyCode: code as u32, modifiers: mods as u32, escapeQuits: escQuits)
            },
            onTick: { _dt in false },
            body
        )
    }

    /// Runs a declarative GPU window app with SF Pro Retina typography, 4-bin subpixel rendering,
    /// tear-free live resize, dirty-hash frame skipping, `TextField`/`ScrollView` routing, and `0.0%` idle CPU.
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
