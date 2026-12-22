# 02 — Apple Rendering/UI Internals & the Clean-Room Pure-`al` Architecture

> Method: public SDK headers (`MacOSX.sdk`, `iPhoneOS27.2.sdk` in Xcode 27.2), exported/imported
> symbol contracts read with `dyld_info -exports/-imports/-dependents` from the dyld shared cache of
> macOS 27.2.1, Objective-C runtime introspection (`class_getSuperclass`, `class_copyMethodList` via
> Python `ctypes`), and published reverse-engineering literature (Rens Breur, OpenSwiftUI /
> OpenAttributeGraph). Nothing below relies on private headers or disassembly of Apple code; private
> symbol names are quoted only as *observed exports*. Every claim about **our** stack was executed on
> this machine (see "Verified on this machine" boxes).

---

## 1. Core Animation (`QuartzCore`) and RenderBox

### 1.1 Layer trees and the implicit transaction
* `CALayer` keeps a **model tree** (what the app sets), a **presentation tree** (`presentationLayer`, model + in-flight animations) and a **render tree** that lives in the render server.
* `CATransaction.h` documents the contract: "`[CATransaction begin]` before modifying the layer tree, and `[CATransaction commit]`" — and implicit transactions "are committed automatically when the thread's run-loop next iterates" (SDK header, lines 19–24). Rens Breur shows the mechanism: Core Animation installs a `CFRunLoop` observer for the **`beforeWaiting`** activity, and SwiftUI's own graph update is also driven by a `beforeWaiting` observer (*The SwiftUI render loop*).
* The commit serialises the changed layer properties and ships them over **Mach IPC** to the render server (WindowServer on macOS, backboardd on iOS). `QuartzCore` exports the server-side API family `CARenderServerCaptureDisplay…`, `CARenderServerCreateSnapshots`, `CARenderServerCopyUpdateHistograms` (`dyld_info -exports`), and the image-queue / backing-store machinery `CAImageQueueCreate/Flush/CopyDisplayedIOSurface…`, `CABackingStoreBeginUpdate/Collect/CopyCGImage…` (21 `CABackingStore*` exports). Layer contents are IOSurfaces referenced by id, not copied pixels.
* **Consequence for UI frameworks:** every frame's visual state is split across two processes. Animations committed as `CAAnimation`s (`CASpringAnimation`, `CAMatchMoveAnimation`, `CAPresentationModifier` — all imported by `SwiftUICore`) are evaluated by the server, so the app cannot read their instantaneous value except via the presentation tree.

### 1.2 `CASpringAnimation`
From `CAAnimation.h` (SDK): properties `mass` ("Must be greater than 0. Defaults to one"), `stiffness`, `damping`, `initialVelocity`, `allowsOverdamping` (macOS 14/iOS 17), read-only `settlingDuration`, and the perceptual initializer `initWithPerceptualDuration:bounce:` (macOS 14/iOS 17) which "will have allowsOverdamping set to true (so will use overdamping when a negative bounce is specified)". This is the damped harmonic oscillator `m x'' + c x' + k (x - target) = 0`; we implement the same closed form in-process (`src/animation.al`), including the duration/bounce parameterisation, overdamping, and velocity-preserving retarget.

### 1.3 Continuous corners
`CALayer.h` exposes `cornerCurve` (`kCACornerCurveCircular` default vs continuous, macOS 10.15/iOS 13) and `+cornerCurveExpansionFactor:` — the continuous ("squircle") curve needs a larger bounding box than a circular arc of the same radius. `al-ui` renders both: exact rounded-box SDF (Inigo Quilez `sdRoundedBox`) for circular corners and a superellipse-norm SDF (`|x|^n + |y|^n`, `n = 4`, scaled by the expansion factor 1.528) for continuous corners — evaluated identically by the Metal fragment shader and the pure-`al` software rasterizer.

