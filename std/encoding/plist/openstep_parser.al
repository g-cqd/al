/// Iterative Hardened OpenStep / Old-Style ASCII Plist Parser (`al.std.encoding.plist.openstep_parser`).
///
/// Parses `{ key = val; }`, `( a, b )` (with optional trailing comma), `<dead beef>` hex data
/// (rejecting odd nibbles), quoted strings (`\\`, `\"`, `\n`, `\r`, `\t`, octal `\NNN`, `\UXXXX`
/// UTF-16 surrogate pairs), unquoted identifiers, `//` and `/* */` comments, and root-braceless
/// `.strings` dictionaries with `PlistOptions` depth/node caps and `CWE-436` last-wins semantics.
///
/// ```al
/// var doc: PlistDocument = try PlistOpenStepParser.parse(b"{ k = \"ok\"; }")
/// defer { doc.release() }
/// var out = Span<u8>(stack: 16)
/// doc.getString(doc.root, key: b"k", &out) == 2
/// ```
proven mod al.std.encoding.plist.openstep_parser

use al.std.encoding.plist.document
use al.std.text.ascii_num
use al.std.text.string
use al.std.text.substring

/// Iterative OpenStep / NeXTSTEP ASCII property list parser.
pub struct PlistOpenStepParser: Sendable {
    private static fun isWs(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } { b == ' ' || b == '\t' || b == '\n' || b == '\r' }

    private static fun isUnquotedChar(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9')
            || b == '_' || b == '$' || b == '/' || b == ':' || b == '.' || b == '-'
    }

    private static fun skipBlockComment(_ data: Span<u8>, start: usize) throws(PlistError) -> usize {
        var p: usize = start
        while p +% 1 < data.count limit data.count {
            if data[p] == '*' && data[p +% 1] == '/' { return p +% 2 }
            p +%= 1
        }
        throw PlistError.unexpectedEof
    }

    private static fun skipBom(_ data: Span<u8>, from: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        (from == 0 && data.count >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF) ? 3 : from
    }

    private static fun skipWsComments(_ data: Span<u8>, from: usize) throws(PlistError) -> usize {
        var p: usize = PlistOpenStepParser.skipBom(data, from: from)
        while p < data.count limit data.count {
            if PlistOpenStepParser.isWs(data[p]) { p +%= 1
                continue }
            if p +% 1 < data.count && data[p] == '/' {
                if data[p +% 1] == '/' {
                    p +%= 2
                    while p < data.count && data[p] != '\n' limit data.count { p +%= 1 }
                    continue
                }
                if data[p +% 1] == '*' {
                    p = try PlistOpenStepParser.skipBlockComment(data, start: p +% 2)
                    continue
                }
            }
            break
        }
        p
    }

    private static fun appendUtf8(out: inout String, cp: u32) {
        if cp < 0x80 { out.append(cp as u8) }
        else if cp < 0x800 { out.append((0xC0 | (cp >> 6)) as u8)
            out.append((0x80 | (cp & 0x3F)) as u8) }
        else if cp < 0x1_0000 { out.append((0xE0 | (cp >> 12)) as u8)
            out.append((0x80 | ((cp >> 6) & 0x3F)) as u8)
            out.append((0x80 | (cp & 0x3F)) as u8) }
        else { out.append((0xF0 | (cp >> 18)) as u8)
            out.append((0x80 | ((cp >> 12) & 0x3F)) as u8)
            out.append((0x80 | ((cp >> 6) & 0x3F)) as u8)
            out.append((0x80 | (cp & 0x3F)) as u8) }
    }

    private static fun readHex4(_ data: Span<u8>, at: usize) throws(PlistError) -> u32 {
        if at +% 4 > data.count { throw PlistError.unexpectedEof }
        var v: u32 = 0
        for i in 0..4 {
            let d: u8 = AsciiNum.hexNibble(data[at +% i])
            if d >= 16 { throw PlistError.malformedSyntax }
            v = (v << 4) | (d as u32)
        }
        v
    }

    private static fun hasUnicodeEscapeAt(_ data: Span<u8>, at: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        at +% 6 <= data.count && data[at] == '\\' && (data[at +% 1] == 'U' || data[at +% 1] == 'u')
    }

