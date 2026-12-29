/// Native macOS `ServiceManagement.framework` `SMAppService` wrapper (`al.std.platform.darwin.sm_service`).
///
/// Replaces deprecated `SMJobBless` and manual `/Library/LaunchDaemons` installs with Apple's macOS 13+
/// bundle-scoped `SMAppService.daemon(plistName:)`, enforcing `ServiceManagement.framework` image provenance
/// before any Objective-C dispatch and compiling cleanly with ZERO Darwin externs on Linux & WebAssembly.
///
/// ```al
/// expect(SMStatus.fromRawStatus(0) == SMStatus.notRegistered)
/// expect(SMStatus.fromRawStatus(1) == SMStatus.enabled)
/// expect(SMStatus.fromRawStatus(2) == SMStatus.requiresApproval)
/// expect(SMStatus.fromRawStatus(99) == SMStatus.notFound)
/// ```
proven mod al.std.platform.darwin.sm_service

use al.std.core.protocols
use al.std.platform.objc.objc_object
use al.std.platform.objc.objc_runtime
use al.std.text.string
use al.std.text.text_stream

@target(darwin)
extern "C" {
    fun dlopen(_ path: Str, _ mode: i32) -> u64
    fun class_getImageName(_ cls: u64) -> u64
}

/// Registration status returned by macOS `SMAppService.status` (`SMAppServiceStatus`).
pub enum SMStatus: u32, Equatable, TextOutputStreamable {
    case notRegistered = 0
    case enabled = 1
    case requiresApproval = 2
    case notFound = 3

    /// Maps raw Apple `SMAppServiceStatus` (`NSInteger`) into a typed `SMStatus` (unknown values fail closed to `.notFound`).
    pub static fun fromRawStatus(_ raw: u64) -> SMStatus
    spec {
        effects no_alloc, no_recursion
    } {
        switch raw {
            case 0 { .notRegistered }
            case 1 { .enabled }
            case 2 { .requiresApproval }
            default { .notFound }
        }
    }

    /// `TextOutputStreamable`: streams `"notRegistered"`, `"enabled"`, `"requiresApproval"`, or `"notFound"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        switch self {
            case .notRegistered { TextStreamFmt.writeText(to: &out, b"notRegistered") }
            case .enabled { TextStreamFmt.writeText(to: &out, b"enabled") }
            case .requiresApproval { TextStreamFmt.writeText(to: &out, b"requiresApproval") }
            case .notFound { TextStreamFmt.writeText(to: &out, b"notFound") }
        }
    }

    /// Formats this service status into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 24)
        _ = self.write(to: &s)
        s
    }
}

/// Bundle-scoped macOS 13+ `SMAppService` daemon handle (`ServiceManagement.framework`).
pub struct SMService: TextOutputStreamable, Sendable {
    let plistName: Str

    /// Creates a handle targeting `Contents/Library/LaunchDaemons/<plistName>` inside the signed `.app` bundle.
    pub static fun daemon(plistName: Str) -> SMService {
        SMService(plistName: plistName)
    }

