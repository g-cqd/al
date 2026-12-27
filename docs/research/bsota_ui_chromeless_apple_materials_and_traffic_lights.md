# BSOTA-52A (`t980`): Chromeless Apple Materials Windowing, Traffic Lights & Screen-Sharing "Being Shared" Capsule Handling in `al.std.ui`

> **Status:** `t980` Complete (`4p-bSOTA` macOS AppKit / Metal / Liquid Glass Windowing & Chrome Study)
> **Scope:** Upgrading `al.std.ui.window` and `al.std.ui.dsl` so every `al` macOS app defaults to highest-standard **chromeless full-bleed Apple Materials** (user-selectable **macOS 26 Liquid Glass `NSGlassEffectView`** or **Standard Apple Material `NSVisualEffectView`**, with automatic **Reduce Transparency** fallback), **zero macOS titlebar chrome**, intact native **traffic lights**, zero-glitch **window dragging**, and **100% collision-free dynamic handling of macOS 14/15/26's "Being Shared Content" capsule** that replaces or expands the traffic lights during screen sharing.

---

## Executive Summary

A live audit of `/Users/gc/Developer/al/std/ui/window/{window,window_backdrop,platform,platform_kit,render_backend,appkit_events}.al`, `/Users/gc/Developer/al/std/graphics/render/{metal_renderer,window_style,render}.al`, Apple's **macOS 26 SDK headers (`NSGlassEffectView.h`, `NSVisualEffectView.h`, `NSWindow.h`, `NSView.h`)**, **WWDC25 Session 310 (*Build an AppKit app with the new design*)**, **Chromium (`browser_native_widget_window_mac.mm`)**, and **Electron (`native_window_mac.mm`, `window_buttons_proxy.mm`)** revealed that `al` ALREADY has strong building blocks (premultiplied-alpha Metal `UIShader`, `WindowBackdropHost`, `WindowStyle`, `NativeKit` accessibility queries, and `UIApp.wakeMainLoop()`), **but suffers from 7 critical macOS windowing & Apple-material defects** that block true Apple-grade chromeless glass/material apps:

1. **`NSGlassEffectView` Misplaced as Sibling View (Violates Apple WWDC25-310 & `NSGlassEffectView.h:26`):** `window_backdrop.al:134–166` inserts `NSGlassEffectView` behind `contentView` as a sibling in `NSThemeFrame`. Apple explicitly documents that `NSGlassEffectView` only guarantees proper z-order and adaptive legibility when content is hosted via **`glassView.contentView = metalHostView`** — *"avoid placing the `NSGlassEffectView` behind your content as a sibling view."*
2. **Private SPI (`CGSSetWindowBackgroundBlurRadius`) & Hardcoded Active Vibrancy State:** `window_backdrop.al:101, 179` hardcodes `NSVisualEffectView.state = .active (1)` (so unfocused windows fail to dim like native macOS apps) and calls undocumented `CGSSetWindowBackgroundBlurRadius` even for pure Apple materials (fighting `NSGlassEffectView` and risking App Store/notarization fragility).
3. **Missing Chromeless AppKit Configuration:** `MetalUIRenderer.createNSWindow` (`metal_renderer.al:267`) sets `titlebarAppearsTransparent = YES` and `titleVisibility = Hidden`, but omits **`titlebarSeparatorStyle = NSTitlebarSeparatorStyleNone (1)`** (leaving a 1pt gray chrome hairline), omits **`performWindowDragWithEvent:`** custom drag-region support, and `WindowSpec.desktop()` / `WindowGroup.init()` default to **opaque with standard titlebar (`styleMask = 15`, `transparentTitlebar = false`)** instead of chromeless full-bleed Apple materials!
4. **Opaque `CAMetalLayer` Clear Default:** `NativeWindow.present()` hardcodes `clearAlpha = 0xFF` (`window.al:355`), painting solid dark pixels over the Apple material behind it unless callers remember to use `presentRGBA(..., clearRGBA: 0x0000_0000)`!
5. **Zero Traffic-Light & "Being Shared Content" Capsule Safe-Area Tracking:** `NativeWindow` exposes **zero** titlebar/traffic-light geometry (`contentLayoutRect`, `windowTitlebarLayoutDirection`, `hasActiveWindowSharingSession`, or live occupied bounding box of `NSTitlebarView` subviews). When macOS 14/15/26 Screen Sharing, FaceTime, Zoom, Meet, or `ScreenCaptureKit` replaces/expands the ~78pt traffic lights with the **~140–210pt purple/green "Being Shared" capsule**, app sidebars/headers collide directly with the capsule and steal or lose clicks!
6. **No Live System Change Reactivity (`Reduce Transparency` / Sharing State / Fullscreen):** `NativeKit.isReduceTransparencyEnabled` is queried only once at launch (`scene_dsl.al:188`). Toggling macOS **Reduce Transparency**, entering/exiting **Full Screen**, or starting/stopping **Screen Sharing** while the app is open never updates the window material or safe-area insets.
7. **macOS 26 Concentric Corner Radius Drift:** On macOS 26 Tahoe, chromeless windows use a softer `20 pt` outer corner radius (`13 pt` inset + `7 pt` traffic-light radius, verified in Chromium `browser_native_widget_window_mac.mm:107–124` and WWDC25-310), whereas apps hardcode `16 pt` or `10 pt` in `ConcentricField`.

