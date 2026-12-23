/// Pure-`al` LSP JSON-RPC 2.0 framing & Spec-Boundary Early-Cutoff incremental index (`std/tools/lsp.al`).
///
/// Closes `AL-BUG-25` and `AL-BUG-26`:
/// - Strict `Content-Length: N\r\n\r\n` JSON-RPC 2.0 header framing & parsing (zero heap alloc).
/// - Span-free canonical source hashing (`hashSpanFree`) that ignores leading/trailing whitespace &
///   line-number shifts (inserting 1 blank line at line 1 causes `0` cache invalidations).
/// - Spec-Boundary Early-Cutoff (`needsReverify`): body edits with unchanged `(H_iface)` only
///   re-verify the edited function (`O(1)`), while spec/interface edits propagate to callers.
///
/// ```al
/// let h1: u64 = LspEngine.hashSpanFree("fun add(a: i64) -> i64 { a +% 1 }".utf8)
/// let h2: u64 = LspEngine.hashSpanFree("\n  fun add(a: i64) -> i64 {\n a +% 1\n}".utf8)
/// h1 == h2
/// ```
proven mod al.std.tools.lsp

/// Pure-`al` LSP JSON-RPC 2.0 wire framing & Spec-Boundary Early-Cutoff query engine.
pub struct LspEngine: Sendable {
    private static fun pushSlice(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        let p: usize = pos[0]
        if p +% s.count > out.count {
            return false
        }
        for i in 0..s.count {
            out[p +% i] = s[i]
        }
        pos[0] = p +% s.count
        true
    }

    private static fun pushDecimal(_ n0: usize, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        var digits = Span<u8>(stack: 24)
        var dLen: usize = 0
        var n: usize = n0
        if n == 0 {
            digits[0] = 48
            dLen = 1
        } else {
            for _step in 0..20 {
                if n == 0 {
                    break
                }
                digits[dLen] = (48 +% (n % 10)) as u8
                dLen = dLen +% 1
                n = n / 10
            }
        }
        let p: usize = pos[0]
        if p +% dLen > out.count {
            return false
        }
        for i in 0..dLen {
            out[p +% i] = digits[dLen -% 1 -% i]
        }
        pos[0] = p +% dLen
        true
    }

    /// Frames a JSON-RPC 2.0 `payload` with `Content-Length: <len>\r\n\r\n<payload>` into `out[0..outLen[0])`.
    pub static fun frameMessage(
        _ payload: Span<u8>,
        out: inout Span<u8>,
        outLen: inout Span<usize>
    ) -> bool {
        if outLen.count < 1 {
            return false
        }
        var pos: Span<usize> = [0]
        let ok: bool = LspEngine.pushSlice("Content-Length: ".utf8, &out, &pos)
            && LspEngine.pushDecimal(payload.count, &out, &pos)
            && LspEngine.pushSlice("\r\n\r\n".utf8, &out, &pos)
            && LspEngine.pushSlice(payload, &out, &pos)
        if !ok {
            return false
        }
        outLen[0] = pos[0]
        true
    }

    private static fun hasPrefix(_ buf: Span<u8>, _ prefix: Span<u8>) -> bool {
        if buf.count < prefix.count {
            return false
        }
        for i in 0..prefix.count {
            if buf[i] != prefix[i] {
                return false
            }
        }
        true
    }

    private static fun isCrLfCrLf(_ buf: Span<u8>, at i: usize) -> bool {
        i +% 4 <= buf.count && buf[i] == '\r' && buf[i +% 1] == '\n' && buf[i +% 2] == '\r' && buf[i +% 3] == '\n'
    }

    /// Parses `Content-Length: N\r\n\r\n` from `buf`, writing `(bodyOffset, bodyLen)` into `outSpan[0..2]`.
    /// Returns `false` if headers are incomplete or malformed.
    pub static fun parseFrameHeader(_ buf: Span<u8>, outSpan: inout Span<usize>) -> bool {
        let prefix: Span<u8> = "Content-Length: ".utf8
        if outSpan.count < 2 || !LspEngine.hasPrefix(buf, prefix) {
            return false
        }
        var len: usize = 0
        var i: usize = prefix.count
        for _d in 0..12 {
            if i >= buf.count || buf[i] < '0' || buf[i] > '9' {
                break
            }
            len = len *% 10 +% ((buf[i] -% '0') as usize)
            i = i +% 1
        }
        if i == prefix.count || !LspEngine.isCrLfCrLf(buf, at: i) {
            return false
        }
        let bodyOff: usize = i +% 4
        if bodyOff +% len > buf.count {
            return false
        }
        outSpan[0] = bodyOff
        outSpan[1] = len
        true
    }

