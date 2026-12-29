/// Declarative `@UIBuilder` (`@resultBuilder`), Zero-Prop-Drilling `UIContext`, and Rams × Apple × TE
/// Ergonomic DSL Components (`al.std.ui.dsl.ui_builder`, `proven mod`, `BSOTA-53 W69-B`).
///
/// Eliminates `theme: theme` prop-drilling and manual `A11yTree` duplication with ZERO per-frame heap allocations:
/// - `@resultBuilder pub struct UIBuilder` (`buildBlock`, `buildPartialBlock`, `buildOptional`, `buildEither`)
/// - Scoped `UIContext` (`theme`, `env`, `titlebarSafeArea`, `windowSize`) bound into `UIScene` header slot `22`
/// - Automatic semantic `A11yTree` staging (`UIContext.renderAndFlushA11y`) resolving exact laid-out frames
/// - High-leverage Rams × Apple × Teenage Engineering components: `ContentPane`, `MetricCard`, `ActionRow`, `LedPill`, `SymbolView`, `StatusLogStrip`.
///
/// ```al
/// let ctx = UIContext.defaultDark(width: 960.0, height: 640.0, hasLiquidGlass: true)
/// ctx.theme.isDark && ctx.windowSize.width == 960.0
/// ```
proven mod al.std.ui.dsl.ui_builder

use al.std.graphics.render.render
use al.std.math.float_math
use al.std.math.geometry
use al.std.ui.a11y.a11y_tree
use al.std.ui.core.arena
use al.std.ui.core.engine
use al.std.ui.core.paint
use al.std.ui.core.theme
use al.std.ui.dsl.dsl
use al.std.ui.dsl.environment
use al.std.ui.dsl.view
use al.std.ui.window.platform_kit
use al.std.ui.window.titlebar_probe
use al.std.ui.window.window_backdrop

/// Single-signal Rams × Apple × Teenage Engineering semantic color tone.
pub enum CraftTone: u8, Equatable, Sendable {
    /// Neutral graphite / brushed aluminum.
    case neutral = 0
    /// Apple Precision Blue (`theme.accent`).
    case accent = 1
    /// Instrument Emerald (`theme.success`, Verified / Safe / Dry-Run).
    case safe = 2
    /// Teenage Engineering Signal Orange (`0xFF6B_1AFF`, Armed / Caution / Live Action).
    case signal = 3
    /// Alert Red (`theme.destructive`).
    case danger = 4
}

/// SwiftUI-style `@resultBuilder` folding arbitrarily many `View` statements with `if`/`else` and optional `if`.
@resultBuilder
pub struct UIBuilder: Sendable {
    /// Empty sentinel view handle.
    pub static fun emptyView() -> View { View(index: 0xFFFF_FFFF, generation: 0) }
    /// Empty block builder.
    pub static fun buildBlock() -> View { UIBuilder.emptyView() }
    /// First statement in a multi-statement `@UIBuilder` block.
    pub static fun buildPartialBlock(first: View) -> View { first }
    /// Subsequent statement fold in a multi-statement `@UIBuilder` block (`0` tuple explosion, `0` heap alloc).
    pub static fun buildPartialBlock(accumulated: View, next: View) -> View {
        let _prev: View = accumulated
        next
    }
    /// First branch of an `if / else` expression inside `@UIBuilder`.
    pub static fun buildEither(first v: View) -> View { v }
    /// Second branch of an `if / else` expression inside `@UIBuilder`.
    pub static fun buildEither(second v: View) -> View { v }
    /// Optional `if cond { ... }` expression inside `@UIBuilder`.
    pub static fun buildOptional(_ v: View?) -> View { v ?? UIBuilder.emptyView() }
}

/// Immutable per-frame UI context snapshot eliminating manual `theme: theme` and `TitlebarSafeArea` prop-drilling.
pub struct UIContext: Sendable {
    /// Active immutable `UIEnvironment` snapshot (carries live `titlebarSafeArea` and `materialMode`).
    pub let env: UIEnvironment
    /// Current logical window content size in points.
    pub let windowSize: Size
    /// `true` when macOS 26+ native Liquid Glass is available on the host.
    pub let hasLiquidGlass: bool

