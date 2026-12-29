/// Minimal interactive Apple macOS 26 Metal Counter app in ~35 lines of pure declarative `al` (`BSOTA-57`).
///
/// Automatically gets live `.system` Dark/Light appearance (`UITheme.system(...)`), `UIStyleEnv`
/// (`ControlSize.regular`), SF Pro Retina typography, tear-free 120 Hz live resize, and `0.0%` idle CPU.
///
/// Build and run:
///   `al run examples/ui_mini_counter.al`
proven mod examples.ui_mini_counter

use al.std.ui.controls.components
use al.std.ui.core.theme
use al.std.ui.dsl.app
use al.std.ui.dsl.dsl
use al.std.ui.dsl.environment
use al.std.ui.dsl.view

pub fun main() -> i32
spec { effects io.window } {
    var count: i64 = 0
    let styleEnv: UIStyleEnv = UIStyleEnv.defaults().withControlSize(.regular)
    UIApp.run(title: "al Counter", width: 320.0, height: 220.0) {
        let theme: UITheme = UITheme.system(materialKind: ThemeMaterialKind.material, highContrast: false)
        VStack(spacing: 14.0) {
            Text("AL DECLARATIVE COUNTER")
                .font(size: TypographyScale.caption)
                .tracking(0.6)
                .alignment(.center)
                .foregroundColor(theme.mutedText)
            TextInt(count, size: 52.0)
                .tracking(-1.0)
                .alignment(.center)
                .foregroundColor(theme.primaryText)
                .flex(1.0)
            HStack(spacing: 10.0) {
                AppleButton("−", style: .bordered, theme: theme, size: 20.0, styleEnv: styleEnv) { count = count -% 1 }.flex(1.0)
                AppleButton("Reset", style: .borderedProminent, role: .destructive, theme: theme, styleEnv: styleEnv) { count = 0 }.flex(1.0)
                AppleButton("+", style: .borderedProminent, theme: theme, size: 20.0, styleEnv: styleEnv) { count = count +% 1 }.flex(1.0)
            }
        }
            .padding(20.0)
            .gradientBackground(top: theme.canvasTop, bottom: theme.canvasBottom)
    }
}
