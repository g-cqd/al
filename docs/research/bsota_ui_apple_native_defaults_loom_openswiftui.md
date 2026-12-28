# BSOTA-57 (`t1028`): Apple-Native Default UI Framework & Components for `al.std.ui` (Benchmarking Telegram Loom, OpenSwiftUI & Apple macOS 26 HIG)

> **Status:** `t1028` Complete (`4p-bSOTA` UI Architecture, Visual-Metrics Benchmark & Zero-Alias Default-Style Study)
> **Primary External Sources Fetched & Verified Live:**
> 1. **Telegram Loom** (`github.com/TelegramMessenger/Loom` — MIT-licensed declarative UI engine powering Telegram for macOS, Linux & Windows: `README.md`, `docs/architecture.md`, `docs/performance.md`, `Sources/LoomCompiler/Docs/{theme,controls}.md`, `Sources/LoomGlassHosting/Mac/HostedGlass.swift`)
> 2. **OpenSwiftUI & OpenAttributeGraph** (`github.com/OpenSwiftUIProject/OpenSwiftUI` — audited against SwiftUI 6.5.4: `BorderedButtonSpecs.swift`, `BorderedButtonStyle_CarMac.swift`, `DefaultButtonStyle.swift`, `Layout/`, & `OpenAttributeGraph`)
> 3. **Apple macOS 26 Human Interface Guidelines** (`design/human-interface-guidelines/{buttons,toggles,materials,sidebars,lists-and-tables}`)
> **Companion Studies:** `BSOTA-52A` (`t980`, Chromeless Apple Materials & Traffic Lights/"Being Shared" Capsule), `BSOTA-53` (`t984`, `@UIBuilder`, `AutoScroll`, `ResponsiveGrid`, Dieter Rams × Apple × Teenage Engineering).

---

## Executive Summary

Auditing **`al/std/ui/` (`33` files, `9,106` LOC)** directly against **Telegram Loom**, **OpenSwiftUI 6.5.4**, and **Apple macOS 26 HIG** reveals **why `al` apps do not yet look unmistakably native Apple out of the box** — and how a small, disciplined set of default-style and architectural upgrades fixes it permanently without adding Java/web bloat:

1. **Non-Apple Default Control Visuals (`std/ui/controls/{components,controls}.al`):**
   - `Toggle` (`components.al:179`) currently draws a chunky **`60×30` pill containing literal `"ON"` / `"OFF"` text** instead of Apple's iconic **`38×22` / `44×24` sliding capsule switch with a circular white thumb** (and spring/drag interaction like Loom's `Toggle`)!
   - `Button` defaults to `15 pt` text, `14×10` padding, and `12 pt` radius (`PrimaryButton` / `SecondaryButton` / `DestructiveButton` — 3 separate functions instead of ONE `Button` + `.buttonStyle(.borderedProminent | .bordered | .borderless | .glass)` + `ButtonRole.destructive`!).
   - `SliderBar` (`components.al:218`) is not even a draggable slider — it is a static `10 pt` bar with `−` / `+` buttons!
   - `ProgressBar` is a bulky `10 pt` bar instead of Apple/Loom's crisp **`6 pt`** track.
   - `SidebarItem` lacks leading **SF Symbols** (`Label("Smart Care", systemImage: "sparkles")`), lacks `0.5–1 pt` Apple inset-grouped `Form` / `Section` rows (`LabeledContent`), and lacks native-style `SegmentedControl` (sliding selection pill) & `SearchField`!