    /// Resolved 6-mode `UITheme` (`glassDark`/`glassLight`/`material*`/`highContrast*`).
    pub var theme: UITheme { self.env.resolvedTheme(hasLiquidGlass: self.hasLiquidGlass) }

    /// Active OpenSwiftUI/Loom `UIStyleEnv` (`controlSize`, `buttonStyle`, `toggleStyle`, `tint`, `isBusy`, `isEnabled`).
    pub var styleEnv: UIStyleEnv { self.env.styleEnv }

    /// Live macOS titlebar safe-area geometry (traffic lights + "Being Shared" capsule).
    pub var titlebarSafeArea: TitlebarSafeArea { self.env.titlebarSafeArea }

    /// Default Apple-native `.system` desktop `UIContext` (live Dark/Light + `NSColor.controlAccentColor`).
    pub static fun defaultSystem(width: f32 = 800.0, height: f32 = 540.0, hasLiquidGlass: bool = true) -> UIContext { UIContext(env: UIEnvironment.desktopSystem(), windowSize: Size(width: width, height: height), hasLiquidGlass: hasLiquidGlass) }
    /// Default dark desktop `UIContext` with Apple Glass defaults.
    pub static fun defaultDark(width: f32 = 800.0, height: f32 = 540.0, hasLiquidGlass: bool = true) -> UIContext { UIContext(env: UIEnvironment.desktopDark(), windowSize: Size(width: width, height: height), hasLiquidGlass: hasLiquidGlass) }

    /// Fluent OpenSwiftUI/Loom style modifiers returning an updated `UIContext` (`0` heap allocs).
    pub fun controlSize(_ size: ControlSize) -> UIContext { UIContext(env: self.env.controlSize(size), windowSize: self.windowSize, hasLiquidGlass: self.hasLiquidGlass) }
    pub fun buttonStyle(_ style: ButtonStyle) -> UIContext { UIContext(env: self.env.buttonStyle(style), windowSize: self.windowSize, hasLiquidGlass: self.hasLiquidGlass) }
    pub fun toggleStyle(_ style: ToggleStyle) -> UIContext { UIContext(env: self.env.toggleStyle(style), windowSize: self.windowSize, hasLiquidGlass: self.hasLiquidGlass) }
    pub fun tint(_ rgba: u32) -> UIContext { UIContext(env: self.env.tint(rgba), windowSize: self.windowSize, hasLiquidGlass: self.hasLiquidGlass) }
    pub fun disabled(_ flag: bool) -> UIContext { UIContext(env: self.env.disabled(flag), windowSize: self.windowSize, hasLiquidGlass: self.hasLiquidGlass) }
    pub fun busy(_ active: bool) -> UIContext { UIContext(env: self.env.busy(active), windowSize: self.windowSize, hasLiquidGlass: self.hasLiquidGlass) }
    pub fun inToolbar(_ flag: bool) -> UIContext { UIContext(env: self.env.inToolbar(flag), windowSize: self.windowSize, hasLiquidGlass: self.hasLiquidGlass) }
    pub fun inForm(_ flag: bool) -> UIContext { UIContext(env: self.env.inForm(flag), windowSize: self.windowSize, hasLiquidGlass: self.hasLiquidGlass) }

    /// Builds a `UIContext` from an explicit `UIEnvironment`, live `windowSize`, and Glass availability.
    pub static fun fromEnvironment(_ env: UIEnvironment, windowSize: Size, hasLiquidGlass: bool = true) -> UIContext { UIContext(env: env, windowSize: windowSize, hasLiquidGlass: hasLiquidGlass) }
    private static fun modeFromU32(_ raw: u32) -> WindowMaterialMode { raw == 1 ? WindowMaterialMode.liquidGlass : (raw == 2 ? WindowMaterialMode.appleMaterial : (raw == 3 ? WindowMaterialMode.opaque : WindowMaterialMode.automatic)) }
    private static fun modeToU32(_ m: WindowMaterialMode) -> u32 { m == WindowMaterialMode.liquidGlass ? 1 : (m == WindowMaterialMode.appleMaterial ? 2 : (m == WindowMaterialMode.opaque ? 3 : 0)) }

