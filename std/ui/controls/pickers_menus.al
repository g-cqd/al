/// Desktop Pickers, Context Menus, Radio Groups & Validated Inputs (`al.std.ui.controls.pickers_menus` — `BSOTA-57` / UI Track T3).
///
/// Exhaustive macOS 26 x Dieter Rams x TE input & overlay catalog (`0` per-frame heap allocs):
/// `Picker` / `Dropdown`, `ComboBox`, `ContextMenu`, `RadioGroup`, `SecureTextField` (zero plaintext
/// A11y exposure), `NumericField`, and `ColorSwatch` (live WCAG 2.2 + APCA contrast badge).
///
/// ```al
/// var nf: NumericFieldState = NumericFieldState.make(value: 10.0, minVal: 0.0, maxVal: 20.0, step: 2.5)
/// nf.stepUp()
/// nf.value == 12.5
/// ```
proven mod al.std.ui.controls.pickers_menus

use al.std.core.protocols
use al.std.graphics.render.apca
use al.std.math.float_math
use al.std.math.geometry
use al.std.text.string_fmt
use al.std.ui.a11y.a11y_tree
use al.std.ui.controls.components
use al.std.ui.controls.text_field
use al.std.ui.controls.widgets
use al.std.ui.core.arena
use al.std.ui.core.input
use al.std.ui.core.theme
use al.std.ui.dsl.dsl
use al.std.ui.dsl.view

/// Shared selection & popup state for `Picker`, `Dropdown`, and `ComboBox`.
pub struct PickerState: Equatable, Sendable {
    pub var selectedIndex: u32
    pub var highlightedIndex: u32
    pub var optionCount: u32
    pub var isOpen: bool

    /// Constructs a clamped `PickerState`.
    pub static fun make(optionCount: u32, selectedIndex: u32 = 0) -> PickerState spec { effects no_alloc, no_recursion } {
        let sel: u32 = optionCount == 0 ? 0 : (selectedIndex < optionCount ? selectedIndex : (optionCount -% 1))
        PickerState(selectedIndex: sel, highlightedIndex: sel, optionCount: optionCount, isOpen: false)
    }

    private mutating fun toggleConfirm(last: u32) spec { effects no_alloc, no_recursion } {
        if self.isOpen { self.selectedIndex = self.highlightedIndex <= last ? self.highlightedIndex : last
            self.isOpen = false }
        else { self.highlightedIndex = self.selectedIndex <= last ? self.selectedIndex : 0
            self.isOpen = true }
    }

    /// Handles `Up`/`Down`/`Enter`/`Space`/`Esc` keyboard control for `Picker` and `ComboBox`.
    pub mutating fun handleKey(keyCode: u32) -> bool spec { effects no_alloc, no_recursion } {
        if self.optionCount == 0 { return false }
        let last: u32 = self.optionCount -% 1
        if keyCode == KeyCode.escape { let was: bool = self.isOpen
            self.isOpen = false
            return was }
        if keyCode == KeyCode.returnKey || keyCode == KeyCode.space { self.toggleConfirm(last: last)
            return true }
        if keyCode == KeyCode.arrowDown { self.isOpen = true
            self.highlightedIndex = self.highlightedIndex < last ? (self.highlightedIndex +% 1) : 0
            return true }
        if keyCode == KeyCode.arrowUp { self.isOpen = true
            self.highlightedIndex = self.highlightedIndex > 0 ? (self.highlightedIndex -% 1) : last
            return true }
        false
    }
}

/// Apple-native `Picker` / `Dropdown` trigger button + anchored option menu.
pub struct Picker: Sendable {
    private static fun buildOptionRow(_ title: Str, idx: u32, active: bool, state: inout PickerState, theme: UITheme, id: u32) {
        _ = Button(title, scale: 1.8, id: id) { state.selectedIndex = idx
            state.highlightedIndex = idx
            state.isOpen = false }
            .font(size: TypographyScale.body)
            .foregroundColor(active ? theme.accentText : theme.primaryText)
            .background(active ? theme.accent : 0x0000_0000, cornerRadius: 5.0)
            .frame(height: 26.0)
    }

