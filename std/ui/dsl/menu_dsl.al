/// Strongly-typed SwiftUI-like `CommandMenu`, `MenuBar`, and native AppKit `NSMenu` bridge
/// (`al.std.ui.dsl.menu_dsl`) — primary type `CommandMenu`.
///
/// Unifies declarative menu sections, keyboard shortcut routing (`MenuBar.matchShortcut` /
/// `matchAppKitKey`), live enable/check state, and image-verified macOS AppKit `NSMenu`
/// installation (`MenuBar.installAppKitMainMenu`) with zero raw `ObjC.*` calls and zero Linux
/// Objective-C linkage (`PlatformKit.isMacOS` compile-time gating).
proven mod al.std.ui.dsl.menu_dsl

use al.std.platform.objc.objc_object
use al.std.platform.objc.objc_runtime
use al.std.ui.core.input
use al.std.ui.dsl.commands
use al.std.ui.window.platform_kit

/// Standard cross-platform menu action identifiers (`0` = no match).
pub struct MenuAction: Sendable {
    /// Sentinel indicating no menu item matched (`0`).
    pub static let none: u32 = 0
    /// Application Quit command (`⌘Q`, `1`).
    pub static let quit: u32 = 1
    /// Close active window (`⌘W`, `2`).
    pub static let closeWindow: u32 = 2
    /// Undo last edit (`⌘Z`, `3`).
    pub static let undo: u32 = 3
    /// Redo last undone edit (`⇧⌘Z`, `4`).
    pub static let redo: u32 = 4
    /// Cut selection (`⌘X`, `5`).
    pub static let cut: u32 = 5
    /// Copy selection (`⌘C`, `6`).
    pub static let copy: u32 = 6
    /// Paste clipboard (`⌘V`, `7`).
    pub static let paste: u32 = 7
    /// Select all content (`⌘A`, `8`).
    pub static let selectAll: u32 = 8
    /// Minimize active window (`⌘M`, `9`).
    pub static let minimize: u32 = 9
    /// Hide application (`⌘H`, `10`).
    pub static let hide: u32 = 10
    /// Open Command Palette (`⌘K`, `11`).
    pub static let commandPalette: u32 = 11
    /// Start of custom application action IDs (`1000`).
    pub static let customBase: u32 = 1000
}

/// Semantic role of an item inside a `CommandMenu`.
pub enum MenuRole {
    /// Standard action command.
    case standard
    /// Destructive action (e.g., Delete / Quit).
    case destructive
    /// Cancel / dismiss action.
    case cancel
    /// Visual divider line between menu groups.
    case separator
    /// Container owning a nested submenu.
    case submenu
}

/// Immutable descriptor of one entry inside a `MenuBar`.
pub struct MenuEntry: Sendable {
    /// Logical menu section (`CommandMenu.sectionID`).
    pub let sectionID: u32
    /// Command identifier dispatched when invoked (`MenuAction.*` or custom `>= 1000`).
    pub let actionID: u32
    /// Bound keyboard shortcut (`KeyboardShortcut`).
    pub let shortcut: KeyboardShortcut
    /// Semantic item role (`MenuRole`).
    pub let role: MenuRole
    /// `true` when the command can be triggered via menu click or shortcut.
    pub let enabled: bool
    /// `true` when the item displays an active checkmark state.
    pub let checked: bool

    /// Sentinel entry returned on out-of-bounds reads.
    pub static var empty: MenuEntry {
        MenuEntry(
            sectionID: 0, actionID: MenuAction.none,
            shortcut: KeyboardShortcut(keyCode: 0, modifiers: KeyModifiers.none),
            role: .separator, enabled: false, checked: false
        )
    }

    /// `true` when this entry is an actionable (enabled, non-separator) command.
    pub var isActionable: bool {
        if !self.enabled || self.actionID == MenuAction.none {
            return false
        }
        switch self.role {
            case .separator { false }
            case .submenu { false }
            default { true }
        }
    }
}

/// Strongly-typed top-level menu section descriptor (mirrors SwiftUI `CommandMenu`).
pub struct CommandMenu: Sendable {
    /// Stable section identifier (`1` App, `2` File, `3` Edit, `4` View, `5` Window, `>= 100` Custom).
    pub let sectionID: u32