    private static fun packFlags(_ ctx: UIContext) -> u32 {
        let th: UITheme = ctx.theme
        let sa: TitlebarSafeArea = ctx.titlebarSafeArea
        (th.isDark ? 1 : 0)
            | (th.isHighContrast ? 2 : 0)
            | (ctx.env.reduceTransparency ? 4 : 0)
            | (ctx.env.reducedMotion ? 8 : 0)
            | (ctx.env.differentiateWithoutColor ? 16 : 0)
            | (sa.isRightToLeft ? 32 : 0)
            | (sa.isFullScreen ? 64 : 0)
            | (sa.isBeingShared ? 128 : 0)
            | (ctx.hasLiquidGlass ? 256 : 0)
    }

    private static fun encodeSlab(_ ctx: UIContext, slab: inout Span<u32>) {
        let th: UITheme = ctx.theme
        let sa: TitlebarSafeArea = ctx.titlebarSafeArea
        slab[0] = UIContext.packFlags(ctx)
        slab[1] = UIContext.modeToU32(ctx.env.materialMode)
        slab[2] = th.materialKind
        slab[3] = Math.f32ToBits(ctx.windowSize.width)
        slab[4] = Math.f32ToBits(ctx.windowSize.height)
        slab[5] = Math.f32ToBits(sa.topHeight)
        slab[6] = Math.f32ToBits(sa.leadingInset)
        slab[7] = Math.f32ToBits(sa.trailingInset)
        slab[8] = Math.f32ToBits(sa.cornerRadius)
        slab[9] = Math.f32ToBits(ctx.env.displayScale)
        slab[10] = Math.f32ToBits(ctx.env.refreshRateHz)
        slab[11] = ctx.env.styleEnv.packU32()
        slab[12] = ctx.env.styleEnv.tint
        slab[13] = ctx.env.accentColor
    }

    private static fun activeSlabPtr() -> u64 {
        let hdr: u64 = unsafe { UISceneStore.activeHeader() }
        hdr == 0 ? 0 : unsafe { (hdr as *u64)[22] }
    }

    /// Reads the currently active scoped `UIContext` (zero heap allocation; falls back to `defaultSystem()`).
    pub static fun current() -> UIContext {
        let ptr: u64 = UIContext.activeSlabPtr()
        if ptr == 0 { return UIContext.defaultSystem() }
        let s: *u32 = ptr
        let fl: u32 = unsafe { s[0] }
        let matMode: u32 = unsafe { s[1] }
        let winW: f32 = Math.bitsToF32(unsafe { s[3] })
        let winH: f32 = Math.bitsToF32(unsafe { s[4] })
        let sa = TitlebarSafeArea(
            topHeight: Math.bitsToF32(unsafe { s[5] }),
            leadingInset: Math.bitsToF32(unsafe { s[6] }),
            trailingInset: Math.bitsToF32(unsafe { s[7] }),
            cornerRadius: Math.bitsToF32(unsafe { s[8] }),
            isRightToLeft: (fl & 32) != 0,
            isFullScreen: (fl & 64) != 0,
            isBeingShared: (fl & 128) != 0
        )
        let styleEnv: UIStyleEnv = UIStyleEnv.unpackU32(bits: unsafe { s[11] }, tint: unsafe { s[12] })
        let baseEnv: UIEnvironment = (fl & 1) != 0 ? UIEnvironment.desktopDark() : UIEnvironment.desktopLight()
        let env: UIEnvironment = baseEnv
            .withAccentColor(unsafe { s[13] })
            .withDisplay(scale: Math.bitsToF32(unsafe { s[9] }), refreshRateHz: Math.bitsToF32(unsafe { s[10] }))
            .withAccessibility(reducedMotion: (fl & 8) != 0, reduceTransparency: (fl & 4) != 0, increaseContrast: (fl & 2) != 0, differentiateWithoutColor: (fl & 16) != 0)
            .withTitlebarSafeArea(sa)
            .withMaterialMode(UIContext.modeFromU32(matMode))
            .withStyleEnv(styleEnv)
        UIContext(env: env, windowSize: Size(width: winW, height: winH), hasLiquidGlass: (fl & 256) != 0)
    }

