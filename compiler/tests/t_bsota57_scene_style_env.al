/// End-to-End Regression Suite — `BSOTA-57 W82-C` (`t1057`): `WindowGroup` `.appearance` / `.controlSize`
/// Fluent Modifiers & `resolvedEnvironment` Propagation (`0` leaks).
proven mod compiler.tests.t_bsota57_scene_style_env

use al.std.graphics.render.window_style
use al.std.ui.core.theme
use al.std.ui.dsl.environment
use al.std.ui.dsl.scene_dsl
use al.std.ui.window.platform
use al.std.ui.window.platform_kit
use al.std.ui.window.window_backdrop

test "t1057 #1: WindowGroup .appearance(.system/.dark/.light) & .controlSize(.mini/.small/.regular/.large) chaining" {
    let gSys = WindowGroup()
        .defaultSize(width: 920.0, height: 600.0)
        .windowChrome(.chromeless)
        .windowMaterial(WindowMaterialMode.automatic)
        .appearance(.system)
        .controlSize(.small)
    expect(gSys.appearanceMode == ThemeMode.system && gSys.styleEnv.controlSize == ControlSize.small)

    let envDarkBase = UIEnvironment.desktopDark()
    let envLightBase = UIEnvironment.desktopLight()
    let resSysDark: UIEnvironment = gSys.resolvedEnvironment(base: envDarkBase)
    let resSysLight: UIEnvironment = gSys.resolvedEnvironment(base: envLightBase)
    expect(resSysDark.colorScheme == ColorScheme.dark && resSysDark.styleEnv.controlSize == ControlSize.small)
    expect(resSysLight.colorScheme == ColorScheme.light && resSysLight.styleEnv.controlSize == ControlSize.small)
    expect(resSysDark.materialMode == WindowMaterialMode.automatic)

    let gDark = gSys.appearance(.dark).controlSize(.mini)
    let gLight = gSys.appearance(.light).controlSize(.large)
    let gReg = gSys.controlSize(.regular)
    expect(gDark.resolvedEnvironment(base: envLightBase).colorScheme == ColorScheme.dark)
    expect(gLight.resolvedEnvironment(base: envDarkBase).colorScheme == ColorScheme.light)
    expect(gDark.styleEnv.controlSize.height == 18.0 && gReg.styleEnv.controlSize.height == 28.0 && gLight.styleEnv.controlSize.height == 36.0)
}

test "t1057 #2: WindowGroup toWindowSpec honors explicit appearance, system fallback & Reduce Transparency" {
    let gLight = WindowGroup()
        .defaultSize(width: 840.0, height: 620.0)
        .windowChrome(.chromeless)
        .windowMaterial(WindowMaterialMode.appleMaterial)
        .appearance(.light)
        .controlSize(.regular)
    let specLight: WindowSpec = gLight.toWindowSpec(environment: UIEnvironment.desktopDark())
    expect(specLight.width == 840.0 && specLight.height == 620.0 && specLight.initialTheme == ThemeMode.light)
    expect(specLight.styleMask == 32_783 && specLight.transparentTitlebar && specLight.windowStyle.kind == WindowMaterialKind.systemMaterial)

    let rtEnv: UIEnvironment = UIEnvironment.desktopLight().withAccessibility(reducedMotion: false, reduceTransparency: true)
    let specRT: WindowSpec = gLight.toWindowSpec(environment: rtEnv)
    expect(specRT.windowStyle.isOpaque && specRT.initialTheme == ThemeMode.light)

    let gSys = WindowGroup().appearance(.system).controlSize(.large)
    let specFromDark: WindowSpec = gSys.toWindowSpec(environment: UIEnvironment.desktopDark())
    let specFromLight: WindowSpec = gSys.toWindowSpec(environment: UIEnvironment.desktopLight())
    expect(specFromDark.initialTheme == ThemeMode.dark && specFromLight.initialTheme == ThemeMode.light)
}