### 1.4 `CAMetalLayer`: triple-buffered drawables
From `CAMetalLayer.h`: `nextDrawable` blocks until a drawable is free and may time out after one second unless `allowsNextDrawableTimeout = NO`; `maximumDrawableCount` (2 or 3, default 3) bounds the swap chain; `displaySyncEnabled` (macOS) ties presentation to vsync; `presentsWithTransaction` synchronises presentation with a CA commit; `framebufferOnly` (default YES) forbids sampling/readback; macOS 26 adds a `residencySet`. Because `nextDrawable` blocks while all drawables are in flight, **drawable acquisition itself is a back-pressure vsync tick** — this is the pacing primitive our shim uses.

### 1.5 How SwiftUI actually draws: `DisplayList` → RenderBox
Observed facts (this machine):
* `SwiftUICore` links `RenderBox.framework`, `AttributeGraph.framework`, `CoreText`, `QuartzCore`, `CoreUI`, `Gestures`, `UIFoundation`, `libicucore` (`dyld_info -dependents`).
* It imports **173 `RB*` symbols**, including classes `RBDisplayList`, `RBDisplayListInterpolator`, `RBDisplayListPredicate`, `RBDisplayListTransform`, `RBLayer`, `RBDevice`, `RBShape`, `RBFill`, `RBShader`, `RBShaderLibrary`, `RBEncoderSet`, `RBTransition`, `RBSymbolAnimator`, and a family of `RBDrawingStateAdd…` filters (`BlurFilter`, `ShadowStyle`, `ColorMatrixFilter`, `ShaderFilter`, `VariableBlurLayer`, …).
* Runtime introspection: `RBLayer : CALayer` (not a `CAMetalLayer`) with `displayWithBounds:callback:`, `drawInDisplayList:`, `maxDrawableCount`, `isDrawableAvailable`, `rendersAsynchronously`, `copyImageInRect:…`; `RBDisplayList : NSObject` with 121 methods including `save`, `restore`, `concat:`, `translateByX:Y:`, `clipShape:mode:`, `drawShape:fill:alpha:blendMode:`, `drawDisplayList:alpha:`, `beginLayerWithFlags:`, `renderInContext:options:`.
* Rens Breur's graph dump shows the root `DisplayList` attribute as the sink of the view graph: "The DisplayList seems to be the main piece of information used to render a view", requested "on the next display cycle" (*Untangling the AttributeGraph*).
* `SwiftUICore` also imports the new SDF layer family `CASDFLayer`, `CASDFElementLayer`, `CASDFGlassDisplacementEffect`, `CASDFGlassHighlightEffect`, `CASDFShadowEffect`, `CABackdropLayer`, `CAPortalLayer` — i.e. modern materials are rendered by Core Animation from signed-distance descriptions.

Interpretation: SwiftUI's graph produces a value-typed **display list**; a `DisplayList.ViewUpdater` maps items to platform layers, and items that are drawn (shapes, text, `Canvas`, `drawingGroup` — "Composites this view's contents into an offscreen image before final display", DocC) are recorded into `RBDisplayList`s and rasterised by RenderBox on the GPU into `RBLayer` contents. Results still travel through the CA commit/IPC path above.

**How `al-ui` improves on it.** We keep the good idea (a flat display list as the single render product) and remove the rest: (1) no layer tree and no IPC — the display list is compiled straight into one instance buffer and drawn into a single `CAMetalLayer` drawable; (2) the display list is a **SoA arena** with damage rectangles computed by diffing per-node bounds against the previous frame, so unchanged regions are culled before encoding; (3) the exact same list renders on CPU (software rasterizer) for deterministic snapshots; (4) the instanced shader is ours and compiled at runtime from source on the device.

> **Verified on this machine:** `src/render_metal.al` compiles the unified UI shader with `newLibraryWithSource:options:error:`, builds an `MTLRenderPipelineState` (`MTLRenderPipelineDescriptor` via `objc_lookUpClass`), renders instanced SDF quads into a **buffer-backed `MTLTexture`** (`-[MTLBuffer newTextureWithDescriptor:offset:bytesPerRow:]`) and reads the pixels back from the shared `MTLBuffer` to compare them with the software rasterizer.