    private static fun decodeUnicodeEscape(
        _ data: Span<u8>, at: usize, allowLossy: bool, out: inout String
    ) throws(PlistError) -> usize {
        let cu: u32 = try PlistOpenStepParser.readHex4(data, at: at)
        let next: usize = at +% 4
        if cu >= 0xD800 && cu <= 0xDBFF {
            if PlistOpenStepParser.hasUnicodeEscapeAt(data, at: next) {
                let cu2: u32 = try PlistOpenStepParser.readHex4(data, at: next +% 2)
                if cu2 >= 0xDC00 && cu2 <= 0xDFFF {
                    let cp: u32 = 0x1_0000 +% (((cu -% 0xD800) << 10) | (cu2 -% 0xDC00))
                    PlistOpenStepParser.appendUtf8(&out, cp: cp)
                    return next +% 6
                }
            }
            if !allowLossy { throw PlistError.invalidUtf16 }
            PlistOpenStepParser.appendUtf8(&out, cp: 0xFFFD)
            return next
        }
        if cu >= 0xDC00 && cu <= 0xDFFF {
            if !allowLossy { throw PlistError.invalidUtf16 }
            PlistOpenStepParser.appendUtf8(&out, cp: 0xFFFD)
            return next
        }
        PlistOpenStepParser.appendUtf8(&out, cp: cu)
        next
    }

    private static fun decodeOctal(_ data: Span<u8>, at: usize, out: inout String) -> usize {
        var val = (data[at] -% '0') as u32
        var p: usize = at +% 1
        for _ in 0..2 {
            if p < data.count && data[p] >= '0' && data[p] <= '7' {
                val = (val << 3) | ((data[p] -% '0') as u32)
                p +%= 1
            } else { break }
        }
        out.append((val & 0xFF) as u8)
        p
    }

    private static fun decodeEscape(
        _ data: Span<u8>, at: usize, allowLossy: bool, out: inout String
    ) throws(PlistError) -> usize {
        if at >= data.count { throw PlistError.unexpectedEof }
        let c: u8 = data[at]
        if c == 'n' || c == 'r' || c == 't' { out.append(c == 'n' ? '\n' : (c == 'r' ? '\r' : '\t'))
            return at +% 1 }
        if c == 'U' || c == 'u' { return try PlistOpenStepParser.decodeUnicodeEscape(data, at: at +% 1, allowLossy: allowLossy, &out) }
        if c >= '0' && c <= '7' { return PlistOpenStepParser.decodeOctal(data, at: at, &out) }
        out.append(c)
        at +% 1
    }

    private static fun parseString(_ data: Span<u8>, from: usize, _ opts: PlistOptions, doc: inout PlistDocument, posOut: inout Span<usize>) throws(PlistError) -> u32
    spec { requires posOut.count >= 1 } {
        if from >= data.count { throw PlistError.unexpectedEof }
        if data[from] == '"' {
            var tmp = String(capacity: 64)
            defer { tmp.release() }
            var p: usize = from +% 1
            while p < data.count limit data.count {
                if data[p] == '"' {
                    posOut[0] = p +% 1
                    if doc.arenaBytes +% tmp.count > opts.maxArenaBytes { throw PlistError.limitExceeded }
                    let sub: Substring = tmp.asSubstring()
                    return doc.addStringSub(sub)
                }
                if data[p] == '\\' {
                    p = try PlistOpenStepParser.decodeEscape(data, at: p +% 1, allowLossy: opts.allowLossyUtf16, &tmp)
                } else {
                    tmp.append(data[p])
                    p +%= 1
                }
            }
            throw PlistError.unexpectedEof
        }
        if !PlistOpenStepParser.isUnquotedChar(data[from]) { throw PlistError.malformedSyntax }
        var p: usize = from
        while p < data.count && PlistOpenStepParser.isUnquotedChar(data[p]) limit data.count { p +%= 1 }
        posOut[0] = p
        let len: usize = p -% from
        if doc.arenaBytes +% len > opts.maxArenaBytes { throw PlistError.limitExceeded }
        doc.addString(data[from..p])
    }

