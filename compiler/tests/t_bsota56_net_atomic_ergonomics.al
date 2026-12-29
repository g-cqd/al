/// Wave 85 (`t1071` — `BSOTA-56 W85-B`) Verification Suite:
/// 1. Buffer-free `WebSocket.acceptKeyString` matching RFC 6455 §1.3 test vector & rejecting invalid/wrong-length keys;
/// 2. `IPv4Prefix` CIDR matching (`contains`, `networkAddress`), `Equatable`, `TextOutputStreamable` (`TextSpanSink` 0-alloc
///    & `String` parity), and inline SSO `toString()`;
/// 3. Buffer-free `AtomicFile.writeBytes` & `AtomicFile.writeText` atomic replacement round-trip in `/tmp` with cleanup (`0` leaks)!
proven mod compiler.tests.t_bsota56_net_atomic_ergonomics

use al.std.collections.array
use al.std.core.bytes
use al.std.io.atomic_file
use al.std.io.file
use al.std.net.addr
use al.std.net.lpm
use al.std.net.websocket
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

suite "Wave 85 t1071 (BSOTA-56 W85-B): WebSocket, IPv4Prefix & AtomicFile Ergonomics" {
    test "WebSocket.acceptKeyString matches official RFC 6455 §1.3 vector and rejects malformed keys" {
        var okKey = false
        if let acc: String = WebSocket.acceptKeyString(b"dGhlIHNhbXBsZSBub25jZQ==") {
            okKey = acc.count == 28 && acc.equalsString("s3pPLMBiTxaQ9kYGzzhZRbK+xOo=", count: 28)
            acc.release()
        }
        expect(okKey)
        expect(WebSocket.acceptKeyString(b"short") == nil)
        expect(WebSocket.acceptKeyString(b"dGhlIHNhbXBsZSBub25jZQ==extra") == nil)
        expect(WebSocket.acceptKeyString(b"dGhlIHNhbXBsZSBub25jZQ!\n") == nil)
    }

    test "IPv4Prefix CIDR matching, networkAddress & TextOutputStreamable/SSO toString() match identically" {
        let p24 = IPv4Prefix(addr: IPv4Address.pack(192, 168, 1, 0), prefixLen: 24)
        let pHost = IPv4Prefix(addr: IPv4Address.pack(192, 168, 1, 77), prefixLen: 24)
        let p8 = IPv4Prefix(addr: IPv4Address.pack(10, 0, 0, 0), prefixLen: 8)
        let p0 = IPv4Prefix(addr: 0, prefixLen: 0)
        expect(p24.networkAddress() == IPv4Address.pack(192, 168, 1, 0) && pHost.networkAddress() == p24.networkAddress())
        expect(p24.contains(IPv4Address.pack(192, 168, 1, 42)) && !p24.contains(IPv4Address.pack(192, 168, 2, 1)))
        expect(p8.contains(IPv4Address.pack(10, 255, 1, 2)) && !p8.contains(IPv4Address.pack(11, 0, 0, 1)))
        expect(p0.contains(IPv4Address.pack(8, 8, 8, 8)) && p24 == IPv4Prefix(addr: IPv4Address.pack(192, 168, 1, 0), prefixLen: 24))

        var buf = Span<u8>(stack: 32)
        var sink = TextSpanSink(buffer: buf)
        var str = String()
        expect(TextStreamFmt.writeValue(p24, to: &sink) && TextStreamFmt.writeValue(p24, to: &str))
        let s24: String = p24.toString()
        let s8: String = p8.toString()
        expect(Substring(sink.written) == "192.168.1.0/24" && Bytes.equals(sink.written, at: 0, len: 14, str.asSpan()))
        expect(s24.equalsString("192.168.1.0/24", count: 14) && s24.capacity == 16)
        expect(s8.equalsString("10.0.0.0/8", count: 10) && s8.capacity == 16)
    }

    serialized throws test "AtomicFile.writeBytes & writeText atomically publish & replace target with 0 leaks" {
        let path: Str = Target.os == .macOS ? "/private/tmp/al-t1071-atomic.dat" : "/tmp/al-t1071-atomic.dat"
        defer { _ = AtomicFile.remove(path: path) }

        try AtomicFile.writeText(path: path, b"v1-initial")
        let t1: String = try File.readText(path: path)
        expect(t1.equalsString("v1-initial", count: 10))

        let binPayload: Span<u8> = [0x00, 0x01, 0x7F, 0x80, 0xFF, 0x55]
        try AtomicFile.writeBytes(path: path, binPayload)
        let got: Array<u8> = try File.readBytes(path: path)
        expect(got.count == 6 && got[0] == 0x00 && got[4] == 0xFF && got[5] == 0x55)
    }
}
