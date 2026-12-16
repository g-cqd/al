/// Abysm-grade Objective-C runtime & `dlopen`/`dlsym` verifier (`al.std.ui.objc_runtime`) —
/// primary type `ObjCRuntime`.
///
/// Provides image provenance verification (`class_getImageName`), live method arity & type-encoding
/// signature verification (`method_getNumberOfArguments` / `method_getTypeEncoding`), signature-checked
/// dispatch, and obfuscated class/symbol lookup backed by `al.std.crypto.obfuscation` (`DecodedSecret`
/// wiped immediately after lookup).
mod al.std.ui.objc_runtime

use al.std.crypto.obfuscation
use al.std.ui.objc_object

native fun objc_lookUpClass(_ name: u64) -> u64
native fun class_getImageName(_ cls: u64) -> u64
native fun sel_getUid(_ name: u64) -> u64
native fun class_getInstanceMethod(_ cls: u64, _ sel: u64) -> u64
native fun class_getClassMethod(_ cls: u64, _ sel: u64) -> u64
native fun object_getClass(_ obj: u64) -> u64
native fun method_getTypeEncoding(_ method: u64) -> u64
native fun method_getNumberOfArguments(_ method: u64) -> u32
native fun dlsym(_ handle: u64, _ symbol: u64) -> u64

/// Abysm-grade Objective-C runtime lookup, image provenance, signature verification, and obfuscated FFI.
pub struct ObjCRuntime {
    private fun isTypeQualifier(_ b: u8) -> bool {
        // ObjC type qualifiers: 'r'(114) 'n'(110) 'N'(78) 'o'(111) 'O'(79) 'R'(82) 'V'(86)
        b == 114 || b == 110 || b == 78 || b == 111 || b == 79 || b == 82 || b == 86
    }

    /// Extracts the first non-qualifier return-type byte from an Objective-C type encoding C-string.
    pub fun firstReturnEncodingByte(_ encodingPtr: u64) -> u8 spec { effects unsafe } {
        if encodingPtr == 0 { return 0 }
        var i: u64 = 0
        for i < 16 limit 16 {
            let b: u8 = UnsafeRawBuffer.load<u8>(encodingPtr, at: i)
            if b == 0 { return 0 }
            if !ObjCRuntime.isTypeQualifier(b) { return b }
            i += 1
        }
        0
    }

    private fun basenameEquals(_ pathPtr: u64, base: u64, baseLen: u64, expected: Str, expLen: u64) -> bool spec { effects unsafe } {
        if baseLen != expLen { return false }
        var i: u64 = 0
        for i < expLen limit 64 {
            if UnsafeRawBuffer.load<u8>(pathPtr, at: base + i) != UnsafeRawBuffer.stringByte(expected, at: i) {
                return false
            }
            i += 1
        }
        true
    }

    private fun imageMatchesSuffix(_ pathPtr: u64, expected: ObjCImage) -> bool spec { effects unsafe } {
        let wantsAny: bool = switch expected {
            case .any { true }
            default { false }
        }
        if wantsAny { return true }
        if pathPtr == 0 { return false }
        var len: u64 = 0
        var lastSlash: u64 = 0
        var foundSlash: bool = false
        for len < 512 limit 512 {
            let ch: u8 = UnsafeRawBuffer.load<u8>(pathPtr, at: len)
            if ch == 0 { break }
            if ch == 47 {
                lastSlash = len
                foundSlash = true
            }
            len += 1
        }
        let base: u64 = foundSlash ? (lastSlash + 1) : 0
        if base >= len { return false }
        let baseLen: u64 = len - base
        switch expected {
            case .any { true }
            case .appKit { ObjCRuntime.basenameEquals(pathPtr, base: base, baseLen: baseLen, expected: "AppKit", expLen: 6) }
            case .foundation { ObjCRuntime.basenameEquals(pathPtr, base: base, baseLen: baseLen, expected: "Foundation", expLen: 10) }
            case .quartzCore { ObjCRuntime.basenameEquals(pathPtr, base: base, baseLen: baseLen, expected: "QuartzCore", expLen: 10) }
            case .coreGraphics { ObjCRuntime.basenameEquals(pathPtr, base: base, baseLen: baseLen, expected: "CoreGraphics", expLen: 12) }
            case .metal { ObjCRuntime.basenameEquals(pathPtr, base: base, baseLen: baseLen, expected: "Metal", expLen: 5) }
            case .uiKit { ObjCRuntime.basenameEquals(pathPtr, base: base, baseLen: baseLen, expected: "UIKit", expLen: 5) }
        }
    }

