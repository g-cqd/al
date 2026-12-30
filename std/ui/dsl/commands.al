/// Strongly-typed SwiftUI-like keyboard shortcuts, modifier OptionSets, high-capacity `CommandRegistry`,
/// and accessibility semantics (`al.std.ui.dsl.commands`) — primary type `KeyboardShortcut`.
///
/// Replaces raw macOS virtual key codes (`53`, `12`, `0x10_0000`) and untyped role flags with
/// exhaustive, cross-platform `al` types ready for AppKit, UIKit, and Linux Wayland hosts.
proven mod al.std.ui.dsl.commands

use al.std.core.protocols
use al.std.graphics.render.render
use al.std.text.string
use al.std.text.text_stream
use al.std.ui.core.input

/// Strongly-typed OptionSet of keyboard modifier keys (mirrors SwiftUI `EventModifiers`).
pub struct KeyModifiers: Equatable, TextOutputStreamable, Sendable {
    /// Raw modifier bitmask (`bit 0 = shift, 1 = control, 2 = option, 3 = command`).
    pub let rawValue: u32

    /// No modifier keys pressed.
    pub static let none: KeyModifiers = KeyModifiers(rawValue: 0)
    /// Shift key (`⇧`).
    pub static let shift: KeyModifiers = KeyModifiers(rawValue: 1)
    /// Control key (`⌃`).
    pub static let control: KeyModifiers = KeyModifiers(rawValue: 2)
    /// Option / Alt key (`⌥`).
    pub static let option: KeyModifiers = KeyModifiers(rawValue: 4)
    /// Command / Super key (`⌘`).
    pub static let command: KeyModifiers = KeyModifiers(rawValue: 8)

    /// Returns the union of `self` and `other`.
    pub fun union(_ other: KeyModifiers) -> KeyModifiers { KeyModifiers(rawValue: self.rawValue | other.rawValue) }
    /// Returns `true` when every modifier bit in `member` is set in `self`.
    pub fun contains(_ member: KeyModifiers) -> bool { (self.rawValue & member.rawValue) == member.rawValue }
    /// Returns `true` when `self` and `other` have identical modifier bits.
    pub fun equals(_ other: KeyModifiers) -> bool { self.rawValue == other.rawValue }

    /// Decodes raw AppKit `NSEventModifierFlags` (`shift=1<<17`, `ctrl=1<<18`, `opt=1<<19`, `cmd=1<<20`)
    /// into normalized `KeyModifiers`.
    pub static fun fromAppKitFlags(_ flags: u32) -> KeyModifiers {
        var bits: u32 = 0
        if (flags & 0x02_0000) != 0 { bits |= 1 }
        if (flags & 0x04_0000) != 0 { bits |= 2 }
        if (flags & 0x08_0000) != 0 { bits |= 4 }
        if (flags & 0x10_0000) != 0 { bits |= 8 }
        KeyModifiers(rawValue: bits)
    }

    /// `TextOutputStreamable`: streams `"KeyModifiers(0x<hex>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"KeyModifiers(0x")
            && TextStreamFmt.writeHex(to: &out, self.rawValue as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this modifier set into an owned `String`.
    pub fun toString() -> String { var s = String(capacity: 24)
        _ = self.write(to: &s)
        s }
}

/// Strongly-typed keyboard shortcut pairing a `KeyCode` with exact `KeyModifiers`.
pub struct KeyboardShortcut: Equatable, TextOutputStreamable, Sendable {
    /// Virtual key code (`KeyCode.*`).
    pub let keyCode: u32
    /// Required modifier set (`KeyModifiers`).
    pub let modifiers: KeyModifiers

