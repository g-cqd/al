/// Abysm-grade Objective-C runtime & `dlsym` verifier (`al.std.platform.objc.objc_runtime`) —
/// primary type `ObjCRuntime`.
///
/// Enforces full system-framework path provenance (`/System/Library/Frameworks/<Name>.framework/`),
/// live method arity + return + argument type-encoding verification (`method_getArgumentType`),
/// leak-free local `AutoreleaseScope` isolation, obfuscated class/symbol lookup via `DecodedSecret`,
/// and `effects unsafe` gating on all arbitrary-selector dispatch helpers.
///
/// ```al
/// let e: u8 = unsafe { ObjCRuntime.firstEncodingByte("q24@0:8" as u64) }
/// e == 'q'
/// ```
proven mod al.std.platform.objc.objc_runtime

use al.std.crypto.obfuscation
use al.std.platform.objc.objc_object

@target(darwin)
extern "C" {
    fun objc_lookUpClass(_ name: u64) -> u64
    fun class_getImageName(_ cls: u64) -> u64
    fun sel_getUid(_ name: u64) -> u64
    fun class_getInstanceMethod(_ cls: u64, _ sel: u64) -> u64
    fun class_getClassMethod(_ cls: u64, _ sel: u64) -> u64
    fun object_getClass(_ obj: u64) -> u64
    fun method_getTypeEncoding(_ method: u64) -> u64
    fun method_getNumberOfArguments(_ method: u64) -> u32
    fun method_getArgumentType(_ method: u64, _ index: u32, _ dst: u64, _ dstLen: u64)
}
@target(posix)
extern "C" {
    fun dlsym(_ handle: u64, _ symbol: u64) -> u64
}

/// Abysm-grade Objective-C runtime lookup, image provenance, signature verification, and obfuscated FFI.
pub struct ObjCRuntime: Sendable {
    private static fun isTypeQualifier(_ b: u8) -> bool {
        switch b {
            case 'r', 'n', 'N', 'o', 'O', 'R', 'V' { true }
            default { false }
        }
    }

    private static fun isIntegerScalarEncoding(_ b: u8) -> bool {
        switch b {
            case 'B', 'c', 'C', 's', 'S', 'i', 'I', 'l', 'L', 'q', 'Q' { true }
            default { false }
        }
    }

    /// Extracts the first non-qualifier type byte from an Objective-C type encoding C-string.
    pub static fun firstEncodingByte(_ encodingPtr: u64) -> u8 spec { effects unsafe } {
        if encodingPtr == 0 {
            return 0
        }
        let enc: *u8 = encodingPtr
        var i: u64 = 0
        while i < 16 limit 16 {
            let b: u8 = enc[i]
            if b == 0 {
                return 0
            }
            if !ObjCRuntime.isTypeQualifier(b) {
                return b
            }
            i += 1
        }
        0
    }

    private static fun pathStartsWith(_ pathPtr: u64, totalLen: u64, prefix: Str, prefixLen: u64) -> bool spec { effects unsafe } {
        if totalLen < prefixLen {
            return false
        }
        let path: *u8 = pathPtr
        let pre: *u8 = prefix
        var i: u64 = 0
        while i < prefixLen limit 128 {
            if path[i] != pre[i] {
                return false
            }
            i += 1
        }
        true
    }

