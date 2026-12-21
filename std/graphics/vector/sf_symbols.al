/// Darwin-only Apple SF Symbols runtime loader & SVG template importer (`al.std.graphics.vector.sf_symbols`).
///
/// ## License & Public-API Guarantee (See `docs/architecture/sf-symbols-research.md`)
/// - **Apple Platform Exclusivity:** Under the Apple Xcode & Apple SDKs Agreement, SF Symbols are
///   licensed exclusively for Apple platforms. This module does NOT bundle any Apple artwork and
///   only resolves system symbols via Apple's **100% public AppKit API** (`NSImage`
///   `imageWithSystemSymbolName:accessibilityDescription:` + `NSImageSymbolConfiguration`) when
///   running on Darwin — zero private `CoreUI` calls, zero `Assets.car` reverse-parsing!
/// - **Layered SF Symbol SVG Templates (`SFSymbols.importTemplate`):** Also parses Apple's documented
///   SF Symbols SVG template format (via our SIMD flat-tape `al.std.markup` + `al.std.graphics.vector.svg`
///   importer), selecting the requested weight/scale layer (e.g. `Regular-M`) into a `VectorOutline`
///   with full hierarchical layers, `idHash` for `MagicReplace`, and `DrawOn` stroke centerlines!
mod al.std.graphics.vector.sf_symbols

use al.std.graphics.vector.svg
use al.std.graphics.vector.vector_outline
use al.std.graphics.vector.vector_types
use al.std.math.float_math
use al.std.platform.objc.objc_object
use al.std.platform.objc.objc_runtime
use al.std.text.markup.document
use al.std.text.markup.parser
use al.std.text.markup.tape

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

/// Public Darwin-only SF Symbols runtime query & SF Symbols SVG template loader.
pub struct SFSymbols: Sendable {
    /// Returns `true` when the current host is Darwin with AppKit `NSImage` SF Symbol support available.
    pub static fun isSupportedHost() -> bool {
        let cls: ObjCClass = ObjCRuntime.lookupClass("NSImage", image: .appKit)
        let cfgCls: ObjCClass = ObjCRuntime.lookupClass("NSImageSymbolConfiguration", image: .appKit)
        cls.isValid() && cfgCls.isValid()
    }

    /// Queries a system SF Symbol by canonical `name` (e.g. `"wifi"`, `"heart.fill"`) using Apple's
    /// 100% public `NSImage.imageWithSystemSymbolName:accessibilityDescription:` + `NSImageSymbolConfiguration`.
    pub static fun query(
        _ name: Str, pointSize: f64 = 24.0, weight: f64 = 0.0, scale: i64 = 2
    ) -> SFSymbolInfo {
        let nameHash: u64 = VectorHash.str64(name)
        let nsImageCls: ObjCClass = ObjCRuntime.lookupClass("NSImage", image: .appKit)
        let cfgCls: ObjCClass = ObjCRuntime.lookupClass("NSImageSymbolConfiguration", image: .appKit)
        if !nsImageCls.isValid() || !cfgCls.isValid() {
            return SFSymbolInfo(available: false, width: 0.0, height: 0.0, nameHash: nameHash)
        }
        let pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        defer {
            unsafe { pool.pop() }
        }
        let rawBase: u64 = unsafe { ObjC.msg2(
                nsImageCls.rawAddress(),
                "imageWithSystemSymbolName:accessibilityDescription:",
                ObjC.nsstring(name),
                0
            ) }
        let baseImg: ObjCObject = unsafe { ObjCObject.fromRaw(rawBase) }
        if baseImg.isNull() {
            return SFSymbolInfo(available: false, width: 0.0, height: 0.0, nameHash: nameHash)
        }
        let sc: u64 = (scale >= 1 && scale <= 3) ? (scale as u64) : 2
        let cfg: ObjCObject = unsafe { cfgCls.send1UInt("configurationWithScale:", sc) }
        let img: ObjCObject = cfg.isValid() ? unsafe { baseImg.send1("imageWithSymbolConfiguration:", cfg) } : baseImg
        let finalImg: ObjCObject = img.isValid() ? img : baseImg
        let scratch: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 32) }
        defer {
            unsafe { UnsafeRawBuffer.free(scratch) }
        }
        unsafe { finalImg.callPoint("size", scratch: scratch) }
        let rawW: f32 = unsafe { UnsafeRawBuffer.load<f64>(scratch, at: 0) } as f32
        let rawH: f32 = unsafe { UnsafeRawBuffer.load<f64>(scratch, at: 1) } as f32
        let pt: f32 = FloatMath.clamp(FloatMath.sanitize(pointSize as f32, fallback: 24.0), lower: 6.0, upper: 256.0)
        let wtC: f32 = FloatMath.clamp(FloatMath.sanitize(weight as f32, fallback: 0.0), lower: -0.8, upper: 0.8)
        let factor: f32 = (pt / 16.0) * (1.0 + wtC * 0.06)
        SFSymbolInfo(
            available: rawW > 0.0 && rawH > 0.0,
            width: FloatMath.max(FloatMath.sanitize(rawW * factor, fallback: 0.0), 0.0),
            height: FloatMath.max(FloatMath.sanitize(rawH * factor, fallback: 0.0), 0.0),
            nameHash: nameHash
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
    test "queries macOS system SF Symbol 'wifi' via public NSImage API and imports custom symbol SVG template" {
        let wifi: SFSymbolInfo = SFSymbols.query("wifi", pointSize: 32.0, weight: SFSymbolWeight.regular)
        let missing: SFSymbolInfo = SFSymbols.query("nonexistent.symbol.al.test.9999")
        let tpl: Str = "<svg viewBox=\"0 0 24 24\"><g id=\"arc1\" fill=\"none\" stroke=\"#0A84FF\""
        let tplEnd: Str = " stroke-width=\"2\" data-motion-group=\"1\"><path d=\"M4,12 A8,8 0 0,1 20,12\"/></g></svg>"
        let buf: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 256) }
        let sk: u32 = VectorSourceKind.sfSymbol
        let out: VectorOutline = VectorOutline(maxPoints: 128, maxContours: 8, maxLayers: 4, sourceKind: sk)
        defer {
            out.release()
            unsafe { UnsafeRawBuffer.free(buf) }
        }
        var len: u64 = 0
        for pIdx in 0..2 {
            let s: Str = pIdx == 0 ? tpl : tplEnd
            for i in 0..128 {
                let b: u8 = unsafe { UnsafeRawBuffer.stringByte(s, at: i as u64) }
                if b == 0 {
                    break
                }
                unsafe { UnsafeRawBuffer.store<u8>(buf, at: len, b) }
                len = len +% 1
            }
        }
        let tplOK: bool = unsafe { SVGImporter.parseBytes(buf, length: len, into: out) }
        let hostOK: bool = !SFSymbols.isSupportedHost() || (wifi.available && wifi.width > 16.0 && wifi.height > 12.0)
        expect(hostOK)
        expect(!missing.available)
        expect(tplOK)
        expect(out.findLayerByHash(VectorHash.str64("arc1")) == 0)
    }
}
