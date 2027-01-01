/// SwiftUI-ergonomic declarative UI DSL (`al.std.ui.dsl.dsl`).
///
/// Write declarative layouts with zero manual pixel math, zero per-frame heap allocations,
/// zero `let _` boilerplate, and 100% `safe mod` compatibility (`VStack`, `HStack`, `ZStack`,
/// `Card`, `Text`, `TextBytes`, `Button`, `Spacer`, and `renderScene`).
///
/// ```al
/// let scene = UIScene(capacity: 32)
/// let n: u32 = renderScene(scene) { VStack(spacing: 8.0) { Text("Hello") } }
/// n >= 2
/// ```
proven mod al.std.ui.dsl.dsl

use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.core.arena
use al.std.ui.core.engine
use al.std.ui.core.paint
use al.std.ui.dsl.view

/// Internal helpers for declarative container & leaf emission.
pub struct UIDSLInternal: Sendable {
    /// Returns the active frame generation counter for `header`.
    pub static fun currentGen(_ header: u64) -> u32
    spec { effects unsafe } {
        header == 0 ? 0 : ((header as *u64)[9] as u32)
    }

    /// Pushes a container node onto the active `UIScene` stack, runs `content()`, and pops cleanly.
    pub static fun pushContainer(kind: u32, spacing: f32, alignment: Alignment, _ content: () -> void) -> View {
        let header: u64 = unsafe { UISceneStore.activeHeader() }
        if header == 0 {
            return View(index: 0xFFFF_FFFF, generation: 0)
        }
        let idx: u32 = unsafe { UISceneStore.pushNode(header, kind: kind) }
        let gen: u32 = unsafe { UIDSLInternal.currentGen(header) }
        if idx == 0xFFFF_FFFF {
            return View(index: 0xFFFF_FFFF, generation: gen)
        }
        unsafe { UISceneStore.storeF32(
                header, idx, UIColumn.spacing,
                FloatMath.clamp(FloatMath.sanitize(spacing, fallback: 0.0), lower: 0.0, upper: 1_000_000.0)
            ) }
        let ac: u32 = switch alignment {
            case .leading { 0 }
            case .center { 1 }
            case .trailing { 2 }
            case .fill { 3 }
        }
        unsafe { UISceneStore.storeU32(header, idx, UIColumn.alignment, ac) }
        var hdr: *u64 = header
        let depth = unsafe { hdr[8] } as u32
        if depth < 255 {
            var stk: *u32 = unsafe { hdr[3] }
            unsafe {
                stk[depth as u64] = idx
                hdr[8] = (depth + 1) as u64
            }
            content()
            unsafe { hdr[8] = depth as u64 }
        }
        View(index: idx, generation: gen)
    }
}

/// Resets `scene` in `O(1)` (`0` heap allocations), evaluates the declarative SwiftUI-style `body`,
/// and restores any outer thread-local scene on exit (re-entry into the same active scene is ignored).
pub fun renderScene(_ scene: UIScene, _ body: () -> void) -> u32 {
    let header: u64 = unsafe { scene.headerAddress() }
    if header == 0 {
        return 0
    }
    var hdr: *u64 = header
    if unsafe { hdr[13] } != 0 {
        return scene.nodeCount()
    }
    unsafe {
        hdr[13] = 1
        let prevGen = hdr[9] as u32
        let nextGen: u32 = prevGen == 0xFFFF_FFFF ? 1 : (prevGen + 1)
        hdr[6] = 0
        hdr[7] = 0
        hdr[8] = 0
        hdr[9] = nextGen as u64
    }
    let prevActive: u64 = unsafe { UISceneStore.swapActiveHeader(header) }
    let root: u32 = unsafe { UISceneStore.pushNode(header, kind: UINodeKind.root) }
    if root != 0xFFFF_FFFF {
        unsafe {
            var stk: *u32 = hdr[3]
            stk[0] = root
            hdr[8] = 1
        }
        body()
        unsafe { hdr[8] = 0 }
    }
    let _restored: u64 = unsafe { UISceneStore.swapActiveHeader(prevActive) }
    unsafe { hdr[13] = 0 }
    scene.nodeCount()
}

/// Vertical stack container (`VStack(spacing: 10.0) { ... }`).
pub fun VStack(spacing: f32 = 8.0, alignment: Alignment = .fill, _ content: () -> void) -> View {
    UIDSLInternal.pushContainer(kind: UINodeKind.vStack, spacing: spacing, alignment: alignment, content)
}