    private static fun parseHexData(_ data: Span<u8>, from: usize, _ opts: PlistOptions, doc: inout PlistDocument, posOut: inout Span<usize>) throws(PlistError) -> u32
    spec { requires posOut.count >= 1 } {
        var tmp = String(capacity: 64)
        defer { tmp.release() }
        var p: usize = from +% 1
        var hiNibble: u8 = 0xFF
        while p < data.count limit data.count {
            let b: u8 = data[p]
            if b == '>' {
                if hiNibble != 0xFF { throw PlistError.invalidHex }
                posOut[0] = p +% 1
                if doc.arenaBytes +% tmp.count > opts.maxArenaBytes { throw PlistError.limitExceeded }
                let sub: Substring = tmp.asSubstring()
                return doc.addDataSub(sub)
            }
            if PlistOpenStepParser.isWs(b) { p +%= 1
                continue }
            let nib: u8 = AsciiNum.hexNibble(b)
            if nib >= 16 { throw PlistError.invalidHex }
            if hiNibble == 0xFF { hiNibble = nib } else {
                tmp.append((hiNibble << 4) | nib)
                hiNibble = 0xFF
            }
            p +%= 1
        }
        throw PlistError.unexpectedEof
    }

    private static fun attachValue(
        doc: inout PlistDocument, frames: inout Span<u32>, depth: usize, valId: u32, rejectDup: bool
    ) throws(PlistError) {
        if depth == 0 {
            doc.root = valId
            return
        }
        let f: usize = (depth -% 1) *% 3
        let kind: u32 = frames[f +% 1]
        if kind == PlistKind.array {
            let _ok: bool = doc.arrayAppend(frames[f], valId)
            return
        }
        let kn: u32 = frames[f +% 2]
        frames[f +% 2] = PlistDocument.noNode
        if !doc.dictPutNode(frames[f], keyNode: kn, valNode: valId, rejectDuplicate: rejectDup) {
            throw PlistError.duplicateKey
        }
    }

    private static fun stepArrayNext(
        _ data: Span<u8>, from: usize, arrNode: u32,
        depthBox: inout Span<usize>, _ doc: PlistDocument, wantVal: inout Span<bool>
    ) throws(PlistError) -> usize {
        var p: usize = from
        if p >= data.count { throw PlistError.unexpectedEof }
        if data[p] == ')' { depthBox[0] = depthBox[0] -% 1
            return p +% 1 }
        if doc.arrayCount(arrNode) > 0 {
            if data[p] != ',' { throw PlistError.malformedSyntax }
            p = try PlistOpenStepParser.skipWsComments(data, from: p +% 1)
            if p < data.count && data[p] == ')' { depthBox[0] = depthBox[0] -% 1
                return p +% 1 }
        }
        wantVal[0] = true
        p
    }

    private static fun stepContainerNext(
        _ data: Span<u8>, from: usize, _ opts: PlistOptions,
        frames: inout Span<u32>, depthBox: inout Span<usize>,
        doc: inout PlistDocument, wantVal: inout Span<bool>
    ) throws(PlistError) -> usize {
        var p: usize = try PlistOpenStepParser.skipWsComments(data, from: from)
        let depth: usize = depthBox[0]
        let f: usize = (depth -% 1) *% 3
        let kind: u32 = frames[f +% 1]
        if kind == PlistKind.array { return try PlistOpenStepParser.stepArrayNext(data, from: p, arrNode: frames[f], &depthBox, doc, &wantVal) }
        let braceless: bool = kind == 99
        if p >= data.count {
            if braceless { depthBox[0] = depth -% 1
                return p }
            throw PlistError.unexpectedEof
        }
        if !braceless && data[p] == '}' { depthBox[0] = depth -% 1
            return p +% 1 }
        var posBox = Span<usize>(stack: 1)
        let kn: u32 = try PlistOpenStepParser.parseString(data, from: p, opts, &doc, &posBox)
        p = try PlistOpenStepParser.skipWsComments(data, from: posBox[0])
        if p >= data.count || data[p] != '=' { throw PlistError.malformedSyntax }
        frames[f +% 2] = kn
        wantVal[0] = true
        p +% 1
    }

    private static fun consumeDictSemi(_ data: Span<u8>, from: usize, _ frames: Span<u32>, depth: usize) throws(PlistError) -> usize {
        if depth == 0 || frames[(depth -% 1) *% 3 +% 1] == PlistKind.array { return from }
        let p: usize = try PlistOpenStepParser.skipWsComments(data, from: from)
        if p >= data.count || data[p] != ';' { throw PlistError.malformedSyntax }
        p +% 1
    }

