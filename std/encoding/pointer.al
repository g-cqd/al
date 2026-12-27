/// Strict RFC 6901 Pointer Resolver & CWE-643 Injection-Immune Escaper (`al.std.encoding.pointer`).
///
/// One shared RFC 6901 §4 tokenizer/unescaper/index-validator serving `JsonTapeView`, `PlistView`,
/// `MarkupView` (`@attr` + child elements), and any `inout any StructuredView` with zero heap allocations:
/// - Strict RFC 6901 §4 escape ordering (`~1` -> `/` BEFORE `~0` -> `~`, so `~01` decodes to `~1`).
/// - Strict RFC 6901 §4 array index ABNF (`"0"` or `[1-9][0-9]*`; rejects leading zeros like `"01"` or `"-"`).
/// - Length-prefixed NUL-safe `Span<u8>` tokens (RFC 6901 §8).
/// - `DataPointer.escapeToken` + `resolveKey` structurally eliminate `CWE-643` path injection!
///
/// ```al
/// var esc = Span<u8>(stack: 16)
/// let n: usize = DataPointer.escapeToken(b"a/b~c", &esc)
/// n == 7 && esc[1] == '~' && esc[2] == '1' && esc[4] == '~' && esc[5] == '0'
/// ```
proven mod al.std.encoding.pointer

use al.std.core.bytes
use al.std.encoding.json.json
use al.std.encoding.plist.document
use al.std.encoding.view
use al.std.text.markup.document
use al.std.text.markup.parser
use al.std.text.markup.tree

/// Security resource limits preventing `CWE-400` algorithmic complexity DoS across pointers & queries.
pub struct QueryLimits: Sendable {
    /// Maximum path/query steps allowed (`default: 64`).
    pub let maxSteps: u32
    /// Maximum visited nodes permitted during traversal (`default: 65_536`).
    pub let maxVisited: u32
    /// Maximum result matches written (`default: 256`).
    pub let maxResults: u32
    /// Maximum single decoded reference-token length in bytes (`default: 1_024`).
    pub let maxTokenBytes: u32

    /// Hardened default query limits (`64` steps, `65_536` visited, `256` matches, `1024` B tokens).
    pub static fun defaults() -> QueryLimits spec { effects no_alloc, no_recursion } {
        QueryLimits(maxSteps: 64, maxVisited: 65_536, maxResults: 256, maxTokenBytes: 1_024)
    }
}

/// Result status codes returned by `DataPointer.resolve*`.
pub struct PointerStatus: Sendable {
    /// Pointer resolved cleanly (`0`).
    pub static var ok: u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    /// Invalid RFC 6901 syntax (missing leading `/`, invalid `~` escape, or leading-zero array index `01`).
    pub static var invalidSyntax: u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    /// No member or element matched the pointer (`2`).
    pub static var notFound: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    /// Exceeded `QueryLimits.maxSteps` or `scratch` capacity (`3`).
    pub static var limitExceeded: u32 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
}

/// Strict RFC 6901 pointer resolver, escaper, and `CWE-643`-safe key navigator over `StructuredView`.
pub struct DataPointer: Sendable {
    /// Escapes a single raw UTF-8 reference token (`~` -> `~0`, `/` -> `~1`) into `out`.
    /// Returns the total escaped byte length (`> out.count` indicates caller buffer too small; fail-closed).
    pub static fun escapeToken(_ raw: Span<u8>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var written: usize = 0
        for i in 0..raw.count {
            let b: u8 = raw[i]
            if b == '~' || b == '/' {
                if written +% 1 < out.count {
                    out[written] = '~'
                    out[written +% 1] = b == '/' ? '1' : '0'
                }
                written +%= 2
            } else {
                if written < out.count { out[written] = b }
                written +%= 1
            }
        }
        written
    }

    /// Strict RFC 6901 §4 unescaping of `raw[start..end)` into `out`:
    /// `~1` -> `/` and `~0` -> `~` in one pass (so `~01` decodes to `~1`, NEVER `/`).
    pub static fun unescapeToken(
        _ raw: Span<u8>, start: usize, end: usize, maxToken: usize, out: inout Span<u8>, statusOut: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires statusOut.count >= 1 && start <= end && end <= raw.count } {
        statusOut[0] = PointerStatus.ok
        var p: usize = start
        var w: usize = 0
        let lim: usize = out.count < maxToken ? out.count : maxToken
        while p < end limit end - start + 1 {
            let b: u8 = raw[p]
            if b == '~' {
                if p +% 1 >= end || (raw[p +% 1] != '0' && raw[p +% 1] != '1') {
                    statusOut[0] = PointerStatus.invalidSyntax
                    return 0
                }
                if w >= lim {
                    statusOut[0] = PointerStatus.limitExceeded
                    return 0
                }
                out[w] = raw[p +% 1] == '1' ? '/' : '~'
                w +%= 1
                p +%= 2
            } else {
                if w >= lim {
                    statusOut[0] = PointerStatus.limitExceeded
                    return 0
                }
                out[w] = b
                w +%= 1
                p +%= 1
            }
        }
        w
    }