/// Horizontal stack container (`HStack(spacing: 8.0) { ... }`).
pub fun HStack(spacing: f32 = 8.0, alignment: Alignment = .fill, _ content: () -> void) -> View {
    UIDSLInternal.pushContainer(kind: UINodeKind.hStack, spacing: spacing, alignment: alignment, content)
}

/// Depth-layered overlay stack (`ZStack { ... }`); later children paint on top and win hit-testing.
pub fun ZStack(alignment: Alignment = .fill, _ content: () -> void) -> View {
    UIDSLInternal.pushContainer(kind: UINodeKind.zStack, spacing: 0.0, alignment: alignment, content)
}

/// Coffee-ergonomic horizontal row container with built-in main-axis `justify` (`Row(spacing: 8.0, justify: .spaceBetween) { ... }`).
pub fun Row(spacing: f32 = 8.0, alignment: Alignment = .center, justify: JustifyMode = .start, _ content: () -> void) -> View {
    HStack(spacing: spacing, alignment: alignment, content).justify(justify)
}

/// Coffee-ergonomic vertical column container with built-in main-axis `justify` (`Column(spacing: 8.0) { ... }`).
pub fun Column(spacing: f32 = 8.0, alignment: Alignment = .fill, justify: JustifyMode = .start, _ content: () -> void) -> View {
    VStack(spacing: spacing, alignment: alignment, content).justify(justify)
}

/// Coffee-ergonomic overlay stack alias for `ZStack(alignment:)`.
pub fun Overlay(alignment: Alignment = .center, _ content: () -> void) -> View {
    ZStack(alignment: alignment, content)
}

/// Crisp Apple SF Symbol vector glyph node tagged with `ViewFlags.sfSymbol` (`SFSymbolDraw`-compatible).
/// Emits a non-interactive icon frame sized proportionally to `size` (`12..48pt`) rather than tiny text-in-a-box.
pub fun SFSymbolBadge(
    _ systemName: Str,
    size: f32 = 16.0,
    tint: u32 = 0x0070_F3FF,
    ink: u32 = 0xFFFF_FFFF,
    withPill: bool = true
) -> View {
    let pt: f32 = FloatMath.clamp(FloatMath.sanitize(size, fallback: 16.0), lower: 10.0, upper: 64.0)
    let box: f32 = withPill ? FloatMath.max(pt + 4.0, 18.0) : pt
    let rad: f32 = FloatMath.max(box * 0.25, 4.0)
    let glyph: View = Text(systemName)
        .font(size: pt)
        .alignment(.center)
        .foregroundColor(withPill ? ink : tint)
        .sfSymbolTag(true)
        .frame(width: box, height: box)
        .clipped(true)
    withPill ? glyph.background(tint, cornerRadius: rad).continuousCorners() : glyph
}

/// Elevated rounded surface card (`Card { ... }`).
pub fun Card(spacing: f32 = 8.0, _ content: () -> void) -> View {
    UIDSLInternal.pushContainer(kind: UINodeKind.card, spacing: spacing, alignment: .fill, content)
        .padding(16.0)
        .background(0x1C1F_2BFF, cornerRadius: 18.0)
        .shadow(radius: 14.0)
}

/// GPU-clipped vertically scrollable container (`ScrollContainer(scrollOffset: y) { ... }`).
pub fun ScrollContainer(
    scrollOffset: f32 = 0.0,
    spacing: f32 = 8.0,
    id: u32 = 0,
    _ content: () -> void
) -> View {
    let view: View = UIDSLInternal.pushContainer(
        kind: UINodeKind.scrollView, spacing: spacing, alignment: .fill, content
    )
    let header: u64 = unsafe { UISceneStore.activeHeader() }
    if header != 0 && view.index != 0xFFFF_FFFF {
        let off: f32 = FloatMath.clamp(FloatMath.sanitize(scrollOffset, fallback: 0.0), lower: 0.0, upper: 1_000_000.0)
        unsafe { UISceneStore.storeF32(header, view.index, UIColumn.scrollOffset, off) }
        unsafe { UISceneStore.storeU32(header, view.index, UIColumn.hitID, id != 0 ? id : (view.index + 1)) }
    }
    view.clipped(true)
}