    @discardableResult
    pub static fun build(_ label: Str, options: Span<Str>, state: inout PickerState, theme: UITheme = UITheme.dark(), baseId: u32 = 3000) -> View {
        state.optionCount = options.count as u32
        let selIdx: usize = (state.selectedIndex as usize) < options.count ? (state.selectedIndex as usize) : 0
        var curText: Str = label
        if options.count > 0 { curText = options[selIdx] }
        VStack(spacing: 4.0, alignment: .fill) {
            HStack(spacing: 6.0, alignment: .center) {
                Button(curText, scale: 1.9, id: baseId) { state.isOpen = !state.isOpen }
                    .font(size: TypographyScale.body).foregroundColor(theme.primaryText).flex(1.0)
                Text(state.isOpen ? "▴" : "▾").font(size: TypographyScale.caption).foregroundColor(theme.secondaryText)
            }.padding(horizontal: 10.0, vertical: 0.0).frame(height: 28.0).background(theme.elevated, cornerRadius: 6.0).border(state.isOpen ? theme.accent : theme.cardBorder, width: state.isOpen ? 1.5 : 1.0)
            if state.isOpen && options.count > 0 {
                VStack(spacing: 2.0, alignment: .fill) {
                    for i in 0..options.count {
                        let ii = i as u32
                        Picker.buildOptionRow(options[i], idx: ii, active: ii == state.selectedIndex || ii == state.highlightedIndex, &state, theme: theme, id: baseId +% 1 +% ii)
                    }
                }.padding(4.0).background(theme.elevated, cornerRadius: 8.0).border(theme.cardBorder, width: 1.0).shadow(radius: 10.0)
            }
        }
    }
}

/// Filterable `ComboBox` matching options case-insensitively against a live UTF-8 query (`0` allocs).
pub struct ComboBox: Sendable {
    private static fun toLowerAscii(_ b: u8) -> u8 spec { effects no_alloc, no_recursion } { (b >= 'A' && b <= 'Z') ? (b +% 32) : b }
    private static fun strLenC(_ s: Str) -> usize spec { effects no_alloc, no_recursion, unsafe } {
        let p: *u8 = s
        var n: usize = 0
        while unsafe { p[n] } != 0 && n < 256 limit 256 { n +%= 1 }
        n
    }
    private static fun matchAt(_ p: *u8, at i: usize, _ query: Span<u8>) -> bool spec { effects no_alloc, no_recursion, unsafe } {
        for k in 0..query.count { if ComboBox.toLowerAscii(unsafe { p[(i +% k) as u64] }) != ComboBox.toLowerAscii(query[k]) { return false } }
        true
    }
    /// Case-insensitive substring matcher (`0` heap allocations, `no_recursion`).
    pub static fun matchesFilter(_ option: Str, query: Span<u8>) -> bool spec { effects no_alloc, no_recursion, unsafe } {
        if query.count == 0 { return true }
        let optLen: usize = ComboBox.strLenC(option)
        if query.count > optLen { return false }
        let p: *u8 = option
        for i in 0..(optLen -% query.count +% 1) { if ComboBox.matchAt(p, at: i, query) { return true } }
        false
    }
    @discardableResult
    pub static fun build(_ placeholder: Str, query: Span<u8>, options: Span<Str>, state: inout PickerState, theme: UITheme = UITheme.dark(), baseId: u32 = 3100) -> View {
        state.optionCount = options.count as u32
        VStack(spacing: 4.0, alignment: .fill) {
            HStack(spacing: 6.0, alignment: .center) {
                if query.count > 0 { TextBytes(query, count: query.count).font(size: TypographyScale.body).foregroundColor(theme.primaryText).flex(1.0) }
                else { Text(placeholder).font(size: TypographyScale.body).foregroundColor(theme.mutedText).flex(1.0) }
                Button(state.isOpen ? "▴" : "▾", scale: 1.6, id: baseId) { state.isOpen = !state.isOpen }.foregroundColor(theme.secondaryText)
            }.padding(horizontal: 10.0, vertical: 0.0).frame(height: 28.0).background(theme.surface, cornerRadius: 6.0).border(state.isOpen ? theme.accent : theme.cardBorder, width: 1.0)
            if state.isOpen {
                VStack(spacing: 2.0, alignment: .fill) {
                    for i in 0..options.count {
                        if !ComboBox.matchesFilter(options[i], query: query) { continue }
                        let ii = i as u32
                        Picker.buildOptionRow(options[i], idx: ii, active: ii == state.selectedIndex, &state, theme: theme, id: baseId +% 1 +% ii)
                    }
                }.padding(4.0).background(theme.elevated, cornerRadius: 8.0).border(theme.cardBorder, width: 1.0).shadow(radius: 10.0)
            }
        }
    }
}

