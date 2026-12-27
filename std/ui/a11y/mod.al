/// Highest-standard pure-`al` Accessibility Subsystem (`al.std.ui.a11y`).
///
/// Re-exports `a11y_tree` (retained double-buffered SoA `A11yTree`), `darwin_bridge`
/// (`NSAccessibility` VoiceOver `ALA11yNode` + `DarwinA11yBridge`), `focus_engine`
/// (Full Keyboard Access + WAI-ARIA APG + Apple HIG outer-halo focus rings), `sys_prefs`
/// (live macOS `NSWorkspace` / `NSColor.controlAccentColor` / AAA high-contrast palettes),
/// and `audit` (8-rule automated WCAG/APCA/CVD/VoiceOver CI gate).
///
/// ```al
/// A11yRole.button.isInteractive && !A11yRole.staticText.isInteractive
/// ```
proven mod al.std.ui.a11y

use al.std.ui.a11y.a11y_tree
use al.std.ui.a11y.audit
use al.std.ui.a11y.darwin_bridge
use al.std.ui.a11y.focus_engine
use al.std.ui.a11y.sys_prefs
