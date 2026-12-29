/// Native Darwin `libxpc` IPC & Clang Global Block ABI (`al.std.platform.darwin.xpc`).
///
/// Zero Swift/C glue: resolves `_NSConcreteGlobalBlock` and `libxpc` entrypoints dynamically via `dlsym`
/// on macOS (compiling cleanly with ZERO Darwin externs on Linux & WebAssembly), provides exact 32-byte
/// C-ABI `DarwinGlobalBlock` / `DarwinBlockDescriptor` serialization, kernel-enforced macOS 12+
/// `xpc_connection_set_peer_code_signing_requirement`, and linear `Releasable` `XpcDict` & `XpcConnection`
/// handles eliminating XPC reference leaks at compile time.
///
/// ```al
/// let desc = DarwinBlockDescriptor.defaultGlobal
/// let blk = DarwinGlobalBlock(invokePtr: 0x1000, descriptorPtr: 0x2000)
/// expect(desc.size == 32 && blk.flags == DarwinGlobalBlock.blockIsGlobalFlag)
/// ```
proven mod al.std.platform.darwin.xpc

use al.std.core.ops
use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

@target(darwin)
extern "C" {
    fun dlsym(_ handle: u64, _ symbol: u64) -> u64
}

/// Clang Block ABI `Block_descriptor_1` (exact 16-byte C layout: `reserved`, `size`).
@repr(C)
pub struct DarwinBlockDescriptor: TextOutputStreamable, Sendable {
    pub var reserved: u64
    pub var size: u64

    /// Default descriptor for a 32-byte global block literal with no captured variables.
    pub static var defaultGlobal: DarwinBlockDescriptor {
        DarwinBlockDescriptor(reserved: 0, size: 32)
    }

    /// Writes the exact 16-byte C ABI `Block_descriptor_1` (`[reserved, size]`) into `out[0..2]`.
    pub fun writeCAbi(into out: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires out.count >= 2
    } {
        out[0] = self.reserved
        out[1] = self.size
    }

    /// `TextOutputStreamable`: writes `"DarwinBlockDescriptor(size=<s>)"` (`no_alloc`, public metadata only).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"DarwinBlockDescriptor(size=")
            && TextStreamFmt.writeU64(to: &stream, self.size)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats `"DarwinBlockDescriptor(size=<s>)"` into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 36)
        _ = self.write(to: &s)
        s
    }
}

/// Clang Block ABI `Block_literal_1` for global zero-capture Objective-C/libxpc handler blocks.
@repr(C)
pub struct DarwinGlobalBlock: TextOutputStreamable, Sendable {
    pub var isa: u64
    pub var flags: i32
    pub var reserved: i32
    pub var invoke: u64
    pub var descriptor: u64

    /// Clang `BLOCK_IS_GLOBAL` flag (`1 << 28 = 0x1000_0000`).
    pub static var blockIsGlobalFlag: i32 { 0x1000_0000 }
    /// Exact byte size of a 64-bit `Block_literal_1` struct (`32` bytes).
    pub static var literalByteSize: u64 { 32 }

    /// Resolves `_NSConcreteGlobalBlock` via `dlsym(RTLD_DEFAULT)` (`0` on non-macOS).
    pub static fun concreteGlobalBlockIsa() -> u64 {
        switch Target.os {
            case .macOS { unsafe { dlsym(0xFFFF_FFFF_FFFF_FFFE, "_NSConcreteGlobalBlock" as u64) } }
            default { 0 }
        }
    }

    /// Resolves `_NSConcreteStackBlock` via `dlsym(RTLD_DEFAULT)` (`0` on non-macOS) for `_Block_copy`-safe stack literals.
    pub static fun concreteStackBlockIsa() -> u64 {
        switch Target.os {
            case .macOS { unsafe { dlsym(0xFFFF_FFFF_FFFF_FFFE, "_NSConcreteStackBlock" as u64) } }
            default { 0 }
        }
    }

