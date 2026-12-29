/// macOS Menu Bar (`NSStatusBar` + `NSStatusItem` + `NSMenu`) companion (`al.std.ui.window.status_bar`).
///
/// Built on `al.std.platform.objc` (`ObjCRuntime`, `ObjCObject`, `AutoreleaseScope`) with runtime
/// Objective-C target-action routing into a per-item pending-tag slot (`pollAction() -> i64`).
/// Compiles cleanly to zero-symbol no-ops on Linux and WebAssembly targets.
///
/// ```al
/// let item: StatusBarItem = StatusBarItem.invalid()
/// let ok: bool = !item.isValid && item.pollAction() == -1
/// item.remove()
/// ok
/// ```
proven mod al.std.ui.window.status_bar

use al.std.platform.objc.objc_object
use al.std.platform.objc.objc_runtime
use al.std.ui.window.window

@target(darwin)
extern "C" {
    fun objc_allocateClassPair(_ superCls: u64, _ name: Str, _ extraBytes: usize) -> u64
    fun objc_registerClassPair(_ cls: u64)
    fun class_addMethod(_ cls: u64, _ sel: u64, _ imp: u64, _ types: Str) -> bool
}

/// Internal macOS AppKit / ObjC runtime helpers for `StatusBarItem`.
struct StatusBarBridge {
    static fun allocStatusItem(_ bar: ObjCObject) -> ObjCObject spec { effects unsafe } {
        switch Target.os {
            case .macOS {
                let invCls: ObjCClass = ObjCRuntime.lookupClass("NSInvocation", image: .foundation)
                let sel: u64 = ObjCRuntime.selector("statusItemWithLength:")
                if !invCls.isValid || sel == 0 { return ObjCObject.null }
                let sig: ObjCObject = bar.send1UInt("methodSignatureForSelector:", sel)
                let inv: ObjCObject = sig.isValid ? invCls.send1Object("invocationWithMethodSignature:", sig) : ObjCObject.null
                if inv.isNull { return ObjCObject.null }
                var length = Span<f64>(stack: 1)
                var retObj = Span<u64>(stack: 1)
                length[0] = -1.0
                let lenAddr: u64 = length.rawPtr
                let retAddr: u64 = retObj.rawPtr
                inv.callVoidObject("setTarget:", bar)
                inv.callVoidUInt("setSelector:", sel)
                inv.callVoid2UInt("setArgument:atIndex:", lenAddr, 2)
                inv.callVoid("invoke")
                inv.callVoidUInt("getReturnValue:", retAddr)
                ObjCObject.fromRaw(retObj[0])
            }
            default { ObjCObject.null }
        }
    }

    static fun ensureTargetClass() -> u64 spec { effects unsafe } {
        switch Target.os {
            case .macOS {
                let existing: ObjCClass = ObjCRuntime.lookupClass("ALStatusBarActionTarget", image: .any)
                if existing.isValid { return existing.rawAddress }
                let nsObj: ObjCClass = ObjCRuntime.lookupClass("NSObject", image: .any)
                if !nsObj.isValid { return 0 }
                let cls: u64 = objc_allocateClassPair(nsObj.rawAddress, "ALStatusBarActionTarget", 0)
                if cls == 0 { return 0 }
                let sel: u64 = ObjCRuntime.selector("alStatusMenuAction:")
                if sel != 0 {
                    let imp = alStatusBarDispatch as u64
                    let _ok: bool = class_addMethod(cls, sel, imp, "v@:@")
                }
                objc_registerClassPair(cls)
                cls
            }
            default { 0 }
        }
    }