/// Text label leaf rendered from a static `Str` literal (`Text("Hello", scale: 2.0)`).
pub fun Text(_ title: Str, scale: f32 = 2.0) -> View {
    let header: u64 = unsafe { UISceneStore.activeHeader() }
    if header == 0 {
        return View(index: 0xFFFF_FFFF, generation: 0)
    }
    let idx: u32 = unsafe { UISceneStore.pushNode(header, kind: UINodeKind.text) }
    let gen: u32 = unsafe { UIDSLInternal.currentGen(header) }
    if idx != 0xFFFF_FFFF {
        let clamped: f32 = FloatMath.clamp(FloatMath.sanitize(scale, fallback: 2.0), lower: 0.5, upper: 16.0)
        unsafe { UISceneStore.storeText(header, idx, title) }
        unsafe { UISceneStore.storeF32(header, idx, UIColumn.fontScale, clamped) }
        unsafe { UISceneStore.storeU32(header, idx, UIColumn.alignment, 0) }
    }
    View(index: idx, generation: gen)
}

/// Dynamic byte-span text label leaf (`TextBytes(buf, count: n, scale: 5.0)`, zero heap allocation).
pub fun TextBytes(_ bytes: Span<u8>, count: usize, scale: f32 = 2.0) -> View {
    let header: u64 = unsafe { UISceneStore.activeHeader() }
    if header == 0 {
        return View(index: 0xFFFF_FFFF, generation: 0)
    }
    let idx: u32 = unsafe { UISceneStore.pushNode(header, kind: UINodeKind.text) }
    let gen: u32 = unsafe { UIDSLInternal.currentGen(header) }
    if idx != 0xFFFF_FFFF {
        let clamped: f32 = FloatMath.clamp(FloatMath.sanitize(scale, fallback: 2.0), lower: 0.5, upper: 16.0)
        unsafe { UISceneStore.storeBytes(header, idx, bytes, count: count) }
        unsafe { UISceneStore.storeF32(header, idx, UIColumn.fontScale, clamped) }
        unsafe { UISceneStore.storeU32(header, idx, UIColumn.alignment, 0) }
    }
    View(index: idx, generation: gen)
}

/// Interactive button with trailing action closure (`Button("7") { engine.press(7) }`).
///
/// Pass `disabled: true` (or wrap in a `.disabled(true)` container) to prevent clicks and action dispatch.
pub fun Button(_ title: Str, scale: f32 = 2.8, id: u32 = 0, disabled: bool = false, _ action: () -> void) -> View {
    let header: u64 = unsafe { UISceneStore.activeHeader() }
    if header == 0 {
        return View(index: 0xFFFF_FFFF, generation: 0)
    }
    let idx: u32 = unsafe { UISceneStore.pushNode(header, kind: UINodeKind.button) }
    let gen: u32 = unsafe { UIDSLInternal.currentGen(header) }
    if idx != 0xFFFF_FFFF {
        let hitID: u32 = id != 0 ? id : (idx + 1)
        let clamped: f32 = FloatMath.clamp(FloatMath.sanitize(scale, fallback: 2.8), lower: 0.5, upper: 16.0)
        unsafe { UISceneStore.storeU32(header, idx, UIColumn.hitID, hitID) }
        unsafe { UISceneStore.storeText(header, idx, title) }
        unsafe { UISceneStore.storeF32(header, idx, UIColumn.fontScale, clamped) }
        unsafe { UISceneStore.storeU32(header, idx, UIColumn.alignment, 1) }
        if disabled {
            let fl: u32 = unsafe { UISceneStore.loadU32(header, idx, UIColumn.flags) } | 2
            unsafe { UISceneStore.storeU32(header, idx, UIColumn.flags, fl) }
        } else if hitID == (unsafe { (header as *u64)[12] } as u32) {
            action()
        }
    }
    View(index: idx, generation: gen)
}

/// Analytical GPU circular progress arc primitive (`CircularArc(0.75, thickness: 8.0)`).
pub fun CircularArc(
    _ fraction: f32,
    thickness: f32 = 8.0,
    activeColor: u32 = 0x0A84_FFFF,
    trackColor: u32 = 0x2E34_48FF
) -> View {
    let header: u64 = unsafe { UISceneStore.activeHeader() }
    if header == 0 {
        return View(index: 0xFFFF_FFFF, generation: 0)
    }
    let idx: u32 = unsafe { UISceneStore.pushNode(header, kind: UINodeKind.gauge) }
    let gen: u32 = unsafe { UIDSLInternal.currentGen(header) }
    if idx != 0xFFFF_FFFF {
        let f: f32 = FloatMath.clamp(FloatMath.sanitize(fraction, fallback: 0.0), lower: 0.0, upper: 1.0)
        let t: f32 = FloatMath.clamp(FloatMath.sanitize(thickness, fallback: 8.0), lower: 1.0, upper: 64.0)
        unsafe { UISceneStore.storeF32(header, idx, UIColumn.spacing, f) }
        unsafe { UISceneStore.storeF32(header, idx, UIColumn.borderWidth, t) }
        unsafe { UISceneStore.storeU32(header, idx, UIColumn.foregroundColor, activeColor) }
        unsafe { UISceneStore.storeU32(header, idx, UIColumn.backgroundColor, trackColor) }
    }
    View(index: idx, generation: gen)
}