    /// Initializes a global block with `_NSConcreteGlobalBlock`, `BLOCK_IS_GLOBAL`, `invokePtr`, and `descriptorPtr`.
    pub init(invokePtr: u64, descriptorPtr: u64) {
        DarwinGlobalBlock(
            isa: DarwinGlobalBlock.concreteGlobalBlockIsa(),
            flags: DarwinGlobalBlock.blockIsGlobalFlag,
            reserved: 0,
            invoke: invokePtr,
            descriptor: descriptorPtr
        )
    }

    /// Serializes the exact 32-byte 64-bit Clang `Block_literal_1` layout (`isa`, `flags|reserved`, `invoke`, `descriptor`) into `out[0..4]`.
    pub fun writeCAbi(into out: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires out.count >= 4
    } {
        out[0] = self.isa
        out[1] = (((self.reserved as u32) as u64) << 32) | ((self.flags as u32) as u64)
        out[2] = self.invoke
        out[3] = self.descriptor
    }

    /// `TextOutputStreamable`: writes `"DarwinGlobalBlock(flags=0x<hex>, hasIsa=<bool>)"` (zero raw pointers leaked!).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"DarwinGlobalBlock(flags=0x")
            && TextStreamFmt.writeHex(to: &stream, (self.flags as u32) as u64)
            && TextStreamFmt.writeText(to: &stream, self.isa != 0 ? b", hasIsa=true)" : b", hasIsa=false)")
    }

    /// Formats block metadata summary into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 56)
        _ = self.write(to: &s)
        s
    }
}