    private static fun imageMatchesSystemFramework(_ pathPtr: u64, expected: ObjCImage) -> bool spec { effects unsafe } {
        let wantsAny: bool = switch expected {
            case .any { true }
            default { false }
        }
        if wantsAny {
            return true
        }
        if pathPtr == 0 {
            return false
        }
        // Measure NUL-terminated path length; fail closed if >= 512 bytes (no truncation spoofing).
        let path: *u8 = pathPtr
        var len: u64 = 0
        var hitNul = false
        while len < 512 limit 512 {
            if path[len] == 0 {
                hitNul = true
                break
            }
            len += 1
        }
        if !hitNul {
            return false
        }
        switch expected {
            case .any { true }
            case .appKit {
                ObjCRuntime.pathStartsWith(pathPtr, totalLen: len, prefix: "/System/Library/Frameworks/AppKit.framework/", prefixLen: 44)
            }
            case .foundation {
                ObjCRuntime.pathStartsWith(pathPtr, totalLen: len, prefix: "/System/Library/Frameworks/Foundation.framework/", prefixLen: 48)
            }
            case .quartzCore {
                ObjCRuntime.pathStartsWith(pathPtr, totalLen: len, prefix: "/System/Library/Frameworks/QuartzCore.framework/", prefixLen: 48)
            }
            case .coreGraphics {
                ObjCRuntime.pathStartsWith(pathPtr, totalLen: len, prefix: "/System/Library/Frameworks/CoreGraphics.framework/", prefixLen: 50)
            }
            case .metal {
                ObjCRuntime.pathStartsWith(pathPtr, totalLen: len, prefix: "/System/Library/Frameworks/Metal.framework/", prefixLen: 43)
            }
            case .uiKit {
                ObjCRuntime.pathStartsWith(pathPtr, totalLen: len, prefix: "/System/Library/Frameworks/UIKit.framework/", prefixLen: 43)
                    || ObjCRuntime.pathStartsWith(pathPtr, totalLen: len, prefix: "/System/Library/PrivateFrameworks/UIKitCore.framework/", prefixLen: 54)
            }
        }
    }

    /// Resolves an Objective-C class and verifies its defining system framework path (`ObjCImage`).
    pub static fun lookupClass(_ name: Str, image: ObjCImage = .any) -> ObjCClass {
        switch Target.os {
            case .macOS, .iOS {
                let raw: u64 = unsafe { ObjC.cls(name) }
                if raw == 0 { return ObjCClass.missing() }
                if !unsafe { ObjCRuntime.imageMatchesSystemFramework(class_getImageName(raw), expected: image) } {
                    return ObjCClass.missing()
                }
                unsafe { ObjCClass.fromRaw(raw) }
            }
            default { ObjCClass.missing() }
        }
    }

    /// Resolves an Objective-C class from an obfuscated byte span, wiping plaintext immediately.
    pub static fun lookupClassObfuscated(_ encoded: Span<u8>, key: u64, image: ObjCImage = .any) -> ObjCClass {
        switch Target.os {
            case .macOS, .iOS {
                let secret = DecodedSecret.decode(encoded, key: key)
                if !secret.isValid { return ObjCClass.missing() }
                let raw: u64 = objc_lookUpClass(unsafe { secret.cStringAddress })
                if raw == 0 { return ObjCClass.missing() }
                if !unsafe { ObjCRuntime.imageMatchesSystemFramework(class_getImageName(raw), expected: image) } {
                    return ObjCClass.missing()
                }
                unsafe { ObjCClass.fromRaw(raw) }
            }
            default { ObjCClass.missing() }
        }
    }

    /// Resolves a C symbol from an obfuscated span via `dlsym(RTLD_DEFAULT)`, wiping plaintext immediately.
    /// Selects Darwin `RTLD_DEFAULT` (`(void*)-2`) on macOS/iOS and `NULL` (`0`) on Linux at compile time.
    pub static fun resolveObfuscatedSymbol(_ encoded: Span<u8>, key: u64) -> u64 spec { effects unsafe } {
        switch Target.os {
            case .macOS, .iOS, .linux {
                let secret = DecodedSecret.decode(encoded, key: key)
                if !secret.isValid { return 0 }
                let rtldDefault: u64 = switch Target.os {
                    case .macOS, .iOS { 0xFFFF_FFFF_FFFF_FFFE }
                    default { 0 }
                }
                dlsym(rtldDefault, secret.cStringAddress)
            }
            default { 0 }
        }
    }