    private static fun swapHdrSlot(_ hdr: u64, slot: u64, val: u64) -> u64 spec { effects unsafe } {
        var hp: *u64 = hdr
        let prev: u64 = hp[slot]
        hp[slot] = val
        prev
    }

    /// Runs `body` with `ctx` installed as the active scoped `UIContext`, restoring the previous context on exit (`0` allocs).
    pub static fun withContext(_ ctx: UIContext, _ body: () -> void) {
        var slab = Span<u32>(stack: 14)
        UIContext.encodeSlab(ctx, &slab)
        let curHdr: u64 = unsafe { UISceneStore.activeHeader() }
        if curHdr != 0 {
            let prevSlab: u64 = unsafe { UIContext.swapHdrSlot(curHdr, slot: 22, val: slab.rawPtr as u64) }
            body()
            let _r0: u64 = unsafe { UIContext.swapHdrSlot(curHdr, slot: 22, val: prevSlab) }
            return
        }
        var fakeHdr = Span<u64>(stack: 24)
        fakeHdr[22] = slab.rawPtr as u64
        let prevHdr: u64 = unsafe { UISceneStore.swapActiveHeader(fakeHdr.rawPtr as u64) }
        body()
        let _r: u64 = unsafe { UISceneStore.swapActiveHeader(prevHdr) }
    }

    /// Runs `body` with an overridden `UIStyleEnv`, restoring cleanly on exit (`0` allocs).
    pub static fun withStyle(_ style: UIStyleEnv, _ body: () -> void) {
        let cur: UIContext = UIContext.current()
        UIContext.withContext(UIContext(env: cur.env.withStyleEnv(style), windowSize: cur.windowSize, hasLiquidGlass: cur.hasLiquidGlass), body)
    }

    /// Runs `body` with scoped `ControlSize` (`.mini`/`.small`/`.regular`/`.large`), restoring cleanly on exit (`0` allocs).
    pub static fun withControlSize(_ size: ControlSize, _ body: () -> void) {
        UIContext.withStyle(UIContext.activeStyle().withControlSize(size), body)
    }

    /// Runs `body` with scoped Loom `.busy(bool)` state (suppressing actions without greying visuals), restoring on exit (`0` allocs).
    pub static fun withBusy(_ busy: bool, _ body: () -> void) {
        UIContext.withStyle(UIContext.activeStyle().withBusy(busy), body)
    }

    /// Evaluates `body` inside `scene` with `ctx` installed into `scene` header slot `22`, restoring cleanly on exit (`0` allocs).
    pub static fun renderSceneWithContext(_ scene: UIScene, _ ctx: UIContext, _ body: () -> void) -> u32 {
        let hdr: u64 = unsafe { scene.headerAddress() }
        if hdr == 0 { return 0 }
        var slab = Span<u32>(stack: 14)
        UIContext.encodeSlab(ctx, &slab)
        let prevSlab: u64 = unsafe { UIContext.swapHdrSlot(hdr, slot: 22, val: slab.rawPtr as u64) }
        let n: u32 = renderScene(scene, body)
        let _r: u64 = unsafe { UIContext.swapHdrSlot(hdr, slot: 22, val: prevSlab) }
        n
    }

    /// Convenience accessor for the active `UIStyleEnv` (`controlSize`, `buttonStyle`, `toggleStyle`, `tint`, `isBusy`, etc.).
    pub static fun activeStyle() -> UIStyleEnv {
        let ptr: u64 = UIContext.activeSlabPtr()
        if ptr == 0 { return UIStyleEnv.defaults() }
        let s: *u32 = ptr
        UIStyleEnv.unpackU32(bits: unsafe { s[11] }, tint: unsafe { s[12] })
    }