    static fun applyButtonVisual(_ item: ObjCObject, title: Str, symbolName: Str, isTemplate: bool = true) spec { effects unsafe } {
        switch Target.os {
            case .macOS {
                let btn: ObjCObject = item.send0("button")
                if btn.isNull { return }
                if (title as *u8)[0] != 0 { btn.callVoidObject("setTitle:", ObjCRuntime.nsString(title)) }
                if (symbolName as *u8)[0] == 0 { return }
                let imgCls: ObjCClass = ObjCRuntime.lookupClass("NSImage", image: .appKit)
                if !imgCls.isValid { return }
                let img: ObjCObject = ObjCObject.fromRaw(imgCls.rawAddress).send2(
                    "imageWithSystemSymbolName:accessibilityDescription:",
                    ObjCRuntime.nsString(symbolName), ObjCObject.null
                )
                if img.isValid {
                    img.callVoidUInt("setTemplate:", isTemplate ? 1 : 0)
                    btn.callVoidObject("setImage:", img)
                }
            }
            default {}
        }
    }
}

/// Pure value-type Apple macOS 26 status bar item configuration (`0` heap allocs, cross-platform testable).
pub struct StatusBarConfig: Sendable {
    /// Menu bar button title text (empty for icon-only items).
    pub let title: Str
    /// SF Symbol name rendered on macOS (`NSImage.imageWithSystemSymbolName`).
    pub let symbolName: Str
    /// Hover tooltip text displayed when resting the pointer on the item.
    pub let tooltip: Str
    /// Optional compact numeric badge (`-1` = hidden, `0..999` = shown).
    pub let badgeCount: i32
    /// Whether the SF Symbol adapts automatically to menu bar light/dark contrast (`isTemplate`).
    pub let isTemplate: bool

    /// Creates a `StatusBarConfig` with optional `title` and Apple template-image defaults.
    pub static fun named(_ title: Str = "") -> StatusBarConfig spec { effects no_alloc, no_recursion } {
        StatusBarConfig(title: title, symbolName: "", tooltip: "", badgeCount: -1, isTemplate: true)
    }

    /// Creates an icon-only SF Symbol `StatusBarConfig` (`template: true`).
    pub static fun sfSymbol(_ name: Str, tooltip: Str = "") -> StatusBarConfig spec { effects no_alloc, no_recursion } {
        StatusBarConfig(title: "", symbolName: name, tooltip: tooltip, badgeCount: -1, isTemplate: true)
    }

    /// Sets the SF Symbol name.
    pub fun symbol(_ name: Str) -> StatusBarConfig spec { effects no_alloc, no_recursion } {
        StatusBarConfig(title: self.title, symbolName: name, tooltip: self.tooltip, badgeCount: self.badgeCount, isTemplate: self.isTemplate)
    }

    /// Sets the menu bar hover tooltip string.
    pub fun tooltip(_ text: Str) -> StatusBarConfig spec { effects no_alloc, no_recursion } {
        StatusBarConfig(title: self.title, symbolName: self.symbolName, tooltip: text, badgeCount: self.badgeCount, isTemplate: self.isTemplate)
    }

    /// Sets the optional badge count (`< 0` hides badge; clamped to `<= 999`).
    pub fun badge(_ count: i32) -> StatusBarConfig spec { effects no_alloc, no_recursion } {
        let clamped: i32 = count < 0 ? -1 : (count > 999 ? 999 : count)
        StatusBarConfig(title: self.title, symbolName: self.symbolName, tooltip: self.tooltip, badgeCount: clamped, isTemplate: self.isTemplate)
    }

    /// Sets whether the status icon renders as an adaptive macOS template image.
    pub fun template(_ enabled: bool) -> StatusBarConfig spec { effects no_alloc, no_recursion } {
        StatusBarConfig(title: self.title, symbolName: self.symbolName, tooltip: self.tooltip, badgeCount: self.badgeCount, isTemplate: enabled)
    }

    /// `true` when an SF Symbol name is configured.
    pub var hasSymbol: bool { unsafe { (self.symbolName as *u8)[0] != 0 } }

    /// `true` when a tooltip is configured.
    pub var hasTooltip: bool { unsafe { (self.tooltip as *u8)[0] != 0 } }

    /// `true` when a non-negative badge count is active.
    pub var hasBadge: bool { self.badgeCount >= 0 }
}