    /// Creates an autoreleased `NSString` wrapped in an `ObjCObject` (`effects unsafe`; null on non-Darwin targets).
    pub static fun nsString(_ text: Str) -> ObjCObject spec { effects unsafe } {
        switch Target.os {
            case .macOS, .iOS { ObjCObject.fromRaw(ObjC.nsstring(text)) }
            default { ObjCObject.null }
        }
    }

    /// Acquires the system default Metal GPU device (`MTLCreateSystemDefaultDevice`, `effects unsafe`).
    pub static fun metalDevice() -> ObjCObject spec { effects unsafe } {
        switch Target.os {
            case .macOS, .iOS { ObjCObject.fromRaw(ObjC.metalDevice()) }
            default { ObjCObject.null }
        }
    }

    /// Attaches the synchronous live-resize AppKit window delegate (`effects unsafe`; null on non-Darwin targets).
    pub static fun attachResizeDelegate(_ window: ObjCObject) -> ObjCObject spec { effects unsafe } {
        switch Target.os {
            case .macOS, .iOS {
                if window.isNull { return ObjCObject.null }
                ObjCObject.fromRaw(ObjC.attachResizeDelegate(window.rawAddress))
            }
            default { ObjCObject.null }
        }
    }

    /// Dispatches an AppKit `NSEvent` while invoking `onResize` synchronously during live resize (`effects unsafe`).
    pub static fun sendEventWithResize(_ app: ObjCObject, _ event: ObjCObject, _ onResize: () -> void)
    spec { effects unsafe } {
        switch Target.os {
            case .macOS, .iOS {
                if app.isNull || event.isNull { return }
                ObjC.sendEventWithResize(app.rawAddress, event.rawAddress, onResize as u64)
            }
            default {}
        }
    }

    /// Invokes any active synchronous live-resize callback registered by `sendEventWithResize` (`effects unsafe`).
    pub static fun invokeLiveResize() spec { effects unsafe } {
        switch Target.os {
            case .macOS, .iOS { ObjC.invokeLiveResize() }
            default {}
        }
    }

    /// Resolves an Objective-C `SEL` pointer by selector name (`effects unsafe`; `0` on non-Darwin targets).
    pub static fun selector(_ name: Str) -> u64 spec { effects unsafe } {
        switch Target.os {
            case .macOS, .iOS {
                let _pool = AutoreleaseScope.push()
                let selObj: u64 = ObjC.nsstring(name)
                if selObj == 0 { return 0 }
                let utf8: u64 = ObjC.msg0(selObj, "UTF8String")
                utf8 == 0 ? 0 : sel_getUid(utf8)
            }
            default { 0 }
        }
    }

    private static fun resolveMethod(_ cls: u64, selector: Str, isClassMethod: bool) -> u64 spec { effects unsafe } {
        switch Target.os {
            case .macOS, .iOS {
                if cls == 0 { return 0 }
                let sel: u64 = ObjCRuntime.selector(selector)
                if sel == 0 { return 0 }
                isClassMethod ? class_getClassMethod(cls, sel) : class_getInstanceMethod(cls, sel)
            }
            default { 0 }
        }
    }

    private static fun firstArgEncodingByte(_ method: u64, index: u32) -> u8 spec { effects unsafe } {
        switch Target.os {
            case .macOS, .iOS {
                var buf = Span<u8>(stack: 32)
                buf[0] = 0
                let addr = buf.rawPtr as u64
                method_getArgumentType(method, index, addr, 32)
                ObjCRuntime.firstEncodingByte(addr)
            }
            default { 0 }
        }
    }