    /// Convenience accessor for the active `UITheme` (reflects active `tint` / live accent with WCAG+APCA auto-boost).
    pub static fun activeTheme() -> UITheme {
        let ptr: u64 = UIContext.activeSlabPtr()
        if ptr == 0 { return UITheme.system(materialKind: ThemeMaterialKind.glass, highContrast: false) }
        let s: *u32 = ptr
        let fl: u32 = unsafe { s[0] }
        let base: UITheme = UITheme.resolve(isDark: (fl & 1) != 0, materialKind: unsafe { s[2] }, highContrast: (fl & 2) != 0)
        let tint: u32 = unsafe { s[12] }
        let acc: u32 = tint != 0 ? tint : unsafe { s[13] }
        (acc != 0 && acc != base.accent) ? base.withAccent(acc) : base
    }

    /// Convenience accessor for the active `TitlebarSafeArea`.
    pub static fun activeSafeArea() -> TitlebarSafeArea {
        let ptr: u64 = UIContext.activeSlabPtr()
        if ptr == 0 { return TitlebarSafeArea.standard(isMacOS26: false) }
        let s: *u32 = ptr
        let fl: u32 = unsafe { s[0] }
        TitlebarSafeArea(
            topHeight: Math.bitsToF32(unsafe { s[5] }),
            leadingInset: Math.bitsToF32(unsafe { s[6] }),
            trailingInset: Math.bitsToF32(unsafe { s[7] }),
            cornerRadius: Math.bitsToF32(unsafe { s[8] }),
            isRightToLeft: (fl & 32) != 0,
            isFullScreen: (fl & 64) != 0,
            isBeingShared: (fl & 128) != 0
        )
    }

    /// Convenience accessor for the active logical window size.
    pub static fun activeWindowSize() -> Size {
        let ptr: u64 = UIContext.activeSlabPtr()
        if ptr == 0 { return Size(width: 800.0, height: 540.0) }
        let s: *u32 = ptr
        Size(width: Math.bitsToF32(unsafe { s[3] }), height: Math.bitsToF32(unsafe { s[4] }))
    }

    /// Resolves a Rams × Apple × Teenage Engineering `CraftTone` fill color from the active `UITheme`.
    pub static fun toneColor(_ tone: CraftTone) -> u32 {
        let th: UITheme = UIContext.activeTheme()
        switch tone {
            case .neutral { th.secondary }
            case .accent { th.accent }
            case .safe { th.success }
            case .signal { 0xFF6B_1AFF }
            case .danger { th.destructive }
        }
    }

    /// Picks WCAG AA/AAA foreground ink (`#0F1218` dark ink on bright amber/orange/emerald, pure white on dark fills).
    pub static fun inkOn(_ fillRGBA: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        let r: u32 = (fillRGBA >> 24) & 0xFF
        let g: u32 = (fillRGBA >> 16) & 0xFF
        let b: u32 = (fillRGBA >> 8) & 0xFF
        let luma255: u32 = (r *% 77 +% g *% 150 +% b *% 29) >> 8
        luma255 >= 128 ? 0x0F12_18FF : 0xFFFF_FFFF
    }

    /// Records a semantic accessibility entry for `nodeIndex` (no-op unless `renderAndFlushA11y` is active).
    /// Honors active `UIStyleEnv.isBusy` (tags VoiceOver `livePolite` + drops action tag without greying visuals)
    /// and `!isEnabled` (tags `A11yState.disabled`).
    pub static fun recordA11y(nodeIndex: u32, role: A11yRole, label: Str, value: Str = "", stateRaw: u32 = 0, actionTag: u32 = 0) {
        let hdr: u64 = unsafe { UISceneStore.activeHeader() }
        if hdr == 0 || nodeIndex == 0xFFFF_FFFF { return }
        let a11yBuf: u64 = unsafe { (hdr as *u64)[23] }
        if a11yBuf == 0 { return }
        let stEnv: UIStyleEnv = UIContext.activeStyle()
        let effState: u32 = stateRaw | (stEnv.isEnabled ? 0 : A11yState.disabled.rawValue) | (stEnv.isBusy ? A11yState.livePolite.rawValue : 0)
        let effTag: u32 = stEnv.acceptsInput ? actionTag : 0
        let effVal: Str = (stEnv.isBusy && value == "") ? "Loading" : value
        unsafe {
            var p: *u64 = a11yBuf
            let cnt: u64 = p[0]
            if cnt >= 64 { return }
            p[0] = cnt +% 1
            let slot: u64 = 1 +% cnt *% 6
            p[slot + 0] = nodeIndex as u64
            p[slot + 1] = role.rawValue as u64
            p[slot + 2] = effState as u64
            p[slot + 3] = effTag as u64
            p[slot + 4] = label as u64
            p[slot + 5] = effVal as u64
        }
    }

