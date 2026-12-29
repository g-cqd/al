/// End-to-End Cross-Platform Regression Suite — `BSOTA-57 W84-D` (`t1068`):
/// Apple macOS 26 `StatusBarConfig` Fluent Presets & `BackdropConfig` Accessibility Degradation (`0` leaks).
proven mod compiler.tests.t_bsota57_statusbar_backdrop_ergonomics

use al.std.graphics.render.window_style
use al.std.ui.window.status_bar
use al.std.ui.window.window_backdrop

test "t1068 #1: StatusBarConfig fluent symbol/tooltip/badge/template presets & sentinel StatusBarItem (0 leaks)" {
    let base: StatusBarConfig = StatusBarConfig.named("Keystone")
        .symbol("shield.lefthalf.filled")
        .tooltip("Keystone Firewall Active")
        .badge(3)
        .template(true)
    expect(base.hasSymbol && base.hasTooltip && base.hasBadge && base.badgeCount == 3 && base.isTemplate)

    let clampedHi: StatusBarConfig = base.badge(5000).template(false)
    let hiddenBadge: StatusBarConfig = base.badge(-5)
    expect(clampedHi.badgeCount == 999 && !clampedHi.isTemplate && !hiddenBadge.hasBadge)

    let iconOnly: StatusBarConfig = StatusBarConfig.sfSymbol("bolt.fill", tooltip: "Armed")
    expect(iconOnly.hasSymbol && iconOnly.hasTooltip && !iconOnly.hasBadge && iconOnly.isTemplate)

    let inert: StatusBarItem = StatusBarItem.invalid()
    expect(!inert.isValid && inert.pollAction() == -1)
    inert.remove()
}

test "t1068 #2: BackdropConfig presets (liquidGlass, hudMaterial, sidebarMaterial, opaque) & Reduce Transparency" {
    let glass: BackdropConfig = BackdropConfig.liquidGlass(clear: true, tintRGBA: 0x0070_F322, opaqueRGBA: 0x1114_1CFF)
    let hud: BackdropConfig = BackdropConfig.hudMaterial(opaqueRGBA: 0x1417_20FF)
    let sidebar: BackdropConfig = BackdropConfig.sidebarMaterial(opaqueRGBA: 0x1619_22FF)
    let solid: BackdropConfig = BackdropConfig.opaque(rgba: 0x1013_1CFF)

    // macOS 26 with Liquid Glass available -> keeps glass; macOS 15 (hasLiquidGlass: false) -> falls back to appleMaterial
    let stGlass26: WindowStyle = glass.toWindowStyle(reduceTransparency: false, hasLiquidGlass: true)
    let stGlass15: WindowStyle = glass.toWindowStyle(reduceTransparency: false, hasLiquidGlass: false)
    expect(stGlass26.kind == WindowMaterialKind.liquidGlass && stGlass26.clearGlass && !stGlass26.isOpaque)
    expect(stGlass15.kind == WindowMaterialKind.systemMaterial && !stGlass15.clearGlass && !stGlass15.isOpaque)

    // HUD & Sidebar preserve exact Apple MaterialThickness values
    let stHud: WindowStyle = hud.toWindowStyle(reduceTransparency: false, hasLiquidGlass: true)
    let stSide: WindowStyle = sidebar.toWindowStyle(reduceTransparency: false, hasLiquidGlass: true)
    expect(stHud.kind == WindowMaterialKind.systemMaterial && stHud.thickness == MaterialThickness.ultraThin)
    expect(stSide.kind == WindowMaterialKind.systemMaterial && stSide.thickness == MaterialThickness.sidebar)

    // macOS Reduce Transparency degrades EVERY translucent preset cleanly to crisp opaque fallback!
    let rtGlass: BackdropConfig = glass.resolvedForAccessibility(reduceTransparency: true, hasLiquidGlass: true)
    let rtHud: BackdropConfig = hud.resolvedForAccessibility(reduceTransparency: true, hasLiquidGlass: true)
    let rtSide: BackdropConfig = sidebar.resolvedForAccessibility(reduceTransparency: true, hasLiquidGlass: true)
    expect(rtGlass.mode == WindowMaterialMode.opaque && !rtGlass.clearGlass && rtGlass.tintRGBA == 0x1114_1CFF)
    expect(rtHud.mode == WindowMaterialMode.opaque && rtHud.tintRGBA == 0x1417_20FF)
    expect(rtSide.mode == WindowMaterialMode.opaque && rtSide.tintRGBA == 0x1619_22FF)
    expect(solid.toWindowStyle().isOpaque && glass.toWindowStyle(reduceTransparency: true).isOpaque)

    // Host null-window fail-closed check with 0 leaks
    let host = WindowBackdropHost()
    defer { host.release() }
    unsafe { host.apply(rtGlass.toWindowStyle(reduceTransparency: true), nsWindow: 0) }
    expect(host.slots != 0)
}