    /// Abysm live signature & arity verifier: checks selector existence, argument count, return encoding,
    /// and (when `arg0Kind != 0`) argument 2's exact type encoding (`1` = integer scalar, `2` = `'@'` object).
    pub static fun verifyMethod(
        _ cls: u64,
        selector: Str,
        isClassMethod: bool,
        expectedArgs: u32,
        expectedReturn: u8,
        arg0Kind: u32 = 0
    ) -> bool spec { effects unsafe } {
        switch Target.os {
            case .macOS, .iOS {
                let method: u64 = ObjCRuntime.resolveMethod(cls, selector: selector, isClassMethod: isClassMethod)
                if method == 0 || method_getNumberOfArguments(method) != expectedArgs + 2 { return false }
                if expectedReturn != 0 && ObjCRuntime.firstEncodingByte(method_getTypeEncoding(method)) != expectedReturn {
                    return false
                }
                if arg0Kind == 0 { return true }
                let a2: u8 = ObjCRuntime.firstArgEncodingByte(method, index: 2)
                arg0Kind == 1 ? ObjCRuntime.isIntegerScalarEncoding(a2) : (arg0Kind == 2 && a2 == '@')
            }
            default { false }
        }
    }

    /// Signature-verified 1-integer `void` setter (Abysm guard: verifies return `'v'` AND integer scalar arg).
    pub static fun setUIntIfSupported(_ object: ObjCObject, selector: Str, value: u64) -> bool spec { effects unsafe } {
        switch Target.os {
            case .macOS, .iOS {
                if object.isNull { return false }
                let cls: u64 = object_getClass(object.rawAddress)
                if !ObjCRuntime.verifyMethod(cls, selector: selector, isClassMethod: false, expectedArgs: 1, expectedReturn: 'v', arg0Kind: 1) {
                    return false
                }
                object.callVoidUInt(selector, value)
                true
            }
            default { false }
        }
    }

    /// Signature-verified 1-object `void` setter (Abysm guard: verifies return `'v'` AND `'@'` object arg).
    pub static fun setObjectIfSupported(_ object: ObjCObject, selector: Str, value: ObjCObject) -> bool spec { effects unsafe } {
        switch Target.os {
            case .macOS, .iOS {
                if object.isNull { return false }
                let cls: u64 = object_getClass(object.rawAddress)
                if !ObjCRuntime.verifyMethod(cls, selector: selector, isClassMethod: false, expectedArgs: 1, expectedReturn: 'v', arg0Kind: 2) {
                    return false
                }
                object.callVoidObject(selector, value)
                true
            }
            default { false }
        }
    }

    /// Signature-verified 0-argument class getter returning an `ObjCObject` (`'@'`, `effects unsafe`).
    pub static fun classObjectIfSupported(_ cls: ObjCClass, selector: Str) -> ObjCObject spec { effects unsafe } {
        switch Target.os {
            case .macOS, .iOS {
                if !cls.isValid { return ObjCObject.null }
                if !ObjCRuntime.verifyMethod(cls.rawAddress, selector: selector, isClassMethod: true, expectedArgs: 0, expectedReturn: '@', arg0Kind: 0) {
                    return ObjCObject.null
                }
                cls.send0(selector)
            }
            default { ObjCObject.null }
        }
    }
}

suite "ObjCRuntime type-encoding & class provenance" {
    test "firstEncodingByte skips qualifiers, handles null/empty, and NSString lookup passes Foundation provenance" {
        let e1: u8 = unsafe { ObjCRuntime.firstEncodingByte("r^v" as u64) }
        let e2: u8 = unsafe { ObjCRuntime.firstEncodingByte("V@16@0:8" as u64) }
        let e3: u8 = unsafe { ObjCRuntime.firstEncodingByte("q24@0:8" as u64) }
        let eNull: u8 = unsafe { ObjCRuntime.firstEncodingByte(0) }
        let eEmpty: u8 = unsafe { ObjCRuntime.firstEncodingByte("" as u64) }
        expect(e1 == '^' && e2 == '@' && e3 == 'q' && eNull == 0 && eEmpty == 0)
        if Target.os == .macOS {
            let cls: ObjCClass = ObjCRuntime.lookupClass("NSString", image: .foundation)
            let missing: ObjCClass = ObjCRuntime.lookupClass("ALNonExistentClass9999", image: .any)
            expect(cls.isValid)
            expect(!missing.isValid)
        }
    }
}
