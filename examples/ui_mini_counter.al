/// Minimal interactive native Metal macOS Counter app in ~20 lines of pure declarative `al`!
///
/// Automatically gets `al` SF Pro Retina typography (OpenType GPOS kerning + R8 atlas),
/// tear-free `presentsWithTransaction` 120 Hz live resize, and `0.0%` idle CPU via `UIApp.run`.
///
/// Build and run:
///   `al run examples/ui_mini_counter.al`
proven mod examples.ui_mini_counter

use al.std.ui.controls.components
use al.std.ui.core.theme
use al.std.ui.dsl.app
use al.std.ui.dsl.dsl
use al.std.ui.dsl.view

pub fun main() -> i32
spec { effects io.window } {
    let theme: UITheme = .darkPalette
    var count: i64 = 0
    UIApp.run(title: "al Counter", width: 320.0, height: 220.0) {
        VStack(spacing: 14.0) {
            Text("AL DECLARATIVE COUNTER")
                .font(size: 12.0)
                .tracking(0.6)
                .alignment(.center)
                .foregroundColor(theme.mutedText)
            TextInt(count, size: 52.0)
                .tracking(-1.0)
                .alignment(.center)
                .foregroundColor(theme.primaryText)
                .flex(1.0)
            HStack(spacing: 10.0) {
                AppleButton("−", style: .bordered, theme: theme, size: 22.0) { count = count -% 1 }.flex(1.0)
                AppleButton("Reset", style: .borderedProminent, role: .destructive, theme: theme) { count = 0 }.flex(1.0)
                AppleButton("+", style: .borderedProminent, theme: theme, size: 22.0) { count = count +% 1 }.flex(1.0)
            }.frame(height: 44.0)
        }
            .padding(20.0)
            .gradientBackground(top: theme.canvasTop, bottom: theme.canvasBottom)
    }
}
