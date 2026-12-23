/// Opaque, null-checked Objective-C object, class, and linear autorelease pool handles
/// (`al.std.platform.objc.objc_object`) — primary type `ObjCObject`.
///
/// Low-level arbitrary selector dispatch and manual release primitives are strictly gated with
/// `spec { effects unsafe }` and compiled out completely on `Target.os == .linux` (emitting zero
/// `@objc_*` calls in Linux LLVM IR).
///
/// ```al
/// let nilObj: ObjCObject = ObjCObject.null()
/// let nilCls = ObjCClass(raw: 0)
/// nilObj.isNull() && !nilCls.isValid()
/// ```
proven mod al.std.platform.objc.objc_object

/// Expected macOS/iOS system framework defining an Objective-C class (Abysm image provenance).
pub enum ObjCImage {
    case any
    case appKit
    case foundation
    case quartzCore
    case coreGraphics
    case metal
    case uiKit
}

/// Linear Objective-C autorelease pool guard (`withPool { ... }` enforces strict LIFO nesting).
pub linear struct AutoreleaseScope {
    let token: u64

    /// Pushes a new Objective-C autorelease pool frame (`effects unsafe`; no-op on Linux).
    pub static fun push() -> AutoreleaseScope spec { effects unsafe } {
        if Target.os == .linux {
            return AutoreleaseScope(token: 0)
        }
        AutoreleaseScope(token: ObjC.autoreleasePush())
    }

    /// Pops and drains the autorelease pool frame (`effects unsafe`; no-op on Linux).
    pub consuming fun pop() spec { effects unsafe } {
        if Target.os == .linux {
            return
        }
        if self.token != 0 {
            ObjC.autoreleasePop(self.token)
        }
    }

    /// Canonical `Releasable` alias so `Checker+AutoRelease` automatically pops pools in strict LIFO order.
    /// Safe to call: a pool is only ever created by `push()` (`effects unsafe`), and popping it is its pairing.
    pub consuming fun release() {
        unsafe { self.pop() }
    }

    /// Runs `body` inside a lexically-scoped Objective-C autorelease pool, guaranteeing strict LIFO
    /// push/pop discipline by construction (impossible to pop pools out of order or leak).
    pub static fun withPool(_ body: () -> void) spec { effects unsafe } {
        if Target.os == .linux {
            body()
            return
        }
        let pool = AutoreleaseScope.push()
        defer {
            pool.pop()
        }
        body()
    }
}

/// Opaque, null-checked handle to an Objective-C object instance (hides raw `u64` pointers).
pub struct ObjCObject {
    let raw: u64

    /// Null Objective-C object (`nil`).
    pub static fun null() -> ObjCObject { ObjCObject(raw: 0) }

    /// Wraps a raw Objective-C pointer at FFI boundaries (`effects unsafe`).
    pub static fun fromRaw(_ address: u64) -> ObjCObject spec { effects unsafe } {
        ObjCObject(raw: address)
    }

    /// Extracts the raw pointer only at verified FFI boundaries (`effects unsafe`).
    pub fun rawAddress() -> u64 spec { effects unsafe } { self.raw }

    /// Returns `true` when this object handle is `nil`.
    pub fun isNull() -> bool { self.raw == 0 }

    /// Returns `true` when this object handle is non-nil.
    pub fun isValid() -> bool { self.raw != 0 }

    /// Pointer-identity equality between two Objective-C object handles.
    pub fun equals(_ other: ObjCObject) -> bool { self.raw == other.raw }

