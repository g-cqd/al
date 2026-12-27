/// Darwin-only Apple SF Symbols runtime loader, Retina `R8` alpha & `RGBA8` multicolor/hierarchical
/// rasterizer, and SVG template importer (`al.std.graphics.vector.sf_symbols`).
///
/// ## License & Public-API Guarantee
/// - **Apple Platform Exclusivity:** Under the Apple Xcode & Apple SDKs Agreement, SF Symbols are
///   licensed exclusively for Apple platforms. This module does NOT bundle any Apple artwork and
///   only resolves system symbols via Apple's **100% public AppKit & CoreGraphics APIs** (`NSImage`,
///   `NSImageSymbolConfiguration`, `NSColor`, `CGImageForProposedRect:context:hints:`,
///   `CGBitmapContextCreate`, and `CGContextDrawImage`) when running on Darwin — zero private
///   `CoreUI` calls, zero `Assets.car` reverse-parsing, and zero Darwin externs emitted on Linux
///   or `wasm32` (even at `-O0`!).
proven mod al.std.graphics.vector.sf_symbols

use al.std.graphics.vector.svg
use al.std.graphics.vector.vector_outline
use al.std.graphics.vector.vector_types
use al.std.math.float_math
use al.std.platform.objc.objc_object
use al.std.platform.objc.objc_runtime
use al.std.text.markup.document
use al.std.text.markup.parser
use al.std.text.markup.tape

@target(darwin)
extern "C" {
    fun dlopen(_ path: Str, _ mode: i32) -> u64
    fun sel_getUid(_ name: u64) -> u64
    fun class_getClassMethod(_ cls: u64, _ sel: u64) -> u64
    fun method_getImplementation(_ method: u64) -> u64
    fun CGColorSpaceCreateDeviceRGB() -> u64
    fun CGColorSpaceRelease(_ cs: u64)
    fun CGBitmapContextCreate(
        _ data: u64, _ width: usize, _ height: usize, _ bitsPerComponent: usize,
        _ bytesPerRow: usize, _ space: u64, _ bitmapInfo: u32
    ) -> u64
    fun CGContextDrawImage(_ ctx: u64, _ x: f64, _ y: f64, _ w: f64, _ h: f64, _ image: u64)
    fun CGContextRelease(_ ctx: u64)
}

/// Apple SF Symbol rendering mode (`NSImageSymbolConfiguration` monochrome, hierarchical, palette, or multicolor).
pub enum SFSymbolRenderMode: u32 {
    /// Single-color monochrome mask (default `R8` `FontAtlas` mode).
    case monochrome = 0
    /// Multi-opacity hierarchical depth layers derived from a single primary color.
    case hierarchical = 1
    /// Explicit palette-colored layers.
    case palette = 2
    /// Apple-authored full-color multicolor symbol rendering (e.g. green badges, yellow suns, red warnings).
    case multicolor = 3
}

/// Apple SF Symbol scale preset constants matching `NSImage.SymbolScale`.
pub struct SFSymbolScale: Sendable {
    /// Small symbol scale (`NSImageSymbolScaleSmall = 1`).
    pub static let small: i64 = 1
    /// Medium symbol scale (`NSImageSymbolScaleMedium = 2`).
    pub static let medium: i64 = 2
    /// Large symbol scale (`NSImageSymbolScaleLarge = 3`).
    pub static let large: i64 = 3
}

/// Apple SF Symbol weight constants matching `NSFontWeight` (`-0.8..+0.62`).
pub struct SFSymbolWeight: Sendable {
    /// Ultralight (`-0.8`).
    pub static let ultralight: f64 = -0.8
    /// Light (`-0.4`).
    pub static let light: f64 = -0.4
    /// Regular (`0.0`).
    pub static let regular: f64 = 0.0
    /// Medium (`0.23`).
    pub static let medium: f64 = 0.23
    /// Semibold (`0.3`).
    pub static let semibold: f64 = 0.3
    /// Bold (`0.4`).
    pub static let bold: f64 = 0.4
    /// Black (`0.62`).
    pub static let black: f64 = 0.62
}

