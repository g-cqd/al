/// Darwin `utun` kernel control socket device (`linear struct UtunDevice: Releasable`) (`proven`).
///
/// Opens a macOS/iOS kernel `utun` tunnel interface via `PF_SYSTEM` (`32`), `SYSPROTO_CONTROL` (`2`),
/// `CTLIOCGINFO` (`0xC064_4E03`), and `UTUN_OPT_IFNAME` (`2`), with 4-byte address-family framing
/// (`AF_INET = 2` / `AF_INET6 = 30`) and automatic descriptor release via `Releasable`.
proven mod al.std.net.utun

use al.std.core.ops
use al.std.net.posix

native fun ioctl(_ fileDescriptor: i32, _ request: u64, arg: inout Span<u8>) -> i32
native fun getsockopt(_ fileDescriptor: i32, _ level: i32, _ option: i32, value: inout Span<u8>, length: inout Span<u32>) -> i32
native fun read(_ fileDescriptor: i32, buffer: inout Span<u8>, _ length: usize) -> i64
native fun write(_ fileDescriptor: i32, _ buffer: Span<u8>, _ length: usize) -> i64

/// Typed error domain for Darwin `utun` kernel control tunnel operations.
pub enum UtunError {
    case unsupportedPlatform
    case socketFailed
    case ctlInfoFailed
    case connectFailed
    case ioFailed
    case timeout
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

    /// Returns the raw file descriptor for this `utun` interface.
    pub fun rawFileDescriptor() -> i32
    spec { effects no_alloc, no_recursion; ensures result == self.fileDescriptor } {
        self.fileDescriptor
    }

    /// Returns the assigned kernel unit number (`0` = auto-assigned).
    pub fun unit() -> u32
    spec { effects no_alloc, no_recursion; ensures result == self.unitNumber } {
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
        requires addr.count >= 32
    } {
        for i in 0..32 {
            addr[i] = 0
        }
        addr[0] = 32
        addr[1] = 32
        addr[2] = 2
        addr[3] = 0
        addr[4] = (ctlId & 0xFF) as u8
        addr[5] = ((ctlId >> 8) & 0xFF) as u8
        addr[6] = ((ctlId >> 16) & 0xFF) as u8
        addr[7] = ((ctlId >> 24) & 0xFF) as u8
        addr[8] = (unit & 0xFF) as u8
        addr[9] = ((unit >> 8) & 0xFF) as u8
        addr[10] = ((unit >> 16) & 0xFF) as u8
        addr[11] = ((unit >> 24) & 0xFF) as u8
    }

    /// Opens a Darwin `utun` kernel tunnel (`unit == 0` picks the next free `utunN`).
    pub static fun open(unit: u32) throws(UtunError) -> UtunDevice
    spec { effects io.net, no_alloc, no_recursion } {
        guard Target.os != .linux else { throw .unsupportedPlatform }
        let fd: i32 = POSIXNet.openSocket(domain: UtunDevice.pfSystem, kind: POSIXNet.sockDatagram, protocolNumber: UtunDevice.sysProtoControl)
        guard fd >= 0 else { throw .socketFailed }
        var info = Span<u8>(stack: 100)
        UtunDevice.encodeCtlInfo(&info)
        if ioctl(fd, UtunDevice.ctlIocGInfo, &info) != 0 {
            POSIXNet.closeFileDescriptor(fd)
            throw .ctlInfoFailed
        }
        let ctlId: u32 = (info[0] as u32)
            | ((info[1] as u32) << 8)
            | ((info[2] as u32) << 16)
            | ((info[3] as u32) << 24)
        var sc = Span<u8>(stack: 32)
        UtunDevice.encodeSockaddrCtl(&sc, ctlId: ctlId, unit: unit)
        if POSIXNet.connectAddress(fd, sc, length: 32) != 0 {
            POSIXNet.closeFileDescriptor(fd)
            throw .connectFailed
        }
        UtunDevice(fileDescriptor: fd, unitNumber: unit)
    }

    /// Queries the assigned interface name (e.g. `"utun4"`) into `nameBuf`, returning byte length (excluding NUL).
    pub fun interfaceName(nameBuf: inout Span<u8>) -> usize
    spec {
        effects io.net, no_alloc, no_recursion
        requires nameBuf.count >= 16
    } {
        var optLen: Span<u32> = [nameBuf.count as u32]
        let rc: i32 = getsockopt(self.fileDescriptor, UtunDevice.sysProtoControl, UtunDevice.utunOptIfName, &nameBuf, &optLen)
        guard rc == 0 && optLen[0] > 0 else { return 0 }
        let n = optLen[0] as usize
        let capped: usize = n <= nameBuf.count ? n : nameBuf.count
        (capped > 0 && nameBuf[capped -% 1] == 0) ? (capped -% 1) : capped
    }

    /// Writes a framed `utun` packet (4-byte big-endian AF header + IP payload) to the tunnel.
    pub fun writePacket(_ packet: Span<u8>, length: usize, isIPv6: bool) throws(UtunError) -> i64
    spec {
        effects io.net, no_alloc, no_recursion
        requires length <= packet.count && length <= 2044
    } {
        guard length <= packet.count && length <= 2044 else { throw .ioFailed }
        var frame = Span<u8>(stack: 2048)
        frame[0] = 0
        frame[1] = 0
        frame[2] = 0
        frame[3] = isIPv6 ? 30 : 2
        for i in 0..length {
            frame[4 +% i] = packet[i]
        }
        let n: i64 = write(self.fileDescriptor, frame, length +% 4)
        guard n >= 4 else { throw .ioFailed }
        n -% 4
    }

    /// Reads one IP packet from the `utun` tunnel (stripping the 4-byte AF header) with a `poll(2)` timeout.
    pub fun readPacket(outPacket: inout Span<u8>, timeoutMs: i32) throws(UtunError) -> i64
    spec {
        effects io.net, no_alloc, no_recursion
        requires outPacket.count >= 1
    } {
        let ready: i32 = POSIXNet.waitReadable(self.fileDescriptor, timeoutMs: timeoutMs)
        if ready == 0 {
            throw .timeout
        }
        guard ready > 0 else { throw .ioFailed }
        var frame = Span<u8>(stack: 2048)
        let n: i64 = read(self.fileDescriptor, &frame, 2048)
        guard n > 4 else { throw .ioFailed }
        let payLen = (n -% 4) as usize
        let copyLen: usize = payLen <= outPacket.count ? payLen : outPacket.count
        for i in 0..copyLen {
            outPacket[i] = frame[4 +% i]
        }
        copyLen as i64
    }

    /// Consumes and closes the `utun` kernel control socket.
    pub consuming fun release()
    spec { effects io.net, no_alloc, no_recursion } {
        POSIXNet.closeFileDescriptor(self.fileDescriptor)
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
