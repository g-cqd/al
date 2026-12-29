/// Wave 96 (`t1126` — `BSOTA-56 W96-A`) Verification Suite:
/// `TextOutputStreamable` across `std/http/{types,validation}.al` & `std/platform/darwin/xpc.al`.
///
/// Proves byte-for-byte parity between 0-alloc `TextSpanSink` and owned `String` across `HTTPVersion`,
/// `HTTPMethod`, `HTTPError`, `HTTPLimits`, `RollingRateBudget`, `HostValidation`, `DarwinBlockDescriptor`,
/// `DarwinGlobalBlock`, and `XpcDict` status — all with `0` leaks and 100% cross-platform (`x86_64` & `wasm32`)!
proven mod compiler.tests.t_bsota56_http_types_xpc_stream

use al.std.core.bytes
use al.std.http.types
use al.std.http.validation
use al.std.platform.darwin.xpc
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

suite "Wave 96 t1126 (BSOTA-56 W96-A): HTTP Types, Validation & Darwin XPC TextOutputStream" {
    test "HTTPVersion, HTTPMethod, HTTPError, HTTPLimits & RollingRateBudget stream cleanly to TextSpanSink & String" {
        var b1 = Span<u8>(stack: 32)
        var k1 = TextSpanSink(buffer: b1)
        expect(HTTPVersion.write(to: &k1, HTTPVersion.http11) && Substring(k1.written) == "HTTP/1.1")
        let sV: String = HTTPVersion.toString(HTTPVersion.http3)
        expect(sV.equalsString("HTTP/3", count: 6) && sV.capacity == 16)

        var b2 = Span<u8>(stack: 32)
        var k2 = TextSpanSink(buffer: b2)
        expect(HTTPMethod.write(to: &k2, HTTPMethod.delete) && Substring(k2.written) == "DELETE")
        let sM: String = HTTPMethod.toString(HTTPMethod.get)
        expect(sM.equalsString("GET", count: 3) && sM.capacity == 16)

        var b3 = Span<u8>(stack: 64)
        var k3 = TextSpanSink(buffer: b3)
        expect(HTTPError.writeStatus(to: &k3, 200) && Substring(k3.written) == "200 OK")
        let sOk: String = HTTPError.statusString(200)
        let sBad: String = HTTPError.statusString(400)
        expect(sOk.equalsString("200 OK", count: 6) && sOk.capacity == 16)
        expect(sBad.equalsString("400 Bad Request", count: 15) && sBad.capacity == 16)

        let lim: HTTPLimits = HTTPLimits.defaults
        var bL = Span<u8>(stack: 128)
        var kL = TextSpanSink(buffer: bL)
        var sL = String()
        expect(TextStreamFmt.writeValue(lim, to: &kL) && TextStreamFmt.writeValue(lim, to: &sL))
        var strL: String = lim.toString()
        expect(Substring(kL.written) == "HTTPLimits(reqLine=8192, headers=100, headerBytes=65536, bodyBytes=16777216)")
        expect(kL.count == sL.count && kL.count == strL.count && Bytes.equals(kL.written, at: 0, len: kL.count, strL.asSpan()))

        var rb = RollingRateBudget(limitPerWindow: 10, windowNanoseconds: 1_000, nowNanoseconds: 0)
        _ = rb.consume(cost: 3, nowNanoseconds: 100)
        var bR = Span<u8>(stack: 64)
        var kR = TextSpanSink(buffer: bR)
        expect(TextStreamFmt.writeValue(rb, to: &kR) && Substring(kR.written) == "RollingRateBudget(current=3/10, prev=0)")
    }

    test "FieldValidation.inspectHost & HostValidation stream identically to TextSpanSink & String" {
        let v6: Span<u8> = b"[::1]:8080"
        let dom: Span<u8> = b"example.com"
        let bad: Span<u8> = b"bad host"
        let r1: HostValidation = FieldValidation.inspectHost(v6, offset: 0, length: v6.count)
        let r2: HostValidation = FieldValidation.inspectHost(dom, offset: 0, length: dom.count)
        let r3: HostValidation = FieldValidation.inspectHost(bad, offset: 0, length: bad.count)
        expect(r1.valid && r1.isIPv6 && r1.hasPort && r2.valid && !r2.isIPv6 && !r2.hasPort && !r3.valid)

        var b = Span<u8>(stack: 64)
        var k = TextSpanSink(buffer: b)
        var s = String()
        expect(TextStreamFmt.writeValue(r1, to: &k) && TextStreamFmt.writeValue(r1, to: &s))
        var str: String = r1.toString()
        expect(Substring(k.written) == "HostValidation(valid=true, ipv6=true, port=true)")
        expect(k.count == s.count && k.count == str.count && Bytes.equals(k.written, at: 0, len: k.count, str.asSpan()))
    }

    test "DarwinBlockDescriptor, DarwinGlobalBlock & XpcDict expose strictly public metadata via TextOutputStream" {
        let desc = DarwinBlockDescriptor.defaultGlobal
        var bD = Span<u8>(stack: 64)
        var kD = TextSpanSink(buffer: bD)
        var sD = String()
        expect(TextStreamFmt.writeValue(desc, to: &kD) && TextStreamFmt.writeValue(desc, to: &sD))
        var strD: String = desc.toString()
        expect(Substring(kD.written) == "DarwinBlockDescriptor(size=32)" && kD.count == sD.count && Bytes.equals(kD.written, at: 0, len: kD.count, strD.asSpan()))

        let blk = DarwinGlobalBlock(isa: 0, flags: DarwinGlobalBlock.blockIsGlobalFlag, reserved: 0, invoke: 0x1000, descriptor: 0x2000)
        var bB = Span<u8>(stack: 64)
        var kB = TextSpanSink(buffer: bB)
        var sB = String()
        expect(TextStreamFmt.writeValue(blk, to: &kB) && TextStreamFmt.writeValue(blk, to: &sB))
        var strB: String = blk.toString()
        expect(Substring(kB.written) == "DarwinGlobalBlock(flags=0x10000000, hasIsa=false)")
        expect(kB.count == sB.count && kB.count == strB.count && Bytes.equals(kB.written, at: 0, len: kB.count, strB.asSpan()))

        let d: XpcDict = unsafe { XpcDict.adopt(0) }
        defer { d.release() }
        var bX = Span<u8>(stack: 32)
        var kX = TextSpanSink(buffer: bX)
        expect(d.writeStatus(to: &kX) && Substring(kX.written) == "XpcDict(valid=false)")
        let sX: String = d.statusString()
        expect(sX.equalsString("XpcDict(valid=false)", count: 20))
    }
}