/// Public-API Darwin SF Symbol descriptor (size metrics & live availability).
pub struct SFSymbolInfo: Sendable {
    /// `true` when the named SF Symbol exists on the current Darwin host.
    pub let available: bool
    /// Logical width in points at the configured `pointSize` / `weight`.
    pub let width: f32
    /// Logical height in points at the configured `pointSize` / `weight`.
    pub let height: f32
    /// Stable 64-bit FNV-1a hash of the symbol name (for cross-frame transition identity).
    pub let nameHash: u64
}

/// Result descriptor from `SFSymbols.rasterizeAlpha` / `SFSymbols.rasterizeRgba` (exact Retina bitmap metrics).
pub struct SFSymbolBitmap: Sendable {
    /// `true` when the symbol resolved and rasterized cleanly into the output pixel buffer.
    pub let valid: bool
    /// Rasterized bitmap width in physical pixels (`0` when `!valid`).
    pub let pixelWidth: u32
    /// Rasterized bitmap height in physical pixels (`0` when `!valid`).
    pub let pixelHeight: u32
    /// Logical width in points (`pixelWidth / backingScale`).
    pub let logicalWidth: f32
    /// Logical height in points (`pixelHeight / backingScale`).
    pub let logicalHeight: f32
}

/// Public Darwin-only SF Symbols runtime query, Retina `R8`/`RGBA8` rasterizer & SVG template loader.
pub struct SFSymbols: Sendable {
    private static fun ensureAppKitLoaded() {
        switch Target.os {
            case .macOS, .iOS {
                let _ak: u64 = unsafe { dlopen("/System/Library/Frameworks/AppKit.framework/AppKit", 1) }
            }
            default { }
        }
    }

    /// Returns `true` when the current host is Darwin with AppKit `NSImage` SF Symbol support available.
    pub static var isSupportedHost: bool {
        switch Target.os {
            case .macOS, .iOS {
                SFSymbols.ensureAppKitLoaded()
                let cls: ObjCClass = ObjCRuntime.lookupClass("NSImage", image: .appKit)
                let cfgCls: ObjCClass = ObjCRuntime.lookupClass("NSImageSymbolConfiguration", image: .appKit)
                cls.isValid && cfgCls.isValid
            }
            default { false }
        }
    }

    private static fun makeNsColor(rgba: u32) -> ObjCObject {
        switch Target.os {
            case .macOS, .iOS {
                let colorCls: ObjCClass = ObjCRuntime.lookupClass("NSColor", image: .appKit)
                if !colorCls.isValid { return ObjCObject.null }
                let selName: Str = "colorWithSRGBRed:green:blue:alpha:"
                let selAddr: u64 = selName
                let sel: u64 = unsafe { sel_getUid(selAddr) }
                let meth: u64 = sel != 0 ? unsafe { class_getClassMethod(colorCls.rawAddress, sel) } : 0
                let imp: u64 = meth != 0 ? unsafe { method_getImplementation(meth) } : 0
                if imp == 0 { return ObjCObject.null }
                let r: f64 = (((rgba >> 24) & 0xFF) as f64) / 255.0
                let g: f64 = (((rgba >> 16) & 0xFF) as f64) / 255.0
                let b: f64 = (((rgba >> 8) & 0xFF) as f64) / 255.0
                let a: f64 = ((rgba & 0xFF) as f64) / 255.0
                let fnColor: (u64, u64, f64, f64, f64, f64) -> u64 = unsafe { UnsafeRawBuffer.u64ToPointer(imp) }
                unsafe { ObjCObject.fromRaw(fnColor(colorCls.rawAddress, sel, r, g, b, a)) }
            }
            default { ObjCObject.null }
        }
    }

