/// Zero-allocation iterative S-expression printer & SBPL-safe literal escaper (`AemiLisp` port, `proven`, `no_alloc`, `no_recursion`).
///
/// Closes `SH-C16` SBPL string injection: `writeQuotedString` rejects NUL/control bytes (`< 0x20` or `0x7F`)
/// and escapes every `\` and `"` deterministically so untrusted paths can NEVER break out of a quoted literal!
///
/// ```al
/// var out = Span<u8>(stack: 64)
/// let n: usize = SExprPrinter.writeQuotedString(&out, at: 0, b"/tmp/a\"b\\c", length: 10)
/// expect(n == 14 && out[0] == '"' && out[13] == '"')
/// ```
proven mod al.std.lisp.printer

use al.std.lisp.parser
use al.std.lisp.sexpr
use al.std.text.string
use al.std.text.text_stream

/// Zero-allocation canonical S-expression formatter & SBPL-safe string escaper (`proven`, `no_alloc`, `no_recursion`).
pub struct SExprPrinter: Sendable {
    pub static let maxDepth: usize = 64

    /// Appends one byte into `out[pos]`; returns `pos + 1` or `out.count + 1` on overflow.
    pub static fun putByte(out: inout Span<u8>, at pos: usize, _ b: u8) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= out.count && out.count <= 1_000_000; ensures result <= out.count +% 1 } {
        guard pos < out.count else { return out.count +% 1 }
        out[pos] = b
        pos + 1
    }

    /// Appends raw ASCII bytes `lit[0..len)` into `out[pos..]`; returns new cursor or `out.count + 1` on overflow.
    pub static fun putBytes(out: inout Span<u8>, at pos: usize, _ lit: Span<u8>, length len: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= out.count && out.count <= 1_000_000 && len <= lit.count && len <= 1_000_000
        ensures result <= out.count +% 1
    } {
        guard len <= out.count - pos else { return out.count +% 1 }
        for i in 0..len { out[pos + i] = lit[i] }
        pos + len
    }

    /// Writes an SBPL-safe quoted string `"..."` into `out[pos..]`:
    /// - Rejects NUL or any ASCII control byte (`< 0x20` or `0x7F`) by returning `out.count + 1` (fail-closed `SH-C16`!).
    /// - Escapes `\` -> `\\` and `"` -> `\"` deterministically.
    pub static fun writeQuotedString(out: inout Span<u8>, at pos: usize, _ raw: Span<u8>, length len: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= out.count && out.count <= 1_000_000 && len <= raw.count && len <= 1_000_000
        ensures result <= out.count +% 1
    } {
        guard SExprArena.isSafeSbplText(raw, length: len) else { return out.count +% 1 }
        var p: usize = SExprPrinter.putByte(&out, at: pos, '"')
        if p > out.count { return out.count +% 1 }
        for i in 0..len {
            let b: u8 = raw[i]
            if b == '\\' || b == '"' {
                p = SExprPrinter.putByte(&out, at: p, '\\')
                if p > out.count { return out.count +% 1 }
            }
            p = SExprPrinter.putByte(&out, at: p, b)
            if p > out.count { return out.count +% 1 }
        }
        SExprPrinter.putByte(&out, at: p, '"')
    }

    /// Writes an SBPL regex/raw literal `#"..."` (exact port of `AemiLisp/LispFormatter+Literals.swift:escapeHashString`).
    /// Rejects NUL/control bytes (`< 0x20` or `0x7F`) fail-closed!
    pub static fun writeHashString(out: inout Span<u8>, at pos: usize, _ raw: Span<u8>, length len: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= out.count && out.count <= 1_000_000 && len <= raw.count && len <= 1_000_000
        ensures result <= out.count +% 1
    } {
        guard SExprArena.isSafeSbplText(raw, length: len) else { return out.count +% 1 }
        var p: usize = SExprPrinter.putBytes(&out, at: pos, b"#\"", length: 2)
        if p > out.count { return out.count +% 1 }
        var pairedNext = false
        for i in 0..len {
            let b: u8 = raw[i]
            if pairedNext {
                p = SExprPrinter.putByte(&out, at: p, b)
                pairedNext = false
            } else if b == '\\' {
                p = SExprPrinter.putByte(&out, at: p, '\\')
                pairedNext = true
            } else if b == '"' {
                p = SExprPrinter.putBytes(&out, at: p, b"\\\"", length: 2)
            } else {
                p = SExprPrinter.putByte(&out, at: p, b)
            }
            if p > out.count { return out.count +% 1 }
        }
        if pairedNext {
            p = SExprPrinter.putByte(&out, at: p, '\\')
            if p > out.count { return out.count +% 1 }
        }
        SExprPrinter.putByte(&out, at: p, '"')
    }

    private static fun writeIndent(out: inout Span<u8>, at pos: usize, depth: usize) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= out.count && out.count <= 1_000_000 && depth <= 64; ensures result <= out.count +% 1 } {
        var p: usize = SExprPrinter.putByte(&out, at: pos, '\n')
        if p > out.count { return out.count +% 1 }
        let spaces: usize = depth * 2
        guard spaces <= out.count - p else { return out.count +% 1 }
        for i in 0..spaces { out[p + i] = ' ' }
        p + spaces
    }

    private static fun emitOpenToken(kind: u32, out: inout Span<u8>, at pos: usize, closeOut: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= out.count && out.count <= 1_000_000 && closeOut.count >= 1; ensures result <= out.count +% 1 } {
        if kind == SExprKind.list || kind == SExprKind.dottedList {
            closeOut[0] = ')'
            return SExprPrinter.putByte(&out, at: pos, '(')
        }
        if kind == SExprKind.bracketList {
            closeOut[0] = ']'
            return SExprPrinter.putByte(&out, at: pos, '[')
        }
        if kind == SExprKind.vector {
            closeOut[0] = ')'
            return SExprPrinter.putBytes(&out, at: pos, b"#(", length: 2)
        }
        closeOut[0] = 0
        if kind == SExprKind.quote { return SExprPrinter.putByte(&out, at: pos, '\'') }
        if kind == SExprKind.quasiquote { return SExprPrinter.putByte(&out, at: pos, '`') }
        if kind == SExprKind.unquote { return SExprPrinter.putByte(&out, at: pos, ',') }
        SExprPrinter.putBytes(&out, at: pos, b",@", length: 2)
    }

    private static fun emitAtomNode(
        _ src: Span<u8>, _ nodes: Span<u32>, _ id: u32, out: inout Span<u8>, at pos: usize
    ) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= out.count && out.count <= 1_000_000 && src.count <= 1_000_000; ensures result <= out.count +% 1 } {
        let s = SExprArena.spanStart(nodes, id) as usize
        let e = SExprArena.spanEnd(nodes, id) as usize
        guard s <= e && e <= src.count else { return out.count +% 1 }
        let len: usize = e - s
        guard len <= out.count - pos else { return out.count +% 1 }
        for i in 0..len { out[pos + i] = src[s + i] }
        pos + len
    }

    private static fun hasCompoundChild(_ nodes: Span<u32>, _ parent: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        var c: u32 = SExprArena.firstChild(nodes, parent)
        for _ in 0..1024 {
            if c == 0 { break }
            if SExprKind.isCompound(SExprArena.kind(nodes, c)) { return true }
            c = SExprArena.nextSibling(nodes, c)
        }
        false
    }

    private static fun emitChildSeparator(
        pretty: bool, multiline: bool, depth: usize, out: inout Span<u8>, at pos: usize
    ) -> usize
    spec { effects no_alloc, no_recursion; requires pos <= out.count && out.count <= 1_000_000 && depth <= 64; ensures result <= out.count +% 1 } {
        if pretty && multiline {
            return SExprPrinter.writeIndent(&out, at: pos, depth: depth)
        }
        SExprPrinter.putByte(&out, at: pos, ' ')
    }

    private static fun emitPendingNode(
        _ src: Span<u8>, _ nodes: Span<u32>, pending: u32, pretty: bool,
        curIds: inout Span<u32>, closeCh: inout Span<u8>, multi: inout Span<u8>, firstFlag: inout Span<u8>,
        depthBox: inout Span<usize>, out: inout Span<u8>, at pos: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires pos <= out.count && out.count <= 1_000_000 && src.count <= 1_000_000
        requires depthBox.count >= 1 && depthBox[0] <= 64 && curIds.count >= 64 && closeCh.count >= 64 && multi.count >= 64 && firstFlag.count >= 64
        ensures result <= out.count +% 1
    } {
        let k: u32 = SExprArena.kind(nodes, pending)
        if !SExprKind.isCompound(k) {
            return SExprPrinter.emitAtomNode(src, nodes, pending, &out, at: pos)
        }
        let d: usize = depthBox[0]
        guard d < SExprPrinter.maxDepth else { return out.count +% 1 }
        var cc = Span<u8>(stack: 1)
        let p: usize = SExprPrinter.emitOpenToken(k, &out, at: pos, &cc)
        if p > out.count { return out.count +% 1 }
        curIds[d] = SExprArena.firstChild(nodes, pending)
        closeCh[d] = cc[0]
        multi[d] = (pretty && cc[0] != 0 && SExprPrinter.hasCompoundChild(nodes, pending)) ? 1 : 0
        firstFlag[d] = 1
        depthBox[0] = d + 1
        p
    }

    /// Iteratively formats one S-expression subtree `rootId` (`pretty == false` compact, `pretty == true` indented).
    /// Returns next cursor offset in `out`, or `out.count + 1` on overflow/invalid tree.
    pub static fun formatNode(
        _ src: Span<u8>, _ nodes: Span<u32>, rootId: u32, pretty: bool, out: inout Span<u8>, at startPos: usize
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires startPos <= out.count && out.count <= 1_000_000 && src.count <= 1_000_000
        ensures result <= out.count +% 1
    } {
        guard SExprArena.isValid(nodes, rootId) else { return out.count +% 1 }
        var curIds = Span<u32>(stack: 64)
        var closeCh = Span<u8>(stack: 64)
        var multi = Span<u8>(stack: 64)
        var firstFlag = Span<u8>(stack: 64)
        var depthBox = Span<usize>(stack: 1)
        depthBox[0] = 0
        var p: usize = startPos
        var pending: u32 = rootId

        for _ in 0..262_144 {
            if pending != 0 {
                p = SExprPrinter.emitPendingNode(src, nodes, pending: pending, pretty: pretty, &curIds, &closeCh, &multi, &firstFlag, &depthBox, &out, at: p)
                if p > out.count { return out.count +% 1 }
                pending = 0
                continue
            }
            let d: usize = depthBox[0]
            if d == 0 { break }
            let top: usize = d - 1
            let child: u32 = curIds[top]
            if child == 0 {
                if closeCh[top] != 0 {
                    p = SExprPrinter.putByte(&out, at: p, closeCh[top])
                    if p > out.count { return out.count +% 1 }
                }
                depthBox[0] = top
            } else {
                if firstFlag[top] == 0 {
                    p = SExprPrinter.emitChildSeparator(pretty: pretty, multiline: multi[top] != 0, depth: d, &out, at: p)
                    if p > out.count { return out.count +% 1 }
                }
                firstFlag[top] = 0
                curIds[top] = SExprArena.nextSibling(nodes, child)
                pending = child
            }
        }
        p
    }

    /// Formats `roots[0..rootCount)` separated by newlines into `out[0..)`. Returns bytes written or `out.count + 1` on error.
    pub static fun formatDocument(
        _ src: Span<u8>, _ nodes: Span<u32>, _ roots: Span<u32>, rootCount: usize, pretty: bool, out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires rootCount <= roots.count && rootCount <= 4_096 && src.count <= 1_000_000 && out.count <= 1_000_000
        ensures result <= out.count +% 1
    } {
        var p: usize = 0
        for i in 0..rootCount {
            if i > 0 {
                p = SExprPrinter.putByte(&out, at: p, '\n')
                if p > out.count { return out.count +% 1 }
            }
            p = SExprPrinter.formatNode(src, nodes, rootId: roots[i], pretty: pretty, &out, at: p)
            if p > out.count { return out.count +% 1 }
        }
        if rootCount > 0 {
            p = SExprPrinter.putByte(&out, at: p, '\n')
        }
        p
    }

    /// Streams an SBPL-safe quoted string `"..."` into any `inout some TextOutputStream` (`0` heap allocs on `TextSpanSink`).
    /// Rejects NUL and ASCII control bytes (`< 0x20` or `0x7F`) fail-closed (`returns false`, emits 0 bytes).
    pub static fun writeQuoted(to stream: inout some TextOutputStream, _ raw: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        guard SExprArena.isSafeSbplText(raw, length: raw.count) else { return false }
        if !TextStreamFmt.writeByte(to: &stream, '"') { return false }
        for i in 0..raw.count {
            let b: u8 = raw[i]
            if (b == '\\' || b == '"') && !TextStreamFmt.writeByte(to: &stream, '\\') { return false }
            if !TextStreamFmt.writeByte(to: &stream, b) { return false }
        }
        TextStreamFmt.writeByte(to: &stream, '"')
    }

    private static fun writeIndentStream(to stream: inout some TextOutputStream, depth: usize) -> bool
    spec { effects no_alloc, no_recursion; requires depth <= 64 } {
        if !TextStreamFmt.writeByte(to: &stream, '\n') { return false }
        var sp = Span<u8>(stack: 128)
        let n: usize = depth *% 2
        for i in 0..n { sp[i] = ' ' }
        n == 0 || TextStreamFmt.writeText(to: &stream, sp[0..n])
    }

    private static fun writeOpenStream(to stream: inout some TextOutputStream, kind: u32, closeOut: inout Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires closeOut.count >= 1 } {
        if kind == SExprKind.list || kind == SExprKind.dottedList {
            closeOut[0] = ')'
            return TextStreamFmt.writeByte(to: &stream, '(')
        }
        if kind == SExprKind.bracketList {
            closeOut[0] = ']'
            return TextStreamFmt.writeByte(to: &stream, '[')
        }
        if kind == SExprKind.vector {
            closeOut[0] = ')'
            return TextStreamFmt.writeText(to: &stream, b"#(")
        }
        closeOut[0] = 0
        if kind == SExprKind.quote { return TextStreamFmt.writeByte(to: &stream, '\'') }
        if kind == SExprKind.quasiquote { return TextStreamFmt.writeByte(to: &stream, '`') }
        if kind == SExprKind.unquote { return TextStreamFmt.writeByte(to: &stream, ',') }
        TextStreamFmt.writeText(to: &stream, b",@")
    }

    private static fun writePendingStream(
        to stream: inout some TextOutputStream, _ src: Span<u8>, _ nodes: Span<u32>, pending: u32, pretty: bool,
        curIds: inout Span<u32>, closeCh: inout Span<u8>, multi: inout Span<u8>, firstFlag: inout Span<u8>, depthBox: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires depthBox.count >= 1 && depthBox[0] <= 64 && curIds.count >= 64 && closeCh.count >= 64 && multi.count >= 64 && firstFlag.count >= 64
    } {
        let k: u32 = SExprArena.kind(nodes, pending)
        if !SExprKind.isCompound(k) {
            let s = SExprArena.spanStart(nodes, pending) as usize
            let e = SExprArena.spanEnd(nodes, pending) as usize
            return s <= e && e <= src.count && TextStreamFmt.writeText(to: &stream, src[s..e])
        }
        let d: usize = depthBox[0]
        guard d < SExprPrinter.maxDepth else { return false }
        var cc = Span<u8>(stack: 1)
        if !SExprPrinter.writeOpenStream(to: &stream, kind: k, &cc) { return false }
        curIds[d] = SExprArena.firstChild(nodes, pending)
        closeCh[d] = cc[0]
        multi[d] = (pretty && cc[0] != 0 && SExprPrinter.hasCompoundChild(nodes, pending)) ? 1 : 0
        firstFlag[d] = 1
        depthBox[0] = d +% 1
        true
    }

    /// Streams one S-expression subtree `rootId` directly into `stream` (`0` heap allocs on `TextSpanSink`).
    pub static fun writeNode(
        to stream: inout some TextOutputStream, _ src: Span<u8>, _ nodes: Span<u32>, rootId: u32, pretty: bool
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        guard SExprArena.isValid(nodes, rootId) else { return false }
        var curIds = Span<u32>(stack: 64)
        var closeCh = Span<u8>(stack: 64)
        var multi = Span<u8>(stack: 64)
        var firstFlag = Span<u8>(stack: 64)
        var depthBox = Span<usize>(stack: 1)
        depthBox[0] = 0
        var pending: u32 = rootId
        for _ in 0..262_144 {
            if pending != 0 {
                if !SExprPrinter.writePendingStream(to: &stream, src, nodes, pending: pending, pretty: pretty, &curIds, &closeCh, &multi, &firstFlag, &depthBox) { return false }
                pending = 0
                continue
            }
            let d: usize = depthBox[0]
            if d == 0 { break }
            let top: usize = d -% 1
            let child: u32 = curIds[top]
            if child == 0 {
                if closeCh[top] != 0 && !TextStreamFmt.writeByte(to: &stream, closeCh[top]) { return false }
                depthBox[0] = top
            } else {
                if firstFlag[top] == 0 {
                    let okSep: bool = (pretty && multi[top] != 0) ? SExprPrinter.writeIndentStream(to: &stream, depth: d) : TextStreamFmt.writeByte(to: &stream, ' ')
                    if !okSep { return false }
                }
                firstFlag[top] = 0
                curIds[top] = SExprArena.nextSibling(nodes, child)
                pending = child
            }
        }
        true
    }

    /// Streams `roots[0..rootCount)` separated by newlines directly into `stream` (`no_alloc`, matches `formatDocument`).
    pub static fun write(
        to stream: inout some TextOutputStream, _ src: Span<u8>, _ nodes: Span<u32>, _ roots: Span<u32>, rootCount: usize, pretty: bool
    ) -> bool
    spec { effects no_alloc, no_recursion; requires rootCount <= roots.count && rootCount <= 4_096 } {
        for i in 0..rootCount {
            if i > 0 && !TextStreamFmt.writeByte(to: &stream, '\n') { return false }
            if !SExprPrinter.writeNode(to: &stream, src, nodes, rootId: roots[i], pretty: pretty) { return false }
        }
        rootCount == 0 || TextStreamFmt.writeByte(to: &stream, '\n')
    }

    /// Buffer-free S-expression document formatter returning an owned `String` (`0` leaks).
    pub static fun toString(
        _ src: Span<u8>, _ nodes: Span<u32>, _ roots: Span<u32>, rootCount: usize, pretty: bool
    ) -> String
    spec { requires rootCount <= roots.count && rootCount <= 4_096 } {
        var out = String(capacity: src.count +% 32)
        _ = SExprPrinter.write(to: &out, src, nodes, roots, rootCount: rootCount, pretty: pretty)
        out
    }
}

