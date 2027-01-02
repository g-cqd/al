/// Wave 129 (`t1331`): End-to-End Verification for:
///   1. `al bindgen --swift` Swift 6 `al_span_*` & `UnsafeMutablePointer<al_span_*>` parity with `--c-header`;
///   2. `\xHH` two-digit hex byte escapes in `b"..."` byte literals & string literals via `StringDecode`
///      and live compiled `b"\xFF\xD8\x00\x7F\xAB"` byte-literal runtime execution (`0` leaks).
proven mod compiler.tests.t_w129_swift_bindgen_span_and_hex_escape

use compiler.emit.bindgen_emit
use compiler.emit.bindgen_lex
use compiler.emit.string_decode

suite "W129-A (t1331): Swift 6 bindgen al_span_* Parity & \\xHH Hex Byte-Literal Escapes" {
    test "StringDecode decodes \\xHH hex escapes in b\"...\" byte literals alongside standard escapes" {
        // Source token: b"\xFF\xD8\x00\x7F\xab" (length 23: b" + 5*4 + ")
        let rawSrc: Span<u8> = b"b\"\\xFF\\xD8\\x00\\x7F\\xab\""
        let tok: u64 = (0 as u64) | ((rawSrc.count as u64) << 32) | ((4 as u64) << 56)
        let decLen: usize = StringDecode.decodedLength(rawSrc, tok)
        expect(decLen == 5)
        var out = Span<u8>(stack: 16)
        let written: usize = StringDecode.decodeInto(rawSrc, tok, writeBytes: true, &out)
        expect(written == 5)
        expect(out[0] == 0xFF && out[1] == 0xD8 && out[2] == 0x00 && out[3] == 0x7F && out[4] == 0xAB)

        // Mixed standard escapes + hex escapes: "A\n\x09\x42\0\\"
        let mixSrc: Span<u8> = b"\"A\\n\\x09\\x42\\0\\\\\""
        let mixTok: u64 = (0 as u64) | ((mixSrc.count as u64) << 32) | ((4 as u64) << 56)
        var mixOut = Span<u8>(stack: 16)
        let mixN: usize = StringDecode.decodeInto(mixSrc, mixTok, writeBytes: true, &mixOut)
        expect(mixN == 6)
        expect(mixOut[0] == 'A' && mixOut[1] == '\n' && mixOut[2] == 0x09 && mixOut[3] == 'B' && mixOut[4] == 0 && mixOut[5] == '\\')
    }

    test "live compiled b\"\\xFF\\xD8\\x00\\x7F\\xAB\" decodes to exact 5 bytes at runtime" {
        let jpeg: Span<u8> = b"\xFF\xD8\x00\x7F\xAB"
        expect(jpeg.count == 5)
        expect(jpeg[0] == 0xFF && jpeg[1] == 0xD8 && jpeg[2] == 0x00 && jpeg[3] == 0x7F && jpeg[4] == 0xAB)
    }

    test "BindgenEmit --swift emits al_span_* & UnsafeMutablePointer<al_span_*> matching --c-header" {
        let src: Span<u8> = b"proven mod luce.raw\npub fun decodeRaw(_ src: Span<u8>, _ dst: inout Span<u16>, _ hist: Span<u32>, _ acc: Span<u64>, _ s32: Span<i32>, _ s64: Span<i64>, _ f1: Span<f32>, _ f2: Span<f64>) -> u32 { 0 }\npub fun passthrough(_ src: Span<u8>) -> Span<u8> { src }\n"
        var cHdr = Span<u8>(heap: 8192)
        defer { cHdr.deallocate() }
        var cPos = Span<usize>(stack: 1)
        let cCount: u32 = BindgenEmit.emitCHeader(src, &cHdr, &cPos)
        expect(cCount == 2)
        expect(BindgenLex.containsBytes(cHdr, len: cPos[0], b"uint32_t decodeRaw(al_span_u8 src, al_span_u16 * dst, al_span_u32 hist, al_span_u64 acc, al_span_i32 s32, al_span_i64 s64, al_span_f32 f1, al_span_f64 f2);"))
        expect(BindgenLex.containsBytes(cHdr, len: cPos[0], b"al_span_u8 passthrough(al_span_u8 src);"))

        var sw = Span<u8>(heap: 8192)
        defer { sw.deallocate() }
        var sPos = Span<usize>(stack: 1)
        let sCount: u32 = BindgenEmit.emitSwiftBridge(src, &sw, &sPos)
        expect(sCount == 2)
        expect(BindgenLex.containsBytes(sw, len: sPos[0], b"_ src: al_span_u8"))
        expect(BindgenLex.containsBytes(sw, len: sPos[0], b"_ dst: UnsafeMutablePointer<al_span_u16>"))
        expect(BindgenLex.containsBytes(sw, len: sPos[0], b"_ hist: al_span_u32"))
        expect(BindgenLex.containsBytes(sw, len: sPos[0], b"_ acc: al_span_u64"))
        expect(BindgenLex.containsBytes(sw, len: sPos[0], b"_ s32: al_span_i32"))
        expect(BindgenLex.containsBytes(sw, len: sPos[0], b"_ s64: al_span_i64"))
        expect(BindgenLex.containsBytes(sw, len: sPos[0], b"_ f1: al_span_f32"))
        expect(BindgenLex.containsBytes(sw, len: sPos[0], b"_ f2: al_span_f64"))
        expect(BindgenLex.containsBytes(sw, len: sPos[0], b"func call_passthrough(_ src: al_span_u8) -> al_span_u8"))
        expect(!BindgenLex.containsBytes(sw, len: sPos[0], b"UnsafeMutablePointer<UnsafeMutableRawPointer?>"))
    }
}