    private static fun buildPaletteConfig(_ cfgCls: ObjCClass, primaryRGBA: u32, secondaryRGBA: u32) -> ObjCObject {
        switch Target.os {
            case .macOS, .iOS {
                let arrCls: ObjCClass = ObjCRuntime.lookupClass("NSMutableArray", image: .foundation)
                let c0: ObjCObject = SFSymbols.makeNsColor(rgba: primaryRGBA)
                if !arrCls.isValid || c0.isNull { return ObjCObject.null }
                let arr: ObjCObject = unsafe { arrCls.send0("array") }
                if arr.isNull { return ObjCObject.null }
                unsafe { arr.callVoidObject("addObject:", c0) }
                if secondaryRGBA != 0 {
                    let c1: ObjCObject = SFSymbols.makeNsColor(rgba: secondaryRGBA)
                    if c1.isValid { unsafe { arr.callVoidObject("addObject:", c1) } }
                }
                unsafe { cfgCls.send1UInt("configurationWithPaletteColors:", arr.rawAddress) }
            }
            default { ObjCObject.null }
        }
    }

    private static fun buildModeConfig(_ cfgCls: ObjCClass, mode: SFSymbolRenderMode, primaryRGBA: u32, secondaryRGBA: u32) -> ObjCObject {
        switch Target.os {
            case .macOS, .iOS {
                switch mode {
                    case .monochrome { unsafe { cfgCls.send0("configurationPreferringMonochrome") } }
                    case .multicolor { unsafe { cfgCls.send0("configurationPreferringMulticolor") } }
                    case .hierarchical {
                        let col: ObjCObject = SFSymbols.makeNsColor(rgba: primaryRGBA)
                        col.isValid ? unsafe { cfgCls.send1UInt("configurationWithHierarchicalColor:", col.rawAddress) } : ObjCObject.null
                    }
                    case .palette { SFSymbols.buildPaletteConfig(cfgCls, primaryRGBA: primaryRGBA, secondaryRGBA: secondaryRGBA) }
                }
            }
            default { ObjCObject.null }
        }
    }

    private static fun buildSymbolConfig(
        _ cfgCls: ObjCClass, pointSize: f64, weight: f64, scale: i64,
        mode: SFSymbolRenderMode, primaryRGBA: u32, secondaryRGBA: u32
    ) -> ObjCObject {
        switch Target.os {
            case .macOS, .iOS {
                let sc: i64 = (scale >= 1 && scale <= 3) ? scale : 2
                let selName: Str = "configurationWithPointSize:weight:scale:"
                let selAddr: u64 = selName
                let sel: u64 = unsafe { sel_getUid(selAddr) }
                let meth: u64 = sel != 0 ? unsafe { class_getClassMethod(cfgCls.rawAddress, sel) } : 0
                let imp: u64 = meth != 0 ? unsafe { method_getImplementation(meth) } : 0
                var szCfg: ObjCObject = ObjCObject.null
                if imp != 0 {
                    let fnCfg: (u64, u64, f64, f64, i64) -> u64 = unsafe { UnsafeRawBuffer.u64ToPointer(imp) }
                    szCfg = unsafe { ObjCObject.fromRaw(fnCfg(cfgCls.rawAddress, sel, pointSize, weight, sc)) }
                }
                if szCfg.isNull { szCfg = unsafe { cfgCls.send1UInt("configurationWithScale:", sc) } }
                let modeCfg: ObjCObject = SFSymbols.buildModeConfig(cfgCls, mode: mode, primaryRGBA: primaryRGBA, secondaryRGBA: secondaryRGBA)
                if szCfg.isValid && modeCfg.isValid {
                    let merged: ObjCObject = unsafe { szCfg.send1("configurationByApplyingConfiguration:", modeCfg) }
                    if merged.isValid { return merged }
                }
                szCfg
            }
            default { ObjCObject.null }
        }
    }