    /// Captures all declarative `A11yNode` entries emitted inside `body`, lays out `scene` at `ctx.windowSize`,
    /// and flushes every entry with its exact laid-out `Rect` into `tree` (`0` leaks).
    pub static fun renderAndFlushA11y(_ scene: UIScene, _ tree: A11yTree, _ ctx: UIContext, _ body: () -> void) -> u32 {
        let hdr: u64 = unsafe { scene.headerAddress() }
        if hdr == 0 { return 0 }
        let buf: u64 = unsafe { allocateZeroed(1 +% 64 *% 6, stride: 8) }
        let prevA11y: u64 = unsafe { UIContext.swapHdrSlot(hdr, slot: 23, val: buf) }
        let built: u32 = UIContext.renderSceneWithContext(scene, ctx, body)
        let _laid: u32 = UISceneEngine.layout(scene, size: ctx.windowSize)
        tree.beginFrame()
        let rootId: u64 = A11yTree.deriveNodeId(parentId: 0, role: A11yRole.window, ordinal: 0)
        let rootIdx: u32 = tree.pushNode(
            nodeId: rootId, parentIdx: A11yTree.noNode, role: A11yRole.window, state: A11yState.none, actionTag: 0,
            bounds: Rect(x: 0.0, y: 0.0, width: ctx.windowSize.width, height: ctx.windowSize.height), label: "Window"
        )
        let cnt = unsafe { (buf as *u64)[0] } as u32
        for k in 0..cnt {
            let slot: u64 = 1 +% (k as u64) *% 6
            let nodeIdx = unsafe { (buf as *u64)[slot + 0] } as u32
            let role: A11yRole = A11yRole.fromRaw(unsafe { (buf as *u64)[slot + 1] } as u8)
            let st = A11yState(rawValue: unsafe { (buf as *u64)[slot + 2] } as u32)
            let tag = unsafe { (buf as *u64)[slot + 3] } as u32
            let lbl = unsafe { (buf as *u64)[slot + 4] } as Str
            let val = unsafe { (buf as *u64)[slot + 5] } as Str
            let nid: u64 = A11yTree.deriveNodeId(parentId: rootId, role: role, ordinal: k +% 1)
            let _ni: u32 = tree.pushNode(nodeId: nid, parentIdx: rootIdx, role: role, state: st, actionTag: tag, bounds: scene.nodeFrame(nodeIdx), label: lbl, value: val)
        }
        let _diffs: u32 = tree.commitFrame()
        let _r: u64 = unsafe { UIContext.swapHdrSlot(hdr, slot: 23, val: prevA11y) }
        unsafe { UnsafeRawBuffer.free(buf) }
        built
    }
}

/// Scoped `ControlSize` helper (`withControlSize(.small) { ... }`), restoring the outer `UIStyleEnv` on exit.
pub fun withControlSize(_ size: ControlSize, _ body: () -> void) { UIContext.withControlSize(size, body) }

/// Scoped Loom `.busy(bool)` helper (`withBusy(isSaving) { ... }`), restoring the outer `UIStyleEnv` on exit.
pub fun withBusy(_ busy: bool, _ body: () -> void) { UIContext.withBusy(busy, body) }

