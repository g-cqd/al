/// Opaque, null-checked Objective-C object, class, and linear autorelease pool handles
/// (`al.std.ui.objc_object`) — primary type `ObjCObject`.
///
/// Replaces raw `u64` Objective-C pointers and unchecked `ObjC.*` calls across `stdlib/ui` with
/// typed handles and compile-time-enforced `linear AutoreleaseScope`.
mod al.std.ui.objc_object

/// Expected Mach-O framework image defining an Objective-C class (Abysm image provenance check).
pub enum ObjCImage {
    case any
    case appKit
    case foundation
    case quartzCore
    case coreGraphics
    case metal
    case uiKit
}

/// Linear Objective-C autorelease pool guard (`defer { pool.pop() }` enforced at compile time).
pub linear struct AutoreleaseScope {
    let token: u64

    /// Pushes a new Objective-C autorelease pool frame.
    pub fun push() -> AutoreleaseScope {
        AutoreleaseScope(token: ObjC.autoreleasePush())
    }

    /// Pops and drains the autorelease pool frame.
    pub fun pop(move self) {
        if self.token != 0 { ObjC.autoreleasePop(self.token) }
    }
}

/// Opaque, null-checked handle to an Objective-C object instance (hides raw `u64` pointers).
pub struct ObjCObject {
    let raw: u64

    /// Null Objective-C object (`nil`).
    pub fun null() -> ObjCObject { ObjCObject(raw: 0) }

    /// Wraps a raw Objective-C pointer at FFI boundaries (`effects unsafe`).
    pub fun fromRaw(_ address: u64) -> ObjCObject spec { effects unsafe } { ObjCObject(raw: address) }

    /// Extracts the raw pointer only at verified FFI boundaries (`effects unsafe`).
    pub fun rawAddress(self) -> u64 spec { effects unsafe } { self.raw }

    /// Returns `true` when this object handle is `nil`.
    pub fun isNull(self) -> bool { self.raw == 0 }

    /// Returns `true` when this object handle is non-nil.
    pub fun isValid(self) -> bool { self.raw != 0 }

    /// Pointer-identity equality between two Objective-C object handles.
    pub fun equals(self, _ other: ObjCObject) -> bool { self.raw == other.raw }

    /// Sends a 0-argument message returning an `ObjCObject` (`nil`-safe).
    pub fun send0(self, _ selector: Str) -> ObjCObject {
        if self.raw == 0 { return ObjCObject.null() }
        ObjCObject(raw: ObjC.msg0(self.raw, selector))
    }

    /// Sends a 1-object-argument message returning an `ObjCObject` (`nil`-safe).
    pub fun send1(self, _ selector: Str, _ arg0: ObjCObject) -> ObjCObject {
        if self.raw == 0 { return ObjCObject.null() }
        ObjCObject(raw: ObjC.msg1(self.raw, selector, arg0.raw))
    }

    /// Sends a 2-object-argument message returning an `ObjCObject` (`nil`-safe).
    pub fun send2(self, _ selector: Str, _ arg0: ObjCObject, _ arg1: ObjCObject) -> ObjCObject {
        if self.raw == 0 { return ObjCObject.null() }
        ObjCObject(raw: ObjC.msg2(self.raw, selector, arg0.raw, arg1.raw))
    }

    /// Sends a 0-argument message returning `bool` (masking low ABI byte cleanly).
    pub fun callBool(self, _ selector: Str) -> bool {
        if self.raw == 0 { return false }
        (ObjC.msg0(self.raw, selector) & 255) != 0
    }

    /// Sends a 2-object-argument message returning `bool` (e.g., `setString:forType:`).
    pub fun callBool2(self, _ selector: Str, _ arg0: ObjCObject, _ arg1: ObjCObject) -> bool {
        if self.raw == 0 { return false }
        (ObjC.msg2(self.raw, selector, arg0.raw, arg1.raw) & 255) != 0
    }

    /// Sends a 0-argument message returning an unsigned 64-bit integer (`NSUInteger` / enum).
    pub fun callUInt64(self, _ selector: Str) -> u64 {
        if self.raw == 0 { return 0 }
        ObjC.msg0(self.raw, selector)
    }

    /// Sends a 0-argument message returning a `f64` (`CGFloat` / `double`).
    pub fun callDouble(self, _ selector: Str) -> f64 {
        if self.raw == 0 { return 0.0 }
        ObjC.msgFloat0(self.raw, selector)
    }