    /// Standard `⌘Q` Quit shortcut.
    pub static let quit: KeyboardShortcut = KeyboardShortcut(keyCode: KeyCode.keyQ, modifiers: KeyModifiers.command)
    /// Standard `⌘W` Close Window shortcut.
    pub static let closeWindow: KeyboardShortcut = KeyboardShortcut(keyCode: KeyCode.keyW, modifiers: KeyModifiers.command)
    /// Standard `⌘Z` Undo shortcut.
    pub static let undo: KeyboardShortcut = KeyboardShortcut(keyCode: KeyCode.keyZ, modifiers: KeyModifiers.command)
    /// Standard `⇧⌘Z` Redo shortcut.
    pub static let redo: KeyboardShortcut = KeyboardShortcut(
        keyCode: KeyCode.keyZ, modifiers: KeyModifiers(rawValue: KeyModifiers.command.rawValue | KeyModifiers.shift.rawValue)
    )
    /// Standard `⌘C` Copy shortcut.
    pub static let copy: KeyboardShortcut = KeyboardShortcut(keyCode: KeyCode.keyC, modifiers: KeyModifiers.command)
    /// Standard `⌘V` Paste shortcut.
    pub static let paste: KeyboardShortcut = KeyboardShortcut(keyCode: KeyCode.keyV, modifiers: KeyModifiers.command)
    /// Standard `⌘A` Select All shortcut.
    pub static let selectAll: KeyboardShortcut = KeyboardShortcut(keyCode: KeyCode.keyA, modifiers: KeyModifiers.command)
    /// Standard `Esc` Cancel shortcut.
    pub static let cancel: KeyboardShortcut = KeyboardShortcut(keyCode: KeyCode.escape, modifiers: KeyModifiers.none)
    /// Standard `Return` Default Action shortcut.
    pub static let defaultAction: KeyboardShortcut = KeyboardShortcut(keyCode: KeyCode.returnKey, modifiers: KeyModifiers.none)

    /// Returns `true` when `(keyCode, appKitFlags)` matches this shortcut's exact key and modifiers.
    ///
    /// ```al
    /// let cmdShiftFlags: u32 = 0x12_0000
    /// KeyboardShortcut.redo.matchesAppKit(keyCode: KeyCode.keyZ, flags: cmdShiftFlags)
    ///     && !KeyboardShortcut.undo.matchesAppKit(keyCode: KeyCode.keyZ, flags: cmdShiftFlags)
    /// ```
    pub fun matchesAppKit(keyCode: u32, flags: u32) -> bool {
        self.keyCode == keyCode && KeyModifiers.fromAppKitFlags(flags).equals(self.modifiers)
    }

    /// Returns `true` when `(keyCode, modifiers)` matches this shortcut exactly.
    pub fun matches(keyCode: u32, modifiers: KeyModifiers) -> bool {
        self.keyCode == keyCode && modifiers.equals(self.modifiers)
    }

    /// `TextOutputStreamable`: streams `"KeyboardShortcut(key=<k>, mods=0x<hex>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"KeyboardShortcut(key=")
            && TextStreamFmt.writeU64(to: &out, self.keyCode as u64)
            && TextStreamFmt.writeText(to: &out, b", mods=0x")
            && TextStreamFmt.writeHex(to: &out, self.modifiers.rawValue as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this keyboard shortcut into an owned `String`.
    pub fun toString() -> String { var s = String(capacity: 40)
        _ = self.write(to: &s)
        s }
}

/// One registered command entry inside `CommandRegistry` (`no_alloc`, `TextOutputStreamable`, `Sendable`).
pub struct CommandEntry: Equatable, TextOutputStreamable, Sendable {
    /// Application-defined command action identifier (`!= 0`).
    pub let actionID: u32
    /// Bound keyboard shortcut (`keyCode` + `KeyModifiers`).
    pub let shortcut: KeyboardShortcut
    /// `true` when this command is eligible for shortcut dispatch.
    pub let enabled: bool

    /// `TextOutputStreamable`: streams `"CommandEntry(id=<id>, key=<k>, mods=0x<m>, enabled=<true|false>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"CommandEntry(id=")
            && TextStreamFmt.writeU64(to: &out, self.actionID as u64)
            && TextStreamFmt.writeText(to: &out, b", key=")
            && TextStreamFmt.writeU64(to: &out, self.shortcut.keyCode as u64)
            && TextStreamFmt.writeText(to: &out, b", mods=0x")
            && TextStreamFmt.writeHex(to: &out, self.shortcut.modifiers.rawValue as u64)
            && TextStreamFmt.writeText(to: &out, self.enabled ? b", enabled=true)" : b", enabled=false)")
    }