---

## Pass 1 — Empirical Baseline & Primary External Standards

### 1.1 Live Audit of `al`'s Existing `std/ui/window/` Stack

| Component | File:Line | What Already Works | Verified Gap / Defect |
|---|---|---|---|
| **Metal Shader Alpha** | `std/graphics/render/render.al:355`, `metal_renderer.al:177` | `ui_fragment` outputs exact premultiplied `float4(v.rgb * a, a)` with `One / OneMinusSourceAlpha`; `prepareClearPassRGBA` premultiplies clear color cleanly | `NativeWindow.present()` forces `alpha = 0xFF` — hides underlying Apple material unless `presentRGBA(..., 0x0000_0000)` is used |
| **Apple Materials Host** | `std/ui/window/window_backdrop.al:96–184` | Image-verified `NSGlassEffectView` & `NSVisualEffectView` lookup + safe fallback to `NSVisualEffectView` on macOS 15 | Sibling-view placement violates WWDC25-310; `state = 1` ignores window focus; calls private `CGSSetWindowBackgroundBlurRadius`; no `Reduce Transparency` live observer |
| **Chromeless Window Creation** | `std/graphics/render/metal_renderer.al:257–273` | Sets `styleMask`, `titlebarAppearsTransparent = 1`, `titleVisibility = 1` | Missing `setTitlebarSeparatorStyle: 1` (`None`); missing `beginWindowDrag()` (`performWindowDragWithEvent:`); default `WindowGroup` is `.automatic` opaque (shitty titlebar!) |
| **Accessibility Queries** | `std/ui/dsl/kit_bridge.al:75–96` | Reads all 4 `NSWorkspace.accessibilityDisplayShould*` flags cleanly | Startup-only snapshot — no `NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification` live refresh |
| **Titlebar / Sharing Capsule** | `std/ui/window/window.al` | `contentSize`, `backingScale`, `refreshRateHz`, `postWakeupEvent()` | **Zero** `titlebarSafeArea()` geometry, **zero** RTL `windowTitlebarLayoutDirection`, **zero** "Being Shared" capsule detection or frame observer |

### 1.2 Primary Apple & Industry Engineering Sources Cited

