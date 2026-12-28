/// Wave 76 (`t1023`) Verification Suite:
/// 1. `ExistentialSynth` generic struct guard (`XLimitedReader<R: XByteIn>: XByteIn {` alongside `any XByteIn`);
/// 2. Cross-module `some P` specialization (`XStream.copyAll` + stdlib `Stream.copyAll` with conformers defined ONLY in Module B);
/// 3. Cross-module multi-word generic struct construction & dispatch (`XLimitedReader<CustomMultiWordIn>` + stdlib `LimitedReader<SpanReader>` + `LimitedReader<CustomStdReader>`);
/// 4. Nested `some P -> some P` forwarding (`XFormat.writeTagged` -> `writeDigit`, `XFormat.writeFramed` -> `item.write(to: &sink)`, and stdlib `TextStreamFmt.writeValue`).
proven mod compiler.tests.t_bsota55_xmod_nested_some_p

use al.std.collections.output_span
use al.std.core.ops
use al.std.io.stream
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream
use compiler.tests.t_bsota55_xmod_helper

/// Multi-word (4-word!) cross-module `XByteIn` conformer declared ONLY in Module B.
pub struct CustomMultiWordIn: XByteIn {
    pub let data: Span<u8>
    pub var pos: usize
    pub let xorMask: u8

    pub mutating fun nextByte() -> u32 {
        if self.pos >= self.data.count { return 0xFFFF_FFFF }
        let b: u8 = self.data[self.pos] ^ self.xorMask
        self.pos +%= 1
        b as u32
    }
}

/// Cross-module `XByteOut` conformer declared ONLY in Module B.
pub struct CustomAccOut: XByteOut {
    pub var count: usize
    pub var sum: u64

    pub mutating fun writeByte(_ b: u8) -> bool {
        self.count +%= 1
        self.sum +%= (b as u64)
        true
    }
}

/// Cross-module `XTextSink` conformer declared ONLY in Module B.
pub local struct CustomStackSink: XTextSink {
    pub var buf: Span<u8>
    pub var len: usize

    pub mutating fun putByte(_ b: u8) -> bool {
        if self.len >= self.buf.count { return false }
        self.buf[self.len] = b
        self.len +%= 1
        true
    }
}

/// Cross-module `XStreamable` + `TextOutputStreamable` conformer declared ONLY in Module B.
pub struct CustomBadge: XStreamable {
    pub let code: u8
    pub let num: u8

    pub fun write(to sink: inout some XTextSink) -> bool {
        XFormat.writeTagged(to: &sink, tag: self.code, digit: self.num)
    }
}

/// Cross-module `TextOutputStreamable` conformer declared ONLY in Module B.
pub struct CustomTextBadge: TextOutputStreamable {
    pub let code: u8
    pub let num: u8

    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeByte(to: &out, self.code) && TextStreamFmt.writeByte(to: &out, '=') && TextStreamFmt.writeU64(to: &out, self.num as u64)
    }
}

/// User-defined cross-module `al.std.io.stream.ByteReader` conformer declared ONLY in Module B.
pub local struct CustomStdReader: ByteReader {
    pub let bytes: Span<u8>
    pub var cursor: usize

    pub mutating fun read(into dst: inout Span<u8>) -> usize {
        if self.cursor >= self.bytes.count || dst.count == 0 { return 0 }
        let rem: usize = self.bytes.count -% self.cursor
        let n: usize = rem < dst.count ? rem : dst.count
        for i in 0..n { dst[i] = self.bytes[self.cursor +% i] }
        self.cursor +%= n
        n
    }
}

/// Local nested `some P -> some P` forwarding helper in Module B.
private fun writeTwice(to sink: inout some XTextSink, tag: u8, d0: u8, d1: u8) -> bool {
    XFormat.writeTagged(to: &sink, tag: tag, digit: d0)
        && sink.putByte(',')
        && XFormat.writeTagged(to: &sink, tag: tag, digit: d1)
}

