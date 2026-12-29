/// Darwin `utun` kernel control socket device (`linear struct UtunDevice: Releasable`) (`proven`).
///
/// Opens a macOS/iOS kernel `utun` tunnel interface via `PF_SYSTEM` (`32`), `SYSPROTO_CONTROL` (`2`),
/// `CTLIOCGINFO` (`0xC064_4E03`), and `UTUN_OPT_IFNAME` (`2`), with 4-byte address-family framing
/// (`AF_INET = 2` / `AF_INET6 = 30`) and automatic descriptor release via `Releasable`.
proven mod al.std.net.utun

use al.std.core.endian
use al.std.core.ops
use al.std.core.protocols
use al.std.net.posix
use al.std.text.ascii_num
use al.std.text.string
use al.std.text.text_stream

@target(darwin)
extern "C" {
    fun ioctl(_ fileDescriptor: i32, _ request: u64, arg: inout Span<u8>) -> i32
    fun getsockopt(_ fileDescriptor: i32, _ level: i32, _ option: i32, value: inout Span<u8>, length: inout Span<u32>) -> i32
    fun read(_ fileDescriptor: i32, buffer: inout Span<u8>, _ length: usize) -> i64
    fun write(_ fileDescriptor: i32, _ buffer: Span<u8>, _ length: usize) -> i64
}

/// Typed error domain for Darwin `utun` kernel control tunnel operations.
pub enum UtunError: Error, Sendable {
    case unsupportedPlatform
    case socketFailed
    case ctlInfoFailed
    case connectFailed
    case ioFailed
    case timeout

    /// Numeric `Error` code (`1..6`).
    pub fun errorCode() -> i32 spec { effects no_alloc, no_recursion } {
        switch self {
            case .unsupportedPlatform { 1 } case .socketFailed { 2 } case .ctlInfoFailed { 3 }
            case .connectFailed { 4 } case .ioFailed { 5 } case .timeout { 6 }
        }
    }

    /// Human-readable diagnostic description.
    pub fun description() -> Str spec { effects no_alloc, no_recursion } {
        switch self {
            case .unsupportedPlatform { "utun unsupported on platform" } case .socketFailed { "utun socket failed" }
            case .ctlInfoFailed { "utun ctl info failed" } case .connectFailed { "utun connect failed" }
            case .ioFailed { "utun IO failed" } case .timeout { "utun timeout" }
        }
    }

    /// Streams the human-readable error message directly into `stream` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let msg: Span<u8> = switch self {
            case .unsupportedPlatform { b"utun unsupported on platform" } case .socketFailed { b"utun socket failed" }
            case .ctlInfoFailed { b"utun ctl info failed" } case .connectFailed { b"utun connect failed" }
            case .ioFailed { b"utun IO failed" } case .timeout { b"utun timeout" }
        }
        TextStreamFmt.writeText(to: &stream, msg)
    }

    /// Formats this error into an owned `String` (inline SSO for `"utun IO failed"` / `"utun timeout"`, `0` leaks).
    pub fun toString() -> String {
        var s = String()
        _ = self.write(to: &s)
        s
    }
}

/// Public metadata descriptor for a Darwin `utun` tunnel interface (`Equatable`, `TextOutputStreamable`, `Sendable`, cross-platform).
pub struct UtunInfo: Equatable, TextOutputStreamable, Sendable {
    /// Darwin unit number (`0` = auto-assigned, `N + 1` = `"utunN"`).
    pub let unit: u32
    /// Configured MTU in bytes (default `1500`).
    pub let mtu: u32
    /// `true` iff IPv6 (`AF_INET6`) packets are enabled on this tunnel.
    pub let ipv6Enabled: bool

    /// `TextOutputStreamable`: writes `"UtunInfo(iface=utun<n>, mtu=<m>, ipv6=<bool>)"` (or `iface=auto` when `unit == 0`, `no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let okIface: bool = self.unit == 0
            ? TextStreamFmt.writeText(to: &stream, b"UtunInfo(iface=auto")
            : (TextStreamFmt.writeText(to: &stream, b"UtunInfo(iface=utun") && TextStreamFmt.writeU64(to: &stream, (self.unit -% 1) as u64))
        if !okIface { return false }
        TextStreamFmt.writeText(to: &stream, b", mtu=")
            && TextStreamFmt.writeU64(to: &stream, self.mtu as u64)
            && TextStreamFmt.writeText(to: &stream, self.ipv6Enabled ? b", ipv6=true)" : b", ipv6=false)")
    }

    /// Formats public `utun` interface metadata into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 48)
        _ = self.write(to: &s)
        s
    }
}

