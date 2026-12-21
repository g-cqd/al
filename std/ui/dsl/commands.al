/// Strongly-typed SwiftUI-like keyboard shortcuts, modifier OptionSets, and accessibility
/// semantics (`al.std.ui.dsl.commands`) — primary type `KeyboardShortcut`.
///
/// Replaces raw macOS virtual key codes (`53`, `12`, `0x10_0000`) and untyped role flags with
/// exhaustive, cross-platform `al` types ready for AppKit, UIKit, and Linux Wayland hosts.
mod al.std.ui.dsl.commands

use al.std.ui.core.input

/// Strongly-typed OptionSet of keyboard modifier keys (mirrors SwiftUI `EventModifiers`).
pub struct KeyModifiers: Sendable {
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
    pub fun union(_ other: KeyModifiers) -> KeyModifiers {
        KeyModifiers(rawValue: self.rawValue | other.rawValue)
    }

    /// Returns `true` when every modifier bit in `member` is set in `self`.
    pub fun contains(_ member: KeyModifiers) -> bool {
        (self.rawValue & member.rawValue) == member.rawValue
    }

    /// Returns `true` when `self` and `other` have identical modifier bits.
    pub fun equals(_ other: KeyModifiers) -> bool {
        self.rawValue == other.rawValue
    }

    /// Decodes raw AppKit `NSEventModifierFlags` (`shift=1<<17`, `ctrl=1<<18`, `opt=1<<19`, `cmd=1<<20`)
    /// into normalized `KeyModifiers`.
    pub static fun fromAppKitFlags(_ flags: u32) -> KeyModifiers {
        var bits: u32 = 0
        if (flags & 0x02_0000) != 0 {
            bits = bits | 1
        }
        if (flags & 0x04_0000) != 0 {
            bits = bits | 2
        }
        if (flags & 0x08_0000) != 0 {
            bits = bits | 4
        }
        if (flags & 0x10_0000) != 0 {
            bits = bits | 8
        }
        KeyModifiers(rawValue: bits)
    }
}

/// Strongly-typed keyboard shortcut pairing a `KeyCode` with exact `KeyModifiers`.
pub struct KeyboardShortcut: Sendable {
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

    /// No extra traits set.
    pub static let none: AccessibilityTraits = AccessibilityTraits(rawValue: 0)
    /// Control is currently selected / checked.
    pub static let selected: AccessibilityTraits = AccessibilityTraits(rawValue: 1)
    /// Control is disabled / non-interactive.
    pub static let disabled: AccessibilityTraits = AccessibilityTraits(rawValue: 2)
    /// Value updates frequently (e.g., live progress or telemetry).
    pub static let updatesFrequently: AccessibilityTraits = AccessibilityTraits(rawValue: 4)
    /// Element acts as a section header for screen-reader navigation.
    pub static let isHeader: AccessibilityTraits = AccessibilityTraits(rawValue: 8)
    /// Element is decorative and hidden from assistive technologies.
    pub static let hidden: AccessibilityTraits = AccessibilityTraits(rawValue: 16)

    /// Returns the union of `self` and `other`.
    pub fun union(_ other: AccessibilityTraits) -> AccessibilityTraits {
        AccessibilityTraits(rawValue: self.rawValue | other.rawValue)
    }

    /// Returns `true` when every bit in `trait` is set in `self`.
    pub fun contains(_ trait: AccessibilityTraits) -> bool {
        (self.rawValue & trait.rawValue) == trait.rawValue
    }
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

    /// Returns `true` when this element should be exposed to assistive technologies.
    pub fun isAccessible() -> bool {
        !self.traits.contains(AccessibilityTraits.hidden)
    }
}

suite "al.std.ui.dsl.commands KeyboardShortcut, KeyModifiers & Accessibility" {
    test "exact AppKit modifier decoding, shortcut matching & accessibility traits" {
        let cmdShift: KeyModifiers = KeyModifiers.command.union(KeyModifiers.shift)
        let decoded: KeyModifiers = KeyModifiers.fromAppKitFlags(0x12_0000)
        let traits: AccessibilityTraits = AccessibilityTraits.selected.union(AccessibilityTraits.isHeader)
        let acc: ViewAccessibility = ViewAccessibility(role: .button, traits: traits, sortPriority: 1.0)
        let hiddenAcc: ViewAccessibility = ViewAccessibility(role: .image, traits: AccessibilityTraits.hidden, sortPriority: 0.0)

        expect(decoded.equals(cmdShift))
        expect(decoded.contains(KeyModifiers.command))
        expect(decoded.contains(KeyModifiers.shift))
        expect(!decoded.contains(KeyModifiers.option))
        expect(KeyboardShortcut.quit.matchesAppKit(keyCode: KeyCode.keyQ, flags: 0x10_0000))
        expect(KeyboardShortcut.redo.matchesAppKit(keyCode: KeyCode.keyZ, flags: 0x12_0000))
        expect(!KeyboardShortcut.undo.matchesAppKit(keyCode: KeyCode.keyZ, flags: 0x12_0000))
        expect(KeyboardShortcut.cancel.matches(keyCode: KeyCode.escape, modifiers: KeyModifiers.none))
        expect(acc.isAccessible())
        expect(!hiddenAcc.isAccessible())
        expect(acc.traits.contains(AccessibilityTraits.selected))
    }
}
