# Platform Kits (AppKit, UIKit, NSKit) & SwiftUI-like DSL — 4-Pass Evidence-First Research

> **Status:** Living joint research foundation (`thread-8` UI/Platform Kits + `thread-4` Compiler/Language Surface S1–S5).
> Every platform claim below is verified against Apple Developer Documentation (`apple-docs` MCP), macOS 27.2 SDK / runtime behavior, and observed `stdlib/ui` modules.

---

## Pass 1 — Current State & Gaps Observed in `stdlib/ui`

**OBSERVED in `stdlib/ui/` (verified at `693b145`):**
- Raw Objective-C message sends (`ObjC.msg*` / `ObjC.void*` / `ObjC.cls`) are concentrated in 5 low-level bridge files:
  - `stdlib/ui/appkit_events.al` (10 calls) — strict `[event window] == nsWindow` + `NSMouseExited` + trackpad/scroll phase translation.
  - `stdlib/ui/window.al` (56 calls) — Metal `CAMetalLayer`, `presentsWithTransaction`, `NSScreen.maximumFramesPerSecond`, live resize delegate.
  - `stdlib/ui/cpu_window.al` (34 calls) — CoreGraphics `CGBitmapContext` → `CGImage` → `CALayer.setContents:` (zero Metal linked).
  - `stdlib/ui/window_backdrop.al` (27 calls) — `NSVisualEffectView`, macOS 26 `NSGlassEffectView`, `CGSSetWindowBackgroundBlurRadius`.
  - `stdlib/ui/metal_renderer.al` (100 calls) — `MTLDevice` / `MTLRenderPipelineState` / `MTLCaptureScope` / 4-bin R8 atlas upload.
- **Prior DX gaps:**
  1. Platform constants (`NSWindow.StyleMask`, `NSVisualEffectView.Material`, `UIBlurEffect.Style`, `NSCursor`, `NSHapticFeedbackManager`) were untyped integers or inline selector strings rather than exhaustive, strongly typed `al` enums.
  2. Accessibility traits (`NSWorkspace.accessibilityDisplayShouldReduceMotion`, `ReduceTransparency`, `IncreaseContrast`, `DifferentiateWithoutColor`) were not yet plumbed into a unified `UIEnvironment` snapshot.
  3. Scene & window construction required assembling `WindowSpec` structs with raw `u32` backend/material codes rather than a fluent SwiftUI-like `WindowGroup` builder.
  4. Native view escape-hatch interop (`NSViewRepresentable` / `UIViewRepresentable`) had no strongly-typed descriptor in the DSL.

---

## Pass 2 — Apple Platform Convergence Matrix (AppKit × UIKit × NSKit × SwiftUI)

All symbols and platform minimums below were verified directly against Apple Developer Documentation:

| Capability | AppKit (macOS) | UIKit (iOS / iPadOS / Catalyst / visionOS) | NSKit / CoreGraphics / QuartzCore | SwiftUI-like `al` DSL Surface |
|---|---|---|---|---|
| **Liquid Glass (26+)** | `NSGlassEffectView` (`.regular`, `.clear`, `tintColor`), `NSGlassEffectContainerView` (`spacing`) | `UIGlassEffect` (`.regular`, `.clear`), `UIGlassContainerEffect` (`spacing`) in `UIVisualEffectView` | `CALayer` compositing + hardware WindowServer | `GlassStyle` (`.regular`, `.clear`, `.identity`), `WindowGroup.liquidGlass(...)`, `GlassEffectContainer(spacing:) { ... }` |
| **System Vibrancy** | `NSVisualEffectView` (`Material`: `.sidebar`, `.hudWindow`, `.menu`, `.popover`, `.sheet`, `.headerView`, `.underWindowBackground`) | `UIVisualEffectView` + `UIBlurEffect.Style` (`.systemUltraThinMaterial`..`.systemChromeMaterial`, iOS 13+) | `CGSSetWindowBackgroundBlurRadius` (`0..100 pt`, 0 ms app CPU) | `MaterialStyle` (`.ultraThin`..`.ultraThick`, `.bar`, `.sidebar`, `.hud`), `WindowGroup.material(...)`, `MaterialSurface(...) { ... }` |
| **Window & Scene Chrome** | `NSWindow.StyleMask` (`.titled`, `.closable`, `.miniaturizable`, `.resizable`, `.fullSizeContentView`, `.hudWindow`) | `UIWindowScene` (`activationState`, `ResizingRestrictions`: `.none`, `.uniform`, `.freeform`) | `CGColorSpace` (`sRGB`, `Display P3`, `Extended Linear sRGB`) | `WindowChromeStyle`, `ScenePhase`, `ColorGamut`, `WindowGroup().defaultSize(...).windowStyle(...)` |
| **Environment & Accessibility** | `NSWorkspace`: `accessibilityDisplayShouldReduceMotion` (10.12+), `ReduceTransparency` (10.10+), `IncreaseContrast` (10.10+), `DifferentiateWithoutColor` (10.10+) | `UITraitCollection` (`userInterfaceStyle`, `displayScale`, `preferredContentSizeCategory`, `accessibilityContrast`), `UIEdgeInsets` | `NSScreen.maximumFramesPerSecond`, `CADisplayLink` / `CAMetalDisplayLink` | `UIEnvironment`, `DynamicTypeSize`, `EdgeInsets`, `NativeKit.readEnvironment(...)` (auto-collapses glass/vibrancy under `reduceTransparency`) |
| **Pointer & Haptics** | `NSCursor` (`arrowCursor`, `IBeamCursor`, `pointingHandCursor`, ...), `NSHapticFeedbackManager` (10.11+: `.generic`, `.alignment`, `.levelChange`) | `UIPointerStyle`, `UIImpactFeedbackGenerator` (`.light`/`.medium`/`.heavy`/`.soft`/`.rigid`), `UINotificationFeedbackGenerator` | `NSPasteboard` / `UIPasteboard` (`public.utf8-plain-text`) | `PointerCursor`, `HapticStyle`, `NativeKit.setCursor(...)`, `NativeKit.performHaptic(...)`, `NativeKit.copyToClipboard(...)` |
| **Native View Interop** | `NSView` + `NSViewRepresentable` (macOS 10.15+) | `UIView` + `UIViewRepresentable` (iOS 13+) | `CALayer` / `CAMetalLayer` host | `NativeViewKind`, `NativeViewDescriptor`, `RepresentableView(...)` |
| **Shape & Symbol Transitions** | `NSSymbolReplaceContentTransition`, `NSSymbolDrawOnEffect` | `UISymbolContentTransition`, `ReplaceSymbolEffect`, `MagicReplace` | Analytic SDF + 1:1 Coverage Atlas at rest | `TransitionStore`, `ShapeMorph` (`Interpolatable`, `smoothMin`), `SymbolTransition` (`Replace`, `MagicReplace`, `DrawOn`/`DrawOff`) |

---

## Pass 3 — Compiler-Verified Platform Selection (S1 & S3 Live) & Next Frontiers

**LIVE ON `main` (verified against `2487437`, `cea1082`, `49ba464`):**
- **S1 `static let` (landed `0d52fdc` / `cea1082`):** `135` zero-arg UI/graphics constants migrated to `pub static let`; all `191` `std/` modules doc-ratcheted across `16` clean domains (`std/platform/{gpu,objc}`, `std/graphics/{font,render,sdf,vector}`, `std/ui/{controls,core,dsl,motion,window}`, `std/math`, `std/net/{quic,tls}`, `std/http/{h1,h2,h3,server}`, `std/text/{encoding,markup}`, etc.).
- **S3 `Target` facts (landed `2487437`, see `static-config-docs-4-pass-research.md` §4.4):**
  - `Target.os` (`.macOS`, `.iOS`, `.linux`), `Target.arch`, `Target.pointerBits`, and `Target.isDebug` fold at compile time inside function bodies and constant initializers (`if Target.os == ...` and exhaustive `switch Target.os { case .macOS ... case .iOS ... case .linux ... }`).
  - Untaken branches are type-checked and then removed before codegen, so OS-specific `native fun` calls inside an OS branch never link on other targets.
  - **Already adopted live in `std/`:** `PlatformKit.defaultToolkit()` selects `.appKit` / `.uiKit` / `.wayland` exhaustively via `switch Target.os`, and `ObjCRuntime.resolveObfuscatedSymbol()` selects Darwin `RTLD_DEFAULT` (`-2`) vs Linux `NULL` (`0`) at compile time while gating `objc_lookUpClass` out on `.linux`.
  - **Remaining compiler milestones:** declaration-level `if`/`switch` around `use` and `native fun`, `Target.minimumOS` / availability `requires` (S5 for `NSGlassEffectView` / `UIGlassEffect` `>= 26`), indirect constant-fact conditions, and `Str` fields in config structs.
