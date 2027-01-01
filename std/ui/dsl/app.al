/// Zero-boilerplate declarative application runner (`al.std.ui.dsl.app`).
///
/// Abstracts 100% of native window creation across BOTH Metal GPU and 100% Pure-CPU backends
/// (`RenderSurface`), hardware WindowServer Liquid Glass / Vibrancy / Desktop Blur (`WindowStyle`),
/// `al` CoreFont (`SFNS.ttf` / `SFNSRounded.ttf` / `SFNSMono.ttf` / `InterVariable.ttf`)
/// zero-copy `mmap` + 4-bin subpixel `R8` `FontAtlas` caching, tear-free `presentsWithTransaction`
/// synchronous 120 Hz ProMotion live resize, RenderBox-style `DisplayList` fingerprint skipping,
/// automatic `TextField` focus + keyboard routing, `ScrollView` trackpad/wheel routing, `0.0%`
/// idle CPU Mach waiting, and deterministic `linear` teardown.
///
/// ```al
/// UIApp.isQuitKey(keyCode: 12, modifiers: 0x10_0000) && !UIApp.isQuitKey(keyCode: 12, modifiers: 0)
/// ```
proven mod al.std.ui.dsl.app

use al.std.graphics.font.font
use al.std.graphics.font.font_io
use al.std.graphics.font.font_raster
use al.std.graphics.render.render
use al.std.graphics.render.window_style
use al.std.math.geometry
use al.std.ui.a11y.a11y_tree
use al.std.ui.a11y.focus_engine
use al.std.ui.a11y.sys_prefs
use al.std.ui.core.arena
use al.std.ui.core.input
use al.std.ui.core.paint
use al.std.ui.core.theme
use al.std.ui.dsl.app_loop
use al.std.ui.dsl.commands
use al.std.ui.dsl.dsl
use al.std.ui.window.platform
use al.std.ui.window.render_backend
use al.std.ui.window.window

/// Declarative native application host (`UIApp`).
pub struct UIApp: Sendable {
    /// Wakes a sleeping AppKit main event loop from any background thread by posting a synthetic
    /// `NSEventTypeApplicationDefined` event (zero polling timers, `0.0%` idle CPU; no-op on non-macOS).
    pub static fun wakeMainLoop() -> bool {
        NativeWindow.postWakeupEvent()
    }
    /// Checks standard macOS quit shortcuts (`Cmd+Q`, `Cmd+W`, or `Esc` when `escapeQuits` is true).
    pub static fun isQuitKey(keyCode: u32, modifiers: u32, escapeQuits: bool = true) -> bool {
        if KeyboardShortcut.quit.matchesAppKit(keyCode: keyCode, flags: modifiers)
            || KeyboardShortcut.closeWindow.matchesAppKit(keyCode: keyCode, flags: modifiers) {
            return true
        }
        escapeQuits && keyCode == KeyCode.escape
    }

    /// Runs a declarative window app configured via `title` and a `WindowSpec` (supports Metal GPU,
    /// 100% Pure-CPU, Liquid Glass, Vibrancy, and Hardware Desktop Blur).
    pub static fun runSpec(title: Str, _ spec: WindowSpec, _ body: () -> void) -> i32
    spec { effects io.window, io.clock } {
        let escQuits: bool = spec.escapeQuits
        UIApp.runSpecInteractive(
            title: title,
            spec,
            onKey: { code, mods in
                !UIApp.isQuitKey(keyCode: code as u32, modifiers: mods as u32, escapeQuits: escQuits)
            },
            onTick: { _dt in false },
            body
        )
    }

    private static fun bindMonoSlot(_ atlas: FontAtlas) {
        do {
            let monoData: FontData = try FontCatalog.load(.monospaced)
            let monoFace: FontFace = try FontFace.parse(consume monoData)
            atlas.setPreviewFace(consume monoFace)
        } catch _ {}
    }