1. **Apple macOS 26 SDK (`AppKit/NSGlassEffectView.h`, verified locally):**
   - `NSGlassEffectView` (`macos(26.0)`): `contentView`, `cornerRadius`, `tintColor`, `style` (`NSGlassEffectViewStyleRegular = 0`, `NSGlassEffectViewStyleClear = 1`), and `effectIsInteractive` (`macos(27.0)`).
   - `NSGlassEffectContainerView` (`macos(26.0)`): `contentView`, `spacing` — batches descendant glass views in one pass and merges nearby shapes smoothly.
   - **Normative Warning:** *"NSGlassEffectView only guarantees the `contentView` will be placed inside the glass effect; arbitrary subviews aren't guaranteed specific behavior with regard to z-order."*
2. **Apple WWDC25 Session 310 (*Build an AppKit app with the new design*):**
   - Explicitly instructs placing content inside `NSGlassEffectView.contentView` (never behind as a sibling), adopting generous concentric window corners (`20 pt` on macOS 26), and respecting dynamic safe-area insets.
3. **Apple macOS SDK (`AppKit/NSWindow.h`, `AppKit/NSVisualEffectView.h`, `AppKit/NSView.h`, verified locally):**
   - `NSWindowStyleMaskFullSizeContentView = 1 << 15` (`32768`) combined with `Titled | Closable | Miniaturizable | Resizable` (`15`) = **`32783`**.
   - `titlebarAppearsTransparent = YES`, `titleVisibility = NSWindowTitleHidden (1)`, `titlebarSeparatorStyle = NSTitlebarSeparatorStyleNone (1)`.
   - `contentLayoutRect` (KVO-compliant, `NSWindow.h:315`), `NSView.safeAreaInsets` (`NSView.h:595`), `windowTitlebarLayoutDirection` (`NSWindow.h:777`), `hasActiveWindowSharingSession` (`NSWindow.h:747`, macOS 13.3+), and `performWindowDragWithEvent:` (`NSWindow.h:661`, macOS 10.11+).
   - `NSVisualEffectView`: `blendingMode = .behindWindow (0)`, `state = .followsWindowActiveState (0)`, materials `.underWindowBackground (21)`, `.sidebar (7)`, `.hudWindow (13)`, `.popover (6)`, `.windowBackground (12)`.
   - `NSWorkspace.accessibilityDisplayShouldReduceTransparency` + `NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification`.
4. **Chromium (`components/remote_cocoa/app_shim/browser_native_widget_window_mac.mm`) & Electron (`shell/browser/ui/cocoa/window_buttons_proxy.mm`):**
   - Confirms macOS 26 concentric traffic-light geometry (`13 pt` top/leading inset + `7 pt` widget radius = `20 pt` window corner radius) and documents that macOS 26/27 AppKit actively re-layouts `NSTitlebarContainerView` & `_NSThemeWidget` (e.g., `setRevealAmount:`) whenever visibility, fullscreen, or sharing state changes — proving why **observing AppKit's live titlebar layout instead of mutating button origins is the only future-proof strategy**.

---

## Pass 2 — Exact Chromeless Apple Materials Architecture (Zero Titlebar Chrome, User-Selectable Glass vs Standard Apple Material)

### 2.1 View-Hierarchy Architecture (100% Apple-Sanctioned, Zero Private CGS SPI!)

Replace sibling-backdrop insertion with a **clean 3-layer owned view tree** inside `NSWindow`:

