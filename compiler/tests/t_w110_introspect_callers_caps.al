/// End-to-End Regression Suite — Wave 110 Milestone (`v0.110.0`, `t1197`):
/// 1. `DriverIntrospect.renderShowQuery` (`show --callers`) accurately distinguishes a caller inside
///    `fun foo()` vs a caller inside `test "..."` (and `throws test "..."`) instead of misattributing
///    test calls to the preceding `fun` declaration!
/// 2. `DriverIntrospect.renderSymbolMap` (`map --sig --json` & `doc --symbols --json`) scales cleanly
///    across a 120-function generated module with well-formed JSON and `0` leaks.
proven mod compiler.tests.t_w110_introspect_callers_caps

use al.std.text.text_stream
use compiler.driver.al_introspect

private fun containsSub(_ hay: Span<u8>, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if needle.count == 0 || needle.count > hay.count { return false }
    let lim: usize = hay.count -% needle.count +% 1
    for i in 0..lim {
        var ok = true
        for k in 0..needle.count {
            if hay[i +% k] != needle[k] { ok = false
                break }
        }
        if ok { return true }
    }
    false
}

test "t1197 #1: show --callers accurately reports fun vs test \"...\" & throws test \"...\" callers (0 leaks)" {
    let src: Span<u8> = b"mod demo\nfun safeShift32(v: u32, amt: u32) -> u32 { v << amt }\nfun derefPtr(_ p: *u32) -> u32 { unsafe { p[0] } }\nfun foo(_ x: u32) -> u32 {\n    safeShift32(v: x, amt: 2)\n}\nsuite \"S\" {\n    test \"valid shifts pass\" {\n        // safeShift32(v: 0, amt: 0)\n        expect(safeShift32(v: 1, amt: 5) == 32)\n    }\n    throws test \"throws shift\" {\n        expect(safeShift32(v: 2, amt: 3) == 16)\n    }\n}\n"

    var txtOut = Span<u8>(stack: 1024)
    let tLen: usize = DriverIntrospect.renderShowQuery(src, b"safeShift32", mode: 1, isJson: false, &txtOut)
    let txt: Span<u8> = txtOut[0..tLen]
    expect(containsSub(txt, b"L5: foo\n"))
    expect(containsSub(txt, b"L10: test \"valid shifts pass\"\n"))
    expect(containsSub(txt, b"L13: test \"throws shift\"\n"))
    // Must NEVER blame preceding `derefPtr` or commented line L9!
    expect(!containsSub(txt, b"derefPtr") && !containsSub(txt, b"L9:"))

    var jOut = Span<u8>(stack: 1024)
    let jLen: usize = DriverIntrospect.renderShowQuery(src, b"safeShift32", mode: 1, isJson: true, &jOut)
    let jsonSlice: Span<u8> = jOut[0..jLen]
    expect(jLen > 60 && jsonSlice[0] == 123 && jsonSlice[jLen -% 2] == 125)
    expect(containsSub(jsonSlice, b"\"schema\":\"al-show-v1\""))
    expect(containsSub(jsonSlice, b"\"line\":5,\"text\":\"foo\""))
    expect(containsSub(jsonSlice, b"\"line\":10,\"text\":\"test \\\"valid shifts pass\\\"\""))
    expect(containsSub(jsonSlice, b"\"line\":13,\"text\":\"test \\\"throws shift\\\"\""))
}

test "t1197 #2: renderSymbolMap (map --sig --json & doc --symbols --json) handles 120 functions cleanly (0 leaks)" {
    var srcBuf = Span<u8>(heap: 16_384)
    var sink = TextSpanSink(buffer: srcBuf)
    expect(TextStreamFmt.writeText(to: &sink, b"proven mod big_api\n"))
    for i in 0..120 {
        expect(TextStreamFmt.writeText(to: &sink, (i % 2) == 0 ? b"pub fun apiFn_" : b"private fun privFn_"))
        expect(TextStreamFmt.writeU64(to: &sink, i as u64))
        expect(TextStreamFmt.writeText(to: &sink, b"(_ x: u64) -> u64 { x +% 1 }\n"))
    }
    let raw: Span<u8> = sink.written

    var mapBuf = Span<u8>(heap: 65_536)
    var docBuf = Span<u8>(heap: 65_536)
    defer {
        srcBuf.deallocate()
        mapBuf.deallocate()
        docBuf.deallocate()
    }

    let mLen: usize = DriverIntrospect.renderSymbolMap(raw, b"big_api.al", pubOnly: false, isJson: true, &mapBuf)
    let dLen: usize = DriverIntrospect.renderSymbolMap(raw, b"big_api.al", pubOnly: true, isJson: true, &docBuf)
    expect(mLen > 8000 && dLen > 4000 && dLen < mLen)
    expect(mapBuf[0] == 123 && mapBuf[mLen -% 2] == 125 && docBuf[0] == 123 && docBuf[dLen -% 2] == 125)
    expect(containsSub(mapBuf[0..mLen], b"\"schema\":\"al-map-v1\"") && containsSub(docBuf[0..dLen], b"\"schema\":\"al-doc-symbols-v1\""))
    expect(containsSub(mapBuf[0..mLen], b"\"name\":\"apiFn_118\"") && containsSub(mapBuf[0..mLen], b"\"name\":\"privFn_119\""))
    expect(containsSub(docBuf[0..dLen], b"\"name\":\"apiFn_118\"") && !containsSub(docBuf[0..dLen], b"privFn_119"))
}
