/// Wave 75 (`t1019` / `BSOTA-55 W75-A`): `TextOutputStream`/`TextOutputStreamable`,
/// Static-Dispatch `ByteReader`/`ByteWriter` Conformances (`OutputRawSpan`, `String`, `File`, `TCPStream`),
/// `LimitedReader<R>` + `Stream.copyAll`, and Swift SE-0206 `StreamingHasher` (`SipHasher` vs `FnvHasher`).
proven mod compiler.tests.t_bsota55_streams_and_hasher

use al.std.collections.output_span
use al.std.core.ops
use al.std.io.file
use al.std.io.stream
use al.std.net.tcp
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

/// Sample value conforming to BOTH `TextOutputStreamable` (zero-alloc formatting) AND `StreamHashable` (SE-0206).
pub struct Endpoint: Equatable, TextOutputStreamable, StreamHashable {
    pub let host: Span<u8>
    pub let port: u16

    pub operator fun ==(self, _ other: Endpoint) -> bool spec { effects no_alloc, no_recursion } {
        if self.port != other.port || self.host.count != other.host.count { return false }
        for i in 0..self.host.count { if self.host[i] != other.host[i] { return false } }
        true
    }

    pub fun write(to out: inout some TextOutputStream) -> bool {
        var pb = Span<u8>(stack: 12)
        let pn: usize = TextFormatBuf.formatU64(self.port as u64, into: &pb)
        out.write(text: self.host) && out.write(text: b":") && out.write(text: pb[0..pn])
    }

    pub fun hashInto(_ hasher: inout some StreamingHasher) {
        hasher.combineBytes(self.host)
        hasher.combineU64(self.port as u64)
    }
}

/// ONE polymorphic `inout some TextOutputStream` formatter writing into stack `OutputRawSpan`, `String`, or `File` (0 temp Strings!).
private fun formatRecord(to sink: inout some TextOutputStream, _ ep: Endpoint, code: i64, tag: u64) -> bool {
    var pb = Span<u8>(stack: 12)
    let pn: usize = TextFormatBuf.formatU64(ep.port as u64, into: &pb)
    var cb = Span<u8>(stack: 24)
    let cn: usize = TextFormatBuf.formatI64(code, into: &cb)
    var hb = Span<u8>(stack: 16)
    let hn: usize = TextFormatBuf.formatHex(tag, into: &hb)
    sink.write(text: b"[")
        && sink.write(text: ep.host)
        && sink.write(text: b":")
        && sink.write(text: pb[0..pn])
        && sink.write(text: b"] code=")
        && sink.write(text: cb[0..cn])
        && sink.write(text: b" hex=")
        && sink.write(text: hb[0..hn])
        && sink.write(text: b"!\n")
}

/// ONE static multi-`some` stream copier accepting ANY `ByteReader` -> ANY `ByteWriter` (0 vtables, 0 heap allocs).
private fun copyStream(from reader: inout some ByteReader, to writer: inout some ByteWriter, scratch: inout Span<u8>) -> usize {
    if scratch.count == 0 { return 0 }
    var total: usize = 0
    for _ in 0..1_048_576 {
        let nRead: usize = reader.read(into: &scratch)
        if nRead == 0 { break }
        var off: usize = 0
        while off < nRead limit 1_048_576 {
            let nWrote: usize = writer.write(scratch[off..nRead])
            if nWrote == 0 { return total }
            off +%= nWrote
            total +%= nWrote
        }
    }
    total
}

/// ONE static `inout some StreamingHasher` helper hashing an `Endpoint` into keyed `SipHasher` OR fast `FnvHasher`.
private fun hashEndpoint(_ ep: Endpoint, using hasher: inout some StreamingHasher) -> u64 {
    hasher.combineBytes(ep.host)
    hasher.combineU64(ep.port as u64)
    hasher.finish()
}