---

## 2. CoreText & the font pipeline

### 2.1 What CoreText does for SwiftUI
`SwiftUICore` imports 85 `CT*` symbols: font descriptors (`CTFontDescriptorCreateForUIType`, `…WithTextStyleAndAttributes`, `…CopyWithVariation`), metrics (`CTFontGetAscent/Descent/Leading/CapHeight/BoundingBox`), outlines (`CTFontCreatePathForGlyph`), lines and runs (`CTLineCreateWithAttributedString`, `CTLineCreateTruncatedLine`, `CTLineGetTypographicBounds`, `CTLineGetTrailingWhitespaceWidth`, `CTLineIsRightToLeft`, `CTRunGetGlyphsPtr`, `CTRunGetPositionsPtr`, `CTRunGetBaseAdvancesAndOrigins`, `CTRunDraw`). Internally CoreText parses the `sfnt` container, maps code points through `cmap`, shapes with `morx`/`GSUB`/`GPOS`, applies bidi, finds line breaks (UAX #14) and hands glyph runs to the renderer, which rasterises and caches glyph bitmaps.

### 2.2 The `sfnt` facts we rely on (OpenType spec, Microsoft Learn; Apple TrueType Reference Manual)
* "All OpenType fonts use big-endian (network) byte order"; the table directory starts with `sfntVersion` `0x00010000` or `'OTTO'`, followed by `numTables` and 16-byte `TableRecord`s `{tag, checksum, offset, length}`.
* `head` (unitsPerEm at offset 18, `indexToLocFormat` at 50), `maxp` (`numGlyphs` at 4), `hhea` (ascender/descender/lineGap at 4/6/8, `numberOfHMetrics` at 34), `hmtx` (`LongHorMetric{advanceWidth, lsb}` × numberOfHMetrics, then lsb-only entries — glyphs beyond use the last advance).
* `cmap` format 4 ("Segment mapping to delta values", BMP): `segCountX2`, `endCode[]`, `startCode[]`, `idDelta[]`, `idRangeOffset[]` where idRangeOffset "is the number of bytes past the actual location of the idRangeOffset word"; format 12 ("Segmented coverage") for supplementary planes.
* `glyf` simple glyphs: `endPtsOfContours[]`, instructions, flags (`ON_CURVE_POINT 0x01`, `X_SHORT_VECTOR 0x02`, `Y_SHORT_VECTOR 0x04`, `REPEAT_FLAG 0x08`, `X_IS_SAME_OR_POSITIVE 0x10`, `Y_IS_SAME_OR_POSITIVE 0x20`), delta-encoded coordinates, implicit on-curve midpoints between consecutive off-curve (quadratic) points; `loca` short (×2) or long offsets.
* Real fonts on this machine (ground truth computed independently with Python `struct`): `SFNS.ttf` (7.8 MB, upem 2048, 2954 glyphs, asc 1980 / desc −432, cmap (0,3) format 4 with 207 segments, `'A'` → glyph 19 advance 1301), `Monaco.ttf` (upem 2048, 1678 glyphs, monospace advance 1229), `Geneva.ttf` (format 12 only).

### 2.3 Clean-room pure-`al` text architecture
`src/font.al` (parser), `src/font_glyph.al` (outline + rasteriser), `src/text.al` (shaping-lite, breaking, atlas):
1. **Parser**: table directory → offsets of `head/maxp/hhea/hmtx/cmap/loca/glyf/kern`; every read is a proven bounds-checked big-endian accessor; malformed input → `throws(FontError)`.
2. **Mapping**: format 4 and 12 lookups (binary search over segments/groups).
3. **Advance & kerning**: `hmtx` advances, legacy `kern` format 0 pair table (binary search on the `(left<<16)|right` key).
4. **Shaping-lite**: one glyph per scalar (UTF-8 decoding in pure `al`), advances in 26.6 fixed point scaled by `size / unitsPerEm`. Complex shaping (`GSUB/GPOS/morx`, bidi) is explicitly out of scope of this milestone.
5. **Line breaking**: greedy UAX #14 subset (break after spaces, mandatory break at LF), widths in 26.6.
6. **Glyph raster + atlas**: quadratic Bézier flattening → non-zero-winding scanline coverage with 4×4 supersampling into an A8 bitmap, packed by a **shelf/skyline packer** into a 512×512 A8 atlas; the GPU samples the atlas from a plain `device const uchar*` buffer (no texture upload API needed).

---

## 3. The irreducible macOS / iOS boundary

| Concern | macOS (AppKit) | iOS (UIKit) | `al-ui` normalized form |
| --- | --- | --- | --- |
| Process/app | `NSApplication.sharedApplication`, `setActivationPolicy:` | `UIApplicationMain` + delegate | — |
| Window | `NSWindow initWithContentRect:styleMask:backing:defer:` | `UIWindow(windowScene:)` | `Surface{w,h,scale}` |
| GPU surface | `CAMetalLayer` as `contentView.layer` (`wantsLayer = YES`) | `CAMetalLayer` as view layer (`+layerClass`) | `GpuSurface` (linear) |
| Vsync | `CADisplayLink` via `NSView/NSScreen displayLinkWithTarget:selector:` (macOS 14+), `CAMetalDisplayLink` (macOS 14/iOS 17), legacy `CVDisplayLink`; or `nextDrawable` back-pressure | `CADisplayLink` (`preferredFrameRateRange`, iOS 15+), `CAMetalDisplayLink` | `FrameTick{target_time, dt}` |
| Pointer | `NSEvent` types `LeftMouseDown=1`, `LeftMouseUp=2`, `MouseMoved=5`, `LeftMouseDragged=6`; `locationInWindow` | `UITouch` phases `Began/Moved/Stationary/Ended/Cancelled`, `preciseLocationInView:`, `majorRadius` | `PointerEvent{kind, id, x, y}` |
| Scroll | `ScrollWheel=22`, `scrollingDeltaX/Y`, `hasPreciseScrollingDeltas`, `phase`/`momentumPhase` | pan gesture translation/velocity (framework-computed) | `ScrollEvent{dx, dy, precise, phase}` |
| Keys | `KeyDown=10`, `FlagsChanged=12`, `keyCode`, `modifierFlags` | `UIPress`/`UIKey` (`keyCode`, `modifierFlags`) | `KeyEvent{code, mods}` |
| Magnify | `Magnify=30` | pinch | `GestureEvent{scale}` |

Everything to the right of the table (event routing, hit-testing, gestures, focus, scroll physics, layout, text, animation, display list, GPU command generation) is shared pure `al`. The platform-specific code is the left two columns only: `src/platform.al` is **≈150 lines of pure `al`** (no C, no Swift) using `ObjC.*` intrinsics plus three `native` libobjc/libSystem entry points.

> **Verified on this machine (inside `al test`):**
> * `objc_lookUpClass` (declared `native`) resolves `CAMetalLayer`, `MTLRenderPipelineDescriptor`, `MTLTextureDescriptor`, `MTLRenderPassDescriptor`, `NSValue`.
> * `dlopen("…/QuartzCore")` + `[CAMetalLayer new]`, `setDevice:`, `setPixelFormat:`; `drawableSize` (a by-value `CGSize`, i.e. an HFA in FP registers) is set through KVC with an `NSValue` built by `valueWithBytes:objCType:"{CGSize=dd}"`; `nextDrawable` returns a 128-px-wide drawable **headlessly** (no window).
> * FP-register arguments (`NSRect`, `CGFloat`) are passed through the `native` declaration of libobjc's exported `objc_msgSend_debug` alias with `f64` parameters (AAPCS64 HFAs travel in `d0–d3`), e.g. `[NSNumber numberWithDouble:2.75]` round-trips exactly.
> * Frame timestamps come from `mach_absolute_time` (libSystem).
>
> **Not verified here:** creating an `NSWindow` and pumping `NSEvent`s requires the main thread and a WindowServer session, which `al test`'s worker threads do not provide; iOS requires `UIApplicationMain` with an Objective-C delegate class, which needs a C-ABI function pointer that `al` cannot currently export. Those entry points are specified in `src/platform.al` but exercised only through their pure-`al` normalisation functions with synthetic `NSEvent`/`UITouch` values.

---

## 4. Full pure-`al` framework blueprint

### 4.1 Data structures (all SoA, all flat, zero GC)
* **`SignalGraph`** (`src/signals.al`): columns `value:i64`, `version:u64`, `rank:u32`, `op:u8`, `dep_a/dep_b:u32`, `dirty:u8`, `recompute:u32`; bucket queue by rank; global `epoch`.
* **`NodeArena`** (`src/tree.al`): `kind:u8`, `gen:u32`, `parent/first_child/next_sibling/last_child:u32`, `key:u64`, `flags:u8`, layout props (`spacing`, `pad_*`, `min/max_*`, `flex`, `align`), resolved frames `fx/fy/fw/fh:i32` (26.6 fixed), `text_id`, `color:u32`; `KeyIndex` open-addressing table `(parent,key) → slot`; free list for O(1) slot reuse; handles are `u64 = gen << 32 | slot`.
* **`DisplayList`** (`src/render.al`): `kind:u8`, `x/y/w/h:f32`, `radius:f32`, `color:u32`, `color2:u32`, `param:f32`, `clip:u16`, `node:u32`; previous-frame bounds per node for damage.
* **GPU resources** (`src/render_metal.al`, `src/platform.al`): `linear struct` wrappers — must be released on every path (`defer`).
* **Fonts**: `FontFace` (offsets into one immutable byte buffer), `GlyphAtlas` (A8 bytes + shelf state), `TextRun` (glyph ids + 26.6 advances).

### 4.2 Frame pipeline
```
Input (normalize, route, hit-test, focus)            src/input.al
  -> Signal propagation (rank-ordered, cut-off)      src/signals.al
  -> Incremental reconcile (keys, O(1) window)        src/tree.al
  -> Bounded single-pass layout (26.6 fixed point)   src/layout.al
  -> Spring physics & timelines (closed form)         src/animation.al
  -> DisplayList + dirty-rect damage & culling        src/render.al
  -> Metal instanced SDF draw  |  software raster      src/render_metal.al | src/render_raster.al
```

### 4.3 `FormalSAT` proof obligations per stage (all discharged by `al test`)
| Stage | Obligation (examples of `spec` clauses) |
| --- | --- |
| Geometry | clamp in range; `Rect.intersect` non-negative size; `inset` never negative; `contains` matches half-open bounds; 26.6 conversions overflow-free |
| Signals | rank of derived > ranks of deps; slot indices `< capacity`; op arithmetic overflow-free (saturating) |
| Tree | handle pack/unpack round-trip; generation increment wraps safely; key-index probe `<= mask` |
| Virtualization | `first <= last <= count`; pool slot `< pool_size` |
| Layout | constrained sizes in `[min,max]` and `>= 0`; recursion depth `<= 64`; distribution never exceeds available space |
| Fonts | every big-endian read in bounds; scaled advances overflow-free; atlas rects inside atlas |
| Render | instance count `<= capacity`; damage union contains inputs; scissor rect clamped to framebuffer |
| Input | focus index `< count` with wrap; hit-test returns a live node or none; rubber-band offset bounded |
| Platform | `linear` GPU/surface handles released exactly once on all paths (checker), typed `throws(UiPlatformError)` |