    /// Formats this command entry into an owned `String`.
    pub fun toString() -> String { var s = String(capacity: 64)
        _ = self.write(to: &s)
        s }
}

/// High-capacity linear command palette & shortcut registry (`16..512` entries, `0` per-lookup allocs, `0` leaks).
pub linear struct CommandRegistry: Releasable {
    let hdr: u64
    let entries: u64
    /// Maximum registered commands (`16..512`, default `128`).
    pub let capacity: u32
    invariant { self.capacity >= 16 && self.capacity <= 512 }

    /// Allocates a `CommandRegistry` holding up to `capacity` (`16..512`) shortcut-bound commands.
    pub init(capacity: u32 = 128) {
        let cap: u32 = capacity < 16 ? 16 : (capacity > 512 ? 512 : capacity)
        Self(
            hdr: unsafe { allocateZeroed(4, stride: 4) },
            entries: unsafe { allocateZeroed((cap as u64) * 4, stride: 4) },
            capacity: cap
        )
    }

    /// Releases backing command registry storage cleanly (`0` leaks).
    pub consuming fun release() {
        if self.hdr != 0 { unsafe { UnsafeRawBuffer.free(self.hdr) } }
        if self.entries != 0 { unsafe { UnsafeRawBuffer.free(self.entries) } }
    }

    /// Number of currently registered commands (`<= capacity`).
    pub var count: u32 { self.hdr == 0 ? 0 : unsafe { (self.hdr as *u32)[0] } }

    /// Registers one command (`actionID != 0`), returning its slot index or `0xFFFF_FFFF` when full.
    pub fun register(actionID: u32, shortcut: KeyboardShortcut, enabled: bool = true) -> u32 {
        if self.hdr == 0 || self.entries == 0 || actionID == 0 { return 0xFFFF_FFFF }
        unsafe {
            var hp: *u32 = self.hdr
            let idx: u32 = hp[0]
            if idx >= self.capacity { return 0xFFFF_FFFF }
            var ep: *u32 = self.entries
            let b: u64 = (idx as u64) * 4
            ep[b] = actionID
            ep[b + 1] = shortcut.keyCode
            ep[b + 2] = shortcut.modifiers.rawValue
            ep[b + 3] = enabled ? 1 : 0
            hp[0] = idx + 1
            idx
        }
    }

    /// Reads the `index`-th `CommandEntry` (or zeroed disabled entry if out of bounds).
    pub fun entryAt(_ index: u32) -> CommandEntry {
        if self.entries == 0 || index >= self.count {
            return CommandEntry(actionID: 0, shortcut: KeyboardShortcut.cancel, enabled: false)
        }
        unsafe {
            let ep: *u32 = self.entries
            let b: u64 = (index as u64) * 4
            CommandEntry(
                actionID: ep[b],
                shortcut: KeyboardShortcut(keyCode: ep[b + 1], modifiers: KeyModifiers(rawValue: ep[b + 2])),
                enabled: ep[b + 3] != 0
            )
        }
    }

    /// Matches `(keyCode, modifiers)` against enabled entries, returning `actionID` or `0`.
    pub fun matchShortcut(keyCode: u32, modifiers: KeyModifiers) -> u32 {
        let n: u32 = self.count
        for i in 0..(n as usize) {
            let e: CommandEntry = self.entryAt(i as u32)
            if e.enabled && e.shortcut.matches(keyCode: keyCode, modifiers: modifiers) { return e.actionID }
        }
        0
    }

    /// Matches raw AppKit `(keyCode, flags)` against enabled entries, returning `actionID` or `0`.
    pub fun matchAppKit(keyCode: u32, flags: u32) -> u32 {
        self.matchShortcut(keyCode: keyCode, modifiers: KeyModifiers.fromAppKitFlags(flags))
    }

    /// Streams a non-consuming summary `"CommandRegistry(count=<n>/<cap>)"` (`0` allocs on `TextSpanSink`).
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"CommandRegistry(count=")
            && TextStreamFmt.writeU64(to: &out, self.count as u64)
            && TextStreamFmt.writeByte(to: &out, '/')
            && TextStreamFmt.writeU64(to: &out, self.capacity as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this registry summary into an owned `String` without consuming `self`.
    pub fun summaryString() -> String { var s = String(capacity: 48)
        _ = self.writeSummary(to: &s)
        s }
}

/// Semantic accessibility role unifying `NSAccessibility.Role`, `UIAccessibilityTraits`, and AT-SPI2.
pub enum AccessibilityRole {
    case none
    case button
    case heading
    case textField
    case scrollArea
    case image
    case symbol
    case group
    case toggle
    case slider
    case window
}

/// Strongly-typed OptionSet of accessibility state traits.
pub struct AccessibilityTraits: Sendable {
    /// Raw trait bitmask (`bit 0 = selected, 1 = disabled, 2 = updatesFrequently, 3 = isHeader, 4 = hidden`).
    pub let rawValue: u32
    pub static let none: AccessibilityTraits = AccessibilityTraits(rawValue: 0)
    pub static let selected: AccessibilityTraits = AccessibilityTraits(rawValue: 1)
    pub static let disabled: AccessibilityTraits = AccessibilityTraits(rawValue: 2)
    pub static let updatesFrequently: AccessibilityTraits = AccessibilityTraits(rawValue: 4)
    pub static let isHeader: AccessibilityTraits = AccessibilityTraits(rawValue: 8)
    pub static let hidden: AccessibilityTraits = AccessibilityTraits(rawValue: 16)