    private static fun resolveConfiguredImage(
        _ name: Str, pointSize: f64, weight: f64, scale: i64,
        mode: SFSymbolRenderMode, primaryRGBA: u32, secondaryRGBA: u32
    ) -> ObjCObject {
        switch Target.os {
            case .macOS, .iOS {
                SFSymbols.ensureAppKitLoaded()
                let nsImageCls: ObjCClass = ObjCRuntime.lookupClass("NSImage", image: .appKit)
                let cfgCls: ObjCClass = ObjCRuntime.lookupClass("NSImageSymbolConfiguration", image: .appKit)
                if !nsImageCls.isValid || !cfgCls.isValid { return ObjCObject.null }
                let rawBase: u64 = unsafe { ObjC.msg2(
                    nsImageCls.rawAddress,
                    "imageWithSystemSymbolName:accessibilityDescription:",
                    ObjC.nsstring(name),
                    0
                ) }
                let baseImg: ObjCObject = unsafe { ObjCObject.fromRaw(rawBase) }
                if baseImg.isNull { return ObjCObject.null }
                let cfg: ObjCObject = SFSymbols.buildSymbolConfig(
                    cfgCls, pointSize: pointSize, weight: weight, scale: scale,
                    mode: mode, primaryRGBA: primaryRGBA, secondaryRGBA: secondaryRGBA
                )
                let img: ObjCObject = cfg.isValid ? unsafe { baseImg.send1("imageWithSymbolConfiguration:", cfg) } : baseImg
                img.isValid ? img : baseImg
            }
            default { ObjCObject.null }
        }
    }

    /// Queries a system SF Symbol by canonical `name` (e.g. `"wifi"`, `"heart.fill"`) using Apple's
    /// 100% public `NSImage.imageWithSystemSymbolName:accessibilityDescription:` + `NSImageSymbolConfiguration`.
    pub static fun query(
        _ name: Str, pointSize: f64 = 24.0, weight: f64 = 0.0, scale: i64 = 2
    ) -> SFSymbolInfo {
        let nameHash: u64 = VectorHash.str64(name)
        switch Target.os {
            case .macOS, .iOS {
                let ptF: f32 = FloatMath.clamp(FloatMath.sanitize(pointSize as f32, fallback: 24.0), lower: 6.0, upper: 256.0)
                let wtF: f32 = FloatMath.clamp(FloatMath.sanitize(weight as f32, fallback: 0.0), lower: -0.8, upper: 0.8)
                let pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
                defer { unsafe { pool.pop() } }
                let img: ObjCObject = SFSymbols.resolveConfiguredImage(
                    name, pointSize: ptF as f64, weight: wtF as f64, scale: scale,
                    mode: .monochrome, primaryRGBA: 0xFFFF_FFFF, secondaryRGBA: 0
                )
                if img.isNull { return SFSymbolInfo(available: false, width: 0.0, height: 0.0, nameHash: nameHash) }
                var scratch = Span<f64>(stack: 4)
                unsafe { img.callPoint("size", scratch: scratch.rawPtr as u64) }
                let w: f32 = FloatMath.max(FloatMath.sanitize(scratch[0] as f32, fallback: 0.0), 0.0)
                let h: f32 = FloatMath.max(FloatMath.sanitize(scratch[1] as f32, fallback: 0.0), 0.0)
                SFSymbolInfo(available: w > 0.0 && h > 0.0, width: w, height: h, nameHash: nameHash)
            }
            default { SFSymbolInfo(available: false, width: 0.0, height: 0.0, nameHash: nameHash) }
        }
    }

    private static fun emptyBitmap() -> SFSymbolBitmap {
        SFSymbolBitmap(valid: false, pixelWidth: 0, pixelHeight: 0, logicalWidth: 0.0, logicalHeight: 0.0)
    }

    private static fun drawCgIntoBuffer(_ cgImg: u64, pxW: usize, pxH: usize, isRgba: bool, outBuf: inout Span<u8>) -> bool {
        switch Target.os {
            case .macOS, .iOS {
                let bpp: usize = isRgba ? 4 : 1
                let bytes: usize = pxW *% pxH *% bpp
                if cgImg == 0 || bytes == 0 || bytes > outBuf.count { return false }
                for i in 0..bytes { outBuf[i] = 0 }
                let cs: u64 = isRgba ? unsafe { CGColorSpaceCreateDeviceRGB() } : 0
                if isRgba && cs == 0 { return false }
                let bmpInfo: u32 = isRgba ? 1 : 7
                let ctx: u64 = unsafe { CGBitmapContextCreate(outBuf.rawPtr as u64, pxW, pxH, 8, pxW *% bpp, cs, bmpInfo) }
                if ctx != 0 {
                    unsafe { CGContextDrawImage(ctx, 0.0, 0.0, pxW as f64, pxH as f64, cgImg) }
                    unsafe { CGContextRelease(ctx) }
                }
                if cs != 0 { unsafe { CGColorSpaceRelease(cs) } }
                ctx != 0
            }
            default { false }
        }
    }