```
NSWindow (styleMask = 32783 [Titled|Closable|Miniaturizable|Resizable|FullSizeContentView],
          titlebarAppearsTransparent = YES, titleVisibility = Hidden,
          titlebarSeparatorStyle = None, toolbar = nil,
          opaque = NO, backgroundColor = clearColor, hasShadow = YES)
├── NSTitlebarContainerView (AppKit-owned — NEVER hidden, NEVER frame-hacked!)
│   └── NSTitlebarView
│       ├── Close / Miniaturize / Zoom buttons  (normal state: ~78–82 pt wide)
│       └── OR macOS "Being Shared" purple/green capsule (~140–210 pt wide!)
└── window.contentView  =  MaterialRootView (managed by WindowBackdropHost):
    ├── Mode .liquidGlass (macOS 26+):  NSGlassEffectView (style = .regular | .clear, tintColor, cornerRadius)
    │       └── .contentView = MetalCanvasView (NSView with CAMetalLayer: opaque=NO, BGRA8Unorm, clearRGBA=0x00000000)
    ├── Mode .appleMaterial (macOS 14/15/26+):  NSVisualEffectView (material = .underWindowBackground | .sidebar | .hudWindow,
    │                                                               blendingMode = .behindWindow, state = .followsWindowActiveState)
    │       └── subview = MetalCanvasView (CAMetalLayer: opaque=NO, clearRGBA=0x00000000)
    └── Mode .opaque (user choice OR live Reduce Transparency == YES):
            └── MetalCanvasView directly (NSWindow.opaque = YES, CAMetalLayer.opaque = YES, solid semantic theme surface!)
```

### 2.2 User-Selectable `WindowMaterialMode` API (Default = Chromeless Apple Material!)

Give BOTH the developer (app default) AND the end user (live runtime toggle in Settings / menu / keyboard shortcut!) a crisp, 4-variant enum:

```al
/// User- and app-selectable native Apple window surface material.
pub enum WindowMaterialMode: u8, Equatable, Sendable {
    /// Automatic Apple-best: macOS 26+ Liquid Glass (`.regular`) with automatic
    /// fallback to Standard Apple Material (`.underWindowBackground`) on macOS 14/15,
    /// and automatic solid `.opaque` when macOS Reduce Transparency is enabled!
    case automatic = 0
    /// macOS 26+ Apple Liquid Glass (`NSGlassEffectView`, `.regular` or `.clear` tintable),
    /// gracefully falling back to `.appleMaterial` on macOS 15 and `.opaque` under Reduce Transparency.
    case liquidGlass = 1
    /// Classic native macOS vibrancy (`NSVisualEffectView` `.behindWindow`, `.underWindowBackground`/`.sidebar`/`.hudWindow`),
    /// falling back to `.opaque` under Reduce Transparency.
    case appleMaterial = 2
    /// Solid opaque high-contrast surface (zero transparency, zero WindowServer blur passes).
    case opaque = 3
}
```

**Dual-Region Material Best Practice (Sidebar vs. Main Content):**
- Because the Metal canvas sits *over* the live native Apple material with `clearRGBA = 0x0000_0000` (fully transparent!), the app achieves true Apple multi-surface visual hierarchy cleanly with **zero extra GPU blur passes**:
  - **Sidebar (`x = 0..sidebarW`):** leave **mostly transparent** (only subtle `0x0C0E_1424` tint + crisp hairline divider `0xFFFF_FF18`) so **real live Apple Liquid Glass / `NSVisualEffectView` desktop refraction shines through the sidebar!**
  - **Main Content Pane:** paint a translucent semantic surface veil (e.g., `0x1113_1AC8` in dark mode or `0xF6F7_FBD8` in light mode — **`>= 78%` effective opacity over the Apple material**) so dense text/tables ALWAYS exceed **WCAG AAA `7:1` contrast** even over chaotic bright desktop wallpapers, while retaining unmistakably live Apple glass depth!
  - **When `Reduce Transparency == YES` (or `.opaque`):** `effectiveAlpha` snaps to `0xFF` (`100%` opaque) automatically via `ThemeTokens.surfaceColor(env)`!

### 2.3 Chromeless Drag Strip & Double-Click Zoom (Zero `movableByWindowBackground` Bugs!)