    /// Standard Application section (`sectionID = 1`).
    pub static let app: CommandMenu = CommandMenu(sectionID: 1)
    /// Standard File section (`sectionID = 2`).
    pub static let file: CommandMenu = CommandMenu(sectionID: 2)
    /// Standard Edit section (`sectionID = 3`).
    pub static let edit: CommandMenu = CommandMenu(sectionID: 3)
    /// Standard View section (`sectionID = 4`).
    pub static let view: CommandMenu = CommandMenu(sectionID: 4)
    /// Standard Window section (`sectionID = 5`).
    pub static let window: CommandMenu = CommandMenu(sectionID: 5)

    /// Creates a custom top-level `CommandMenu` section with an explicit `sectionID`.
    pub static fun custom(_ sectionID: u32) -> CommandMenu { CommandMenu(sectionID: sectionID) }
}

/// Pre-allocated zero-allocation flat SoA menu & shortcut registry (`linear struct MenuBar`).
pub linear struct MenuBar {
    let header: u64
    let entries: u64
    /// Maximum number of menu entries (`16..512`).
    pub let capacity: u32
    private static let strideWords: u64 = 6

    invariant {
        self.capacity >= 16 && self.capacity <= 512
    }

    private static fun roleToU32(_ role: MenuRole) -> u32 {
        switch role {
            case .standard { 0 }
            case .destructive { 1 }
            case .cancel { 2 }
            case .separator { 3 }
            case .submenu { 4 }
        }
    }

    private static fun u32ToRole(_ code: u32) -> MenuRole {
        switch code {
            case 1 { .destructive }
            case 2 { .cancel }
            case 3 { .separator }
            case 4 { .submenu }
            default { .standard }
        }
    }

    /// Allocates a `MenuBar` with fixed capacity `16..512` (`0` allocations on shortcut dispatch).
    ///
    /// ```al
    /// let bar: MenuBar = MenuBar(capacity: 32)
    /// bar.populateStandardDesktop()
    /// bar.matchAppKitKey(keyCode: KeyCode.keyQ, flags: 0x10_0000) == MenuAction.quit
    /// ```
    pub init(capacity: u32 = 64) {
        let cap: u32 = capacity < 16 ? 16 : (capacity > 512 ? 512 : capacity)
        let hdr: u64 = unsafe { allocateZeroed(4, stride: 8) }
        let buf: u64 = unsafe { allocateZeroed((cap as u64) * MenuBar.strideWords, stride: 4) }
        Self(header: hdr, entries: buf, capacity: cap)
    }

    /// Releases backing SoA storage cleanly (invoked automatically by `Checker+AutoRelease`).
    pub consuming fun release() {
        if self.header != 0 {
            unsafe { UnsafeRawBuffer.free(self.header) }
        }
        if self.entries != 0 {
            unsafe { UnsafeRawBuffer.free(self.entries) }
        }
    }
    /// Current number of registered menu entries (`<= capacity <= 512`).
    pub fun entryCount() -> u32 {
        if self.header == 0 {
            return 0
        }
        let raw: u64 = unsafe { (self.header as *u64)[0] }
        let cap: u64 = self.capacity <= 512 ? (self.capacity as u64) : 512
        (raw <= cap ? raw : cap) as u32
    }
    /// Appends a typed command item to `menu`; returns its entry index or `0xFFFF_FFFF` if full.
    pub fun addItem(
        menu: CommandMenu, actionID: u32, shortcut: KeyboardShortcut,
        role: MenuRole = .standard, enabled: bool = true, checked: bool = false
    ) -> u32 {
        if self.header == 0 || self.entries == 0 {
            return 0xFFFF_FFFF
        }
        let count: u32 = self.entryCount()
        let cap: u32 = self.capacity <= 512 ? self.capacity : 512
        if count >= cap {
            return 0xFFFF_FFFF
        }
        let base: u64 = (count as u64) * MenuBar.strideWords
        let flags: u32 = (enabled ? (1 as u32) : (0 as u32)) | (checked ? (2 as u32) : (0 as u32))
        unsafe {
            var ep: *u32 = self.entries
            var hp: *u64 = self.header
            ep[base + 0] = menu.sectionID
            ep[base + 1] = actionID
            ep[base + 2] = shortcut.keyCode
            ep[base + 3] = shortcut.modifiers.rawValue
            ep[base + 4] = MenuBar.roleToU32(role)
            ep[base + 5] = flags
            hp[0] = (count + 1) as u64
        }
        count
    }
    /// Appends a visual separator into `menu`.
    pub fun addSeparator(menu: CommandMenu) -> u32 {
        self.addItem(
            menu: menu, actionID: MenuAction.none,
            shortcut: KeyboardShortcut(keyCode: 0, modifiers: KeyModifiers.none),
            role: .separator, enabled: false, checked: false
        )
    }
    /// Reads the `MenuEntry` at `index` (or `MenuEntry.empty` if out of bounds).
    pub fun entryAt(_ index: u32) -> MenuEntry {
        if self.entries == 0 || index >= self.entryCount() {
            return MenuEntry.empty
        }
        let base: u64 = (index as u64) * MenuBar.strideWords
        unsafe {
            let ep: *u32 = self.entries
            let flags: u32 = ep[base + 5]
            MenuEntry(
                sectionID: ep[base + 0],
                actionID: ep[base + 1],
                shortcut: KeyboardShortcut(
                    keyCode: ep[base + 2],
                    modifiers: KeyModifiers(rawValue: ep[base + 3])
                ),
                role: MenuBar.u32ToRole(ep[base + 4]),
                enabled: (flags & 1) != 0,
                checked: (flags & 2) != 0
            )
        }
    }
    private fun updateFlagBit(actionID: u32, bit: u32, set: bool) {
        let count: u32 = self.entryCount()
        if self.entries == 0 || count == 0 || count > 512 {
            return
        }
        unsafe {
            var ep: *u32 = self.entries
            for rawIdx in 0..(count as usize) {
                let base: u64 = (rawIdx as u64) * MenuBar.strideWords
                if ep[base + 1] == actionID {
                    let prev: u32 = ep[base + 5]
                    ep[base + 5] = set ? (prev | bit) : (prev & (0xFFFF_FFFF ^ bit))
                }
            }
        }
    }
    /// Updates the enabled state of every entry registered with `actionID`.
    pub fun setEnabled(actionID: u32, enabled: bool) {
        self.updateFlagBit(actionID: actionID, bit: 1, set: enabled)
    }
    /// Updates the checkmark state of every entry registered with `actionID`.
    pub fun setChecked(actionID: u32, checked: bool) {
        self.updateFlagBit(actionID: actionID, bit: 2, set: checked)
    }
    /// Dispatches `(keyCode, modifiers)` against all enabled menu shortcuts; returns `MenuAction.none` if unmatched.
    pub fun matchShortcut(keyCode: u32, modifiers: KeyModifiers) -> u32 {
        let count: u32 = self.entryCount()
        if count == 0 || count > 512 {
            return MenuAction.none
        }
        for rawIdx in 0..(count as usize) {
            let entry: MenuEntry = self.entryAt(rawIdx as u32)
            if entry.isActionable && entry.shortcut.matches(keyCode: keyCode, modifiers: modifiers) {
                return entry.actionID
            }
        }
        MenuAction.none
    }
    /// Decodes AppKit `NSEvent.modifierFlags` and dispatches against all enabled menu shortcuts.
    pub fun matchAppKitKey(keyCode: u32, flags: u32) -> u32 {
        self.matchShortcut(keyCode: keyCode, modifiers: KeyModifiers.fromAppKitFlags(flags))
    }

    /// Populates the standard macOS Application menu (`Hide ⌘H`, separator, `Quit ⌘Q`).
    pub fun addStandardAppMenu() {
        _ = self.addItem(menu: CommandMenu.app, actionID: MenuAction.hide, shortcut: KeyboardShortcut(keyCode: 4, modifiers: KeyModifiers.command))
        _ = self.addSeparator(menu: CommandMenu.app)
        _ = self.addItem(menu: CommandMenu.app, actionID: MenuAction.quit, shortcut: KeyboardShortcut.quit, role: .destructive)
    }

    /// Populates the standard macOS Edit menu (`Undo ⌘Z`, `Redo ⇧⌘Z`, separator, `Cut ⌘X`, `Copy ⌘C`, `Paste ⌘V`, `Select All ⌘A`).
    pub fun addStandardEditMenu() {
        _ = self.addItem(menu: CommandMenu.edit, actionID: MenuAction.undo, shortcut: KeyboardShortcut.undo)
        _ = self.addItem(menu: CommandMenu.edit, actionID: MenuAction.redo, shortcut: KeyboardShortcut.redo)
        _ = self.addSeparator(menu: CommandMenu.edit)
        _ = self.addItem(menu: CommandMenu.edit, actionID: MenuAction.cut, shortcut: KeyboardShortcut(keyCode: 7, modifiers: KeyModifiers.command))
        _ = self.addItem(menu: CommandMenu.edit, actionID: MenuAction.copy, shortcut: KeyboardShortcut.copy)
        _ = self.addItem(menu: CommandMenu.edit, actionID: MenuAction.paste, shortcut: KeyboardShortcut.paste)
        _ = self.addItem(menu: CommandMenu.edit, actionID: MenuAction.selectAll, shortcut: KeyboardShortcut.selectAll)
    }

    /// Populates the standard macOS Window menu (`Minimize ⌘M`, `Close ⌘W`).
    pub fun addStandardWindowMenu() {
        _ = self.addItem(menu: CommandMenu.window, actionID: MenuAction.minimize, shortcut: KeyboardShortcut(keyCode: KeyCode.keyM, modifiers: KeyModifiers.command))
        _ = self.addItem(menu: CommandMenu.window, actionID: MenuAction.closeWindow, shortcut: KeyboardShortcut.closeWindow)
    }

    /// Adds the standard macOS Command Palette shortcut (`⌘K`, `MenuAction.commandPalette`) into `CommandMenu.view`.
    pub fun addCommandPaletteItem() {
        _ = self.addItem(menu: CommandMenu.view, actionID: MenuAction.commandPalette, shortcut: KeyboardShortcut(keyCode: 40, modifiers: KeyModifiers.command))
    }

    /// One-line macOS 26 standard `MenuBar` factory (`App`, `Edit`, `Window`, plus optional `⌘K` Command Palette).
    pub static fun standardMacOS(includeCommandPalette: bool = false, capacity: u32 = 32) -> MenuBar {
        let bar = MenuBar(capacity: capacity)
        bar.addStandardAppMenu()
        bar.addStandardEditMenu()
        bar.addStandardWindowMenu()
        if includeCommandPalette { bar.addCommandPaletteItem() }
        bar
    }

    /// Populates canonical desktop shortcuts (`Quit ⌘Q`, `Close ⌘W`, `Undo ⌘Z`, `Redo ⇧⌘Z`, `Cut ⌘X`, `Copy ⌘C`, `Paste ⌘V`, `Select All ⌘A`).
    pub fun populateStandardDesktop() {
        self.addStandardAppMenu()
        self.addStandardEditMenu()
        _ = self.addItem(menu: CommandMenu.window, actionID: MenuAction.closeWindow, shortcut: KeyboardShortcut.closeWindow)
    }

    private static fun appendNativeItem(
        _ menu: ObjCObject, title: Str, actionSelector: Str, keyEquiv: Str, shiftCmd: bool = false
    ) {
        if !PlatformKit.isMacOS || menu.isNull {
            return
        }
        let nsTitle: ObjCObject = unsafe { ObjCRuntime.nsString(title) }
        let nsKey: ObjCObject = unsafe { ObjCRuntime.nsString(keyEquiv) }
        let sel: u64 = unsafe { ObjCRuntime.selector(actionSelector) }
        if nsTitle.isNull || nsKey.isNull {
            return
        }
        let item: ObjCObject = unsafe { menu.send3UInt(
                "addItemWithTitle:action:keyEquivalent:", unsafe { nsTitle.rawAddress }, sel, unsafe { nsKey.rawAddress }
            ) }
        if shiftCmd && item.isValid {
            let _ok: bool = unsafe { ObjCRuntime.setUIntIfSupported(item, selector: "setKeyEquivalentModifierMask:", value: 0x12_0000) }
        }
    }

    private static fun attachSubmenu(_ mainMenu: ObjCObject, menuCls: ObjCClass, itemCls: ObjCClass, title: Str) -> ObjCObject {
        if !PlatformKit.isMacOS {
            return ObjCObject.null
        }
        let holder: ObjCObject = unsafe { itemCls.allocInit() }
        let sub: ObjCObject = unsafe { menuCls.send0("alloc").send1("initWithTitle:", unsafe { ObjCRuntime.nsString(title) }) }
        if holder.isValid && sub.isValid {
            let _s: bool = unsafe { ObjCRuntime.setObjectIfSupported(holder, selector: "setSubmenu:", value: sub) }
            unsafe { mainMenu.callVoidObject("addItem:", holder) }
        }
        unsafe { holder.releaseObject() }
        sub
    }

    /// Installs a native macOS AppKit `NSMenu` main menu bar (`App`, `Edit`, `Window`) onto `NSApp`
    /// using image-verified `ObjCRuntime` lookups (compiled out completely on non-macOS targets).
    pub static fun installAppKitMainMenu(appName: Str) -> bool {
        if !PlatformKit.isMacOS {
            return false
        }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let appCls: ObjCClass = ObjCRuntime.lookupClass("NSApplication", image: .appKit)
        let menuCls: ObjCClass = ObjCRuntime.lookupClass("NSMenu", image: .appKit)
        let itemCls: ObjCClass = ObjCRuntime.lookupClass("NSMenuItem", image: .appKit)
        let nsApp: ObjCObject = unsafe { ObjCRuntime.classObjectIfSupported(appCls, selector: "sharedApplication") }
        if nsApp.isNull || !menuCls.isValid || !itemCls.isValid {
            return false
        }

        let mainMenu: ObjCObject = unsafe { menuCls.allocInit() }
        if mainMenu.isNull {
            return false
        }
        let appSub: ObjCObject = MenuBar.attachSubmenu(mainMenu, menuCls: menuCls, itemCls: itemCls, title: appName)
        MenuBar.appendNativeItem(appSub, title: "Hide", actionSelector: "hide:", keyEquiv: "h")
        let sep: ObjCObject = unsafe { ObjCRuntime.classObjectIfSupported(itemCls, selector: "separatorItem") }
        if sep.isValid {
            unsafe { appSub.callVoidObject("addItem:", sep) }
        }
        MenuBar.appendNativeItem(appSub, title: "Quit", actionSelector: "terminate:", keyEquiv: "q")

        let editSub: ObjCObject = MenuBar.attachSubmenu(mainMenu, menuCls: menuCls, itemCls: itemCls, title: "Edit")
        MenuBar.appendNativeItem(editSub, title: "Undo", actionSelector: "undo:", keyEquiv: "z")
        MenuBar.appendNativeItem(editSub, title: "Redo", actionSelector: "redo:", keyEquiv: "z", shiftCmd: true)
        MenuBar.appendNativeItem(editSub, title: "Cut", actionSelector: "cut:", keyEquiv: "x")
        MenuBar.appendNativeItem(editSub, title: "Copy", actionSelector: "copy:", keyEquiv: "c")
        MenuBar.appendNativeItem(editSub, title: "Paste", actionSelector: "paste:", keyEquiv: "v")
        MenuBar.appendNativeItem(editSub, title: "Select All", actionSelector: "selectAll:", keyEquiv: "a")

        let winSub: ObjCObject = MenuBar.attachSubmenu(mainMenu, menuCls: menuCls, itemCls: itemCls, title: "Window")
        MenuBar.appendNativeItem(winSub, title: "Minimize", actionSelector: "performMiniaturize:", keyEquiv: "m")
        MenuBar.appendNativeItem(winSub, title: "Close", actionSelector: "performClose:", keyEquiv: "w")

        let okMain: bool = unsafe { ObjCRuntime.setObjectIfSupported(nsApp, selector: "setMainMenu:", value: mainMenu) }
        let _okWin: bool = unsafe { ObjCRuntime.setObjectIfSupported(nsApp, selector: "setWindowsMenu:", value: winSub) }
        unsafe { winSub.releaseObject() }
        unsafe { editSub.releaseObject() }
        unsafe { appSub.releaseObject() }
        unsafe { mainMenu.releaseObject() }
        okMain
    }
}

