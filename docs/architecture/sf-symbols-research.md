# SF Symbols, Variable Fonts & SVG Symbol Sources — Evidence-First Research

> **Host Environment:** macOS 27.2 (`26B123`, Apple Silicon ARM64), Xcode SDK `Symbols.framework` v207.
> **Method:** Direct read-only inspection of shipped macOS system bundles, OpenType binary tables, public SDK TBDs, live AppKit `NSImage` rendering into `CGPDFContext`, and read-only Objective-C runtime class introspection (`class_copyMethodList`).
> Every claim below is tagged **OBSERVED** (directly measured on this machine) or **INFERRED** (deduced from observed artifacts and Apple documentation).

---

## 1. Where SF Symbols Live on macOS

### OBSERVED
1. **System Catalog Location:** SF Symbols live in `/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/`:
   - `Assets.car` — `118,706,056` bytes (`~113 MiB`), magic header `42 4f 4d 53 74 6f 72 65 00 00 00 01` (`BOMStore` v1 archive).
   - Companion metadata files:
     - `name_availability.plist` (`324,763` bytes) — maps every canonical symbol name (e.g. `"0.circle" => "2019"`, `"00.circle.ar" => "2023.2"`) to its introduction release.
     - `symbol_categories.plist` (`337,888` bytes), `symbol_order.plist` (`270,303` bytes), `symbol_search.plist` (`151,190` bytes).
     - `nofill_to_fill.strings` (`176,383` bytes), `name_aliases.strings` (`78,546` bytes), `semantic_to_descriptive_name.strings` (`413` bytes).
     - `symbol_restrictions.strings` (`41,341` bytes) — per-symbol legal/usage restrictions (e.g. `"airplay.audio" => "This symbol may not be modified and may only be used to refer to Apple's AirPlay."`).
2. **NOT in System Font PUA:** Inspecting `/System/Library/Fonts/SFNS.ttf` (`7.87 MiB`) `cmap` Format 12 (`pid=0, eid=4`, `1,463` groups) shows only **`13` BMP PUA** codepoints (`U+E000..U+F8FF`) and **`1` Supplementary PUA** codepoint (`>= U+F0000`). Shipped macOS SF Symbols are **not** stored as PUA glyphs in `SFNS.ttf`.

### INFERRED
- Third-party references to SF Symbols living in `U+100000+` PUA refer to Apple's standalone downloadable *SF Pro* design font installed for Figma/Sketch mockups, not the runtime macOS system font stack.

---

## 2. How Apple Stores Layers, Motion Groups & macOS 26/27 `DrawOn` Data

### OBSERVED
Read-only Objective-C runtime introspection of `/System/Library/PrivateFrameworks/CoreUI.framework` on macOS 27.2 reveals the exact runtime object model behind `NSSymbolImageRep`:

1. **`CUINamedVectorGlyph` (`187` selectors):**
   - Loads **three vector masters** (`Ultralight`, `Regular`, `Black`) from `Assets.car` and continuously interpolates paths, alignment rects, anchors, cap heights, baseline offsets, stroke widths, and draw attachments across continuous weight and size:
     - `initWithName:scaleFactor:deviceIdiom:pointSize:continuousWeight:continuousSize:interpolatedFromRegular:ultralight:black:fromCatalog:themeRef:`
     - `_interpolatedPathWithWeight:glyphSize:fromUltralightSmall:regularSmall:blackSmall:`
     - `_interpolatedStrokeWidthWithWeight:glyphSize:fromUltralight:regular:black:`
     - `_createInterpolatedDrawAttachmentDataStoreWithWeight:glyphSize:fromUltralight:regular:black:`
   - Exposes `hierarchicalLayers`, `hierarchyLevels`, `hierarchicalLayerThresholds`, `layerStackWithDisplayScale:forTargetSize:`, and rendering-mode draw entry points (`Monochrome`, `Hierarchical`, `Palette`, `Multicolor`).
2. **`CUIVectorGlyphLayer` (`54` selectors) + Subclasses:**
   - Parses CSS/SVG-style layer metadata (`_readCSSAttributes:styleAttributes:`).
   - Layer identity & styling: `name`, `index`, `sublayers`, `path`, `shape`, `strokeWidth`, `opacity`, `lineCap`, `lineJoin`, `isEraserLayer`, `isPassthrough`, `tags`, `valueThreshold`, `gradientType`, `gradientAlignsToLayer`.
   - Subclasses:
     - `CUIVectorGlyphHierarchicalLayer` (`hierarchyLevel` — Primary / Secondary / Tertiary).
     - `CUIVectorGlyphMulticolorLayer` (`fillColor`, `fillColorName`, `strokeColor`, `strokeColorName`).
   - **macOS 26/27 `DrawOn` / `DrawOff` & Motion Annotations:**
     - `motionGroup` — integer/group ordering for staged `byLayer` / `individually` reveals.
     - `drawAttachments` — authored draw-path attachment store attached to layers.
     - `participatesInVariableDraw`, `supportsVariableDraw`, `variableDrawLength`, `variableDrawOffset`.
     - `copyClipShapeWithStartProgress:endProgress:` — clips a layer shape between normalized `[start, end]` draw progress.
     - `alwaysBreathes`, `alwaysPulses`, `alwaysRotates`.

### INFERRED
- Inside `Assets.car`, each SF Symbol rendition stores a compressed SVG/CoreUI vector glyph document containing the 3 masters (`Ultralight`, `Regular`, `Black`) with matching point topologies so CoreUI can interpolate vertex positions linearly across weight/size, plus per-layer CSS/class annotations for hierarchy levels, motion groups, and DrawOn guide attachments.

---

## 3. What Public Darwin APIs Expose (Without Private API)