suite "Wave 76 t1023 (BSOTA-55 W76): Cross-Module some P, Multi-Word Generic Fields, Nested Forwarding & ExistentialSynth Guard" {
    test "cross-module some P + multi-word XLimitedReader<CustomMultiWordIn> + ExistentialSynth guard" {
        // 1. Cross-module multi-some call with conformers defined ONLY in Module B:
        var cin = CustomMultiWordIn(data: b"ABC", pos: 0, xorMask: 0)
        var cout = CustomAccOut(count: 0, sum: 0)
        let n1: usize = XStream.copyAll(from: &cin, to: &cout)
        expect(n1 == 3 && cout.count == 3 && cout.sum == (65 +% 66 +% 67))

        // 2. Cross-module multi-word generic struct construction & direct method call:
        var lim1 = XLimitedReader<CustomMultiWordIn>(inner: CustomMultiWordIn(data: b"ABCDE", pos: 0, xorMask: 0), remaining: 3)
        expect(lim1.nextByte() == 65 && lim1.nextByte() == 66 && lim1.nextByte() == 67 && lim1.nextByte() == 0xFFFF_FFFF)

        // 3. Passing cross-module XLimitedReader<CustomMultiWordIn> directly into cross-module XStream.copyAll!
        var lim2 = XLimitedReader<CustomMultiWordIn>(inner: CustomMultiWordIn(data: b"XYZ123", pos: 0, xorMask: 0), remaining: 2)
        var cout2 = CustomAccOut(count: 0, sum: 0)
        let n2: usize = XStream.copyAll(from: &lim2, to: &cout2)
        expect(n2 == 2 && cout2.count == 2 && cout2.sum == (88 +% 89))

        // 4. Existential `any XByteIn` still works cleanly alongside `XLimitedReader<R: XByteIn>: XByteIn {`:
        var lc = LocalConstIn(val: 7, left: 4)
        var refLc: any XByteIn = any XByteIn(&lc)
        expect(XStream.drainAny(&refLc) == 28)
    }

    test "nested some P -> some P forwarding (single-some, multi-some & cross-module)" {
        var b0 = Span<u8>(stack: 32)
        var s0 = CustomStackSink(buf: b0, len: 0)
        expect(XFormat.writeTagged(to: &s0, tag: 'K', digit: 7))
        expect(s0.len == 3 && b0[0] == 'K' && b0[1] == ':' && b0[2] == '7')

        var b1 = Span<u8>(stack: 32)
        var s1 = CustomStackSink(buf: b1, len: 0)
        expect(writeTwice(to: &s1, tag: 'P', d0: 3, d1: 9))
        expect(s1.len == 7 && b1[0] == 'P' && b1[2] == '3' && b1[3] == ',' && b1[4] == 'P' && b1[6] == '9')

        var b2 = Span<u8>(stack: 32)
        var s2 = CustomStackSink(buf: b2, len: 0)
        let badge = CustomBadge(code: 'V', num: 5)
        expect(XFormat.writeFramed(badge, to: &s2))
        expect(s2.len == 5 && b2[0] == '[' && b2[1] == 'V' && b2[2] == ':' && b2[3] == '5' && b2[4] == ']')
    }

    test "real stdlib Stream.copyAll, LimitedReader<SpanReader>/<CustomStdReader> & TextStreamFmt.writeValue cross-module (0 leaks)" {
        let msg: Span<u8> = b"cross-module-zero-alloc-w76"

        // Real stdlib Stream.copyAll with user-defined CustomStdReader -> OutputRawSpan (0 heap allocs!):
        var csr = CustomStdReader(bytes: msg, cursor: 0)
        var rawBuf = Span<u8>(stack: 64)
        var rawOut = OutputRawSpan(buffer: rawBuf)
        expect(Stream.copyAll(from: &csr, to: &rawOut) == msg.count && rawOut.count == msg.count && rawBuf[0] == 'c' && rawBuf[26] == '6')

        // Real stdlib Stream.copyAll with SpanReader -> String (0 leaks!):
        var sr = SpanReader(msg)
        var dstStr = String()
        defer { dstStr.release() }
        expect(Stream.copyAll(from: &sr, to: &dstStr) == msg.count && dstStr.asSubstring() == "cross-module-zero-alloc-w76")

        // Real stdlib LimitedReader<SpanReader> constructed cross-module + passed to Stream.copyAll!
        var limStd = LimitedReader<SpanReader>(remaining: 12, inner: SpanReader(msg))
        var limBuf = Span<u8>(stack: 32)
        var limOut = OutputRawSpan(buffer: limBuf)
        expect(Stream.copyAll(from: &limStd, to: &limOut) == 12 && limBuf[0] == 'c' && limBuf[11] == 'e')

        // Real stdlib LimitedReader<CustomStdReader> constructed cross-module + passed to Stream.copyAll!
        var limUsr = LimitedReader<CustomStdReader>(remaining: 5, inner: CustomStdReader(bytes: msg, cursor: 0))
        var limUBuf = Span<u8>(stack: 16)
        var limUOut = OutputRawSpan(buffer: limUBuf)
        expect(Stream.copyAll(from: &limUsr, to: &limUOut) == 5 && limUBuf[0] == 'c' && limUBuf[4] == 's')

        // Real stdlib TextStreamFmt.writeValue (multi-some nested forwarding!) -> OutputRawSpan & String:
        let bdg = CustomTextBadge(code: 'W', num: 76)
        var fmtBuf = Span<u8>(stack: 16)
        var fmtRaw = OutputRawSpan(buffer: fmtBuf)
        var fmtStr = String(capacity: 16)
        defer { fmtStr.release() }
        expect(TextStreamFmt.writeValue(bdg, to: &fmtRaw) && TextStreamFmt.writeValue(bdg, to: &fmtStr))
        expect(fmtRaw.count == 4 && fmtBuf[0] == 'W' && fmtBuf[1] == '=' && fmtBuf[2] == '7' && fmtBuf[3] == '6' && fmtStr.count == 4 && fmtStr.equalsString("W=76", count: 4))
    }
}