    /// Strict RFC 6901 §4 array index parser: `"0"` or `[1-9][0-9]*` (rejects `"01"`, `"-1"`, `"-"`, `""`, overflow).
    pub static fun parseArrayIndex(_ token: Span<u8>, length: usize) -> usize
    spec { effects no_alloc, no_recursion; requires length <= token.count } {
        if length == 0 { return 0xFFFF_FFFF }
        if token[0] == '0' { return length == 1 ? 0 : 0xFFFF_FFFF }
        if token[0] < '1' || token[0] > '9' { return 0xFFFF_FFFF }
        var acc: usize = 0
        for i in 0..length {
            let c: u8 = token[i]
            if c < '0' || c > '9' || acc >= 429_496_729 { return 0xFFFF_FFFF }
            acc = acc *% 10 +% ((c - '0') as usize)
        }
        acc
    }

    /// Parses the next `/`-delimited RFC 6901 token from `pointer` at `pos`, writing decoded bytes into `scratch`.
    /// Advances `pos`, increments `steps`, and sets `statusOut[0]`.
    pub static fun nextDecodedToken(
        _ pointer: Span<u8>, pos: inout usize, steps: inout u32, limits: QueryLimits,
        scratch: inout Span<u8>, statusOut: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires statusOut.count >= 1 } {
        if steps >= limits.maxSteps {
            statusOut[0] = PointerStatus.limitExceeded
            return 0
        }
        let tokStart: usize = pos +% 1
        var tokEnd: usize = tokStart
        while tokEnd < pointer.count && pointer[tokEnd] != '/' limit pointer.count +% 1 { tokEnd +%= 1 }
        let decLen: usize = DataPointer.unescapeToken(
            pointer, start: tokStart, end: tokEnd, maxToken: limits.maxTokenBytes as usize, &scratch, &statusOut
        )
        steps +%= 1
        pos = tokEnd
        decLen
    }

    private static fun initResolve(_ pointer: Span<u8>, root: u32, statusOut: inout Span<u32>) -> u32
    spec { effects no_alloc, no_recursion; requires statusOut.count >= 1 } {
        statusOut[0] = PointerStatus.ok
        if root == DataNode.none {
            statusOut[0] = PointerStatus.notFound
            return DataNode.none
        }
        if pointer.count > 0 && pointer[0] != '/' {
            statusOut[0] = PointerStatus.invalidSyntax
            return DataNode.none
        }
        root
    }

    /// `CWE-643` injection-immune direct key lookups (zero delimiter/escape parsing on untrusted `key`).
    pub static fun resolveKeyJson(_ view: JsonTapeView, from: u32, key: Span<u8>) -> u32 {
        from == DataNode.none ? DataNode.none : view.childByKey(from, key: key)
    }
    pub static fun resolveKeyPlist(_ view: PlistView, from: u32, key: Span<u8>) -> u32 {
        from == DataNode.none ? DataNode.none : view.childByKey(from, key: key)
    }
    pub static fun resolveKeyMarkup(_ view: MarkupView, from: u32, key: Span<u8>) -> u32 {
        from == DataNode.none ? DataNode.none : view.childByKey(from, key: key)
    }

    /// Strict RFC 6901 resolution over `JsonTapeView` (`no_alloc`, zero wrapper).
    pub static fun resolveJson(
        _ view: JsonTapeView, pointer: Span<u8>, limits: QueryLimits = QueryLimits.defaults(),
        scratch: inout Span<u8>, statusOut: inout Span<u32>
    ) -> u32 {
        if statusOut.count < 1 { return DataNode.none }
        var cur: u32 = DataPointer.initResolve(pointer, root: view.rootNode(), &statusOut)
        if cur == DataNode.none || pointer.count == 0 { return cur }
        var pos: usize = 0
        var steps: u32 = 0
        while pos < pointer.count limit pointer.count +% 1 {
            let decLen: usize = DataPointer.nextDecodedToken(pointer, &pos, &steps, limits: limits, &scratch, &statusOut)
            if statusOut[0] != PointerStatus.ok { return DataNode.none }
            let k: DataKind = view.nodeKind(cur)
            if k == .arrayVal {
                let idx: usize = DataPointer.parseArrayIndex(scratch, length: decLen)
                if idx == 0xFFFF_FFFF { statusOut[0] = PointerStatus.invalidSyntax
                    return DataNode.none }
                cur = view.childAt(cur, index: idx)
            } else if k == .objectVal {
                cur = view.childByKey(cur, key: scratch[0..decLen])
            } else { cur = DataNode.none }
            if cur == DataNode.none { statusOut[0] = PointerStatus.notFound
                return DataNode.none }
        }
        cur
    }