    /// Sends a 0-argument message returning a 2-double `CGPoint`/`CGSize` into `scratch` (`effects unsafe`).
    pub fun callPoint(self, _ selector: Str, scratch: u64) spec { effects unsafe } {
        if self.raw == 0 || scratch == 0 { return }
        ObjC.msgPoint0(self.raw, selector, scratch)
    }

    /// Sends a 0-argument message returning a 4-double `CGRect` into `scratch` (`effects unsafe`).
    pub fun callRect(self, _ selector: Str, scratch: u64) spec { effects unsafe } {
        if self.raw == 0 || scratch == 0 { return }
        ObjC.msgRect0(self.raw, selector, scratch)
    }

    /// Sends a 0-argument `void` message (`nil`-safe).
    pub fun callVoid(self, _ selector: Str) {
        if self.raw != 0 { ObjC.void0(self.raw, selector) }
    }

    /// Sends a 1-integer-argument `void` message (`nil`-safe).
    pub fun callVoidUInt(self, _ selector: Str, _ arg0: u64) {
        if self.raw != 0 { ObjC.void1(self.raw, selector, arg0) }
    }

    /// Sends a 1-object-argument `void` message (`nil`-safe).
    pub fun callVoidObject(self, _ selector: Str, _ arg0: ObjCObject) {
        if self.raw != 0 { ObjC.void1(self.raw, selector, arg0.raw) }
    }

    /// Sends a 2-integer-argument `void` message (`nil`-safe).
    pub fun callVoid2UInt(self, _ selector: Str, _ arg0: u64, _ arg1: u64) {
        if self.raw != 0 { ObjC.void2(self.raw, selector, arg0, arg1) }
    }

    /// Sends a 3-argument `void` message (`nil`-safe; e.g., `addSubview:positioned:relativeTo:`).
    pub fun callVoid3(self, _ selector: Str, _ arg0: ObjCObject, _ arg1: u64, _ arg2: ObjCObject) {
        if self.raw != 0 { ObjC.void3(self.raw, selector, arg0.raw, arg1, arg2.raw) }
    }

    /// Sends a 4-double `void` message (e.g., `setFrame:`).
    pub fun callVoidRect(self, _ selector: Str, _ a: f64, _ b: f64, _ c: f64, _ d: f64) {
        if self.raw != 0 { ObjC.voidFloat4(self.raw, selector, a, b, c, d) }
    }

    /// Releases a retained Objective-C object (`-release`).
    pub fun releaseObject(self) {
        if self.raw != 0 { ObjC.void0(self.raw, "release") }
    }
}

/// Opaque handle to a resolved, optionally image-verified Objective-C class.
pub struct ObjCClass {
    let raw: u64

    /// Missing / unresolved class handle.
    pub fun missing() -> ObjCClass { ObjCClass(raw: 0) }

    /// Wraps a verified raw class pointer (`effects unsafe`).
    pub fun fromRaw(_ address: u64) -> ObjCClass spec { effects unsafe } { ObjCClass(raw: address) }

    /// Extracts the raw class pointer (`effects unsafe`).
    pub fun rawAddress(self) -> u64 spec { effects unsafe } { self.raw }

    /// Returns `true` when the class was found and passed image provenance checks.
    pub fun isValid(self) -> bool { self.raw != 0 }

    /// Allocates and default-initializes an instance (`[[cls alloc] init]`).
    pub fun allocInit(self) -> ObjCObject {
        if self.raw == 0 { return ObjCObject.null() }
        let allocated: u64 = ObjC.msg0(self.raw, "alloc")
        if allocated == 0 { return ObjCObject.null() }
        ObjCObject(raw: ObjC.msg0(allocated, "init"))
    }

    /// Sends a 0-argument class message returning an `ObjCObject`.
    pub fun send0(self, _ selector: Str) -> ObjCObject {
        if self.raw == 0 { return ObjCObject.null() }
        ObjCObject(raw: ObjC.msg0(self.raw, selector))
    }

    /// Sends a 1-integer-argument class message returning an `ObjCObject` (e.g., `colorWithCGColor:`).
    pub fun send1UInt(self, _ selector: Str, _ arg0: u64) -> ObjCObject {
        if self.raw == 0 { return ObjCObject.null() }
        ObjCObject(raw: ObjC.msg1(self.raw, selector, arg0))
    }
}