    /// Returns the union of `self` and `other`.
    pub fun union(_ other: AccessibilityTraits) -> AccessibilityTraits { AccessibilityTraits(rawValue: self.rawValue | other.rawValue) }
    /// Returns `true` when every bit in `trait` is set in `self`.
    pub fun contains(_ trait: AccessibilityTraits) -> bool { (self.rawValue & trait.rawValue) == trait.rawValue }
}

/// Compact per-view accessibility descriptor attachable to `UIScene` nodes.
pub struct ViewAccessibility: Sendable {
    /// Semantic role announced by VoiceOver / AT-SPI2.
    pub let role: AccessibilityRole
    /// Combined state traits (`AccessibilityTraits`).
    pub let traits: AccessibilityTraits
    /// Sort priority for screen-reader focus order (`0.0` default; higher comes first).
    pub let sortPriority: f32

    /// Default unannotated accessibility descriptor.
    pub static fun standard(_ role: AccessibilityRole = .none) -> ViewAccessibility {
        ViewAccessibility(role: role, traits: AccessibilityTraits.none, sortPriority: 0.0)
    }

    /// `true` when this element should be exposed to assistive technologies.
    pub var isAccessible: bool { !self.traits.contains(AccessibilityTraits.hidden) }
}

suite "al.std.ui.dsl.commands KeyboardShortcut, KeyModifiers, CommandRegistry & Accessibility" {
    test "exact AppKit modifier decoding, shortcut matching, CommandRegistry & accessibility traits" {
        let cmdShift = KeyModifiers.command.union(KeyModifiers.shift)
        let decoded = KeyModifiers.fromAppKitFlags(0x12_0000)
        let traits = AccessibilityTraits.selected.union(AccessibilityTraits.isHeader)
        let acc = ViewAccessibility(role: .button, traits: traits, sortPriority: 1.0)
        let hiddenAcc = ViewAccessibility(role: .image, traits: AccessibilityTraits.hidden, sortPriority: 0.0)
        expect(decoded.equals(cmdShift) && decoded.contains(KeyModifiers.command) && decoded.contains(KeyModifiers.shift) && !decoded.contains(KeyModifiers.option))
        expect(KeyboardShortcut.quit.matchesAppKit(keyCode: KeyCode.keyQ, flags: 0x10_0000))
        expect(KeyboardShortcut.redo.matchesAppKit(keyCode: KeyCode.keyZ, flags: 0x12_0000))
        expect(!KeyboardShortcut.undo.matchesAppKit(keyCode: KeyCode.keyZ, flags: 0x12_0000))
        expect(KeyboardShortcut.cancel.matches(keyCode: KeyCode.escape, modifiers: KeyModifiers.none))
        expect(acc.isAccessible && !hiddenAcc.isAccessible && acc.traits.contains(AccessibilityTraits.selected))
        let reg = CommandRegistry(capacity: 32)
        defer { reg.release() }
        expect(reg.register(actionID: 42, shortcut: KeyboardShortcut.redo) == 0)
        expect(reg.matchAppKit(keyCode: KeyCode.keyZ, flags: 0x12_0000) == 42)
    }
}