    private static fun rasterizeInternal(
        _ name: Str, pointSize: f32, weight: f32, symbolScale: u32, backingScale: f32,
        mode: SFSymbolRenderMode, primaryRGBA: u32, secondaryRGBA: u32, isRgba: bool, outBuf: inout Span<u8>
    ) -> SFSymbolBitmap {
        switch Target.os {
            case .macOS, .iOS {
                let pt: f32 = FloatMath.clamp(FloatMath.sanitize(pointSize, fallback: 20.0), lower: 6.0, upper: 256.0)
                let wt: f32 = FloatMath.clamp(FloatMath.sanitize(weight, fallback: 0.0), lower: -0.8, upper: 0.8)
                let bs: f32 = FloatMath.clamp(FloatMath.sanitize(backingScale, fallback: 2.0), lower: 1.0, upper: 4.0)
                let sc: i64 = (symbolScale >= 1 && symbolScale <= 3) ? (symbolScale as i64) : 2
                let pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
                defer { unsafe { pool.pop() } }
                let img: ObjCObject = SFSymbols.resolveConfiguredImage(
                    name, pointSize: pt as f64, weight: wt as f64, scale: sc,
                    mode: mode, primaryRGBA: primaryRGBA, secondaryRGBA: secondaryRGBA
                )
                if img.isNull { return SFSymbols.emptyBitmap() }
                var sz = Span<f64>(stack: 4)
                unsafe { img.callPoint("size", scratch: sz.rawPtr as u64) }
                let logW: f32 = FloatMath.sanitize(sz[0] as f32, fallback: 0.0)
                let logH: f32 = FloatMath.sanitize(sz[1] as f32, fallback: 0.0)
                if logW <= 0.0 || logH <= 0.0 { return SFSymbols.emptyBitmap() }
                let pxW = FloatMath.clamp(FloatMath.floor(logW * bs + 0.5), lower: 1.0, upper: 512.0) as u32
                let pxH = FloatMath.clamp(FloatMath.floor(logH * bs + 0.5), lower: 1.0, upper: 512.0) as u32
                var prop = Span<f64>(stack: 4)
                prop[0] = 0.0
                prop[1] = 0.0
                prop[2] = sz[0]
                prop[3] = sz[1]
                let cgImg: u64 = unsafe { ObjC.msg3(img.rawAddress, "CGImageForProposedRect:context:hints:", prop.rawPtr as u64, 0, 0) }
                if !SFSymbols.drawCgIntoBuffer(cgImg, pxW: pxW as usize, pxH: pxH as usize, isRgba: isRgba, &outBuf) {
                    return SFSymbols.emptyBitmap()
                }
                SFSymbolBitmap(
                    valid: true, pixelWidth: pxW, pixelHeight: pxH,
                    logicalWidth: (pxW as f32) / bs, logicalHeight: (pxH as f32) / bs
                )
            }
            default { SFSymbols.emptyBitmap() }
        }
    }

    /// Rasterizes a macOS system SF Symbol directly into Retina `R8` alpha coverage bytes `outAlpha[0..(pxW * pxH)]`.
    /// Pass `mode: .hierarchical` to preserve Apple's multi-opacity hierarchical depth layers in `R8` alpha!
    pub static fun rasterizeAlpha(
        _ name: Str, pointSize: f32, weight: f32 = 0.0, symbolScale: u32 = 2,
        backingScale: f32 = 2.0, outAlpha: inout Span<u8>, mode: SFSymbolRenderMode = .monochrome
    ) -> SFSymbolBitmap {
        SFSymbols.rasterizeInternal(
            name, pointSize: pointSize, weight: weight, symbolScale: symbolScale, backingScale: backingScale,
            mode: mode, primaryRGBA: 0xFFFF_FFFF, secondaryRGBA: 0, isRgba: false, outBuf: &outAlpha
        )
    }