    /// Resolves an Objective-C class by name and verifies its defining framework image (`ObjCImage`).
    pub fun lookupClass(_ name: Str, image: ObjCImage = .any) -> ObjCClass {
        let raw: u64 = ObjC.cls(name)
        if raw == 0 { return ObjCClass.missing() }
        if !ObjCRuntime.imageMatchesSuffix(class_getImageName(raw), expected: image) {
            return ObjCClass.missing()
        }
        ObjCClass.fromRaw(raw)
    }

    /// Resolves an Objective-C class from an obfuscated byte span (`ObfuscatedString`), wiping plaintext immediately.
    pub fun lookupClassObfuscated(_ encoded: Span<u8>, key: u64, image: ObjCImage = .any) -> ObjCClass {
        let secret: DecodedSecret = DecodedSecret.decode(encoded, key: key)
        defer { secret.release() }
        if !secret.isValid() { return ObjCClass.missing() }
        let raw: u64 = objc_lookUpClass(secret.cStringAddress())
        if raw == 0 { return ObjCClass.missing() }
        if !ObjCRuntime.imageMatchesSuffix(class_getImageName(raw), expected: image) {
            return ObjCClass.missing()
        }
        ObjCClass.fromRaw(raw)
    }

    /// Resolves a C symbol from an obfuscated span via `dlsym` (`RTLD_DEFAULT`), wiping plaintext immediately.
    pub fun resolveObfuscatedSymbol(_ encoded: Span<u8>, key: u64) -> u64 spec { effects unsafe } {
        let secret: DecodedSecret = DecodedSecret.decode(encoded, key: key)
        defer { secret.release() }
        if !secret.isValid() { return 0 }
        let rtldDefault: u64 = 0xFFFF_FFFF_FFFF_FFFE
        dlsym(rtldDefault, secret.cStringAddress())
    }

    /// Creates an autoreleased `NSString` wrapped in an `ObjCObject`.
    pub fun nsString(_ text: Str) -> ObjCObject {
        ObjCObject.fromRaw(ObjC.nsstring(text))
    }

    /// Abysm live signature & arity verifier: checks selector existence, argument count, and return encoding.
    pub fun verifyMethod(
        _ cls: u64,
        selector: Str,
        isClassMethod: bool,
        expectedArgs: u32,
        expectedReturn: u8
    ) -> bool spec { effects unsafe } {
        if cls == 0 { return false }
        let selObj: u64 = ObjC.nsstring(selector)
        if selObj == 0 { return false }
        let utf8: u64 = ObjC.msg0(selObj, "UTF8String")
        if utf8 == 0 { return false }
        let sel: u64 = sel_getUid(utf8)
        if sel == 0 { return false }
        let method: u64 = isClassMethod ? class_getClassMethod(cls, sel) : class_getInstanceMethod(cls, sel)
        if method == 0 { return false }
        if method_getNumberOfArguments(method) != expectedArgs + 2 { return false }
        if expectedReturn == 0 { return true }
        ObjCRuntime.firstReturnEncodingByte(method_getTypeEncoding(method)) == expectedReturn
    }

    /// Verifies instance `selector` on `object` against expected argument count and return encoding byte.
    pub fun verifies(_ object: ObjCObject, selector: Str, args: u32, returnType: u8) -> bool {
        if object.isNull() { return false }
        let cls: u64 = object_getClass(object.rawAddress())
        ObjCRuntime.verifyMethod(cls, selector: selector, isClassMethod: false, expectedArgs: args, expectedReturn: returnType)
    }

    /// Signature-verified 1-integer `void` setter (Abysm guard: safely no-ops if selector or signature moved).
    pub fun setUIntIfSupported(_ object: ObjCObject, selector: Str, value: u64) -> bool {
        if !ObjCRuntime.verifies(object, selector: selector, args: 1, returnType: 118) { return false }
        object.callVoidUInt(selector, value)
        true
    }

    /// Signature-verified 1-object `void` setter (Abysm guard: safely no-ops if selector or signature moved).
    pub fun setObjectIfSupported(_ object: ObjCObject, selector: Str, value: ObjCObject) -> bool {
        if !ObjCRuntime.verifies(object, selector: selector, args: 1, returnType: 118) { return false }
        object.callVoidObject(selector, value)
        true
    }

    /// Signature-verified 0-argument class getter returning an `ObjCObject` (`'@'`).
    pub fun classObjectIfSupported(_ cls: ObjCClass, selector: Str) -> ObjCObject {
        if !cls.isValid() { return ObjCObject.null() }
        if !ObjCRuntime.verifyMethod(cls.rawAddress(), selector: selector, isClassMethod: true, expectedArgs: 0, expectedReturn: 64) {
            return ObjCObject.null()
        }
        cls.send0(selector)
    }
}