    /// Sends a 0-argument message returning an `ObjCObject` (`effects unsafe`).
    pub fun send0(_ selector: Str) -> ObjCObject spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return ObjCObject.null()
        }
        ObjCObject(raw: ObjC.msg0(self.raw, selector))
    }

    /// Sends a 1-object-argument message returning an `ObjCObject` (`effects unsafe`).
    pub fun send1(_ selector: Str, _ arg0: ObjCObject) -> ObjCObject spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return ObjCObject.null()
        }
        ObjCObject(raw: ObjC.msg1(self.raw, selector, arg0.raw))
    }

    /// Sends a 2-object-argument message returning an `ObjCObject` (`effects unsafe`).
    pub fun send2(_ selector: Str, _ arg0: ObjCObject, _ arg1: ObjCObject) -> ObjCObject
    spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return ObjCObject.null()
        }
        ObjCObject(raw: ObjC.msg2(self.raw, selector, arg0.raw, arg1.raw))
    }

    /// Sends a 1-integer-argument message returning an `ObjCObject` (`effects unsafe`).
    pub fun send1UInt(_ selector: Str, _ arg0: u64) -> ObjCObject spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return ObjCObject.null()
        }
        ObjCObject(raw: ObjC.msg1(self.raw, selector, arg0))
    }

    /// Sends a 2-integer-argument message returning an `ObjCObject` (`effects unsafe`).
    pub fun send2UInt(_ selector: Str, _ arg0: u64, _ arg1: u64) -> ObjCObject spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return ObjCObject.null()
        }
        ObjCObject(raw: ObjC.msg2(self.raw, selector, arg0, arg1))
    }

    /// Sends a 3-integer-argument message returning an `ObjCObject` (`effects unsafe`).
    pub fun send3UInt(_ selector: Str, _ arg0: u64, _ arg1: u64, _ arg2: u64) -> ObjCObject
    spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return ObjCObject.null()
        }
        ObjCObject(raw: ObjC.msg3(self.raw, selector, arg0, arg1, arg2))
    }

    /// Sends a 4-integer-argument message returning an `ObjCObject` (`effects unsafe`).
    pub fun send4UInt(_ selector: Str, _ arg0: u64, _ arg1: u64, _ arg2: u64, _ arg3: u64) -> ObjCObject
    spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return ObjCObject.null()
        }
        ObjCObject(raw: ObjC.msg4(self.raw, selector, arg0, arg1, arg2, arg3))
    }

    /// Sends a rect + 3 integer arguments initializer (`initWithContentRect:styleMask:backing:defer:`, `effects unsafe`).
    pub fun sendRect3(
        _ selector: Str, _ x: f64, _ y: f64, _ w: f64, _ h: f64, _ a: u64, _ b: u64, _ c: u64
    ) -> ObjCObject spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return ObjCObject.null()
        }
        ObjCObject(raw: ObjC.msgRect3(self.raw, selector, x, y, w, h, a, b, c))
    }

    /// Sends a 0-argument message returning `bool` (`effects unsafe`).
    pub fun callBool(_ selector: Str) -> bool spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return false
        }
        (ObjC.msg0(self.raw, selector) & 255) != 0
    }

    /// Sends a 2-object-argument message returning `bool` (`effects unsafe`).
    pub fun callBool2(_ selector: Str, _ arg0: ObjCObject, _ arg1: ObjCObject) -> bool
    spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return false
        }
        (ObjC.msg2(self.raw, selector, arg0.raw, arg1.raw) & 255) != 0
    }

    /// Sends a 0-argument message returning an unsigned 64-bit integer (`effects unsafe`).
    pub fun callUInt64(_ selector: Str) -> u64 spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return 0
        }
        ObjC.msg0(self.raw, selector)
    }

    /// Sends a 0-argument message returning a `f64` (`effects unsafe`).
    pub fun callDouble(_ selector: Str) -> f64 spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return 0.0
        }
        ObjC.msgFloat0(self.raw, selector)
    }

    /// Sends a 0-argument message returning a 2-double `CGPoint`/`CGSize` into `scratch` (`effects unsafe`).
    pub fun callPoint(_ selector: Str, scratch: u64) spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 || scratch == 0 {
            return
        }
        ObjC.msgPoint0(self.raw, selector, scratch)
    }

    /// Sends a 0-argument message returning a 4-double `CGRect` into `scratch` (`effects unsafe`).
    pub fun callRect(_ selector: Str, scratch: u64) spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 || scratch == 0 {
            return
        }
        ObjC.msgRect0(self.raw, selector, scratch)
    }

    /// Sends a 0-argument `void` message (`effects unsafe`).
    pub fun callVoid(_ selector: Str) spec { effects unsafe } {
        if Target.os == .linux {
            return
        }
        if self.raw != 0 {
            ObjC.void0(self.raw, selector)
        }
    }

    /// Sends a 1-integer-argument `void` message (`effects unsafe`).
    pub fun callVoidUInt(_ selector: Str, _ arg0: u64) spec { effects unsafe } {
        if Target.os == .linux {
            return
        }
        if self.raw != 0 {
            ObjC.void1(self.raw, selector, arg0)
        }
    }

    /// Sends a 1-object-argument `void` message (`effects unsafe`).
    pub fun callVoidObject(_ selector: Str, _ arg0: ObjCObject) spec { effects unsafe } {
        if Target.os == .linux {
            return
        }
        if self.raw != 0 {
            ObjC.void1(self.raw, selector, arg0.raw)
        }
    }

    /// Sends a 2-integer-argument `void` message (`effects unsafe`).
    pub fun callVoid2UInt(_ selector: Str, _ arg0: u64, _ arg1: u64) spec { effects unsafe } {
        if Target.os == .linux {
            return
        }
        if self.raw != 0 {
            ObjC.void2(self.raw, selector, arg0, arg1)
        }
    }

    /// Sends a 3-argument `void` message (`effects unsafe`).
    pub fun callVoid3(_ selector: Str, _ arg0: ObjCObject, _ arg1: u64, _ arg2: ObjCObject)
    spec { effects unsafe } {
        if Target.os == .linux {
            return
        }
        if self.raw != 0 {
            ObjC.void3(self.raw, selector, arg0.raw, arg1, arg2.raw)
        }
    }

    /// Sends a 3-integer `void` message (`effects unsafe`, e.g., Metal `setVertexBuffer:offset:atIndex:`).
    pub fun callVoid3UInt(_ selector: Str, _ arg0: u64, _ arg1: u64, _ arg2: u64) spec { effects unsafe } {
        if Target.os == .linux {
            return
        }
        if self.raw != 0 {
            ObjC.void3(self.raw, selector, arg0, arg1, arg2)
        }
    }

    /// Sends a 1-double `void` message (`effects unsafe`, e.g., `setContentsScale:`).
    pub fun callVoidFloat1(_ selector: Str, _ a: f64) spec { effects unsafe } {
        if Target.os == .linux {
            return
        }
        if self.raw != 0 {
            ObjC.voidFloat1(self.raw, selector, a)
        }
    }

    /// Sends a 2-double `void` message (`effects unsafe`, e.g., `setDrawableSize:`).
    pub fun callVoidFloat2(_ selector: Str, _ a: f64, _ b: f64) spec { effects unsafe } {
        if Target.os == .linux {
            return
        }
        if self.raw != 0 {
            ObjC.voidFloat2(self.raw, selector, a, b)
        }
    }

    /// Sends a 4-double `void` message (`effects unsafe`).
    pub fun callVoidRect(_ selector: Str, _ a: f64, _ b: f64, _ c: f64, _ d: f64)
    spec { effects unsafe } {
        if Target.os == .linux {
            return
        }
        if self.raw != 0 {
            ObjC.voidFloat4(self.raw, selector, a, b, c, d)
        }
    }

    /// Retains an Objective-C object (`-retain`, `effects unsafe`).
    pub fun retainObject() -> ObjCObject spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return ObjCObject.null()
        }
        ObjCObject(raw: ObjC.msg0(self.raw, "retain"))
    }

    /// Releases a retained Objective-C object (`-release`, `effects unsafe`).
    pub fun releaseObject() spec { effects unsafe } {
        if Target.os == .linux {
            return
        }
        if self.raw != 0 {
            ObjC.void0(self.raw, "release")
        }
    }
}