suite "BSOTA-55 W75-A: TextOutputStream, ByteReader/ByteWriter + LimitedReader & SE-0206 StreamingHasher" {
    test "ONE inout some TextOutputStream function formats into stack OutputRawSpan (0 allocs) AND heap String identically" {
        let ep = Endpoint(host: b"10.0.0.1", port: 8443)
        var stackBuf = Span<u8>(stack: 64)
        var rawOut = OutputRawSpan(buffer: stackBuf)
        expect(formatRecord(to: &rawOut, ep, code: -17, tag: 0x2A))
        let rawSlice: Span<u8> = rawOut.filled()

        var strOut = String(capacity: 64)
        expect(formatRecord(to: &strOut, ep, code: -17, tag: 0x2A))
        let strSlice: Span<u8> = strOut.utf8
        expect(rawSlice.count == strSlice.count && strOut.asSubstring() == "[10.0.0.1:8443] code=-17 hex=2a!\n")
        for i in 0..rawSlice.count { expect(rawSlice[i] == strSlice[i]) }

        // Direct TextOutputStreamable.write(to:) into BOTH stack OutputRawSpan & heap String (0 temp Strings!)
        var epBuf = Span<u8>(stack: 32)
        var epRaw = OutputRawSpan(buffer: epBuf)
        var epStr = String(capacity: 32)
        expect(ep.write(to: &epRaw) && ep.write(to: &epStr) && epRaw.count == epStr.count && epStr.asSubstring() == "10.0.0.1:8443")
        epStr.release()

        // Atomic overflow rejection on OutputRawSpan TextOutputStream + TextSpanSink via TextStreamFmt
        var tinyBuf = Span<u8>(stack: 4)
        var tinyOut = OutputRawSpan(buffer: tinyBuf)
        expect(!tinyOut.write(text: b"12345") && tinyOut.count == 0)
        expect(tinyOut.write(text: b"9876") && tinyOut.count == 4)

        var tsBuf = Span<u8>(stack: 32)
        var tsSink = TextSpanSink(buffer: tsBuf)
        expect(TextStreamFmt.writeU64(to: &tsSink, 12345) && TextStreamFmt.writeByte(to: &tsSink, ',') && TextStreamFmt.writeHex(to: &tsSink, 0xBEEF))
        expect(tsSink.count == 10 && tsSink.written[0] == '1' && tsSink.written[9] == 'f')
        strOut.release()
    }

    test "Stream.copyAll + LimitedReader<SpanReader> -> OutputSpanWriter, SpanReader -> OutputRawSpan & String (0 vtables, 0 leaks)" {
        let msg: Span<u8> = b"protocol-oriented-zero-alloc-streaming-2026"
        var scratch = Span<u8>(stack: 8)

        // 1. std.io.stream.Stream.copyAll & Stream.copyLimited directly on SpanReader -> OutputSpanWriter (0 heap allocs!)
        var sr0 = SpanReader(msg)
        var limBuf = Span<u8>(stack: 32)
        var limW = OutputSpanWriter(limBuf)
        let nLim: usize = Stream.copyLimited(from: &sr0, limitBytes: 17, to: &limW, scratch: &scratch)
        expect(nLim == 17 && sr0.cursor == 17 && limW.writtenCount == 17 && limW.written[0] == 'p' && limW.written[16] == 'd')

        var srFull = SpanReader(msg)
        var fullBuf = Span<u8>(stack: 64)
        var fullW = OutputSpanWriter(fullBuf)
        expect(Stream.copyAll(from: &srFull, to: &fullW, scratch: &scratch) == msg.count && fullW.writtenCount == msg.count)

        // 2. SpanReader -> OutputRawSpan via static copyStream (0 heap allocs!)
        var sr1 = SpanReader(msg)
        var outBuf = Span<u8>(stack: 64)
        var rawOut = OutputRawSpan(buffer: outBuf)
        let n1: usize = copyStream(from: &sr1, to: &rawOut, scratch: &scratch)
        let got1: Span<u8> = rawOut.filled()
        expect(n1 == msg.count && sr1.isAtEnd && got1.count == msg.count && got1[0] == 'p' && got1[42] == '6')

        // 3. SpanReader -> String via static copyStream (promotes >16B cleanly, 0 intermediate buffers, 0 leaks!)
        var sr2 = SpanReader(msg)
        var dstStr = String()
        let n2: usize = copyStream(from: &sr2, to: &dstStr, scratch: &scratch)
        expect(n2 == msg.count && sr2.isAtEnd && dstStr.count == msg.count && dstStr.asSubstring() == "protocol-oriented-zero-alloc-streaming-2026")
        dstStr.release()
    }

    serialized throws test "File & TCPStream conform to ByteReader/ByteWriter/TextOutputStream with static copyStream" {
        let path: Str = "/tmp/al-w75-stream-proto.txt"
        var scratch = Span<u8>(stack: 16)
        let ep = Endpoint(host: b"127.0.0.1", port: 9000)

        var wf: File = try File.createWrite(path: path)
        expect(formatRecord(to: &wf, ep, code: 200, tag: 0xFF))
        wf.release()

        var rf: File = try File.openRead(path: path)
        var fBuf = Span<u8>(stack: 64)
        var fOut = OutputRawSpan(buffer: fBuf)
        let fnRead: usize = copyStream(from: &rf, to: &fOut, scratch: &scratch)
        rf.release()
        let fGot: Span<u8> = fOut.filled()
        expect(fnRead == 34 && fGot[0] == '[' && fGot[15] == ']' && fGot[33] == 10)

        let listener: TCPListener = try TCPListener.bindLoopback(port: 0, backlog: 16)
        var client: TCPStream = try TCPStream.connectLoopback(port: listener.port())
        var server: TCPStream = try listener.acceptStream()
        var txSrc = SpanReader(b"bsota55-tcp")
        expect(copyStream(from: &txSrc, to: &client, scratch: &scratch) == 11)
        client.release()
        expect(try server.waitReadable())
        var rxBuf = Span<u8>(stack: 16)
        var rxW = OutputRawSpan(buffer: rxBuf)
        expect(copyStream(from: &server, to: &rxW, scratch: &scratch) == 11 && rxW.count == 11 && rxBuf[0] == 'b' && rxBuf[10] == 'p')
        server.release()
        listener.release()
    }

    test "SE-0206 StreamingHasher dispatches keyed SipHasher vs fast FnvHasher statically with 0 heap allocs" {
        let ep1 = Endpoint(host: b"api.al.dev", port: 443)
        let ep2 = Endpoint(host: b"api.al.dev", port: 443)
        let ep3 = Endpoint(host: b"api.al.dev", port: 8443)

        var sipA = SipHasher(k0: 0x0706050403020100, k1: 0x0f0e0d0c0b0a0908)
        var sipB = SipHasher(k0: 0x0706050403020100, k1: 0x0f0e0d0c0b0a0908)
        var sipKey2 = SipHasher(k0: 0x1111222233334444, k1: 0x5555666677778888)
        var sipDiff = SipHasher(k0: 0x0706050403020100, k1: 0x0f0e0d0c0b0a0908)

        let hSip1: u64 = hashEndpoint(ep1, using: &sipA)
        let hSip2: u64 = hashEndpoint(ep2, using: &sipB)
        let hSipK2: u64 = hashEndpoint(ep1, using: &sipKey2)
        let hSip3: u64 = hashEndpoint(ep3, using: &sipDiff)
        expect(ep1 == ep2 && hSip1 == hSip2 && hSip1 != hSipK2 && hSip1 != hSip3)

        // Direct StreamHashable.hashInto(&hasher) matches hashEndpoint identically on BOTH SipHasher & FnvHasher
        var sipDirect = SipHasher(k0: 0x0706050403020100, k1: 0x0f0e0d0c0b0a0908)
        ep1.hashInto(&sipDirect)
        expect(sipDirect.finish() == hSip1)

        var fnvA = FnvHasher()
        var fnvB = FnvHasher()
        var fnvDiff = FnvHasher()
        let hFnv1: u64 = hashEndpoint(ep1, using: &fnvA)
        ep2.hashInto(&fnvB)
        let hFnv2: u64 = fnvB.finish()
        let hFnv3: u64 = hashEndpoint(ep3, using: &fnvDiff)
        expect(hFnv1 == hFnv2 && hFnv1 != hFnv3 && hFnv1 != hSip1)

        // Direct cross-module SipHash-1-3 reference check via Hashing.hashU64 / Hashing.hashBytes
        var hRef = Hasher(k0: 0x0706050403020100, k1: 0x0f0e0d0c0b0a0908)
        var sRef = SipHasher(k0: 0x0706050403020100, k1: 0x0f0e0d0c0b0a0908)
        var fRef = FnvHasher()
        let dH: u64 = Hashing.hashU64(0x0706050403020100, using: &hRef)
        let dS: u64 = Hashing.hashU64(0x0706050403020100, using: &sRef)
        let dF: u64 = Hashing.hashBytes(b"hello", using: &fRef)
        expect(dH == 0x369095118d299a8e && dS == dH && dF != 0)
    }
}