    /// Strict RFC 6901 resolution over `PlistView` (XML / `bplist00` / OpenStep, zero wrapper).
    pub static fun resolvePlist(
        _ view: PlistView, pointer: Span<u8>, limits: QueryLimits = QueryLimits.defaults(),
        scratch: inout Span<u8>, statusOut: inout Span<u32>
    ) -> u32 {
        if statusOut.count < 1 { return DataNode.none }
        var cur: u32 = DataPointer.initResolve(pointer, root: view.rootNode(), &statusOut)
        if cur == DataNode.none || pointer.count == 0 { return cur }
        var pos: usize = 0
        var steps: u32 = 0
        while pos < pointer.count limit pointer.count +% 1 {
            let decLen: usize = DataPointer.nextDecodedToken(pointer, &pos, &steps, limits: limits, &scratch, &statusOut)
            if statusOut[0] != PointerStatus.ok { return DataNode.none }
            let k: DataKind = view.nodeKind(cur)
            if k == .arrayVal {
                let idx: usize = DataPointer.parseArrayIndex(scratch, length: decLen)
                if idx == 0xFFFF_FFFF { statusOut[0] = PointerStatus.invalidSyntax
                    return DataNode.none }
                cur = view.childAt(cur, index: idx)
            } else if k == .objectVal {
                cur = view.childByKey(cur, key: scratch[0..decLen])
            } else { cur = DataNode.none }
            if cur == DataNode.none { statusOut[0] = PointerStatus.notFound
                return DataNode.none }
        }
        cur
    }

    /// Strict RFC 6901 resolution over `MarkupView` (XML/HTML/SVG with `@attr`, child indices, and tag names).
    pub static fun resolveMarkup(
        _ view: MarkupView, pointer: Span<u8>, limits: QueryLimits = QueryLimits.defaults(),
        scratch: inout Span<u8>, statusOut: inout Span<u32>
    ) -> u32 {
        if statusOut.count < 1 { return DataNode.none }
        var cur: u32 = DataPointer.initResolve(pointer, root: view.rootNode(), &statusOut)
        if cur == DataNode.none || pointer.count == 0 { return cur }
        var pos: usize = 0
        var steps: u32 = 0
        while pos < pointer.count limit pointer.count +% 1 {
            let decLen: usize = DataPointer.nextDecodedToken(pointer, &pos, &steps, limits: limits, &scratch, &statusOut)
            if statusOut[0] != PointerStatus.ok { return DataNode.none }
            if view.nodeKind(cur) != .elementVal { statusOut[0] = PointerStatus.notFound
                return DataNode.none }
            if decLen > 0 && scratch[0] == '@' {
                cur = view.childByKey(cur, key: scratch[0..decLen])
            } else {
                let idx: usize = DataPointer.parseArrayIndex(scratch, length: decLen)
                cur = idx != 0xFFFF_FFFF ? view.childAt(cur, index: idx) : view.childByKey(cur, key: scratch[0..decLen])
            }
            if cur == DataNode.none { statusOut[0] = PointerStatus.notFound
                return DataNode.none }
        }
        cur
    }
}

suite "al.std.encoding.pointer — Strict RFC 6901 Resolution, ~1/~0 Order & CWE-643 Escape" {
    test "decodes ~1 before ~0, rejects leading-zero 01 array index, and escapes untrusted keys safely" {
        let src: Span<u8> = b"{\"a/b\":1,\"m~n\":2,\"~1\":3,\"arr\":[10,20]}"
        var tape = Span<u64>(stack: 32)
        var stk = Span<u32>(stack: 8)
        let _r: u64 = JSONTape.parse(src, &tape, &stk, maxDepth: 4)
        let view = JsonTapeView(src, tape)
        var sc = Span<u8>(stack: 64)
        var st = Span<u32>(stack: 1)
        var out = Span<u8>(stack: 16)

        let n1: u32 = DataPointer.resolveJson(view, pointer: b"/a~1b", scratch: &sc, statusOut: &st)
        expect(st[0] == PointerStatus.ok && view.copyScalar(n1, &out) == 1 && out[0] == '1')
        let n2: u32 = DataPointer.resolveJson(view, pointer: b"/m~0n", scratch: &sc, statusOut: &st)
        expect(st[0] == PointerStatus.ok && view.copyScalar(n2, &out) == 1 && out[0] == '2')
        let n3: u32 = DataPointer.resolveJson(view, pointer: b"/~01", scratch: &sc, statusOut: &st)
        expect(st[0] == PointerStatus.ok && view.copyScalar(n3, &out) == 1 && out[0] == '3')
        let n4: u32 = DataPointer.resolveJson(view, pointer: b"/arr/1", scratch: &sc, statusOut: &st)
        expect(st[0] == PointerStatus.ok && view.copyScalar(n4, &out) == 2 && Bytes.equals(out, at: 0, len: 2, b"20"))
        let bad: u32 = DataPointer.resolveJson(view, pointer: b"/arr/01", scratch: &sc, statusOut: &st)
        expect(bad == DataNode.none && st[0] == PointerStatus.invalidSyntax)
        let nEsc: usize = DataPointer.escapeToken(b"a/b~c", &sc)
        expect(nEsc == 7 && Bytes.equals(sc, at: 0, len: 7, b"a~1b~0c"))
        expect(DataPointer.resolveKeyJson(view, from: view.rootNode(), key: b"a/b") == n1)
    }
}