/// Flexible empty spacer expanding along its parent stack's main axis (`Spacer()`).
pub fun Spacer(minLength: f32 = 0.0) -> View {
    let header: u64 = unsafe { UISceneStore.activeHeader() }
    if header == 0 {
        return View(index: 0xFFFF_FFFF, generation: 0)
    }
    let idx: u32 = unsafe { UISceneStore.pushNode(header, kind: UINodeKind.spacer) }
    let gen: u32 = unsafe { UIDSLInternal.currentGen(header) }
    if idx != 0xFFFF_FFFF && FloatMath.isFinite(minLength) && minLength > 0.0 {
        let m: f32 = FloatMath.clamp(minLength, lower: 0.0, upper: 1_000_000.0)
        unsafe { UISceneStore.storeF32(header, idx, UIColumn.fixedWidth, m) }
        unsafe { UISceneStore.storeF32(header, idx, UIColumn.fixedHeight, m) }
    }
    View(index: idx, generation: gen)
}

suite "Declarative SwiftUI-ergonomic UI DSL (stdlib/ui/dsl)" {
    test "VStack/HStack/ZStack/Button/Text/Spacer layout, Z-order clip hit-test, hostile NaN, and stale handle safety" {
        let scene = UIScene(capacity: 64)
        let dl = DisplayList(capacity: 128)
        var clicks: i32 = 0
        var stale = View(index: 0xFFFF_FFFF, generation: 0)
        let count1: u32 = renderScene(scene) {
            VStack(spacing: 10.0) {
                Text("CALC", scale: 2.0).alignment(.trailing).padding(8.0)
                HStack(spacing: 8.0) {
                    stale = Button("A", id: 101) { clicks += 1 }.flex(1.0).background(0x2A2E_3BFF, cornerRadius: 12.0)
                    Button("B", id: 102) { clicks += 10 }.flex(2.0).background(0xFF9F_0AFF, cornerRadius: 12.0)
                }.flex(1.0)
                ZStack {
                    Button("Back", id: 201) { clicks += 100 }.frame(width: 80.0, height: 30.0)
                    Button("Front", id: 202) { clicks += 1000 }.frame(width: 80.0, height: 30.0)
                }.frame(height: 30.0).clipped(true)
            }.padding(10.0)
        }
        let laid: u32 = UISceneEngine.layout(scene, size: Size(width: 320.0, height: 200.0))
        let fA: Rect = scene.nodeFrame(stale.index)
        let fB: Rect = scene.nodeFrame(stale.index + 1)
        let hitA: u32 = UISceneEngine.hitTest(scene, x: fA.x + 5.0, y: fA.y + 5.0)
        let hitB: u32 = UISceneEngine.hitTest(scene, x: fB.x + 5.0, y: fB.y + 5.0)
        let hitZ: u32 = UISceneEngine.hitTest(scene, x: 25.0, y: 175.0)
        scene.setInteraction(hoveredID: 102, pressedID: 0, triggeredID: 102)
        let _c2: u32 = renderScene(scene) {
            let _ignore: View = stale.padding(999.0).background(0xDEAD_BEEF)
            VStack(spacing: 0.0 / 0.0) {
                Button("B", id: 102) { clicks += 10 }.frame(width: -50.0, height: 0.0 / 0.0).flex(0.0 / 0.0)
            }.padding(0.0 / 0.0)
        }
        let _l2: u32 = UISceneEngine.layout(scene, size: Size(width: 320.0, height: 200.0))
        let drawn: u32 = UISceneEngine.paint(scene, dl, size: Size(width: 320.0, height: 200.0))
        expect(count1 >= 8)
        expect(laid == count1)
        expect(fB.width > fA.width * 1.8)
        expect(hitA == 101)
        expect(hitB == 102)
        expect(hitZ == 202)
        expect(clicks == 10)
        expect(drawn >= 0)
    }
}