/// Linear handle to a macOS menu bar `NSStatusItem` with attached `NSMenu` and action polling.
pub linear struct StatusBarItem {
    let statusItem: ObjCObject
    let menu: ObjCObject
    let target: ObjCObject
    let actionSlot: u64

    /// Returns an inert sentinel handle (`isValid == false`; safe to pass to `remove()`).
    pub static fun invalid() -> StatusBarItem {
        StatusBarItem(statusItem: ObjCObject.null, menu: ObjCObject.null, target: ObjCObject.null, actionSlot: 0)
    }

    /// Installs a new macOS menu bar `NSStatusItem` with initial `title` and optional SF Symbol.
    pub static fun open(title: Str, symbolName: Str = "") -> StatusBarItem {
        if Target.os != .macOS { return StatusBarItem.invalid() }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let barCls: ObjCClass = ObjCRuntime.lookupClass("NSStatusBar", image: .appKit)
        let menuCls: ObjCClass = ObjCRuntime.lookupClass("NSMenu", image: .appKit)
        let bar: ObjCObject = barCls.isValid ? unsafe { barCls.send0("systemStatusBar") } : ObjCObject.null
        if bar.isNull || !menuCls.isValid { return StatusBarItem.invalid() }
        let rawItem: ObjCObject = unsafe { StatusBarBridge.allocStatusItem(bar) }
        if rawItem.isNull { return StatusBarItem.invalid() }
        let retainedItem: ObjCObject = unsafe { rawItem.retainObject() }
        let menu: ObjCObject = unsafe { menuCls.allocInit() }
        let tCls: u64 = unsafe { StatusBarBridge.ensureTargetClass() }
        let target: ObjCObject = tCls != 0 ? unsafe { ObjCClass.fromRaw(tCls).allocInit() } : ObjCObject.null
        let slot: u64 = unsafe { allocateZeroed(2, stride: 8) }
        if slot != 0 {
            unsafe {
                var sp: *i64 = slot
                sp[0] = -1
            }
        }
        unsafe {
            StatusBarBridge.applyButtonVisual(retainedItem, title: title, symbolName: symbolName)
            if menu.isValid { retainedItem.callVoidObject("setMenu:", menu) }
        }
        StatusBarItem(statusItem: retainedItem, menu: menu, target: target, actionSlot: slot)
    }

    /// Installs a macOS menu bar `NSStatusItem` from a declarative `StatusBarConfig` preset.
    pub static fun openConfig(_ config: StatusBarConfig) -> StatusBarItem {
        let item: StatusBarItem = StatusBarItem.open(title: config.title, symbolName: config.symbolName)
        if item.isValid && Target.os == .macOS {
            let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
            unsafe { StatusBarBridge.applyButtonVisual(item.statusItem, title: config.title, symbolName: config.symbolName, isTemplate: config.isTemplate) }
            if config.hasTooltip { item.setTooltip(config.tooltip) }
        }
        item
    }

    /// Returns `true` when the native `NSStatusItem` is installed in the system menu bar.
    pub var isValid: bool { self.statusItem.isValid }

    /// Updates the menu bar button title text.
    pub fun setTitle(_ title: Str) {
        if !self.isValid || Target.os != .macOS { return }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let btn: ObjCObject = unsafe { self.statusItem.send0("button") }
        if btn.isValid { unsafe { btn.callVoidObject("setTitle:", ObjCRuntime.nsString(title)) } }
    }

    /// Updates the menu bar hover tooltip string.
    pub fun setTooltip(_ tooltip: Str) {
        if !self.isValid || Target.os != .macOS { return }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let btn: ObjCObject = unsafe { self.statusItem.send0("button") }
        if btn.isValid { unsafe { btn.callVoidObject("setToolTip:", ObjCRuntime.nsString(tooltip)) } }
    }

    /// Appends a clickable menu item carrying integer `tag` (delivered via `pollAction()`).
    pub fun addMenuItem(title: Str, tag: i64) -> bool {
        if !self.isValid || self.menu.isNull || Target.os != .macOS { return false }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let itemCls: ObjCClass = ObjCRuntime.lookupClass("NSMenuItem", image: .appKit)
        let actSel: u64 = unsafe { ObjCRuntime.selector("alStatusMenuAction:") }
        if !itemCls.isValid || actSel == 0 { return false }
        let mi: ObjCObject = unsafe { itemCls.send0("alloc").send3UInt(
            "initWithTitle:action:keyEquivalent:",
            ObjCRuntime.nsString(title).rawAddress, actSel, ObjCRuntime.nsString("").rawAddress
        ) }
        if mi.isNull { return false }
        unsafe {
            mi.callVoidUInt("setTag:", tag as u64)
            if self.target.isValid { mi.callVoidObject("setTarget:", self.target) }
            if self.actionSlot != 0 {
                let nsNumCls: ObjCClass = ObjCRuntime.lookupClass("NSNumber", image: .foundation)
                let boxed: ObjCObject = nsNumCls.isValid ? nsNumCls.send1UInt("numberWithUnsignedLongLong:", self.actionSlot) : ObjCObject.null
                if boxed.isValid { mi.callVoidObject("setRepresentedObject:", boxed) }
            }
            self.menu.callVoidObject("addItem:", mi)
            mi.releaseObject()
        }
        true
    }

    /// Appends a visual separator line to the status bar dropdown menu.
    pub fun addSeparator() -> bool {
        if !self.isValid || self.menu.isNull || Target.os != .macOS { return false }
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let itemCls: ObjCClass = ObjCRuntime.lookupClass("NSMenuItem", image: .appKit)
        let sep: ObjCObject = itemCls.isValid ? unsafe { itemCls.send0("separatorItem") } : ObjCObject.null
        if sep.isNull { return false }
        unsafe { self.menu.callVoidObject("addItem:", sep) }
        true
    }

    /// Polls and clears the most recently clicked menu item tag (`-1` when no action is pending).
    pub fun pollAction() -> i64 {
        if self.actionSlot == 0 { return -1 }
        unsafe {
            var sp: *i64 = self.actionSlot
            let tag: i64 = sp[0]
            if tag != -1 { sp[0] = -1 }
            tag
        }
    }

    /// Removes the status item from the macOS menu bar and releases all retained handles (`0` leaks).
    pub consuming fun remove() {
        if Target.os == .macOS {
            let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
            if self.statusItem.isValid {
                let barCls: ObjCClass = ObjCRuntime.lookupClass("NSStatusBar", image: .appKit)
                let bar: ObjCObject = barCls.isValid ? unsafe { barCls.send0("systemStatusBar") } : ObjCObject.null
                if bar.isValid { unsafe { bar.callVoidObject("removeStatusItem:", self.statusItem) } }
                unsafe { self.statusItem.releaseObject() }
            }
            unsafe { self.menu.releaseObject()
                self.target.releaseObject() }
        }
        if self.actionSlot != 0 { unsafe { UnsafeRawBuffer.free(self.actionSlot) } }
    }
}

/// Internal Objective-C IMP callback for `-[ALStatusBarActionTarget alStatusMenuAction:]`.
@export("C")
pub fun alStatusBarDispatch(_ selfObj: u64, _ sel: u64, _ sender: u64) {
    let _u0: u64 = selfObj ^ sel
    if Target.os != .macOS || sender == 0 { return }
    let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
    let mi: ObjCObject = unsafe { ObjCObject.fromRaw(sender) }
    let tag = unsafe { mi.callUInt64("tag") } as i64
    let rep: ObjCObject = unsafe { mi.send0("representedObject") }
    if rep.isValid {
        let slotAddr: u64 = unsafe { rep.callUInt64("unsignedLongLongValue") }
        if slotAddr != 0 { unsafe { var sp: *i64 = slotAddr
            sp[0] = tag } }
    }
    let _w: bool = NativeWindow.postWakeupEvent()
}