suite "al.std.ui.dsl.menu_dsl CommandMenu, MenuBar shortcuts & live state" {
    test "dispatches standard desktop shortcuts, skips disabled items/separators & updates check state" {
        let bar = MenuBar(capacity: 32)
        bar.populateStandardDesktop()
        let customID: u32 = MenuAction.customBase + 7
        let customIdx: u32 = bar.addItem(
            menu: CommandMenu.view, actionID: customID,
            shortcut: KeyboardShortcut(keyCode: KeyCode.keyM, modifiers: KeyModifiers.command)
        )
        let quitHit: u32 = bar.matchAppKitKey(keyCode: KeyCode.keyQ, flags: 0x10_0000)
        let redoHit: u32 = bar.matchAppKitKey(keyCode: KeyCode.keyZ, flags: 0x12_0000)
        let undoHit: u32 = bar.matchAppKitKey(keyCode: KeyCode.keyZ, flags: 0x10_0000)
        bar.setEnabled(actionID: MenuAction.undo, enabled: false)
        let undoDisabled: u32 = bar.matchAppKitKey(keyCode: KeyCode.keyZ, flags: 0x10_0000)
        bar.setChecked(actionID: customID, checked: true)
        expect(quitHit == MenuAction.quit)
        expect(redoHit == MenuAction.redo)
        expect(undoHit == MenuAction.undo)
        expect(undoDisabled == MenuAction.none)
        expect(bar.entryAt(customIdx).checked)
        expect(bar.matchShortcut(keyCode: KeyCode.keyM, modifiers: KeyModifiers.command) == customID)
    }
}
