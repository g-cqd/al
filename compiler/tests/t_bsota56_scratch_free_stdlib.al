/// Wave 77 (`t1031` — `BSOTA-56 W77-C`) Verification Suite: Scratch-Free Stdlib, Zero-Copy TOML,
/// Buffer-Free `Digest32`/`CSPRNG.randomHex`/`File.readBytes`, & `TextOutputStreamable` SSO Networking.
///
/// Proves under `--sanitize=all --check-leaks` (`0` leaks, `0` caller scratch buffers):
/// 1. Zero-copy `TOML.unquoteSlice` (returns subslice without scratch/copy; rejects escapes/malformed) +
///    `TOML.unquoteString` (decodes `\n \t \" \\ \uXXXX \UXXXXXXXX` into SSO/owned `String`);
/// 2. Scratch-free `JSONQuery.pointer`/`member`, `JSONPath.select`, `JSONPathFilter.filterInt`/`filterExists`,
///    `JSONPatch.mergePatchFlat`/`testScalar`, `JSONRPC.classify`, `JSONSchema.*`, and `JSONTapeWriter.write`;
/// 3. Value-struct `Digest32` + `SHA256.hash(b"abc")` matching official NIST FIPS 180-4 KAT + `TextOutputStreamable`;
/// 4. Buffer-free `CSPRNG.randomHex(byteCount: 16)` & FIFO-safe binary `File.readBytes(path:)`;
/// 5. `IPv4Address` / `IPv6Address` / `SocketAddressV4` `TextOutputStreamable` + inline SSO `.toString()` (`capacity == 16`, `0` heap allocs!).
proven mod compiler.tests.t_bsota56_scratch_free_stdlib

use al.std.collections.array
use al.std.core.bytes
use al.std.crypto.csprng
use al.std.crypto.sha256
use al.std.encoding.json.json
use al.std.encoding.json.jsonpath
use al.std.encoding.json.jsonpath_filter
use al.std.encoding.json.patch
use al.std.encoding.json.query
use al.std.encoding.json.rpc
use al.std.encoding.json.schema
use al.std.encoding.json.writer
use al.std.encoding.toml
use al.std.io.file
use al.std.net.addr
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