/// Linearly-owned `xpc_object_t` dictionary (`Releasable` — guaranteed `xpc_release` on every exit path).
pub linear struct XpcDict: Releasable {
    let raw: u64

    private static fun sym(_ name: Str) -> u64 spec { effects unsafe } {
        switch Target.os {
            case .macOS { dlsym(0xFFFF_FFFF_FFFF_FFFE, name as u64) }
            default { 0 }
        }
    }

    /// Creates an empty `xpc_dictionary_t` (`isValid == false` on non-macOS).
    pub static fun empty() -> XpcDict {
        switch Target.os {
            case .macOS {
                let fnPtr: u64 = unsafe { XpcDict.sym("xpc_dictionary_create") }
                if fnPtr == 0 { return XpcDict(raw: 0) }
                let handle: u64 = unsafe { UnsafeRawBuffer.call3(fnPtr as Str, 0, 0, 0) }
                XpcDict(raw: handle)
            }
            default { XpcDict(raw: 0) }
        }
    }

    /// Adopts ownership of a retained `xpc_object_t` handle (`effects unsafe`).
    pub static fun adopt(_ rawHandle: u64) -> XpcDict spec { effects unsafe } {
        XpcDict(raw: rawHandle)
    }

    /// Returns `true` when this handle owns a non-null `xpc_object_t`.
    pub var isValid: bool { self.raw != 0 }

    /// Exposes the raw `xpc_object_t` pointer for FFI calls (`effects unsafe`).
    pub var rawHandle: u64 spec { effects unsafe } { self.raw }

    /// Sets a UTF-8 NUL-terminated string entry (`xpc_dictionary_set_string`).
    pub fun setString(key: Str, value: Str) {
        if Target.os != .macOS || self.raw == 0 { return }
        let fnPtr: u64 = unsafe { XpcDict.sym("xpc_dictionary_set_string") }
        if fnPtr != 0 {
            let _r: u64 = unsafe { UnsafeRawBuffer.call3(fnPtr as Str, self.raw, key as u64, value as u64) }
        }
    }

    /// Sets an unsigned 64-bit integer entry (`xpc_dictionary_set_uint64`).
    pub fun setUInt64(key: Str, value: u64) {
        if Target.os != .macOS || self.raw == 0 { return }
        let fnPtr: u64 = unsafe { XpcDict.sym("xpc_dictionary_set_uint64") }
        if fnPtr != 0 {
            let _r: u64 = unsafe { UnsafeRawBuffer.call3(fnPtr as Str, self.raw, key as u64, value) }
        }
    }

    /// Sets a binary data entry (`xpc_dictionary_set_data`).
    pub fun setData(key: Str, bytes: Span<u8>) {
        if Target.os != .macOS || self.raw == 0 { return }
        let fnPtr: u64 = unsafe { XpcDict.sym("xpc_dictionary_set_data") }
        if fnPtr != 0 {
            let _r: u64 = unsafe { UnsafeRawBuffer.call4(fnPtr as Str, self.raw, key as u64, bytes.rawPtr as u64, bytes.count as u64) }
        }
    }

    /// Reads an unsigned 64-bit integer entry (`xpc_dictionary_get_uint64`; `0` if absent).
    pub fun getUInt64(key: Str) -> u64 {
        if Target.os != .macOS || self.raw == 0 { return 0 }
        let fnPtr: u64 = unsafe { XpcDict.sym("xpc_dictionary_get_uint64") }
        fnPtr == 0 ? 0 : unsafe { UnsafeRawBuffer.call2(fnPtr as Str, self.raw, key as u64) }
    }

    /// Returns the borrowed C-string pointer for `key` (`xpc_dictionary_get_string`, `0` if absent, `effects unsafe`).
    pub fun getStringPtr(key: Str) -> u64 spec { effects unsafe } {
        if Target.os != .macOS || self.raw == 0 { return 0 }
        let fnPtr: u64 = XpcDict.sym("xpc_dictionary_get_string")
        fnPtr == 0 ? 0 : UnsafeRawBuffer.call2(fnPtr as Str, self.raw, key as u64)
    }

    /// Safely copies the UTF-8 string value for `key` into `out`, returning byte count copied (bounded by `out.count`).
    pub fun copyString(key: Str, into out: inout Span<u8>) -> usize {
        if Target.os != .macOS || self.raw == 0 || out.count == 0 { return 0 }
        let ptr: u64 = unsafe { self.getStringPtr(key: key) }
        if ptr == 0 { return 0 }
        let src = ptr as *u8
        var n: usize = 0
        while n < out.count limit out.count +% 1 {
            let b: u8 = unsafe { src[n] }
            if b == 0 { break }
            out[n] = b
            n +%= 1
        }
        n
    }

    /// Safely copies the binary payload for `key` (`xpc_dictionary_get_data`) into `out`, returning bytes copied.
    pub fun copyData(key: Str, into out: inout Span<u8>) -> usize {
        if Target.os != .macOS || self.raw == 0 || out.count == 0 { return 0 }
        let fnPtr: u64 = unsafe { XpcDict.sym("xpc_dictionary_get_data") }
        if fnPtr == 0 { return 0 }
        var lenBox = Span<u64>(stack: 1)
        lenBox[0] = 0
        let ptr: u64 = unsafe { UnsafeRawBuffer.call3(fnPtr as Str, self.raw, key as u64, lenBox.rawPtr as u64) }
        if ptr == 0 || lenBox[0] == 0 { return 0 }
        let total = lenBox[0] as usize
        let take: usize = total < out.count ? total : out.count
        let src = ptr as *u8
        for i in 0..take {
            out[i] = unsafe { src[i] }
        }
        take
    }

    /// Releases the owned `xpc_object_t` via `xpc_release`.
    pub consuming fun release() {
        if Target.os != .macOS || self.raw == 0 { return }
        let fnPtr: u64 = unsafe { XpcDict.sym("xpc_release") }
        if fnPtr != 0 {
            let _r: u64 = unsafe { UnsafeRawBuffer.call1(fnPtr as Str, self.raw) }
        }
    }

    /// Streams `"XpcDict(valid=<bool>)"` (strictly public validity boolean, zero payloads/pointers!).
    pub fun writeStatus(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, self.raw != 0 ? b"XpcDict(valid=true)" : b"XpcDict(valid=false)")
    }

    /// Formats `"XpcDict(valid=<bool>)"` into an owned `String` (`0` leaks).
    pub fun statusString() -> String {
        var s = String(capacity: 24)
        _ = self.writeStatus(to: &s)
        s
    }
}

private fun xpcNoopEventCallback(_ block: u64, _ event: u64) {}