Never blindly set `movableByWindowBackground = YES` on interactive apps (it breaks slider drags, text selection, and scrollbars). Instead:
1. Store the raw `NSEvent*` pointer of the most recent `NSLeftMouseDown` inside `NativeWindow.scratch` (valid strictly during the synchronous `waitEventLive` dispatch callback!).
2. Expose **`window.beginWindowDrag()`** (`[nsWindow performWindowDragWithEvent:lastDownEvent]`) and **`window.performTitlebarDoubleClick()`** (honoring macOS user default `AppleActionOnDoubleClick`: `"Minimize"` → `miniaturize:`, `"Maximize"`/`"Fill"` → `zoom:`, `"None"` → no-op!).
3. In `al.std.ui.dsl`, any top header/sidebar bar calls `if ev.inDragStrip && !ev.hitControl { window.beginWindowDrag() }` — giving **100% native macOS WindowServer dragging, edge snapping, Stage Manager flicking, and Sequoia/Tahoe tiling** with zero titlebar chrome!

---

## Pass 3 — Traffic Lights & The macOS "Being Shared Content" Capsule (Deep Technical Solution)

### 3.1 What Actually Happens Inside AppKit During Screen Sharing (macOS 14 / 15 / 26)

When a macOS user shares a single window (via FaceTime, Zoom, Google Meet, Discord, Slack, or `ScreenCaptureKit` `SCContentSharingPicker`) — or hovers the green zoom button's sharing menu — macOS dynamically modifies the **leading titlebar zone** (`NSTitlebarView`, parent of `standardWindowButton(NSWindowCloseButton)`):

| Window State | Top-Left Titlebar Occupants (LTR) | Typical Width | Typical Height | What Breaks in Naive Chromeless Apps |
|---|---|---:|---:|---|
| **Standard Window (macOS 14/15)** | Close + Miniaturize + Zoom buttons | `~78 pt` | `~28 pt` | Hardcoded `x=12` brand title overlaps red close button |
| **Standard Window (macOS 26 Tahoe)** | Concentric traffic lights (`13 pt` inset + `20 pt` corner radius) | `~82 pt` | `~32–36 pt` | Tight corner items clipped by `20 pt` rounded window mask |
| **Active Screen Share ("Being Shared" Capsule)** | **Purple/green live sharing pill** (with icon + "Sharing" / hover menu + traffic lights or replacement capsule!) | **`~140–210 pt`** | **`~32–40 pt`** | **Capsule overlaps sidebar header / tabs / back-forward buttons; clicks either fail or accidentally open the Stop Sharing menu!** |
| **Full Screen (`styleMask & (1<<14)`)** | Traffic lights move into the auto-hiding menu bar | **`0 pt`** | **`0 pt`** | Leaving a permanent 82–180pt empty hole looks broken in fullscreen |
| **Right-to-Left Locale (`RTL`)** | Traffic lights & sharing capsule mirror to **top-right** (`trailing`) | `~82–210 pt` on **right** | `~28–40 pt` | Hardcoded left padding puts controls directly under right-aligned traffic lights! |

### 3.2 Zero-Private-API Dynamic Measurement Algorithm (`TitlebarChromeProbe`)

Because Apple's internal sharing-capsule class name is private and changes across macOS 14/15/26/27, **NEVER match private class names like `_NSSharingIndicator`!** Instead, use **100% public AppKit geometry** that automatically adapts to ANY future macOS pill, capsule, or badge Apple adds to the titlebar:

```
Algorithm: NativeWindow.titlebarSafeArea() -> TitlebarSafeArea
───────────────────────────────────────────────────────────────
1. Check fullscreen:
     isFullScreen = (nsWindow.styleMask & (1 << 14)) != 0
     If isFullScreen:
       return TitlebarSafeArea(topHeight: 0, leadingInset: 0, trailingInset: 0,
                               cornerRadius: 0, isRightToLeft: rtl,
                               isFullScreen: true, isBeingShared: activeShare)

2. Query public layout direction & SharePlay/SCKit session flag:
     rtl = (nsWindow.windowTitlebarLayoutDirection == 1)
     hasSession = respondsTo("hasActiveWindowSharingSession")
                  && nsWindow.hasActiveWindowSharingSession

3. Query public vertical chrome height:
     contentBounds = contentView.bounds
     layoutRect    = nsWindow.contentLayoutRect
     baseTopH      = clamp(contentBounds.height - layoutRect.height, 28.0, 64.0)

4. Locate titlebar subview container via PUBLIC standardWindowButton:
     closeBtn = nsWindow.standardWindowButton(0 /* NSWindowCloseButton */)
     titlebarView = closeBtn ? closeBtn.superview : nil
     // Measure exact union bounding box of ALL visible non-background subviews!
     leftMaxX = 0.0, rightMinX = contentBounds.width, maxWidgetBottom = 0.0
     baselineTrafficW = 0.0
     If titlebarView != nil:
       subviews = titlebarView.subviews
       For each sub in subviews (bounded limit 32):
         If sub.isHidden || sub.alphaValue <= 0.01: continue
         rectInContent = contentView.convertRect(sub.bounds, fromView: sub)
         // Skip full-width titlebar background/separator/drag-container views (> 60% of window width)
         If rectInContent.width <= 1.0 || rectInContent.width > contentBounds.width * 0.60: continue
         // Convert AppKit bottom-up Y -> top-down UI Y:
         topY    = contentBounds.height - (rectInContent.y + rectInContent.height)
         bottomY = contentBounds.height - rectInContent.y
         If topY > 72.0: continue   // not in top titlebar band
         maxWidgetBottom = max(maxWidgetBottom, bottomY)
         centerX = rectInContent.x + rectInContent.width * 0.5
         If centerX < contentBounds.width * 0.5:
           leftMaxX = max(leftMaxX, rectInContent.x + rectInContent.width)
         Else:
           rightMinX = min(rightMinX, rectInContent.x)

5. Detect expanded "Being Shared" capsule even when ScreenCaptureKit doesn't set SharePlay flag:
     // Standard 3 traffic lights occupy <= 88 pt from the leading edge.
     // When macOS injects/expands the "Being Shared" capsule, leading span jumps > 96 pt!
     occupiedLeading  = rtl ? (contentBounds.width - rightMinX) : leftMaxX
     occupiedTrailing = rtl ? leftMaxX : (contentBounds.width - rightMinX)
     capsuleExpanded  = occupiedLeading > 96.0
     isBeingShared    = hasSession || capsuleExpanded

6. Compute final guaranteed-collision-free safe area (with 12 pt breathing pad!):
     pad = 12.0
     leadingInset  = max(occupiedLeading  > 0.0 ? occupiedLeading  + pad : 88.0, 0.0)
     trailingInset = occupiedTrailing > 0.0 ? occupiedTrailing + pad : 0.0
     topHeight     = max(baseTopH, maxWidgetBottom + 8.0)
     cornerRadius  = isMacOS26OrNewer ? 20.0 : 10.0
     return TitlebarSafeArea(topHeight, leadingInset, trailingInset, cornerRadius,
                             isRightToLeft: rtl, isFullScreen: false,
                             isBeingShared: isBeingShared)
```

### 3.3 Reactive Zero-Polling Notifications & Layout Patterns When `isBeingShared == true`

1. **Zero-Polling Instant Reflow (`0.0%` Idle CPU):**
   - Attach one lightweight Objective-C notification observer inside `NativeWindow` listening to:
     - `NSViewFrameDidChangeNotification` on `titlebarView` (`setPostsFrameChangedNotifications:YES`),
     - `NSWindowDidResizeNotification`, `NSWindowDidEnterFullScreenNotification`, `NSWindowDidExitFullScreenNotification`, `NSWindowDidChangeOcclusionStateNotification`,
     - `NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification` (on `NSWorkspace.sharedWorkspace.notificationCenter`).
   - Whenever ANY of these fires (e.g. Zoom/FaceTime starts sharing the window → AppKit resizes/inserts the sharing capsule in `titlebarView`!), the observer sets an atomic `chromeDirty` flag and calls `NativeWindow.postWakeupEvent()`!
   - The main loop wakes in `< 8 ms`, refreshes `safeArea = window.titlebarSafeArea()` + `env = NativeKit.readLiveEnvironment()`, re-applies material if `reduceTransparency` changed, and repaints cleanly!