### OBSERVED
1. **`AppKit` `NSImage(systemSymbolName:accessibilityDescription:)` + `NSImage.SymbolConfiguration`:**
   - Returns an `NSImage` backed by a single private `NSSymbolImageRep` (`size=(18,13)`, `pixelsWide=0`).
   - Applying `NSImage.SymbolConfiguration(pointSize: 48, weight: .regular)` + `hierarchicalColor` / `paletteColors` / `preferringMulticolor` produces a configured `NSImage` (`size=(63,46)`).
   - `cgImage(forProposedRect:context:hints:)` yields an exact Retina RGBA bitmap (`126×92`, `16 bpc / 64 bpp` wide-gamut or `8 bpc` when drawn into an RGBA8 `CGBitmapContext`).
   - **Important negative observation:** Drawing `NSImage(systemSymbolName:)` into an in-memory `CGPDFContext` produced `10,698` bytes containing `/Image` (a **raster XObject**), **not** vector PDF path operators.
2. **Public `Symbols.framework` (`Symbols.tbd`, current-version `207`):**
   - Exports declarative effect value types (`DrawOnSymbolEffect`, `DrawOffSymbolEffect`, `ReplaceSymbolEffect`, `PulseSymbolEffect`, `ScaleSymbolEffect`, `BounceSymbolEffect`, `BreatheSymbolEffect`, `RotateSymbolEffect`, `WiggleSymbolEffect`, `VariableColorSymbolEffect`, `DrawLayerBehavior`) bridging to `NSSymbolEffect` / `NSSymbolContentTransition`.
   - Does **not** export vector outlines, layer trees, motion groups, or raw draw-attachment paths.

---

## 4. Legal, License & Private-Format Risks (Stated Plainly)

1. **Apple Platform Exclusivity (License Risk):**
   - Under the *Apple Xcode and Apple SDKs Agreement*, SF Symbols are licensed **exclusively for use on Apple platforms** (macOS, iOS, iPadOS, watchOS, tvOS, visionOS).
   - **Consequence for `al`:** Any SF Symbols runtime loader MUST be strictly **Darwin-only** (`OS == .macOS` / `.iOS`, guarded so non-Darwin targets cannot link or emit Apple symbol calls), and this repository must **never** bundle or redistribute Apple SF Symbols artwork or extracted `Assets.car` payloads.
2. **Trademarked & Restricted Symbols (License Risk):**
   - As directly observed in `symbol_restrictions.strings`, Apple prohibits modifying or repurposing restricted symbols (`accessibility*`, `airplay.*`, `airpod.*`, `icloud.*`, `applelogo`, etc.) outside references to the corresponding Apple technology.
3. **Private API & Private Binary Format Risk:**
   - Calling `CoreUI.framework` (`CUINamedVectorGlyph`, `CUIVectorGlyphLayer`, `drawAttachments`) directly is **private API**: subject to App Store Review rejection (Guideline 2.5.1) and silent breakage across macOS point releases.
   - Directly parsing `/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources/Assets.car` (`BOMStore` + private CoreUI `CAR` rendition headers) depends on an undocumented private binary format and bypasses public OS APIs.

### Recommended Safe Architecture for `stdlib/ui`
- **Public Darwin-only runtime source (`stdlib/ui/sf_symbols.al`):**
  - Uses **100% public AppKit/CoreGraphics APIs only** (`NSImage.imageWithSystemSymbolName:accessibilityDescription:` + `NSImageSymbolConfiguration` → `CGBitmapContext` RGBA8 rasterization) for zero-private-API App-Store-safe SF Symbol rendering on macOS, paired with `VectorOutline` SVG template import for custom layered symbols (Apple's documented SF Symbols SVG template format — `<g id="Regular-M">` with standard SVG paths, `id` layer tags, and custom draw-on centerline groups!).
  - Full layered vector outlines, `MagicReplace` layer matching, and `DrawOn` centerlines work **cross-platform with zero private API** via our **Variable Font (`fvar`/`avar`/`gvar`/`HVAR`/`MVAR`)** and **SVG (`<g id="...">`, `<path>`, `<stroke>`)** sources feeding one unified `VectorOutline`!

---

## 5. Companion Findings: OpenType Variable Fonts on macOS 27.2

### OBSERVED
Inspecting the shipped macOS system fonts directly confirms full OpenType `glyf` + Variable Font tables:

| System Font | Size | `fvar` Axes (min / default / max) | Named Instances | Variation Tables Present |
|---|---|---|---|---|
| `/System/Library/Fonts/SFNS.ttf` | `7.87 MiB` | `wdth` (`30/100/150`), `opsz` (`17/28/96`), `GRAD` (`400/400/1000`), `wght` (`1/400/1000`) | `369` | `fvar`, `avar`, `gvar` (`6.75 MiB`), `HVAR` (`48.8 KiB`), `MVAR` (`1.0 KiB`) |
| `/System/Library/Fonts/SFNSRounded.ttf` | `1.77 MiB` | `GRAD` (`400/400/1000`), `wght` (`1/400/1000`) | `46` | `fvar`, `gvar` (`909 KiB`), `HVAR` (`8.3 KiB`), `MVAR` (`114 B`) |
| `/System/Library/Fonts/SFNSMono.ttf` | `219 KiB` | `YAXS` (`294.7/294.7/900`), `wght` (`294.7/294.7/900`) | `6` | `fvar`, `gvar` (`98 KiB`), `HVAR` (`66 B`), `MVAR` (`126 B`) |

All three system fonts use **TrueType `glyf` outlines + `gvar` point deltas + `HVAR` advance deltas** (no `CFF`/`CFF2`), meaning two variable instances of the same glyph share **exact identical contour and point counts** — ideal for zero-allocation weight/optical-size/grade morphing in `VectorOutline`!