/// Declarative item specification for `ContextMenu`.
pub struct MenuItemSpec: Equatable, Sendable {
    pub let title: Str
    pub let shortcut: Str
    pub let actionId: u32
    pub let disabled: bool
    pub let isSeparator: bool
    pub let isDestructive: bool

    pub static fun item(_ title: Str, shortcut: Str = "", actionId: u32 = 1, disabled: bool = false, isDestructive: bool = false) -> MenuItemSpec spec { effects no_alloc, no_recursion } {
        MenuItemSpec(title: title, shortcut: shortcut, actionId: actionId, disabled: disabled, isSeparator: false, isDestructive: isDestructive)
    }
    pub static fun separator() -> MenuItemSpec spec { effects no_alloc, no_recursion } {
        MenuItemSpec(title: "", shortcut: "", actionId: 0, disabled: true, isSeparator: true, isDestructive: false)
    }
}

/// Anchored right-click `ContextMenu` state.
pub struct ContextMenuState: Equatable, Sendable {
    pub var isOpen: bool
    pub var anchorX: f32
    pub var anchorY: f32
    pub var highlighted: u32
    pub var triggeredAction: u32

    pub static fun closed() -> ContextMenuState spec { effects no_alloc, no_recursion } { ContextMenuState(isOpen: false, anchorX: 0.0, anchorY: 0.0, highlighted: 0, triggeredAction: 0) }
    pub mutating fun open(x: f32, y: f32) spec { effects no_alloc, no_recursion } { self.isOpen = true
        self.anchorX = FloatMath.sanitize(x, fallback: 0.0)
        self.anchorY = FloatMath.sanitize(y, fallback: 0.0)
        self.highlighted = 0
        self.triggeredAction = 0 }
    pub mutating fun close() spec { effects no_alloc, no_recursion } { self.isOpen = false }
}

/// Anchored macOS right-click `ContextMenu` with shortcut badges, separators, and disabled/destructive items.
pub struct ContextMenu: Sendable {
    private static fun buildMenuRow(_ it: MenuItemSpec, state: inout ContextMenuState, theme: UITheme, id: u32) {
        if it.isSeparator { _ = Spacer().frame(height: 1.0).background(theme.separator, cornerRadius: 0.0)
            return }
        let act: u32 = it.actionId
        let ink: u32 = it.disabled ? theme.mutedText : (it.isDestructive ? theme.destructive : theme.primaryText)
        _ = HStack(spacing: 8.0, alignment: .center) {
            Button(it.title, scale: 1.8, id: id, disabled: it.disabled) { state.triggeredAction = act
                state.isOpen = false }.font(size: TypographyScale.body).foregroundColor(ink).flex(1.0)
            if unsafe { *(it.shortcut as *u8) } != 0 { KeyBadge(it.shortcut, theme: theme) }
        }.padding(horizontal: 8.0, vertical: 0.0).frame(height: 26.0)
    }

    @discardableResult
    pub static fun build(items: Span<MenuItemSpec>, state: inout ContextMenuState, theme: UITheme = UITheme.dark(), baseId: u32 = 3200) -> View {
        if !state.isOpen { return Spacer() }
        VStack(spacing: 2.0, alignment: .fill) {
            for i in 0..items.count { ContextMenu.buildMenuRow(items[i], &state, theme: theme, id: baseId +% (i as u32)) }
        }.padding(6.0).background(theme.elevated, cornerRadius: 10.0).border(theme.cardBorder, width: 1.0).shadow(radius: 14.0)
    }
}