    /// Rasterizes a macOS system SF Symbol into premultiplied `RGBA8` pixels `outRgba[0..(pxW * pxH * 4)]`
    /// supporting `.multicolor`, `.hierarchical`, `.palette`, and `.monochrome` rendering modes (`0` leaks!).
    pub static fun rasterizeRgba(
        _ name: Str, pointSize: f32, weight: f32 = 0.0, symbolScale: u32 = 2,
        backingScale: f32 = 2.0, mode: SFSymbolRenderMode = .multicolor,
        primaryRGBA: u32 = 0xFFFF_FFFF, outRgba: inout Span<u8>, secondaryRGBA: u32 = 0
    ) -> SFSymbolBitmap {
        SFSymbols.rasterizeInternal(
            name, pointSize: pointSize, weight: weight, symbolScale: symbolScale, backingScale: backingScale,
            mode: mode, primaryRGBA: primaryRGBA, secondaryRGBA: secondaryRGBA, isRgba: true, outBuf: &outRgba
        )
    }

    /// Imports an Apple-documented SF Symbols SVG template string into `dest` (`VectorOutline`),
    /// preserving named layers (`idHash`), motion groups (`data-motion-group`), and `DrawOn` centerlines.
    ///
    /// ```al
    /// let dst: VectorOutline = VectorOutline(maxPoints: 64, maxContours: 8, maxLayers: 4)
    /// let ok: bool = SFSymbols.importTemplate(
    ///     "<svg viewBox=\"0 0 24 24\"><circle id=\"dot\" cx=\"12\" cy=\"12\" r=\"6\"/></svg>",
    ///     into: dst
    /// )
    /// ok && dst.findLayerByHash(VectorHash.str64("dot")) == 0
    /// ```
    pub static fun importTemplate(_ svgTemplate: Str, into dest: VectorOutline) -> bool {
        SVGImporter.parseString(svgTemplate, into: dest)
    }
}

suite "al.std.graphics.vector.sf_symbols Darwin public SF Symbols & template importer" {
    test "queries & rasterizes macOS system SF Symbol 'wifi' (R8) and 'sun.max.fill' (RGBA8 multicolor)" {
        let wifi: SFSymbolInfo = SFSymbols.query("wifi", pointSize: 32.0, weight: SFSymbolWeight.regular)
        let missing: SFSymbolInfo = SFSymbols.query("nonexistent.symbol.al.test.9999")
        let tpl: Span<u8> = """
            <svg viewBox="0 0 24 24">
              <g id="arc1" fill="none" stroke="#0A84FF" stroke-width="2" data-motion-group="1">
                <path d="M4,12 A8,8 0 0,1 20,12"/>
              </g>
            </svg>
            """
        let sk: u32 = VectorSourceKind.sfSymbol
        let out = VectorOutline(maxPoints: 128, maxContours: 8, maxLayers: 4, sourceKind: sk)
        let tplOK: bool = unsafe { SVGImporter.parseBytes(tpl.rawPtr as u64, length: tpl.count as u64, into: out) }
        var alpha = Span<u8>.allocate(count: 128 * 128)
        var rgba = Span<u8>.allocate(count: 128 * 128 * 4)
        defer { alpha.deallocate() }
        defer { rgba.deallocate() }
        let bmp: SFSymbolBitmap = SFSymbols.rasterizeAlpha("wifi", pointSize: 20.0, outAlpha: &alpha)
        let mcBmp: SFSymbolBitmap = SFSymbols.rasterizeRgba("sun.max.fill", pointSize: 20.0, mode: .multicolor, outRgba: &rgba)
        let badBmp: SFSymbolBitmap = SFSymbols.rasterizeRgba("nonexistent.symbol.al.test.9999", pointSize: 20.0, outRgba: &rgba)
        let hostOK: bool = !SFSymbols.isSupportedHost || (wifi.available && wifi.width > 16.0 && bmp.valid && bmp.pixelWidth >= 16 && mcBmp.valid && mcBmp.pixelWidth >= 16)
        expect(hostOK)
        expect(!missing.available && !badBmp.valid)
        expect(tplOK)
        expect(out.findLayerByHash(VectorHash.str64("arc1")) == 0)
    }
}