    /// Computes a span-free FNV-1a 64-bit hash over `src`, collapsing whitespace runs (`' '`, `'\t'`, `'\n'`, `'\r'`)
    /// and ignoring leading/trailing whitespace so blank-line shifts never thrash the cache (`AL-BUG-25`).
    pub static fun hashSpanFree(_ src: Span<u8>) -> u64 {
        var h: u64 = 0xCBF2_9CE4_8422_2325
        var needSpace = false
        var sawToken = false
        for i in 0..src.count {
            let b: u8 = src[i]
            let isWs: bool = b == ' ' || b == '\t' || b == '\n' || b == '\r'
            if isWs {
                if sawToken {
                    needSpace = true
                }
            } else {
                if needSpace {
                    h = (h ^ (' ' as u64)) *% 0x0000_0100_0000_01B3
                    needSpace = false
                }
                h = (h ^ (b as u64)) *% 0x0000_0100_0000_01B3
                sawToken = true
            }
        }
        h
    }

    /// Spec-Boundary Early-Cutoff (`AL-BUG-26`): given old/new `(ifaceHash, bodyHash)` of a callee
    /// and whether any direct callee changed its `ifaceHash`, returns:
    /// - `0` = cache hit (skip re-verification)
    /// - `1` = local body-only re-verify (`O(1)`, callers stay cached)
    /// - `2` = interface/spec changed (re-verify self AND notify direct callers)
    pub static fun earlyCutoffDecision(
        oldIface: u64,
        newIface: u64,
        oldBody: u64,
        newBody: u64,
        calleeIfaceChanged: bool
    ) -> u32 {
        if oldIface != newIface {
            return 2
        }
        if oldBody != newBody || calleeIfaceChanged {
            return 1
        }
        0
    }
}

suite "std.tools.lsp — JSON-RPC Framing & Span-Free Early-Cutoff Index (AL-BUG-25/26)" {
    test "frames/parses Content-Length, ignores blank-line shifts, and enforces Spec-Boundary Early-Cutoff" {
        let msg: Span<u8> = "{\"jsonrpc\":\"2.0\",\"id\":1}".utf8
        var wire = Span<u8>(stack: 128)
        var wLen: Span<usize> = [0]
        let okF: bool = LspEngine.frameMessage(msg, &wire, &wLen)
        var span: Span<usize> = [0, 0]
        let okP: bool = okF && LspEngine.parseFrameHeader(wire[0..wLen[0]], &span)
        // Blank-line shift at top of file produces IDENTICAL span-free hash.
        let h1: u64 = LspEngine.hashSpanFree("fun add(a: i64) -> i64 { a +% 1 }".utf8)
        let h2: u64 = LspEngine.hashSpanFree("\n\n\n  fun add(a: i64) -> i64 {\n    a +% 1\n  }".utf8)
        // Early cutoff: body-only edit -> 1 (callers stay cached), blank line -> 0, spec edit -> 2.
        let dHit: u32 = LspEngine.earlyCutoffDecision(oldIface: h1, newIface: h2, oldBody: h1, newBody: h2, calleeIfaceChanged: false)
        let dBody: u32 = LspEngine.earlyCutoffDecision(oldIface: 10, newIface: 10, oldBody: 1, newBody: 2, calleeIfaceChanged: false)
        let dSpec: u32 = LspEngine.earlyCutoffDecision(oldIface: 10, newIface: 11, oldBody: 1, newBody: 1, calleeIfaceChanged: false)
        expect(okP)
        expect(span[1] == msg.count)
        expect(h1 == h2)
        expect(dHit == 0)
        expect(dBody == 1)
        expect(dSpec == 2)
    }
}