    private static fun parseValueStep(
        _ data: Span<u8>, from: usize, maxD: usize, _ options: PlistOptions,
        frames: inout Span<u32>, depthBox: inout Span<usize>, doc: inout PlistDocument
    ) throws(PlistError) -> usize {
        let p: usize = try PlistOpenStepParser.skipWsComments(data, from: from)
        if p >= data.count { throw PlistError.unexpectedEof }
        if doc.nodeCount >= (options.maxNodes as usize) { throw PlistError.limitExceeded }
        let b: u8 = data[p]
        if b == '{' || b == '(' {
            if depthBox[0] >= maxD { throw PlistError.limitExceeded }
            let cid: u32 = b == '{' ? doc.addDict() : doc.addArray()
            try PlistOpenStepParser.attachValue(&doc, &frames, depth: depthBox[0], valId: cid, rejectDup: options.rejectDuplicateKeys)
            let f: usize = depthBox[0] *% 3
            frames[f] = cid
            frames[f +% 1] = b == '{' ? PlistKind.dict : PlistKind.array
            frames[f +% 2] = PlistDocument.noNode
            depthBox[0] = depthBox[0] +% 1
            return p +% 1
        }
        var posBox = Span<usize>(stack: 1)
        let sid: u32 = b == '<'
            ? (try PlistOpenStepParser.parseHexData(data, from: p, options, &doc, &posBox))
            : (try PlistOpenStepParser.parseString(data, from: p, options, &doc, &posBox))
        try PlistOpenStepParser.attachValue(&doc, &frames, depth: depthBox[0], valId: sid, rejectDup: options.rejectDuplicateKeys)
        try PlistOpenStepParser.consumeDictSemi(data, from: posBox[0], frames, depth: depthBox[0])
    }

    private static fun probeRootStrings(
        _ data: Span<u8>, from: usize, _ options: PlistOptions,
        frames: inout Span<u32>, depthBox: inout Span<usize>,
        wantVal: inout Span<bool>, doc: inout PlistDocument
    ) throws(PlistError) -> usize {
        if data[from] == '{' || data[from] == '(' || data[from] == '<' { return from }
        var posBox = Span<usize>(stack: 1)
        let probe: u32 = try PlistOpenStepParser.parseString(data, from: from, options, &doc, &posBox)
        let afterK: usize = try PlistOpenStepParser.skipWsComments(data, from: posBox[0])
        if afterK < data.count && data[afterK] == '=' {
            doc.root = doc.addDict()
            frames[0] = doc.root
            frames[1] = 99
            frames[2] = probe
            depthBox[0] = 1
            return afterK +% 1
        }
        doc.root = probe
        wantVal[0] = false
        afterK
    }

    /// Parses an OpenStep / ASCII plist (`{...}`, `(...)`, or `.strings`) into a `linear` `PlistDocument`.
    pub static fun parse(_ data: Span<u8>, options: PlistOptions = PlistOptions.defaults()) throws(PlistError) -> PlistDocument {
        var p: usize = try PlistOpenStepParser.skipWsComments(data, from: 0)
        if p >= data.count { throw PlistError.unexpectedEof }
        var doc = PlistDocument(format: PlistFormat.openStep)
        defer(on_error) { doc.release() }
        let maxD: usize = (options.maxDepth as usize) <= 512 ? (options.maxDepth as usize) : 512
        var frames = Span<u32>.allocate(count: (maxD +% 2) *% 3)
        defer { frames.deallocate() }
        var depthBox = Span<usize>(stack: 1)
        var wantVal = Span<bool>(stack: 1)
        wantVal[0] = true
        p = try PlistOpenStepParser.probeRootStrings(data, from: p, options, &frames, &depthBox, &wantVal, &doc)
        var steps: usize = 0
        let maxSteps: usize = (options.maxNodes as usize) *% 4 +% 64
        while (wantVal[0] == true || depthBox[0] > 0) && steps < maxSteps limit maxSteps {
            steps +%= 1
            if wantVal[0] == true {
                wantVal[0] = false
                p = try PlistOpenStepParser.parseValueStep(data, from: p, maxD: maxD, options, &frames, &depthBox, &doc)
            } else {
                let prevD: usize = depthBox[0]
                p = try PlistOpenStepParser.stepContainerNext(data, from: p, options, &frames, &depthBox, &doc, &wantVal)
                if depthBox[0] < prevD { p = try PlistOpenStepParser.consumeDictSemi(data, from: p, frames, depth: depthBox[0]) }
            }
        }
        if wantVal[0] == true || depthBox[0] > 0 { throw PlistError.limitExceeded }
        doc
    }
}