/// Mutually exclusive `RadioGroup` with `16x16` circular indicators and `A11yRole.radioButton` emission.
pub struct RadioGroup: Sendable {
    @discardableResult
    pub static fun build(options: Span<Str>, selected: inout u32, theme: UITheme = UITheme.dark(), baseId: u32 = 3300) -> View {
        VStack(spacing: 6.0, alignment: .leading) {
            for i in 0..options.count {
                let ii = i as u32
                let active: bool = ii == selected
                HStack(spacing: 8.0, alignment: .center) {
                    ZStack(alignment: .center) {
                        Spacer().frame(width: 16.0, height: 16.0).background(active ? theme.accent : theme.surface, cornerRadius: 8.0).border(active ? theme.accent : theme.cardBorder, width: 1.5)
                        if active { Spacer().frame(width: 6.0, height: 6.0).background(theme.accentText, cornerRadius: 3.0) }
                    }.frame(width: 16.0, height: 16.0)
                    Button(options[i], scale: 1.8, id: baseId +% ii) { selected = ii }.font(size: TypographyScale.body).foregroundColor(theme.primaryText)
                }.frame(height: 24.0)
            }
        }
    }

    /// Publishes mutually exclusive `A11yRole.radioButton` nodes into `tree`.
    pub static fun pushA11y(_ tree: A11yTree, parentIdx: u32, parentId: u64, options: Span<Str>, selected: u32, originY: f32 = 0.0) {
        for i in 0..options.count {
            let ii = i as u32
            let st: A11yState = ii == selected ? A11yState.checked.union(A11yState.selected) : A11yState.none
            let nid: u64 = A11yTree.deriveNodeId(parentId: parentId, role: .radioButton, ordinal: ii)
            _ = tree.pushNode(nodeId: nid, parentIdx: parentIdx, role: .radioButton, state: st, actionTag: 3300 +% ii, bounds: Rect(x: 0.0, y: originY + (ii as f32) * 28.0, width: 200.0, height: 24.0), label: options[i])
        }
    }
}

/// Password `SecureTextField` rendering masked bullets (`*`) with zero plaintext exposure in A11y.
pub struct SecureTextField: Sendable {
    /// Writes masked bullet bytes (`*`, never plaintext) matching `buffer.length` into `out` and returns byte count.
    pub static fun maskedBytes(_ buffer: TextBuffer, out: inout Span<u8>) -> usize spec { effects no_alloc, no_recursion } {
        let len: usize = (buffer.length as usize) <= out.count ? (buffer.length as usize) : out.count
        for i in 0..len { out[i] = '*' }
        len
    }

    /// Builds a masked password field (`0` plaintext bytes stored in `UIScene` text arena).
    @discardableResult
    pub static fun build(_ placeholder: Str, buffer: TextBuffer, focused: bool = false, theme: UITheme = UITheme.dark(), id: u32 = 3400) -> View {
        var mask = Span<u8>(stack: 64)
        let n: usize = SecureTextField.maskedBytes(buffer, &mask)
        HStack(spacing: 6.0, alignment: .center) {
            if n > 0 { TextBytes(mask, count: n).font(size: TypographyScale.body).foregroundColor(theme.primaryText).flex(1.0) }
            else { Text(placeholder).font(size: TypographyScale.body).foregroundColor(theme.mutedText).flex(1.0) }
            Text("LOCK").font(size: TypographyScale.caption).foregroundColor(theme.mutedText)
        }.padding(horizontal: 10.0, vertical: 0.0).frame(height: 28.0).background(theme.surface, cornerRadius: 6.0).border(focused ? theme.accent : theme.cardBorder, width: focused ? 2.0 : 1.0)
    }

    /// Emits `A11yRole.textField` with `A11yState.secureText` and empty value (zero plaintext exposure!).
    @discardableResult
    pub static fun pushA11y(_ tree: A11yTree, parentIdx: u32, nodeId: u64, label: Str, bounds: Rect, focused: bool = false) -> u32 {
        tree.pushNode(nodeId: nodeId, parentIdx: parentIdx, role: .textField, state: focused ? A11yState.secureText.union(A11yState.focused) : A11yState.secureText, actionTag: 3400, bounds: bounds, label: label, value: "")
    }
}