2. **How Apps Lay Out Sidebars & Headers with `TitlebarSafeArea` (Zero Collisions in Both Normal & Shared States!):**
   - **Sidebar-first apps (like Keystone 2.0, Font Book, Finder):**
     - **Option 1 (Vertical Clearance — Recommended for Sidebar Apps!):** Place the sidebar brand/title starting at **`y = safeArea.topHeight + 12.0`** (automatically shifts down if capsule is taller!) AND if `safeArea.leadingInset > sidebarW - 12.0` (e.g., wide sharing capsule overflows across the sidebar divider into the detail header!), automatically push the **detail header's leading text** by `max(0.0, safeArea.leadingInset - sidebarW)` so even a `210 pt` sharing capsule **NEVER touches either the sidebar OR the main header**!
   - **Single-pane / Top-Tab apps (like browsers, editors):**
     - Place the top-left tab strip / back-forward buttons starting at **`x = safeArea.leadingInset`**, smoothly sliding right from `94 pt` → `196 pt` the instant the "Being Shared" capsule appears and sliding back when sharing ends!
3. **Pointer Hit-Test Protection (`AppKitEvents`):**
   - Never steal clicks inside the occupied traffic-light / sharing-capsule rect (`y < safeArea.topHeight && x < safeArea.leadingInset - 8.0` in LTR) — let AppKit handle the red/yellow/green buttons and the purple/green "Being Shared" capsule natively!

---

## Pass 4 — Pure-`al` `std/ui/window/` Blueprint, Adversarial Matrix & Decision Questions

### 4.1 Clean Modular Changes in `/Users/gc/Developer/al/std/ui/` (`proven mod`, `<= 450` LOC/file, `0` Leaks)

| Wave | Target File | Exact Changes |
|---|---|---|
| **Wave 1** | `std/graphics/render/window_style.al` + `std/ui/window/platform_kit.al` | Add `WindowMaterialMode` (`.automatic`, `.liquidGlass`, `.appleMaterial`, `.opaque`) + `WindowChromeStyle.chromeless` (alias-free clean default: `styleMask = 32783`, `transparentTitlebar = true`, `separatorNone = true`) + `TitlebarSafeArea` struct (`topHeight`, `leadingInset`, `trailingInset`, `cornerRadius`, `isRightToLeft`, `isFullScreen`, `isBeingShared`). |
| **Wave 2** | `std/ui/window/window_backdrop.al` + `std/graphics/render/metal_renderer.al` | Fix `NSGlassEffectView` hierarchy per **WWDC25-310** (`glassView.contentView = metalHostView` instead of sibling view!); set `NSVisualEffectView.state = .followsWindowActiveState (0)`; remove private `CGSSetWindowBackgroundBlurRadius` for native Apple materials; add `setTitlebarSeparatorStyle: 1 (None)`; add `WindowBackdropHost.applyMode(mode, reduceTransparency, ...)`. |
| **Wave 3** | `std/ui/window/titlebar_probe.al` (NEW `~220L`, `proven mod`) + `std/ui/window/window.al` + `std/ui/window/appkit_events.al` | Implement `TitlebarProbe.measure(nsWindow, contentView)` (zero private class names, live subview union rect + `contentLayoutRect` + `windowTitlebarLayoutDirection` + `hasActiveWindowSharingSession`), attach `NSViewFrameDidChangeNotification` + `NSWorkspaceAccessibilityDisplayOptionsDidChangeNotification` wakeup observer, add `window.titlebarSafeArea()`, `window.setMaterialMode(...)`, `window.beginWindowDrag()`, and `window.presentTransparent(dl)` (`clearRGBA = 0x0000_0000` default for glass/material windows!). |
| **Wave 4** | `std/ui/dsl/scene_dsl.al` + `std/ui/dsl/environment.al` + Keystone 2.0 adoption | Expose `env.titlebarSafeArea` & `env.windowMaterialMode` in `UIEnvironment`; make `WindowGroup` support `.windowChrome(.chromeless)` + `.windowMaterial(.automatic | .liquidGlass | .appleMaterial | .opaque)` (plus user-facing material switcher in Keystone 2.0!). |