/// Linear Darwin `utun` kernel tunnel interface — automatically closed via `Releasable`.
pub linear struct UtunDevice: Releasable {
    let fileDescriptor: i32
    let unitNumber: u32

    /// Darwin `PF_SYSTEM` protocol family (`32`).
    pub static let pfSystem: i32 = 32
    /// Darwin `SYSPROTO_CONTROL` protocol (`2`).
    pub static let sysProtoControl: i32 = 2
    /// Darwin `AF_SYS_CONTROL` address family (`2`).
    pub static let afSysControl: u16 = 2
    /// Darwin `CTLIOCGINFO` ioctl request code (`_IOWR('N', 3, struct ctl_info)` = `0xC064_4E03`).
    pub static let ctlIocGInfo: u64 = 0xC064_4E03
    /// Darwin `UTUN_OPT_IFNAME` socket option (`2`).
    pub static let utunOptIfName: i32 = 2
    /// Big-endian 4-byte `utun` header for IPv4 (`AF_INET = 2`).
    pub static let headerAfInet: u32 = 2
    /// Big-endian 4-byte `utun` header for IPv6 (`AF_INET6 = 30` on Darwin).
    pub static let headerAfInet6: u32 = 30

    /// Raw file descriptor for this `utun` interface.
    pub var rawFileDescriptor: i32 spec { effects no_alloc, no_recursion; ensures result == self.fileDescriptor } {
        self.fileDescriptor
    }

    /// Assigned kernel unit number (`0` = auto-assigned).
    pub var unit: u32 spec { effects no_alloc, no_recursion; ensures result == self.unitNumber } {
        self.unitNumber
    }

    /// Encodes a 100-byte Darwin `struct ctl_info` for `"com.apple.net.utun_control"`.
    pub static fun encodeCtlInfo(info: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires info.count >= 100
    } {
        for i in 0..100 {
            info[i] = 0
        }
        let name: Span<u8> = b"com.apple.net.utun_control"
        for i in 0..name.count {
            info[4 +% i] = name[i]
        }
    }

    /// Encodes a 32-byte Darwin `struct sockaddr_ctl` for `ctlId` and `unit` (`0` = auto-assign).
    pub static fun encodeSockaddrCtl(addr: inout Span<u8>, ctlId: u32, unit: u32)
    spec {
        effects no_alloc, no_recursion
        requires addr.count >= 32 && addr.count <= 1_000_000_000
    } {
        for i in 0..32 {
            addr[i] = 0
        }
        addr[0] = 32
        addr[1] = 32
        addr[2] = 2
        addr[3] = 0
        let _c: usize = Endian.storeLE32(&addr, at: 4, ctlId)
        let _u: usize = Endian.storeLE32(&addr, at: 8, unit)
    }

    /// Parses the numeric suffix of `"utunN"` into `N + 1` (Darwin unit convention), returning `0` on mismatch or overflow.
    pub static fun parseUnitFromName(_ name: Span<u8>, length: usize) -> u32
    spec { effects no_alloc, no_recursion; requires length <= name.count && length <= 1_000_000 } {
        guard length >= 5 && name[0] == 'u' && name[1] == 't' && name[2] == 'u' && name[3] == 'n' else { return 0 }
        let parsed: ParsedU64 = AsciiNum.parseU64Checked(name, start: 4, end: length)
        guard parsed.valid && parsed.value < 0xFFFF_FFFF else { return 0 }
        (parsed.value as u32) +% 1
    }

    /// Opens a Darwin `utun` kernel tunnel (`unit == 0` picks the next free `utunN`).
    pub static fun open(unit: u32) throws(UtunError) -> UtunDevice
    spec { effects io.net, no_alloc, no_recursion } {
        switch Target.os {
            case .macOS, .iOS {
                let fd: i32 = POSIXNet.openSocket(domain: UtunDevice.pfSystem, kind: POSIXNet.sockDatagram, protocolNumber: UtunDevice.sysProtoControl)
                guard fd >= 0 else { throw .socketFailed }
                var info = Span<u8>(stack: 100)
                UtunDevice.encodeCtlInfo(&info)
                if ioctl(fd, UtunDevice.ctlIocGInfo, &info) != 0 {
                    POSIXNet.closeFileDescriptor(fd)
                    throw .ctlInfoFailed
                }
                let ctlId: u32 = Endian.loadLE32(info, at: 0)
                var sc = Span<u8>(stack: 32)
                UtunDevice.encodeSockaddrCtl(&sc, ctlId: ctlId, unit: unit)
                if POSIXNet.connectAddress(fd, sc, length: 32) != 0 {
                    POSIXNet.closeFileDescriptor(fd)
                    throw .connectFailed
                }
                var assignedUnit: u32 = unit
                if assignedUnit == 0 {
                    var nbuf = Span<u8>(stack: 32)
                    var nlen: Span<u32> = [32]
                    if getsockopt(fd, UtunDevice.sysProtoControl, UtunDevice.utunOptIfName, &nbuf, &nlen) == 0 && nlen[0] > 0 {
                        let rawLen = (nlen[0] as usize) <= 32 ? (nlen[0] as usize) : 32
                        let strLen: usize = (rawLen > 0 && nbuf[rawLen -% 1] == 0) ? (rawLen -% 1) : rawLen
                        assignedUnit = UtunDevice.parseUnitFromName(nbuf, length: strLen)
                    }
                }
                UtunDevice(fileDescriptor: fd, unitNumber: assignedUnit)
            }
            default { throw .unsupportedPlatform }
        }
    }

    /// Queries the assigned interface name (e.g. `"utun4"`) into `nameBuf`, NUL-terminating when space allows.
    pub fun interfaceName(nameBuf: inout Span<u8>) -> usize
    spec {
        effects io.net, no_alloc, no_recursion
        requires nameBuf.count >= 16
    } {
        switch Target.os {
            case .macOS, .iOS {
                var optLen: Span<u32> = [nameBuf.count as u32]
                let rc: i32 = getsockopt(self.fileDescriptor, UtunDevice.sysProtoControl, UtunDevice.utunOptIfName, &nameBuf, &optLen)
                guard rc == 0 && optLen[0] > 0 else { return 0 }
                let n = optLen[0] as usize
                let capped: usize = n <= nameBuf.count ? n : nameBuf.count
                let strLen: usize = (capped > 0 && nameBuf[capped -% 1] == 0) ? (capped -% 1) : capped
                if strLen < nameBuf.count {
                    nameBuf[strLen] = 0
                }
                strLen
            }
            default { 0 }
        }
    }

    /// Writes a framed `utun` packet (4-byte big-endian AF header + IP payload) to the tunnel (fails on partial write).
    pub fun writePacket(_ packet: Span<u8>, length: usize, isIPv6: bool) throws(UtunError) -> i64
    spec {
        effects io.net, no_alloc, no_recursion
        requires length <= packet.count && length <= 4092
    } {
        switch Target.os {
            case .macOS, .iOS {
                guard length <= packet.count && length <= 4092 else { throw .ioFailed }
                var frame = Span<u8>(stack: 4096)
                frame[0] = 0
                frame[1] = 0
                frame[2] = 0
                frame[3] = isIPv6 ? 30 : 2
                for i in 0..length {
                    frame[4 +% i] = packet[i]
                }
                let expected: usize = length +% 4
                let n: i64 = write(self.fileDescriptor, frame, expected)
                guard n == (expected as i64) else { throw .ioFailed }
                length as i64
            }
            default { throw .unsupportedPlatform }
        }
    }

    /// Reads one IP packet (up to 4092 B) from the `utun` tunnel (stripping the 4-byte AF header) with a `poll(2)` timeout.
    pub fun readPacket(outPacket: inout Span<u8>, timeoutMs: i32) throws(UtunError) -> i64
    spec {
        effects io.net, no_alloc, no_recursion
        requires outPacket.count >= 1
    } {
        switch Target.os {
            case .macOS, .iOS {
                let ready: i32 = POSIXNet.waitReadable(self.fileDescriptor, timeoutMs: timeoutMs)
                if ready == 0 {
                    throw .timeout
                }
                guard ready > 0 else { throw .ioFailed }
                var frame = Span<u8>(stack: 4096)
                let n: i64 = read(self.fileDescriptor, &frame, 4096)
                guard n > 4 else { throw .ioFailed }
                let payLen = (n -% 4) as usize
                let copyLen: usize = payLen <= outPacket.count ? payLen : outPacket.count
                for i in 0..copyLen {
                    outPacket[i] = frame[4 +% i]
                }
                copyLen as i64
            }
            default { throw .unsupportedPlatform }
        }
    }

    /// Consumes and closes the `utun` kernel control socket.
    pub consuming fun release()
    spec { effects io.net, no_alloc, no_recursion } {
        POSIXNet.closeFileDescriptor(self.fileDescriptor)
    }

    /// Builds a public `UtunInfo` descriptor for this device (`no_alloc`, zero raw FD exposure).
    pub fun info(mtu: u32 = 1500, ipv6Enabled: bool = true) -> UtunInfo
    spec { effects no_alloc, no_recursion } {
        UtunInfo(unit: self.unitNumber, mtu: mtu, ipv6Enabled: ipv6Enabled)
    }
}

test "UtunDevice encodes ctl_info and sockaddr_ctl layouts accurately" {
    var info = Span<u8>(stack: 100)
    UtunDevice.encodeCtlInfo(&info)
    expect(info[4] == 'c' && info[29] == 'l' && info[30] == 0)
    var sc = Span<u8>(stack: 32)
    UtunDevice.encodeSockaddrCtl(&sc, ctlId: 0x1234_5678, unit: 5)
    expect(sc[0] == 32 && sc[1] == 32 && sc[2] == 2 && sc[4] == 0x78 && sc[7] == 0x12 && sc[8] == 5)
}