/// Validated numeric input state with `[minVal, maxVal]` clamping and `Up`/`Down` stepping.
pub struct NumericFieldState: Equatable, Sendable {
    pub var value: f64
    pub let minVal: f64
    pub let maxVal: f64
    pub let step: f64
    pub let decimals: u32

    pub static fun make(value: f64 = 0.0, minVal: f64 = 0.0, maxVal: f64 = 100.0, step: f64 = 1.0, decimals: u32 = 1) -> NumericFieldState spec { effects no_alloc, no_recursion } {
        let lo: f64 = (minVal == minVal) ? minVal : 0.0
        let hiRaw: f64 = (maxVal == maxVal) ? maxVal : (lo + 100.0)
        let hi: f64 = hiRaw >= lo ? hiRaw : lo
        let st: f64 = (step == step && step > 0.0) ? step : 1.0
        let v0: f64 = (value == value) ? value : lo
        NumericFieldState(value: v0 < lo ? lo : (v0 > hi ? hi : v0), minVal: lo, maxVal: hi, step: st, decimals: decimals > 6 ? 6 : decimals)
    }
    pub mutating fun setValue(_ v: f64) spec { effects no_alloc, no_recursion } { if v == v { self.value = v < self.minVal ? self.minVal : (v > self.maxVal ? self.maxVal : v) } }
    pub mutating fun stepUp() spec { effects no_alloc, no_recursion } { let nxt: f64 = self.value + self.step
        self.setValue(nxt) }
    pub mutating fun stepDown() spec { effects no_alloc, no_recursion } { let nxt: f64 = self.value - self.step
        self.setValue(nxt) }
    pub mutating fun handleKey(keyCode: u32) -> bool spec { effects no_alloc, no_recursion } {
        if keyCode == KeyCode.arrowUp { self.stepUp()
            return true }
        if keyCode == KeyCode.arrowDown { self.stepDown()
            return true }
        false
    }
    private static fun parseUnsignedDec(_ bytes: Span<u8>, start: usize, outVal: inout Span<f64>) -> bool spec { effects no_alloc, no_recursion; requires outVal.count >= 1 } {
        var intPart: f64 = 0.0
        var fracPart: f64 = 0.0
        var fracDiv: f64 = 1.0
        var inFrac = false
        var digits: u32 = 0
        var i: usize = start
        while i < bytes.count limit 32 {
            let b: u8 = bytes[i]
            if b == '.' { if inFrac { return false }
                inFrac = true }
            else if b >= '0' && b <= '9' { digits +%= 1
                let d = (b -% '0') as f64
                if !inFrac { intPart = intPart * 10.0 + d }
                else { fracDiv = fracDiv * 10.0
                    fracPart = fracPart + d / fracDiv } }
            else { return false }
            i +%= 1
        }
        outVal[0] = intPart + fracPart
        digits > 0
    }
    /// Parses signed integer/decimal ASCII bytes into `[minVal, maxVal]` (`false` on malformed input).
    pub mutating fun parseAndApply(_ bytes: Span<u8>) -> bool spec { effects no_alloc, no_recursion } {
        if bytes.count == 0 || bytes.count > 32 { return false }
        let neg: bool = bytes[0] == '-'
        let start: usize = (neg || bytes[0] == '+') ? 1 : 0
        if start >= bytes.count { return false }
        var mag = Span<f64>(stack: 1)
        if !NumericFieldState.parseUnsignedDec(bytes, start: start, &mag) { return false }
        self.setValue(neg ? -mag[0] : mag[0])
        true
    }
}