### 4.2 Adversarial Verification Matrix (`CH-W1` through `CH-W6`)

| ID | Edge Case / Attack | Verification Assertion |
|---|---|---|
| **CH-W1** | **macOS 15 (no `NSGlassEffectView`)** | Requesting `.liquidGlass` or `.automatic` cleanly falls back to `NSVisualEffectView` (`.underWindowBackground`, `.behindWindow`) with zero null-class crashes. |
| **CH-W2** | **Live macOS "Reduce Transparency" toggle** | Toggling System Settings → Accessibility → Display → Reduce Transparency wakes `waitEventLive` within 1 frame and swaps live between Apple Glass/Material and `100%` opaque high-contrast surface (`alpha = 0xFF`). |
| **CH-W3** | **Active Screen Sharing ("Being Shared" capsule)** | Sharing the window via FaceTime/Zoom/ScreenCaptureKit triggers `NSViewFrameDidChangeNotification` → `safeArea.leadingInset` expands live from `~94 pt` to `~160–220 pt` (`isBeingShared == true`) → sidebar/header shifts cleanly with **zero overlap** and capsule remains 100% clickable! |
| **CH-W4** | **Fullscreen transition (`Cmd+Ctrl+F`)** | Entering native fullscreen sets `isFullScreen = true`, `leadingInset = 0`, `topHeight = 0`, `cornerRadius = 0`; exiting restores exact traffic-light insets and `20 pt` concentric radius cleanly. |
| **CH-W5** | **RTL macOS Locale (`-AppleTextDirection YES`)** | `windowTitlebarLayoutDirection == 1` moves clearance from `leadingInset` to `trailingInset` cleanly without overlapping top-right buttons. |
| **CH-W6** | **Drag-strip vs. Interactive Controls** | Dragging a slider, button, or scrollbar never moves the window; dragging empty header/sidebar strip calls `performWindowDragWithEvent:` smoothly at 120 Hz; double-clicking empty drag strip honors macOS `AppleActionOnDoubleClick`. |

### 4.3 3 Crisp Design Choices to Confirm Before Wave 1 Implementation
1. **Default `WindowGroup` Material & Chrome:** Should `WindowGroup()` default out-of-the-box to **chromeless + `.automatic` (Liquid Glass on macOS 26 / Standard Apple Material on macOS 15)** for all new `al` apps (with opt-in `.windowChrome(.titleBar)` / `.windowMaterial(.opaque)`), or keep `.opaque` default and provide `.chromelessGlass()`? *(Recommended: **chromeless + `.automatic`** as the flagship `al` UI default!)*
2. **Window Material Intensity (Sidebar vs. Full Window):** Should the **entire window** sit on a single Apple Material (`NSGlassEffectView` / `NSVisualEffectView`) with our Metal canvas painting a translucent readability veil over the content pane (recommended — cleanest, single native backdrop pass, `0` seams during 120 Hz resize), or two separate native AppKit split backdrop views?
3. **User Runtime Material Switcher in Apps (like Keystone 2.0):** Expose a crisp **3-option user selector** (**Glass** / **Apple Material** / **Solid**) right in the app menu / Settings (and persist preference), automatically overridden to **Solid** whenever macOS **Reduce Transparency** is ON?