- **Abysm + Obfuscation Integration (`ca12fa5`..`6bbec27`, RT-24/25/26 verified):**
  - Zero direct `ObjC.*` calls remain outside `std/platform/objc/{objc_object,objc_runtime}.al`; all arbitrary selector dispatch & manual release primitives require `effects unsafe`, image provenance checks `/System/Library/Frameworks/<Name>.framework/`, live method verification checks arity + return + `method_getArgumentType`, and `std/crypto/obfuscation.al` + `al obfuscate` CLI provide SplitMix64 wire-compatible obfuscation with `linear DecodedSecret` zeroization.

**Next Research & Engineering Frontiers:**
1. **Text Input, IME & Complex Shaping:**
   - Bridge `NSTextInputClient` (AppKit) and `UITextInput` (UIKit) for dead keys, CJK/Japanese marked-text composition, accent popovers, and hardware keyboard shortcuts.
   - Extend pure-`al` typography from TrueType `glyf`/`GPOS` + Variable Fonts (`fvar`/`gvar`/`avar`) to OpenType `GSUB` ligatures/contextual alternates and Unicode BiDi (UAX #9).
2. **Display Pacing, ProMotion VRR & Wide-Gamut Color:**
   - Replace fixed timers with `CAMetalDisplayLink` / `CADisplayLink` target-timestamp prediction (`targetTimestamp - CACurrentMediaTime()`) so `Spring` and `ScrollPhysics` advance to the exact photons-on-glass deadline at 10–120 Hz ProMotion VRR.
   - Support Display P3 and Extended Linear sRGB (`MTLPixelFormatRGBA16Float` / EDR headroom) in `MetalRenderer` and `ColorGamut`.
3. **Accessibility Semantic Tree:**
   - Expose declarative `View` roles (`button`, `textField`, `scrollArea`, `heading`, `group`), labels, values, and actions to `NSAccessibilityElement` (macOS), `UIAccessibilityElement` (iOS), and AT-SPI2 (Linux) directly from the flat SoA `UIScene` arena with zero per-frame object churn.
4. **Menus, Toolbars, Sheets & Multi-Window Scene Lifecycle:**
   - Typed `CommandMenu` (`NSMenu` / `UIMenu`), `ToolbarItem` (`NSToolbar` / `UIToolbar`), modal `Sheet`/`Popover`, and multi-window `Scene` registration (iOS 26/27 `UIWindowScene` lifecycle).
5. **Layered Symbol & Shape Transitions (U1 Slice 2):**
   - Wire `std/graphics/vector/` (`VectorOutline` from SF Symbols, SVG, and Variable Fonts) into `std/ui/motion/symbol_transition.al` (`MagicReplace` layer-ID diffing + `DrawOn`/`DrawOff` stroke trimming) and add a transient glyph-SDF cache gated by `SymbolTransition.shouldUseGlyphSDF()`.

---

## Pass 4 — Verification, Safety & Developer Ergonomics Contract

Every platform-kit wrapper and DSL module in `stdlib/ui/` obeys five non-negotiable invariants:
1. **Zero raw `u64` / magic numbers in developer-facing APIs:** All AppKit/UIKit/NSKit selectors, bitmasks, and raw enum integers stay strictly private inside `kit_bridge.al`, `window_backdrop.al`, `appkit_events.al`, `window.al`, and `cpu_window.al`.
2. **Single-primary-type per file + full `///` documentation:** `<= 350` lines/file, `<= 80` lines/fn, cyclomatic complexity `<= 12`, `0` `al lint` violations.
3. **Fail-closed safety & accessibility by default:** Every floating-point input is NaN/Inf-sanitized; `WindowGroup.run` reads live `UIEnvironment` and honors `Reduce Transparency` and `Reduce Motion` automatically; OOM and missing ObjC classes degrade gracefully without crashing.
4. **Zero-allocation hot path & `0.0%` idle CPU:** Scene layout (`UIScene`), cross-frame geometry (`TransitionStore`), and transitions settle to `active == false`, returning the host event loop immediately to `0.0%` CPU Mach waiting.
5. **100% FormalSAT + Headless + Red-Team Verification:** Every module passes `al lint`, `al check`, `al verify`, `al test`, `swift test`, and adversarial red-team review (`thread-6`).