/// Validated `NumericField` with crisp `-`/`+` step buttons and formatted numeric readout.
pub struct NumericField: Sendable {
    @discardableResult
    pub static fun build(_ label: Str, state: inout NumericFieldState, theme: UITheme = UITheme.dark(), baseId: u32 = 3500) -> View {
        var buf = Span<u8>(stack: 32)
        let n: usize = StringFmt.formatFixed(state.value, decimals: state.decimals, &buf)
        HStack(spacing: 8.0, alignment: .center) {
            Text(label).font(size: TypographyScale.body).foregroundColor(theme.secondaryText)
            Spacer()
            Button("-", scale: 1.8, id: baseId) { state.stepDown() }.frame(width: 24.0, height: 24.0).foregroundColor(theme.primaryText).background(theme.elevated, cornerRadius: 5.0).border(theme.cardBorder, width: 1.0)
            TextBytes(buf, count: n).font(size: TypographyScale.body).foregroundColor(theme.primaryText).padding(horizontal: 6.0, vertical: 0.0)
            Button("+", scale: 1.8, id: baseId +% 1) { state.stepUp() }.frame(width: 24.0, height: 24.0).foregroundColor(theme.primaryText).background(theme.elevated, cornerRadius: 5.0).border(theme.cardBorder, width: 1.0)
        }.padding(horizontal: 8.0, vertical: 2.0).frame(height: 30.0).background(theme.surface, cornerRadius: 6.0).border(theme.cardBorder, width: 1.0)
    }
}

/// Tactile `ColorSwatch` with active selection ring and live WCAG 2.2 + APCA contrast badge.
pub struct ColorSwatch: Sendable {
    pub static fun contrastReport(swatchRGBA: u32, againstRGBA: u32) -> ContrastReport spec { effects no_alloc, no_recursion } {
        APCAContrast.report(text: SRGBColor.fromRGBA(swatchRGBA), background: SRGBColor.fromRGBA(againstRGBA))
    }
    pub static fun tierLabel(_ tier: u32) -> Str spec { effects no_alloc, no_recursion } {
        switch tier { case 3 { "AAA" } case 2 { "AA" } case 1 { "AA-L" } default { "FAIL" } }
    }
    @discardableResult
    pub static fun build(rgba: u32, selected: bool, theme: UITheme = UITheme.dark(), id: u32 = 3600, _ onSelect: () -> void) -> View {
        let rep: ContrastReport = ColorSwatch.contrastReport(swatchRGBA: rgba, againstRGBA: theme.surface)
        HStack(spacing: 6.0, alignment: .center) {
            Button("", scale: 1.0, id: id) { onSelect() }.frame(width: 28.0, height: 28.0).background(rgba, cornerRadius: 7.0).border(selected ? theme.accent : theme.cardBorder, width: selected ? 2.5 : 1.0)
            Text(ColorSwatch.tierLabel(rep.tier)).font(size: TypographyScale.caption).foregroundColor(rep.tier >= 2 ? theme.success : theme.warning)
        }
    }
}

suite "Pickers, ContextMenu, RadioGroup, SecureTextField, NumericField & ColorSwatch" {
    test "keyboard Picker, ComboBox filter, NumericField clamp, SecureTextField mask & ColorSwatch WCAG" {
        var ps: PickerState = PickerState.make(optionCount: 3, selectedIndex: 0)
        expect(ps.handleKey(keyCode: KeyCode.arrowDown) && ps.isOpen && ps.highlightedIndex == 1 && ps.handleKey(keyCode: KeyCode.returnKey) && !ps.isOpen && ps.selectedIndex == 1)
        expect(ComboBox.matchesFilter("Apple Silicon", query: b"sili") && !ComboBox.matchesFilter("Apple Silicon", query: b"x86"))
        var nf: NumericFieldState = NumericFieldState.make(value: 10.0, minVal: 0.0, maxVal: 20.0, step: 2.5)
        expect(nf.handleKey(keyCode: KeyCode.arrowUp) && nf.value == 12.5 && nf.parseAndApply(b"999.0") && nf.value == 20.0 && !nf.parseAndApply(b"12.3.4"))
        let buf = TextBuffer(capacity: 32)
        defer { buf.release() }
        _ = buf.handleMacKey(keyCode: 0, modifiers: 0)
        _ = buf.handleMacKey(keyCode: 1, modifiers: 0)
        var masked = Span<u8>(stack: 16)
        expect(SecureTextField.maskedBytes(buf, &masked) == 2 && masked[0] == '*' && masked[1] == '*')
        let rep: ContrastReport = ColorSwatch.contrastReport(swatchRGBA: 0xFFFF_FFFF, againstRGBA: 0x1C1C_1EFF)
        expect(rep.tier == 3 && rep.wcagRatio > 15.0)
    }
}