    /// `TextOutputStreamable`: streams `"SMService(plist=<plistName>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        if !TextStreamFmt.writeText(to: &out, b"SMService(plist=") { return false }
        let p = self.plistName as *u8
        for i in 0..256 {
            let b: u8 = unsafe { p[i] }
            if b == 0 { break }
            if !TextStreamFmt.writeByte(to: &out, b) { return false }
        }
        TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this service handle into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }

    private static fun hasServiceManagementPrefix(_ pathPtr: u64) -> bool spec { effects unsafe } {
        if pathPtr == 0 { return false }
        let p = pathPtr as *u8
        let pre: Str = "/System/Library/Frameworks/ServiceManagement.framework/"
        let prePtr = pre as *u8
        for i in 0..55 {
            if p[i] == 0 || p[i] != prePtr[i] { return false }
        }
        true
    }

    private static fun loadClass() -> ObjCClass spec { effects unsafe } {
        switch Target.os {
            case .macOS {
                let h: u64 = dlopen("/System/Library/Frameworks/ServiceManagement.framework/ServiceManagement", 5)
                if h == 0 { return ObjCClass.missing() }
                let cls: ObjCClass = ObjCRuntime.lookupClass("SMAppService", image: .any)
                if !cls.isValid { return ObjCClass.missing() }
                let img: u64 = class_getImageName(cls.rawAddress)
                SMService.hasServiceManagementPrefix(img) ? cls : ObjCClass.missing()
            }
            default { ObjCClass.missing() }
        }
    }

    private fun resolveInstance() -> ObjCObject spec { effects unsafe } {
        let cls: ObjCClass = SMService.loadClass()
        if !cls.isValid { return ObjCObject.null }
        let nsName: ObjCObject = ObjCRuntime.nsString(self.plistName)
        if nsName.isNull { return ObjCObject.null }
        cls.send1Object("daemonServiceWithPlistName:", nsName)
    }

    /// Queries the current `SMAppService.status` (`SMStatus.notFound` on non-macOS or missing plist).
    pub fun status() -> SMStatus {
        switch Target.os {
            case .macOS {
                let pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
                defer { unsafe { pool.pop() } }
                let svc: ObjCObject = unsafe { self.resolveInstance() }
                if svc.isNull { return .notFound }
                SMStatus.fromRawStatus(unsafe { svc.callUInt64("status") })
            }
            default { .notFound }
        }
    }

    /// Registers the bundled LaunchDaemon via `-[SMAppService registerAndReturnError:]`, returning `true` on success.
    pub fun register() -> bool {
        switch Target.os {
            case .macOS {
                let pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
                defer { unsafe { pool.pop() } }
                let svc: ObjCObject = unsafe { self.resolveInstance() }
                if svc.isNull { return false }
                var errOut = Span<u64>(stack: 1)
                errOut[0] = 0
                let res: ObjCObject = unsafe { svc.send1UInt("registerAndReturnError:", errOut.rawPtr as u64) }
                (unsafe { res.rawAddress } & 0xFF) != 0
            }
            default { false }
        }
    }

    /// Unregisters the bundled LaunchDaemon via `-[SMAppService unregisterAndReturnError:]`, returning `true` on success.
    pub fun unregister() -> bool {
        switch Target.os {
            case .macOS {
                let pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
                defer { unsafe { pool.pop() } }
                let svc: ObjCObject = unsafe { self.resolveInstance() }
                if svc.isNull { return false }
                var errOut = Span<u64>(stack: 1)
                errOut[0] = 0
                let res: ObjCObject = unsafe { svc.send1UInt("unregisterAndReturnError:", errOut.rawPtr as u64) }
                (unsafe { res.rawAddress } & 0xFF) != 0
            }
            default { false }
        }
    }

    /// Opens macOS System Settings -> General -> Login Items & Extensions (`+[SMAppService openSystemSettingsLoginItems]`).
    pub static fun openSystemSettingsLoginItems() {
        switch Target.os {
            case .macOS {
                let pool: AutoreleaseScope = unsafe { AutoreleaseScope.push() }
                defer { unsafe { pool.pop() } }
                let cls: ObjCClass = unsafe { SMService.loadClass() }
                if cls.isValid {
                    let _r: ObjCObject = unsafe { cls.send0("openSystemSettingsLoginItems") }
                }
            }
            default {}
        }
    }
}

suite "SMStatus raw conversion" {
    test "fromRawStatus maps all SMAppServiceStatus values and fails closed on unknown values" {
        expect(SMStatus.fromRawStatus(0) == SMStatus.notRegistered)
        expect(SMStatus.fromRawStatus(1) == SMStatus.enabled)
        expect(SMStatus.fromRawStatus(2) == SMStatus.requiresApproval)
        expect(SMStatus.fromRawStatus(3) == SMStatus.notFound)
        expect(SMStatus.fromRawStatus(42) == SMStatus.notFound)
    }
}