test "SExprPrinter escapes SBPL injection attempts and round-trips compact & pretty forms" {
    // 1. SBPL injection defense: quotes/backslashes escaped, control bytes/NUL rejected fail-closed!
    var buf = Span<u8>(stack: 128)
    let hostile: Span<u8> = b"/tmp/x\") (allow network*) \""
    let qn: usize = SExprPrinter.writeQuotedString(&buf, at: 0, hostile, length: hostile.count)
    expect(qn <= buf.count && buf[0] == '"' && buf[qn - 1] == '"')
    // Must parse back as ONE single string atom (zero injected S-expressions!)
    var nodes = Span<u32>(stack: 128)
    var cnt = Span<usize>(stack: 1)
    var roots = Span<u32>(stack: 8)
    let pr: SExprParseResult = SExprParser.parse(buf[0..qn], &nodes, &cnt, &roots)
    expect(pr.errorCode == 0 && pr.rootCount == 1 && SExprArena.kind(nodes, roots[0]) == SExprKind.string)

    // Control byte / newline MUST be rejected fail-closed (> buf.count)
    var ctrl = Span<u8>(stack: 6)
    ctrl[0] = '/'
    ctrl[1] = 't'
    ctrl[2] = '\n'
    ctrl[3] = '('
    expect(SExprPrinter.writeQuotedString(&buf, at: 0, ctrl, length: 4) > buf.count)

    // 2. Round-trip parse -> compact & pretty format -> re-parse
    let src: Span<u8> = b"(version 1)\n(allow file-read* (subpath (param \"P0\")))\n"
    let r0: SExprParseResult = SExprParser.parse(src, &nodes, &cnt, &roots)
    expect(r0.errorCode == 0 && r0.rootCount == 2)
    var outC = Span<u8>(stack: 256)
    let nC: usize = SExprPrinter.formatDocument(src, nodes, roots, rootCount: r0.rootCount, pretty: false, &outC)
    expect(nC == src.count && SExprArena.spanEquals(outC, start: 0, end: nC, src))
    var outP = Span<u8>(stack: 256)
    let nP: usize = SExprPrinter.formatDocument(src, nodes, roots, rootCount: r0.rootCount, pretty: true, &outP)
    expect(nP > nC && nP <= outP.count)
    let r1: SExprParseResult = SExprParser.parse(outP[0..nP], &nodes, &cnt, &roots)
    expect(r1.errorCode == 0 && r1.rootCount == 2)
}