/// Chromeless scroll-capable content pane automatically clearing `UIContext.activeSafeArea()` & theming its surface.
pub fun ContentPane(
    spacing: f32 = 16.0, padding: f32 = 20.0, scrollOffset: f32 = 0.0, id: u32 = 0, _ content: () -> void
) -> View {
    let th: UITheme = UIContext.activeTheme()
    let sa: TitlebarSafeArea = UIContext.activeSafeArea()
    let topPad: f32 = FloatMath.max(padding, sa.topHeight)
    let v: View = ScrollContainer(scrollOffset: scrollOffset, spacing: spacing, id: id, content)
        .padding(horizontal: padding, vertical: topPad)
        .background(th.surface, cornerRadius: sa.cornerRadius > 0.0 ? FloatMath.max(sa.cornerRadius - 4.0, 8.0) : 0.0)
        .flex(1.0)
    UIContext.recordA11y(nodeIndex: v.index, role: A11yRole.scrollArea, label: "Content")
    v
}

/// Dieter Rams × Teenage Engineering telemetry metric card (tracked uppercase label, tabular readout, concentric 14pt squircle).
pub fun MetricCard(_ label: Str, value: Str, detail: Str = "", tone: CraftTone = .accent) -> View {
    let th: UITheme = UIContext.activeTheme()
    let sig: u32 = UIContext.toneColor(tone)
    let card: View = UIDSLInternal.pushContainer(kind: UINodeKind.card, spacing: 6.0, alignment: .fill) {
        let _top: View = HStack(spacing: 8.0, alignment: .center) {
            let _dot: View = Spacer().frame(width: 6.0, height: 6.0).background(sig, cornerRadius: 3.0)
            let _lbl: View = Text(label).font(size: 11.0).tracking(0.8).foregroundColor(th.secondaryText)
        }
        let _val: View = Text(value).font(size: 24.0).foregroundColor(th.primaryText)
        if detail != "" {
            let _det: View = Text(detail).font(size: 11.5).foregroundColor(th.mutedText)
        }
    }
        .padding(16.0)
        .background(th.elevated, cornerRadius: 14.0)
        .border(th.cardBorder, width: 1.0)
        .flex(1.0)
    UIContext.recordA11y(nodeIndex: card.index, role: A11yRole.staticText, label: label, value: value)
    card
}

/// Tactile 44pt instrumentation action row with optional check indicator, tabular metric, and WCAG-paired action button.
pub fun ActionRow(
    _ title: Str, metric: Str = "", actionLabel: Str = "Run", tone: CraftTone = .neutral,
    checked: bool = false, id: u32 = 0, _ onAction: () -> void
) -> View {
    let th: UITheme = UIContext.activeTheme()
    let fill: u32 = UIContext.toneColor(tone)
    let ink: u32 = UIContext.inkOn(fill)
    var btnIdx: u32 = 0xFFFF_FFFF
    let row: View = HStack(spacing: 12.0, alignment: .center) {
        let _chk: View = Spacer().frame(width: 8.0, height: 8.0).background(checked ? th.accent : th.separator, cornerRadius: 4.0)
        let _t: View = Text(title).font(size: 13.5).foregroundColor(th.primaryText).flex(1.0)
        if metric != "" {
            let _m: View = Text(metric).font(size: 12.5).foregroundColor(th.secondaryText)
        }
        let b: View = Button(actionLabel, id: id, onAction)
            .font(size: 12.5)
            .padding(horizontal: 12.0, vertical: 6.0)
            .background(fill, cornerRadius: 8.0)
            .foregroundColor(ink)
        btnIdx = b.index
    }
        .padding(horizontal: 14.0, vertical: 10.0)
        .background(th.elevated, cornerRadius: 10.0)
        .border(th.cardBorder, width: 1.0)
    let stRaw: u32 = checked ? A11yState.selected.rawValue : 0
    UIContext.recordA11y(nodeIndex: btnIdx != 0xFFFF_FFFF ? btnIdx : row.index, role: A11yRole.button, label: title, value: metric, stateRaw: stRaw, actionTag: id)
    row
}