/// Linearly-owned `xpc_connection_t` Mach service connection (`Releasable`).
pub linear struct XpcConnection: Releasable {
    let raw: u64
    var hasHandler: bool
    var isResumed: bool

    /// Listener Mach service flag (`XPC_CONNECTION_MACH_SERVICE_LISTENER = 1`).
    pub static var machServiceListener: u64 { 1 }
    /// Privileged root LaunchDaemon Mach service flag (`XPC_CONNECTION_MACH_SERVICE_PRIVILEGED = 2`).
    pub static var machServicePrivileged: u64 { 2 }

    private static fun sym(_ name: Str) -> u64 spec { effects unsafe } {
        switch Target.os {
            case .macOS { dlsym(0xFFFF_FFFF_FFFF_FFFE, name as u64) }
            default { 0 }
        }
    }

    /// Creates a Mach service XPC connection (`xpc_connection_create_mach_service(name, NULL, flags)`).
    pub static fun createMachService(name: Str, flags: u64 = 0) -> XpcConnection {
        switch Target.os {
            case .macOS {
                let fnPtr: u64 = unsafe { XpcConnection.sym("xpc_connection_create_mach_service") }
                if fnPtr == 0 { return XpcConnection(raw: 0, hasHandler: false, isResumed: false) }
                let handle: u64 = unsafe { UnsafeRawBuffer.call3(fnPtr as Str, name as u64, 0, flags) }
                XpcConnection(raw: handle, hasHandler: false, isResumed: false)
            }
            default { XpcConnection(raw: 0, hasHandler: false, isResumed: false) }
        }
    }

    /// Returns `true` when this handle owns a non-null `xpc_connection_t`.
    pub var isValid: bool { self.raw != 0 }

    /// Enforces a macOS 12+ kernel-verified peer code-signing requirement (`0` on success, non-zero on error).
    pub fun setPeerCodeSigningRequirement(_ requirement: Str) -> i32 {
        if Target.os != .macOS || self.raw == 0 { return -1 }
        let fnPtr: u64 = unsafe { XpcConnection.sym("xpc_connection_set_peer_code_signing_requirement") }
        if fnPtr == 0 { return -1 }
        (unsafe { UnsafeRawBuffer.call2(fnPtr as Str, self.raw, requirement as u64) } & 0xFFFF_FFFF) as i32
    }

    /// Installs a Clang block event handler (`xpc_connection_set_event_handler`, `effects unsafe`).
    pub mutating fun setEventHandler(_ blockCAbiPtr: u64) spec { effects unsafe } {
        if Target.os != .macOS || self.raw == 0 || blockCAbiPtr == 0 { return }
        let fnPtr: u64 = XpcConnection.sym("xpc_connection_set_event_handler")
        if fnPtr != 0 {
            let _r: u64 = UnsafeRawBuffer.call2(fnPtr as Str, self.raw, blockCAbiPtr)
            self.hasHandler = true
        }
    }

    /// Wraps a C-ABI callback (`void (*)(u64 block, u64 event)`) in a `_Block_copy`-safe stack block
    /// backed by a static `.rodata` 16-byte `Block_descriptor_1` (`reserved=0, size=32`) and installs it.
    pub mutating fun setEventHandlerCallback(_ invokePtr: u64) spec { effects unsafe } {
        if Target.os != .macOS || self.raw == 0 || invokePtr == 0 { return }
        let stackIsa: u64 = DarwinGlobalBlock.concreteStackBlockIsa()
        if stackIsa == 0 { return }
        // Static `.rodata` 16-byte `Block_descriptor_1`: little-endian `{ reserved: u64 = 0, size: u64 = 32 (' ') }`.
        // Survives asynchronously after `_Block_copy` / `_Block_release` on `libdispatch` worker threads (zero UAF, zero leaks).
        let descRodata: Str = "\0\0\0\0\0\0\0\0 \0\0\0\0\0\0\0"
        var blkBuf = Span<u64>(stack: 4)
        blkBuf[0] = stackIsa
        blkBuf[1] = 0
        blkBuf[2] = invokePtr
        blkBuf[3] = descRodata as u64
        self.setEventHandler(blkBuf.rawPtr as u64)
    }

    /// Activates / resumes message delivery (`xpc_connection_resume`).
    pub mutating fun resume() {
        if Target.os != .macOS || self.raw == 0 { return }
        let fnPtr: u64 = unsafe { XpcConnection.sym("xpc_connection_resume") }
        if fnPtr != 0 {
            let _r: u64 = unsafe { UnsafeRawBuffer.call1(fnPtr as Str, self.raw) }
            self.isResumed = true
        }
    }

    /// Cancels the connection (`xpc_connection_cancel`).
    pub fun cancel() {
        if Target.os != .macOS || self.raw == 0 { return }
        let fnPtr: u64 = unsafe { XpcConnection.sym("xpc_connection_cancel") }
        if fnPtr != 0 {
            let _r: u64 = unsafe { UnsafeRawBuffer.call1(fnPtr as Str, self.raw) }
        }
    }

    /// Sends `message` synchronously and returns the owned reply `XpcDict` (`xpc_connection_send_message_with_reply_sync`).
    pub fun sendMessageWithReplySync(_ message: XpcDict) -> XpcDict {
        if Target.os != .macOS || self.raw == 0 || !message.isValid { return XpcDict(raw: 0) }
        let fnPtr: u64 = unsafe { XpcConnection.sym("xpc_connection_send_message_with_reply_sync") }
        if fnPtr == 0 { return XpcDict(raw: 0) }
        let replyRaw: u64 = unsafe { UnsafeRawBuffer.call2(fnPtr as Str, self.raw, message.rawHandle) }
        unsafe { XpcDict.adopt(replyRaw) }
    }

    /// Cancels, ensures non-suspended state per Apple `libxpc` contract, and releases `xpc_connection_t`.
    pub consuming fun release() {
        if Target.os != .macOS || self.raw == 0 { return }
        if !self.hasHandler {
            let cb: (u64, u64) -> void = xpcNoopEventCallback
            let cbPtr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(cb as *u8) }
            unsafe { self.setEventHandlerCallback(cbPtr) }
        }
        self.cancel()
        if !self.isResumed { self.resume() }
        let fnPtr: u64 = unsafe { XpcConnection.sym("xpc_release") }
        if fnPtr != 0 {
            let _r: u64 = unsafe { UnsafeRawBuffer.call1(fnPtr as Str, self.raw) }
        }
    }

    /// Streams `"XpcConnection(valid=<bool>, handler=<bool>, resumed=<bool>)"` (public booleans only, zero handles!).
    pub fun writeStatus(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, self.raw != 0 ? b"XpcConnection(valid=true" : b"XpcConnection(valid=false")
            && TextStreamFmt.writeText(to: &stream, self.hasHandler ? b", handler=true" : b", handler=false")
            && TextStreamFmt.writeText(to: &stream, self.isResumed ? b", resumed=true)" : b", resumed=false)")
    }

    /// Formats connection lifecycle booleans into an owned `String` (`0` leaks).
    pub fun statusString() -> String {
        var s = String(capacity: 64)
        _ = self.writeStatus(to: &s)
        s
    }
}

suite "DarwinGlobalBlock & XpcDict ABI invariants" {
    test "DarwinBlockDescriptor and DarwinGlobalBlock serialize exact 16B and 32B C ABI buffers" {
        let desc = DarwinBlockDescriptor.defaultGlobal
        var descBuf = Span<u64>(stack: 2)
        desc.writeCAbi(into: &descBuf)
        expect(descBuf[0] == 0 && descBuf[1] == 32)
        let blk = DarwinGlobalBlock(invokePtr: 0x1234, descriptorPtr: descBuf.rawPtr as u64)
        var blkBuf = Span<u64>(stack: 4)
        blk.writeCAbi(into: &blkBuf)
        expect(blkBuf[1] == 0x1000_0000 && blkBuf[2] == 0x1234 && blkBuf[3] == (descBuf.rawPtr as u64))
    }
}