/// Opaque handle to a resolved, optionally image-verified Objective-C class.
pub struct ObjCClass {
    let raw: u64

    /// Missing / unresolved class handle.
    pub static fun missing() -> ObjCClass { ObjCClass(raw: 0) }

    /// Wraps a verified raw class pointer (`effects unsafe`).
    pub static fun fromRaw(_ address: u64) -> ObjCClass spec { effects unsafe } {
        ObjCClass(raw: address)
    }

    /// Extracts the raw class pointer (`effects unsafe`).
    pub fun rawAddress() -> u64 spec { effects unsafe } { self.raw }

    /// Returns `true` when the class was found and passed image provenance checks.
    pub fun isValid() -> bool { self.raw != 0 }

    /// Allocates and default-initializes an instance (`[[cls alloc] init]`, `effects unsafe`).
    pub fun allocInit() -> ObjCObject spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return ObjCObject.null()
        }
        let allocated: u64 = ObjC.msg0(self.raw, "alloc")
        if allocated == 0 {
            return ObjCObject.null()
        }
        ObjCObject(raw: ObjC.msg0(allocated, "init"))
    }

    /// Sends a 0-argument class message returning an `ObjCObject` (`effects unsafe`).
    pub fun send0(_ selector: Str) -> ObjCObject spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return ObjCObject.null()
        }
        ObjCObject(raw: ObjC.msg0(self.raw, selector))
    }

    /// Sends a 1-integer-argument class message returning an `ObjCObject` (`effects unsafe`).
    pub fun send1UInt(_ selector: Str, _ arg0: u64) -> ObjCObject spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return ObjCObject.null()
        }
        ObjCObject(raw: ObjC.msg1(self.raw, selector, arg0))
    }

    /// Sends a 1-object-argument class message returning an `ObjCObject` (`effects unsafe`).
    pub fun send1Object(_ selector: Str, _ arg0: ObjCObject) -> ObjCObject spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return ObjCObject.null()
        }
        ObjCObject(raw: ObjC.msg1(self.raw, selector, arg0.raw))
    }

    /// Sends a 4-integer-argument class message returning an `ObjCObject` (`effects unsafe`).
    pub fun send4UInt(_ selector: Str, _ arg0: u64, _ arg1: u64, _ arg2: u64, _ arg3: u64) -> ObjCObject
    spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return ObjCObject.null()
        }
        ObjCObject(raw: ObjC.msg4(self.raw, selector, arg0, arg1, arg2, arg3))
    }

    /// Sends a 1-double-argument class message returning an `ObjCObject` (`effects unsafe`, e.g., `NSDate`).
    pub fun sendWithFloat1(_ selector: Str, _ value: f64) -> ObjCObject spec { effects unsafe } {
        if Target.os == .linux || self.raw == 0 {
            return ObjCObject.null()
        }
        ObjCObject(raw: ObjC.msgWithFloat1(self.raw, selector, value))
    }
}

suite "ObjCObject & ObjCClass null-safety guards" {
    test "null ObjCObject/ObjCClass fail closed without dispatching into libobjc" {
        let nilObj: ObjCObject = ObjCObject.null()
        let nilCls = ObjCClass(raw: 0)
        let _pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
        let b: bool = unsafe { nilObj.callBool("description") }
        let u: u64 = unsafe { nilObj.callUInt64("hash") }
        let inst: ObjCObject = unsafe { nilCls.allocInit() }
        expect(nilObj.isNull() && nilObj.rawAddress() == 0)
        expect(!nilCls.isValid() && nilCls.rawAddress() == 0)
        expect(!b && u == 0 && inst.isNull())
    }
}