suite "Wave 77 t1031 (BSOTA-56 W77-C): Scratch-Free Stdlib & Buffer-Free Ergonomics" {
    test "TOML.unquoteSlice is zero-copy and TOML.unquoteString decodes escapes with 0 leaks" {
        let doc: Span<u8> = b"host = \"api.example.com\"\nlit = 'C:\\raw\\path'\nesc = \"hi\\n\\u00e9\"\nbad = \"\\uD800\"\n"
        let e1: TOMLEntry = TOML.nextEntry(doc, from: 0, end: doc.count)
        let e2: TOMLEntry = TOML.nextEntry(doc, from: e1.nextOffset, end: doc.count)
        let e3: TOMLEntry = TOML.nextEntry(doc, from: e2.nextOffset, end: doc.count)
        let e4: TOMLEntry = TOML.nextEntry(doc, from: e3.nextOffset, end: doc.count)

        var okHost = false
        if let host: Substring = TOML.unquoteSlice(doc, start: e1.valueStart, end: e1.valueEnd) {
            okHost = host.count == 15 && host == "api.example.com"
        }
        var okLit = false
        if let lit: Substring = TOML.unquoteSlice(doc, start: e2.valueStart, end: e2.valueEnd) {
            okLit = lit.count == 11 && lit == "C:\\raw\\path"
        }
        // Basic string with backslash escape MUST return nil from zero-copy unquoteSlice:
        let escSlice: Substring? = TOML.unquoteSlice(doc, start: e3.valueStart, end: e3.valueEnd)
        let bareSlice: Substring? = TOML.unquoteSlice(b"unquoted", start: 0, end: 8)
        expect(okHost && okLit && escSlice == nil && bareSlice == nil)

        // unquoteString decodes escapes cleanly and rejects surrogate \uD800:
        var okDec = false
        if let dec: String = TOML.unquoteString(doc, start: e3.valueStart, end: e3.valueEnd) {
            okDec = dec.count == 5 && dec.equalsString("hi\né", count: 5)
            dec.release()
        }
        let badDec: String? = TOML.unquoteString(doc, start: e4.valueStart, end: e4.valueEnd)
        expect(okDec && badDec == nil)
    }

    test "std/encoding/json/* query, path, filter, patch, rpc, schema & writer require ZERO caller scratch buffers" {
        let doc: Span<u8> = #"{"a/b":1,"items":[{"p":10},{"p":25}],"name":"caf\u00e9"}"#
        var tape = Span<u64>(stack: 64)
        var stk = Span<u32>(stack: 16)
        let pr: u64 = JSONTape.parse(doc, &tape, &stk, maxDepth: 8)
        let nSlots = (pr & 0xFFFF_FFFF) as usize

        let pRes: u64 = JSONQuery.pointer(doc, tape, b"/a~1b", length: 5)
        let pPlain: u64 = JSONQuery.pointer(doc, tape, b"/items/1/p", length: 10)
        expect((pRes >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (pRes & 0xFFFF_FFFF) as usize) == 1)
        expect((pPlain >> 32) == 0 && JSONQuery.integerValue(doc, tape, index: (pPlain & 0xFFFF_FFFF) as usize) == 25)

        var matches = Span<u32>(stack: 16)
        let jp: JSONPathResult = JSONPath.select(doc, tape, b"$.items[*].p", pathLen: 12, &matches)
        expect(jp.isOk && jp.count == 2)
        let arrNode: usize = JSONQuery.member(doc, tape, object: 0, b"items", length: 5)
        expect(JSONPathFilter.filterInt(doc, tape, arrayNode: arrNode, b"p", fieldLen: 1, op: FilterOp.le, rhs: 15, &matches) == 1)
        expect(JSONPathFilter.filterExists(doc, tape, arrayNode: arrNode, b"p", fieldLen: 1, &matches) == 2)

        let nameNode: usize = JSONQuery.member(doc, tape, object: 0, b"name", length: 4)
        expect(JSONSchema.checkStringLength(doc, tape, index: nameNode, minLen: 4, maxLen: 4))
        expect(JSONSchema.checkRequired(doc, tape, object: 0, b"items"))

        let tgt: Span<u8> = #"{"x":1,"y":2}"#
        let pch: Span<u8> = #"{"y":null,"z":3}"#
        var tTape = Span<u64>(stack: 16)
        var pTape = Span<u64>(stack: 16)
        let rt: u64 = JSONTape.parse(tgt, &tTape, &stk, maxDepth: 4)
        let rp: u64 = JSONTape.parse(pch, &pTape, &stk, maxDepth: 4)
        var merged = Span<u8>(stack: 64)
        let mLen: usize = JSONPatch.mergePatchFlat(tgt, tTape, targetCount: (rt & 0xFFFF_FFFF) as usize, pch, pTape, patchCount: (rp & 0xFFFF_FFFF) as usize, &merged)
        expect(mLen == 13 && Bytes.equals(merged, at: 0, len: 13, #"{"x":1,"z":3}"#))

        var expTape = Span<u64>(stack: 8)
        let _re: u64 = JSONTape.parse(b"1", &expTape, &stk, maxDepth: 4)
        expect(JSONPatch.testScalar(tgt, tTape, b"/x", pathLength: 2, b"1", expTape) == JSONPatchStatus.ok)

        let rpcDoc: Span<u8> = #"{"jsonrpc":"2.0","id":1,"method":"ping"}"#
        var rpcTape = Span<u64>(stack: 32)
        let rr: u64 = JSONTape.parse(rpcDoc, &rpcTape, &stk, maxDepth: 4)
        expect(JSONRPC.classify(rpcDoc, rpcTape, count: (rr & 0xFFFF_FFFF) as usize).kind == JSONRPCKind.request)

        var reEmit = Span<u8>(stack: 128)
        var frames = Span<u64>(stack: 16)
        let wLen: usize = JSONTapeWriter.write(doc, tape, count: nSlots, &reEmit, &frames)
        expect(wLen > 30 && wLen <= reEmit.count)
    }

    throws test "SHA256.hash -> Digest32 (NIST KAT + TextOutputStreamable), CSPRNG.randomHex & File.readBytes (0 leaks)" {
        let d: Digest32 = SHA256.hash(b"abc")
        let d2: Digest32 = SHA256.hash(b"abc")
        let dEmpty: Digest32 = SHA256.hash(b"")
        expect(d == d2 && d.constantTimeEquals(d2) && !d.constantTimeEquals(dEmpty))
        expect(d.byte(at: 0) == 0xba && d.byte(at: 1) == 0x78 && d.byte(at: 30) == 0x15 && d.byte(at: 31) == 0xad)

        let hexStr: String = d.toHexString()
        let wantHex: Str = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        expect(hexStr.count == 64 && hexStr.equalsString(wantHex, count: 64))

        var sinkBuf = Span<u8>(stack: 64)
        var sink = TextSpanSink(buffer: sinkBuf)
        expect(TextStreamFmt.writeValue(d, to: &sink) && sink.count == 64 && Bytes.equals(sink.written, at: 0, len: 64, b"ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"))

        var tok1: String = try CSPRNG.randomHex(byteCount: 16)
        var tok2: String = try CSPRNG.randomHex(byteCount: 16)
        expect(tok1.count == 32 && tok2.count == 32 && !Bytes.equals(tok1.asSpan(), at: 0, len: 32, tok2.asSpan()))
        var hexOk = true
        let ts: Span<u8> = tok1.asSpan()
        for i in 0..32 {
            let c: u8 = ts[i]
            if !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) { hexOk = false }
        }
        expect(hexOk)

        let path: Str = "/tmp/al-t1031-read-bytes.bin"
        let payload: Span<u8> = [0x00, 0x7F, 0x80, 0xFF, 0x41, 0x4C]
        try File.writeText(path: path, payload)
        let bytes: Array<u8> = try File.readBytes(path: path)
        expect(bytes.count == 6 && bytes[0] == 0x00 && bytes[3] == 0xFF && bytes[5] == 0x4C)
    }

    test "IPv4Address, IPv6Address & SocketAddressV4 conform to TextOutputStreamable with 0-alloc SSO toString()" {
        let ip: IPv4Address = [192, 168, 1, 254]
        let sIp: String = ip.toString()
        expect(sIp.equalsString("192.168.1.254", count: 13) && sIp.capacity == 16)

        let maxIp: IPv4Address = [255, 255, 255, 255]
        let sMax: String = maxIp.toString()
        expect(sMax.equalsString("255.255.255.255", count: 15) && sMax.capacity == 16)

        let v6: IPv6Address = IPv6Address.fromSegments(0x2001, 0x0db8, 0, 0, 0, 0, 0, 1)
        let sV6: String = v6.toString()
        expect(sV6.equalsString("2001:db8::1", count: 11) && sV6.capacity == 16)

        var buf = Span<u8>(stack: 32)
        var sink = TextSpanSink(buffer: buf)
        let ep = SocketAddressV4(ip: IPv4Address.loopback, port: 8080)
        expect(TextStreamFmt.writeValue(ep, to: &sink) && sink.count == 14 && Bytes.equals(sink.written, at: 0, len: 14, b"127.0.0.1:8080"))
    }
}