    /// Runs a declarative window app configured via `WindowSpec` with dual-slot `SF Pro` (slot 0) + `SF Mono` (slot 1)
    /// `FontAtlas(2048, 2048)`, transparent-clear support for Apple Glass/Materials, and `onKey`/`onTick` hooks.
    pub static fun runSpecInteractive(
        title: Str,
        _ spec: WindowSpec,
        onKey: (u32, u32) -> bool,
        onTick: (f32) -> bool,
        _ body: () -> void
    ) -> i32
    spec { effects io.window, io.clock } {
        let surface = RenderSurface.open(
            title: title,
            width: spec.width,
            height: spec.height,
            backend: spec.backend,
            style: spec.windowStyle,
            maxCommands: spec.commandCapacity,
            styleMask: spec.styleMask,
            transparentTitlebar: spec.transparentTitlebar
        )
        let scene = UIScene(capacity: spec.nodeCapacity)
        let dl = DisplayList(capacity: spec.commandCapacity)
        defer {
            dl.release()
            scene.release()
            surface.close()
        }
        if !surface.isValid { return 1 }
        let clearRGBA: u32 = spec.windowStyle.isOpaque ? spec.windowStyle.tintRGBA : 0x0000_0000
        if spec.backend == RenderBackend.cpuSoftware {
            return UIAppLoop.runBitmap(surface, scene, dl, clearRGBA: clearRGBA, onKey: onKey, onTick: onTick, body)
        }
        do {
            let fontData: FontData = try FontCatalog.load(spec.font)
            let fontFace: FontFace = try FontFace.parse(consume fontData)
            let fontAtlas = FontAtlas(consume fontFace, width: 2048, height: 2048)
            defer { fontAtlas.release() }
            UIApp.bindMonoSlot(fontAtlas)
            let _bound: bool = surface.setFontAtlas(fontAtlas)
            scene.setFontAtlas(fontAtlas, backingScale: surface.backingScale)
            return UIAppLoop.runWithAtlas(
                surface, scene, dl, fontAtlas, clearRGBA: clearRGBA, onKey: onKey, onTick: onTick, body
            )
        } catch _ {
            return UIAppLoop.runBitmap(surface, scene, dl, clearRGBA: clearRGBA, onKey: onKey, onTick: onTick, body)
        }
    }

    /// Runs a declarative GPU window app with SF Pro Retina typography, 4-bin subpixel rendering,
    /// tear-free live resize, dirty-hash frame skipping, `TextField`/`ScrollView` routing, and `0.0%` idle CPU.
    pub static fun run(
        title: Str,
        width: f32 = 640.0,
        height: f32 = 480.0,
        font: FontFamily = .system,
        nodeCapacity: u32 = 512,
        commandCapacity: u32 = 2048,
        _ body: () -> void
    ) -> i32
    spec { effects io.window, io.clock } {
        let spec = WindowSpec(
            width: width,
            height: height,
            font: font,
            initialTheme: .dark,
            backend: RenderBackend.metalGPU,
            windowStyle: WindowStyle.opaque(),
            nodeCapacity: nodeCapacity,
            commandCapacity: commandCapacity,
            escapeQuits: true,
            styleMask: 15,
            transparentTitlebar: false
        )
        UIApp.runSpec(title: title, spec, body)
    }

    /// Runs a declarative GPU window app with custom keyboard (`onKey`) and animation (`onTick`) hooks.
    pub static fun runInteractive(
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
    spec { effects io.window, io.clock } {
        let spec = WindowSpec(
            width: width,
            height: height,
            font: font,
            initialTheme: .dark,
            backend: RenderBackend.metalGPU,
            windowStyle: WindowStyle.opaque(),
            nodeCapacity: nodeCapacity,
            commandCapacity: commandCapacity,
            escapeQuits: true,
            styleMask: 15,
            transparentTitlebar: false
        )
        UIApp.runSpecInteractive(title: title, spec, onKey: onKey, onTick: onTick, body)
    }

    /// Headless declarative test harness: builds, lays out, optionally simulates a click at `(clickX, clickY)`,
    /// syncs `A11yTree` + `FocusEngine` ring, paints into a `DisplayList`, and returns emitted command count (`0` window needed).
    pub static fun renderHeadless(
        width: f32,
        height: f32,
        clickX: f32 = -1.0,
        clickY: f32 = -1.0,
        _ body: () -> void
    ) -> u32 {
        let scene = UIScene(capacity: 512)
        let dl = DisplayList(capacity: 1024)
        let tree = A11yTree(capacity: 128)
        defer {
            tree.release()
            dl.release()
            scene.release()
        }
        let size = Size(width: width, height: height)
        var state = LoopRunState.initial(SystemA11yPrefs.standard(isDark: true))
        let _t0: UITheme = UIAppLoop.renderFrameCore(scene, dl, tree, size: size, scale: 2.0, &state, forceLayout: true, body)
        if clickX >= 0.0 && clickY >= 0.0 {
            let hit: u32 = UISceneEngine.hitTest(scene, x: clickX, y: clickY)
            if hit != 0 {
                state.hoveredID = hit
                state.triggeredID = hit
                let _t1: UITheme = UIAppLoop.renderFrameCore(scene, dl, tree, size: size, scale: 2.0, &state, forceLayout: true, body)
            }
        }
        dl.count
    }
}

suite "al.std.ui.dsl.app zero-boilerplate declarative app host" {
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
        expect(count == 1)
        expect(cmds >= 2)
        expect(UIApp.isQuitKey(keyCode: 12, modifiers: 0x10_0000))
        expect(!UIApp.isQuitKey(keyCode: 18, modifiers: 0))
    }
}