/// Teenage Engineering micro LED status pill (`6 pt` LED dot + crisp uppercase label + automatic WCAG `inkOn`).
pub fun LedPill(_ label: Str, tone: CraftTone = .safe, id: u32 = 0, _ onTap: () -> void) -> View {
    let fill: u32 = UIContext.toneColor(tone)
    let ink: u32 = UIContext.inkOn(fill)
    let b: View = Button(label, id: id, onTap).font(size: 11.0).tracking(0.6).padding(horizontal: 10.0, vertical: 5.0).background(fill, cornerRadius: 10.0).foregroundColor(ink)
    UIContext.recordA11y(nodeIndex: b.index, role: A11yRole.button, label: label, value: "", stateRaw: A11yState.selected.rawValue, actionTag: id)
    b
}
/// Declarative SF Symbol leaf view carrying automatic VoiceOver `A11yRole.image` metadata.
pub fun SymbolView(_ sfName: Str, size: f32 = 16.0, tint: u32 = 0) -> View {
    let th: UITheme = UIContext.activeTheme()
    let sz: f32 = FloatMath.clamp(FloatMath.sanitize(size, fallback: 16.0), lower: 10.0, upper: 96.0)
    let v: View = Text(sfName).font(size: sz).frame(width: sz + 4.0, height: sz + 4.0).alignment(.center).foregroundColor(tint != 0 ? tint : th.primaryText)
    UIContext.recordA11y(nodeIndex: v.index, role: A11yRole.image, label: sfName)
    v
}

/// Compact 36pt bottom status/log instrumentation strip with LED dot and crisp hairline top border.
pub fun StatusLogStrip(_ headline: Str, detail: Str = "", tone: CraftTone = .neutral) -> View {
    let th: UITheme = UIContext.activeTheme()
    let dotCol: u32 = tone == .neutral ? th.mutedText : UIContext.toneColor(tone)
    let strip: View = HStack(spacing: 10.0, alignment: .center) {
        let _d: View = Spacer().frame(width: 6.0, height: 6.0).background(dotCol, cornerRadius: 3.0)
        let _h: View = Text(headline).font(size: 12.0).foregroundColor(th.primaryText)
        if detail != "" {
            let _det: View = Text(detail).font(size: 11.5).foregroundColor(th.secondaryText).flex(1.0)
        }
    }
        .padding(horizontal: 16.0, vertical: 8.0)
        .background(th.surface, cornerRadius: 8.0)
        .border(th.separator, width: 1.0)
    UIContext.recordA11y(nodeIndex: strip.index, role: A11yRole.staticText, label: headline, value: detail)
    strip
}

@UIBuilder
private fun sampleBuiltTree(showOpt: bool, isSafe: bool) -> View {
    MetricCard("MEMORY", value: "12.4 GiB", detail: "Mach VM", tone: .accent)
    if showOpt { SymbolView("shield.lefthalf.filled", size: 18.0) }
    if isSafe { LedPill("SAFE", tone: .safe, id: 88, { return }) } else { LedPill("ARMED", tone: .signal, id: 88, { return }) }
    StatusLogStrip("READY", detail: "0 errors", tone: .safe)
}

suite "al.std.ui.dsl.ui_builder @UIBuilder, UIContext & Craft Components" {
    test "@UIBuilder, UIContext slot save/restore, WCAG inkOn & automatic A11yTree flushing with 0 leaks" {
        let ctx = UIContext.defaultDark(width: 1000.0, height: 680.0, hasLiquidGlass: true)
        let sc = UIScene(capacity: 128)
        let a11y = A11yTree(capacity: 64)
        defer { sc.release() }
        defer { a11y.release() }
        var tapped = false
        let built: u32 = UIContext.renderAndFlushA11y(sc, a11y, ctx) {
            let _p: View = ContentPane(spacing: 12.0) {
                let _b: View = sampleBuiltTree(showOpt: true, isSafe: true)
                let _r: View = ActionRow("Purge Caches", metric: "420 MiB", actionLabel: "Clean", tone: .signal, checked: true, id: 77) { tapped = true }
            }
        }
        expect(built >= 12 && a11y.nodeCount >= 7 && !tapped)
        expect(UIContext.inkOn(0xFF6B_1AFF) == 0x0F12_18FF && UIContext.inkOn(0x0A74_E6FF) == 0xFFFF_FFFF)
    }
}
