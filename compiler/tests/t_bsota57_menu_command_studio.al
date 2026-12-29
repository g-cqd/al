/// End-to-End Regression Suite — `BSOTA-57 W83-C` (`t1063`): Apple macOS 26 `MenuBar.standardMacOS`
/// Standard Menu Builders (`App`, `Edit`, `Window`, `⌘K` Command Palette) & Shortcut Dispatch (`0` leaks).
proven mod compiler.tests.t_bsota57_menu_command_studio

use al.std.ui.core.input
use al.std.ui.dsl.commands
use al.std.ui.dsl.menu_dsl

test "t1063 #1: MenuBar.standardMacOS composes App/Edit/Window/Cmd+K menus & routes every standard shortcut (0 leaks)" {
    let bar: MenuBar = MenuBar.standardMacOS(includeCommandPalette: true)
    defer { bar.release() }

    // App (Hide ⌘H, sep, Quit ⌘Q) + Edit (Undo/Redo/sep/Cut/Copy/Paste/SelectAll) + Window (Minimize ⌘M, Close ⌘W) + View (⌘K) = 13 entries
    expect(bar.entryCount() == 13)
    expect(bar.matchAppKitKey(keyCode: KeyCode.keyQ, flags: 0x10_0000) == MenuAction.quit)
    expect(bar.matchAppKitKey(keyCode: 4, flags: 0x10_0000) == MenuAction.hide)
    expect(bar.matchAppKitKey(keyCode: KeyCode.keyW, flags: 0x10_0000) == MenuAction.closeWindow)
    expect(bar.matchAppKitKey(keyCode: KeyCode.keyM, flags: 0x10_0000) == MenuAction.minimize)
    expect(bar.matchAppKitKey(keyCode: KeyCode.keyZ, flags: 0x10_0000) == MenuAction.undo)
    expect(bar.matchAppKitKey(keyCode: KeyCode.keyZ, flags: 0x12_0000) == MenuAction.redo)
    expect(bar.matchAppKitKey(keyCode: 7, flags: 0x10_0000) == MenuAction.cut)
    expect(bar.matchAppKitKey(keyCode: KeyCode.keyC, flags: 0x10_0000) == MenuAction.copy)
    expect(bar.matchAppKitKey(keyCode: KeyCode.keyV, flags: 0x10_0000) == MenuAction.paste)
    expect(bar.matchAppKitKey(keyCode: KeyCode.keyA, flags: 0x10_0000) == MenuAction.selectAll)
    expect(bar.matchAppKitKey(keyCode: 40, flags: 0x10_0000) == MenuAction.commandPalette)
}

test "t1063 #2: MenuBar modular helpers & enable/disable state honor zero-leak lifecycle" {
    let bar = MenuBar(capacity: 24)
    defer { bar.release() }
    bar.addStandardAppMenu()
    bar.addStandardWindowMenu()
    expect(bar.entryCount() == 5)
    expect(bar.matchAppKitKey(keyCode: 40, flags: 0x10_0000) == MenuAction.none)
    bar.addCommandPaletteItem()
    expect(bar.matchAppKitKey(keyCode: 40, flags: 0x10_0000) == MenuAction.commandPalette)
    bar.setEnabled(actionID: MenuAction.commandPalette, enabled: false)
    expect(bar.matchAppKitKey(keyCode: 40, flags: 0x10_0000) == MenuAction.none)
    bar.setEnabled(actionID: MenuAction.commandPalette, enabled: true)
    expect(bar.matchAppKitKey(keyCode: 40, flags: 0x10_0000) == MenuAction.commandPalette)
}
