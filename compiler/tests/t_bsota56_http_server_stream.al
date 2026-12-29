/// Wave 94 (`t1117` / `BSOTA-56 W94-B`): `TextOutputStreamable` & Zero-Alloc Server Diagnostics on
/// `std/http/server/{router,responder,supervisor}.al` (`proven mod`, `0` leaks).
proven mod compiler.tests.t_bsota56_http_server_stream

use al.std.http.server.responder
use al.std.http.server.router
use al.std.http.server.supervisor
use al.std.http.types
use al.std.text.string
use al.std.text.text_stream

suite "BSOTA-56 W94-B — HTTP Server Router, Responder & Supervisor TextOutputStream Parity" {
    test "RouteMatch streams exact, parameterized & notFound routes identically on TextSpanSink & String" {
        let pPlain: Span<u8> = b"/plaintext"
        let rPlain: RouteMatch = Router.matchParity(pPlain, method: HTTPMethod.get, pathOffset: 0, pathLength: pPlain.count)
        var b1 = Span<u8>(stack: 64)
        var s1 = TextSpanSink(buffer: b1)
        expect(rPlain.write(to: &s1) && s1.written == b"RouteMatch(/plaintext)")
        var str1: String = rPlain.toString()
        defer { str1.release() }
        expect(str1.utf8 == s1.written && rPlain.paramSpan(pPlain) == b"")

        let pHello: Span<u8> = b"/hello/ada"
        let rHello: RouteMatch = Router.matchParity(pHello, method: HTTPMethod.get, pathOffset: 0, pathLength: pHello.count)
        expect(rHello.paramSpan(pHello) == b"ada")
        var b2 = Span<u8>(stack: 64)
        var s2 = TextSpanSink(buffer: b2)
        expect(rHello.write(to: &s2) && s2.written == b"RouteMatch(/hello/:name, param=7+3)")
        var str2: String = rHello.toString()
        defer { str2.release() }
        expect(str2.utf8 == s2.written)

        let rMiss: RouteMatch = Router.matchParity(b"/nope", method: HTTPMethod.get, pathOffset: 0, pathLength: 5)
        var str3: String = rMiss.toString()
        defer { str3.release() }
        expect(str3.utf8 == b"RouteMatch(notFound)")
    }

    test "ResponseSummary & ParityResponder.writeGet/writeEcho match writeGetAt/writeEchoAt byte-for-byte on TextSpanSink & String" {
        let date: Span<u8> = b"Sun, 06 Nov 1994 08:49:37 GMT"
        let req: Span<u8> = b"Ada"
        let infoJson: Span<u64> = [2, 0, 0, HTTPVersion.http11 as u64, 0, 1]

        var refTx = Span<u8>(stack: 256)
        let refN: usize = ParityResponder.writeGetAt(req, infoJson, date, &refTx, at: 0)

        var sb = Span<u8>(stack: 256)
        var sink = TextSpanSink(buffer: sb)
        expect(ParityResponder.writeGet(to: &sink, req, infoJson, date) && sink.written == refTx[0..refN])

        var strOut = String(capacity: 256)
        defer { strOut.release() }
        expect(ParityResponder.writeGet(to: &strOut, req, infoJson, date) && strOut.utf8 == refTx[0..refN])

        var refEcho = Span<u8>(stack: 256)
        let echoN: usize = ParityResponder.writeEchoAt(b"ping", bodyOffset: 0, bodyLength: 4, version: HTTPVersion.http11, keepAlive: true, date, &refEcho, at: 0)
        var eb = Span<u8>(stack: 256)
        var esink = TextSpanSink(buffer: eb)
        expect(ParityResponder.writeEcho(to: &esink, b"ping", version: HTTPVersion.http11, keepAlive: true, date) && esink.written == refEcho[0..echoN])

        let sum = ResponseSummary(status: 200, bytesWritten: refN, keepAlive: true, omitBody: false)
        var sumb = Span<u8>(stack: 96)
        var sums = TextSpanSink(buffer: sumb)
        expect(sum.write(to: &sums) && sums.written == b"HTTPResponse(status=200, bytes=135, keepAlive=true, head=false)")
        var sumStr: String = sum.toString()
        defer { sumStr.release() }
        expect(sumStr.utf8 == sums.written)
    }

    test "SupervisorBudget & ReactorQuantum stream health state identically on TextSpanSink (0-alloc) & String" {
        var sup = SupervisorBudget(maximumRestarts: 3, periodNanoseconds: 10_000, nowNanoseconds: 0)
        expect(sup.allowRestart(nowNanoseconds: 100) && sup.allowRestart(nowNanoseconds: 200))
        sup.beginDrain()
        var sb = Span<u8>(stack: 96)
        var ss = TextSpanSink(buffer: sb)
        expect(sup.write(to: &ss) && ss.written == b"SupervisorBudget(window=2/3, total=2, draining=true)")
        var sStr: String = sup.toString()
        defer { sStr.release() }
        expect(sStr.utf8 == ss.written)

        var q = ReactorQuantum(maximumConnections: 64, maximumPipelinedPerTurn: 16)
        expect(q.tryAdmit() && q.tryAdmit())
        var qb = Span<u8>(stack: 96)
        var qs = TextSpanSink(buffer: qb)
        expect(q.write(to: &qs) && qs.written == b"ReactorQuantum(active=2/64, pipeline=16)")
        var qStr: String = q.toString()
        defer { qStr.release() }
        expect(qStr.utf8 == qs.written)
    }
}