2. **Missing Context-Aware Style Inheritance (OpenSwiftUI's Secret Weapon):**
   - In OpenSwiftUI (`BorderedButtonStyle_CarMac.swift`), writing `Button("Refresh") { ... }` inside a **Toolbar** automatically renders as a borderless/glass toolbar button; inside a **Form/Card** it renders as a bordered macOS push button; with `.keyboardShortcut(.defaultAction)` it renders bold & accent-prominent — all driven by `EnvironmentValues` (`controlSize`, `buttonStyle`, `toggleStyle`, `listStyle`, `tint`, `isEnabled`) without repeating style props!
3. **Typography & Semantic Palette Still Tuned for iOS/Web, Not macOS 26:**
   - Apple macOS HIG and Telegram Loom (`theme.md`) both anchor body copy at **`13 pt` Regular** (not `15–16 pt`), headlines at **`15 pt` Semibold**, titles at **`20 pt` Semibold**, captions at **`11 pt`**, with macOS neutral dark surfaces (`#1C1C1E` / `#242426` / `#2C2C2E`, separator `#3A3A3C`) and crisp light surfaces (`#FFFFFF` / `#F4F4F5`, separator `#E3E3E8`).
4. **High-Leverage Engine Ideas Borrowed Directly from Telegram Loom & OpenAttributeGraph:**
   - **Minimal Generic Element-Kind Ratchet (Loom):** Keep `UINodeKind` strictly minimal (`<= 12` primitives: shapes, text, image/SF Symbol, stacks, grid, scroll, controls); build every higher-level Apple component (`Form`, `LabeledContent`, `Switch`, `SegmentedControl`, `SidebarItem`, `MetricCard`, `Sheet`) cleanly in pure-`al` on top!
   - **Relayout Boundaries & 0-Relayout Theme/Color Switches (Loom `docs/performance.md`):** A ticking value/badge re-measures under its cached proposal; if size is unchanged, siblings are never visited; dark/light/tint color swaps recolor without re-layout!
   - **Single-Pass Apple Silicon Tile-Memory Glass (`[[color(0)]]`)** for in-canvas toolbar/segmented glass pills (`LoomGlassSetup`), paired with native `NSGlassEffectView` / `NSVisualEffectView` for the chromeless window surface (`BSOTA-52A`).
   - **NSScrollView-Exact Rubber-Band (`0.075`) & Quartic Momentum Glide** inside `SmoothScrollAxis` (`AutoScroll`).

---

## Pass 1 — Primary External Benchmarks: OpenSwiftUI, Telegram Loom & Apple macOS 26 HIG

### 1.1 Exact Apple macOS 26 Default Metrics Table (Synthesized from OpenSwiftUI `BorderedButtonSpecs.swift`, Telegram Loom `theme.md`/`controls.md`, & Apple HIG)

| Dimension / Control | Apple macOS 26 HIG / OpenSwiftUI 6.5.4 / Telegram Loom | Current `al/std/ui/` (`components.al` / `controls.al`) | Exact Gap to Close |
|---|---|---|---|
| **macOS Type Scale (`FontStyle`)** | `largeTitle 26B`, `title 20SB`, `title2 17SB`, `headline 15SB`, **`body 13R`**, `callout 12R`, `subheadline 12R`, `caption 11R`, `footnote 10R` | Arbitrary inline `12..32 pt` literals; no `.font(.body)` / `.font(.headline)` semantic scale | Add `TextStyle` enum (`largeTitle`..`footnote`) + `.font(.body)` reading macOS-native sizes & weights! |
| **Semantic Palette (Dark / Light)** | Dark: `bg #1C1C1E`, `card #242426`, `surface #2C2C2E`, `sep #3A3A3C`, `track #3A3A3C`, `text #FFFFFF`, `secondary #8E8E93`; Light: `bg #FFFFFF`, `grouped #F4F4F5`, `sep #E3E3E8`, `track #E5E5EA` | Dark-only custom navy-slate (`#111520` / `#1D2434`); light mode secondary | Anchor `AppleTheme.dark()` & `AppleTheme.light()` on Apple's exact neutral graphite/white surfaces (with chromeless Apple Material transparency from `BSOTA-52A` and TE Signal Orange `#FF6B1A` for armed/caution states!) |
| **`ControlSize` (OpenSwiftUI `BorderedButtonSpecs.swift`)** | `.mini`/`.small`: `10×5` pad, `11–12pt`; **`.regular`**: **`12×7` pad, `13pt`, `28pt` height**; `.large`: `20×15` pad, `36pt` height + Dynamic Type scaling | Hardcoded `14×10` pad, `15pt`, `34–38pt` height everywhere | Add `ControlSize` (`.mini`, `.small`, `.regular`, `.large`) in `UIContext` + `.controlSize(...)` modifier! |
| **`Button` & `ButtonStyle`** | One `Button` + `.buttonStyle(.automatic \| .bordered \| .borderedProminent \| .borderless \| .plain \| .glass)` + `ButtonRole.destructive`; `6–8 pt` radius (capsule in glass toolbars); `0.5` opacity disabled; **context-aware** (toolbar vs form!) | 3 separate functions (`PrimaryButton`, `SecondaryButton`, `DestructiveButton`), `12pt` radius, no `ButtonStyle` or toolbar context | Unify into ONE **`Button`** reading `UIContext.buttonStyle`, `controlSize`, `tint`, `inToolbar`, and `role`! |
| **`Toggle` (Switch)** | **Sliding capsule `38×22` (macOS compact) or `44×24` (Loom/iOS)** with circular white thumb (`18–20pt`), `2pt` inset, spring slide + pointer drag snap + optional checkbox `.toggleStyle(.checkbox)` | `60×30` box with text `"ON"` / `"OFF"` (`components.al:179`)! | Replace with true **Apple sliding-thumb `Toggle`** (`40×22` `.regular`, circular white knob, smooth spring + drag, `.switch` & `.checkbox` styles)! |
| **`SegmentedControl` (`Picker` `.segmented`)** | Track platter (`24 / 28 / 36 pt` per `ControlSize` / Loom `glassSize`), **`2–3 pt` inner inset**, sliding elevated pill with hairline rim, `13 pt` medium labels, optional SF Symbol icons | Separate `TabButton` tiles with `10pt` gaps (no unified track, no sliding pill!) | Add **`SegmentedControl`** with unified rounded track, `2.5 pt` inset, and spring-animated sliding selection thumb! |
| **`Slider`** | `4 pt` rounded track, accent fill on leading side, draggable **`18–20 pt` circular white thumb** with crisp hairline border + subtle shadow, arrow-key stepping | Non-draggable `ProgressBar` with `−` / `+` buttons (`components.al:218`)! | Upgrade `Slider` to real **pointer-drag + click-to-seek + arrow-key circular-thumb slider**! |
| **`ProgressView`** | **`6 pt` tall** capsule track (determinate) + **12-fin `16–20 pt` `Spinner`** (indeterminate) | `10 pt` tall bar; no `Spinner` | Slim `ProgressView` default to `6 pt` + add GPU-drawn 12-fin `Spinner`! |
| **`Form` / `Section` / `LabeledContent`** | Grouped inset rounded container (`10–12 pt` radius), **`16 pt` leading/trailing padding**, `10–12 pt` row vertical padding, **`0.5–1 pt` inset hairline dividers** between rows, aligned leading label + trailing value/control | `Section` adds `14pt` uniform padding + `12pt` shadow; no `Form` or auto-inserted inset `Divider`s or `LabeledContent` | Add Apple-native **`Form`**, **`Section`**, **`LabeledContent`**, and automatic inset hairline row dividers! |
| **`Label` + `SidebarItem`** | Leading **`16 pt` SF Symbol** (`8 pt` gap) + `13 pt` label + optional trailing count pill; `28–30 pt` row height; `6–8 pt` selection radius; translucent highlight over live Apple Material sidebar | `SidebarItem` has text + count only (no SF Symbol icon!); opaque `theme.surface` sidebar background | Add **`Label(title, systemImage:)`** & upgrade `SidebarItem` (`28–30 pt`, SF Symbol, translucent sidebar over live Apple Material)! |
| **`SearchField` & `TextField`** | `28–30 pt` tall rounded field (`6–8 pt` radius), leading magnifier SF Symbol, trailing clear `xmark.circle.fill`, Escape-to-clear, crisp accent focus ring | `TextField` exists (`std/ui/controls/text_field.al`) but no `SearchField` chrome or focus ring | Add **`SearchField`** wrapping `TextField` with magnifier, clear button, Escape-to-clear, and Apple focus ring! |

### 1.2 Four Architectural Gems Adopted Directly from Telegram Loom & OpenSwiftUI

1. **Loom's Element-Kind Ratchet (`Tests/Fixtures/element-kinds.json`):** Never bloat `UINodeKind` with product-specific widgets (no `UINodeKind.keystoneCard` or `UINodeKind.virusScanner`). Keep `UINodeKind` frozen at **~12 generic primitives** (`stack`, `grid`, `scroll`, `text`, `symbol`, `shape`, `button`, `textField`, `slider`, `canvas`). Every Apple control (`Toggle`, `SegmentedControl`, `Form`, `LabeledContent`, `SidebarItem`, `SearchField`, `Sheet`, `Popover`) composes purely from those 12 primitives!
2. **OpenSwiftUI's Environment & Style Resolution (`EnvironmentValues` + `ControlSize`):** Store a tiny `48`-byte stack-copied `UIStyleEnv` inside thread-local `UIContext` (`controlSize`, `buttonStyle`, `toggleStyle`, `listStyle`, `tint`, `isEnabled`, `inToolbar`, `inForm`, `colorScheme`, `reduceTransparency`, `reduceMotion`, `titlebarSafeArea`). Modifiers like `.controlSize(.small)`, `.buttonStyle(.borderedProminent)`, `.tint(.orange)`, `.disabled(!valid)` push/pop `UIStyleEnv` with **`0` heap allocations**!
3. **OpenAttributeGraph / Loom Relayout Boundaries & 0-Relayout Recolor:**
   - Cache each subtree's `(proposedW, proposedH, stateHash) -> (measuredW, measuredH)` inside `UIScene` (fixed flat array, `0` heap allocs!). When only a numeric badge or hover state changes without altering size, **skip sibling relayout completely**!
   - When only `colorScheme` or `tint` changes (fonts unchanged), repaint DisplayList directly without running layout!
4. **Loom's `.busy(cond)` State & Accessibility Polish:** Add `.busy(bool)` alongside `.disabled(bool)` — drops pointer/keyboard activation and notifies VoiceOver `"Loading"` / `"Done"` *without* washing out the control's visual contrast during async scans!

---

## Pass 2 — Zero-Alias Apple-Native Component & Modifier Surface (`al.std.ui`)

### 2.1 Strict Zero-Alias API Surface (Inheriting Apple Style Automatically!)

Eliminate redundant aliases (`PrimaryButton` / `SecondaryButton` / `DestructiveButton` / `TabButton` / `SliderBar` / `KeyValueRow`) in favor of **ONE canonical Apple-idiomatic name per concept**:

```al
// 1. Canonical Apple Typography & Control Sizing (Zero Magic Pixel Numbers!):
Text("System Health").font(.headline)                  // 15pt Semibold SF Pro
Text("16.0 GB").font(.title).monospaced()              // 20pt Semibold SF Mono tabular!
Label("Smart Care", systemImage: "sparkles")           // 16pt SF Symbol + 8pt gap + 13pt label

// 2. ONE Context-Aware Button (automatically adopts macOS push / toolbar / glass style!):
Button("Run Scan", systemImage: "play.fill") { runScan() }
    .buttonStyle(.borderedProminent)                   // Accent fill + automatic WCAG inkOn()
    .controlSize(.regular)                             // 12x7 pad, 28pt height, 7pt radius
Button("Delete", role: .destructive) { remove() }      // Automatic red destructive treatment

// 3. Real Apple Sliding-Thumb Toggle & Draggable Slider:
Toggle("PF Stealth Mode", isOn: &stealth)              // 40x22 sliding capsule + circular white thumb!
Toggle("Dry-Run Only", isOn: &dryRun).toggleStyle(.checkbox)
Slider(value: &limitMbps, in: 1.0..1000.0, step: 10.0) // 4pt track + draggable 18pt white thumb!
SegmentedControl(selection: &secTab, titles: ["Posture", "PF", "Net", "Persist", "ClamAV", "Vault"])

// 4. Apple Inset-Grouped Form & LabeledContent (automatic 0.5pt inset hairlines!):
Form {
    Section("FIREWALL & NETWORK", footer: "Isolated in com.apple/260.Keystone with 30s safety rollback.") {
        LabeledContent("PF Anchor", value: "com.apple/260.Keystone").monospaced()
        Toggle("Public Wi-Fi Stealth", isOn: &stealth)
        Toggle("Auto Hotspot Saver", isOn: &hotspot)
    }
}

// 5. Full Chromeless Apple Material Split-View App (30 lines -> flagship native macOS app!):
WindowGroup("Keystone")
    .defaultSize(width: 1120.0, height: 740.0)
    .windowChrome(.chromeless)                         // Zero titlebar chrome, traffic lights + "Being Shared" safe area!
    .windowMaterial(.automatic)                        // macOS 26 Liquid Glass -> macOS 15 Apple Material -> Reduce Transparency Solid
    .run {
        NavigationSplitView {
            SidebarList {
                SidebarItem("Smart Care", systemImage: "sparkles", selected: ws == 0) { ws = 0 }
                SidebarItem("Storage", systemImage: "internaldrive", badge: "4.2 GB", selected: ws == 1) { ws = 1 }
                SidebarItem("Security", systemImage: "shield.lefthalf.filled", selected: ws == 5) { ws = 5 }
            }
        } detail: {
            Toolbar("Security & Firewall", subtitle: "Zero-shell native defense") {
                SearchField("Filter rules...", text: &query).frame(width: 190.0)
                Button("Scan", systemImage: "arrow.clockwise") { scan() }
                    .buttonStyle(.borderedProminent)
            }
            ContentPane {                              // Automatic AutoScroll + ResponsiveGrid on live resize!
                Form { ... }
            }
        }
    }
```

### 2.2 Unifying Apple Native Defaults + Dieter Rams × Teenage Engineering Craft
There is **zero tension** between "inherits Apple style by default" and "Dieter Rams × Apple × Teenage Engineering":
- **Apple macOS 26 owns the chassis, ergonomics, and familiarity:** exact `13 pt` body / `28 pt` controls / `40×22` switch / `6 pt` progress / `Form` inset-grouped rows / `SidebarItem` SF Symbols / chromeless `NSGlassEffectView` & `NSVisualEffectView` / traffic lights + "Being Shared" capsule clearance / VoiceOver & Full Keyboard Access.
- **Dieter Rams owns the discipline:** strict `4/8 pt` grid, zero decorative drop-shadow soup, crisp `1 px` specular hairlines, honest layout alignment.
- **Teenage Engineering owns the instrumentation:** `.monospaced()` tabular `SF Mono` readouts for live telemetry/bytes/PIDs, `6 pt` LED status dots (`LedPill`), and Signal Orange `#FF6B1A` strictly reserved for *Live/Armed/Caution* state!

---

## Pass 3 — Adversarial Self-Critique (`CH-U1` through `CH-U5`)

| ID | Risk / Failure Mode | Structural Mitigation |
|---|---|---|
| **CH-U1** | **Glass-on-Glass Muddy Legibility (Apple HIG Anti-Pattern):** Putting `.buttonStyle(.glass)` or transparent cards on top of a full-window `NSGlassEffectView` washes out contrast and violates macOS 26 HIG. | Enforce Apple HIG layering in `AppleTheme`: the **sidebar** exposes live window glass directly; the **main content canvas** renders a translucent semantic veil (`>= 78%` opacity, `100%` under Reduce Transparency); `.glass` controls are used for **floating toolbars / segmented platters / overlays** above scrolled content, never stacked glass-on-glass! |
| **CH-U2** | **Duplicate Component Bloat (`PrimaryButton` vs `Button` + `.buttonStyle`):** Keeping both old `PrimaryButton`/`SliderBar`/`TabButton` AND new Apple-native `Button`/`Slider`/`SegmentedControl` violates `al`'s strict zero-alias rule. | Replace the old wrappers cleanly (zero dual APIs!), migrating `examples/` and `Keystone` in the same wave so there is ONE canonical Apple-native component per concept. |
| **CH-U3** | **Hit Target Too Small for Accessibility on `.mini`/`.small` Controls:** A `22 pt` macOS switch or `18 pt` slider thumb is tight for pointer/motor accessibility. | Keep the **visual** chrome at exact Apple macOS metrics (`40×22` switch, `18 pt` thumb) while expanding the **interactive hit box** vertically to `>= 28–32 pt` (matching AppKit/Loom's padded hit area!). |
| **CH-U4** | **Full-Tree Relayout Jitter on 120 Hz Typing/Hover:** Re-running layout when a user hovers a button or updates a live MiB counter wastes CPU. | Implement Loom-style **paint-only invalidation** (hover/press/color changes skip layout completely) + **relayout boundaries** on fixed-height rows and `LabeledContent`! |
| **CH-U5** | **Cross-Platform Portability (macOS vs Linux/Windows):** Hardcoding AppKit views for every control breaks portability (the exact lesson Loom's README warns against: *"One implementation for every platform"*). | Follow Loom's exact architecture: **100% of layout, control state machines, switch/slider/segmented/scroll physics, and Metal/GPU rendering live once in `al.std.ui`**; only the thin window surface (`NSGlassEffectView`/`NSVisualEffectView`), `TitlebarSafeArea`, `StatusBarItem`, IME/clipboard, and VoiceOver bridge touch AppKit! |

---

## Pass 4 — Concrete 3-Wave Implementation Plan (Waves 77–79) & 5 Crisp User Decision Questions

### 4.1 Concrete Rollout Roadmap (`<= 420` LOC/file, `proven mod`, `0` Leaks)

| Wave | Scope | Exact Target Files | Verification Gate |
|---|---|---|---|
| **Wave 77** | **Apple Theme, Typography Scale & Environment Inheritance** | `std/ui/core/theme.al` (`AppleTheme.dark()` / `.light()` exact macOS 26 neutral palette + `TextStyle` scale `10..26 pt` + `ControlSize` metrics), `std/ui/dsl/ui_builder.al` (`UIStyleEnv`: `controlSize`, `buttonStyle`, `toggleStyle`, `tint`, `isEnabled`, `inToolbar`, `inForm`, `busy`) | Static WCAG AA/AAA `proof` on every light & dark `(fg, bg)` pair; `0` heap allocs |
| **Wave 78** | **Apple-Native Default Controls (Zero-Alias Overhaul)** | `std/ui/controls/{components,controls,craft_kit}.al`: (1) ONE context-aware `Button` + `ButtonStyle` + `ButtonRole`; (2) true sliding-thumb `40×22` `Toggle` + `.checkbox`; (3) real draggable `Slider` with `18 pt` thumb; (4) `SegmentedControl` with sliding selection pill; (5) `Label(title, systemImage:)`; (6) `Form` + `Section` + `LabeledContent` with automatic inset `0.5–1 pt` dividers; (7) `SearchField` + `6 pt` `ProgressView` + 12-fin `Spinner` | Interactive hit-test, drag, keyboard Tab/Space/Arrow, VoiceOver `A11yTree`, & `al test --sanitize=all` (`0` leaks) |
| **Wave 79** | **Loom-Grade Performance Fast Paths & Keystone 2.0 Showcase** | `std/ui/core/{engine,paint,layout}.al`: paint-only hover/color-switch fast path (skip layout!), relayout boundary caching, `NSScrollView`-faithful `0.075` rubber-band + quartic momentum in `AutoScroll`, `.busy(bool)` support; cut `Keystone 2.0` & `examples/ui_workspace_app.al` over to 100% Apple-native defaults! | `< 0.5 ms` frame build at `120 Hz`, `0.0%` idle CPU, live visual verification in both Dark & Light mode + Glass/Material/Solid! |

---

### 4.2 5 Crisp User Decision Questions (Ready for `question` Tool)

1. **Default Light vs. Dark Appearance:** Should `al.std.ui` default to **`.system` (automatically following macOS Light / Dark Mode live via AppKit appearance notification, with exact Apple `#FFFFFF/#F4F4F5` Light and `#1C1C1E/#242426` Dark tokens — recommended!)**, or default to Dark Mode first?
2. **Default Accent Color:** Should `al.std.ui` inherit the **user's live macOS System Accent Color (`NSColor.controlAccentColor`)** automatically (recommended — makes every `al` app feel 100% native to the user's Mac!), while keeping TE Signal Orange `#FF6B1A` for armed/caution states?
3. **Zero-Alias Control Cleanup:** Confirm replacing `PrimaryButton` / `SecondaryButton` / `DestructiveButton` / `TabButton` / `SliderBar` / `KeyValueRow` cleanly with Apple-native **`Button` (+ `.buttonStyle` / `role:`)**, **`SegmentedControl`**, **`Slider`**, and **`LabeledContent`** (migrating `examples/` and `Keystone` in Wave 78 — recommended under zero-alias discipline)?
4. **Control Rendering Strategy (GPU-Native vs. AppKit `NSControl` Hosting):** Follow **Telegram Loom's core rule** — render buttons, sliding switches, sliders, segmented pills, progress bars, and `Form`s natively in our 120 Hz Metal engine (cross-platform, zero-jitter inside `AutoScroll`, sub-millisecond!) while reserving AppKit for **chromeless Apple Materials (`NSGlassEffectView`/`NSVisualEffectView`), traffic lights / "Being Shared" capsule, native menus, `StatusBarItem`, IME text input, and VoiceOver `NSAccessibility`** (recommended!), or embed `NSButton`/`NSSwitch` AppKit subviews?
5. **macOS `ControlSize` Default:** Use Apple's exact macOS desktop default **`ControlSize.regular` (`13 pt` body, `28 pt` buttons, `40×22` switch, `28–30 pt` sidebar rows — crisp, information-dense like Finder/System Settings/Telegram macOS — recommended)**, or slightly airier `14 pt` / `32 pt` sizing?
