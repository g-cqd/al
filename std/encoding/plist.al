/// Read-only Safe macOS Property List (`XML plist` + `bplist00`) Parser (`al.std.encoding.plist`).
///
/// Parses Apple XML plists (`<plist><dict><key>...<string|integer|true|false|array|dict>`) and
/// validates/reads binary `bplist00` root dictionaries in pure zero-allocation `al` (zero `plutil`
/// subprocesses, fail-closed bounds checks on truncated/malformed input).
///
/// ```al
/// let xml: Span<u8> = b"<plist version=\"1.0\"><dict><key>Label</key><string>dev.al.demo</string></dict></plist>"
/// var val = Span<u8>(stack: 64)
/// let n: usize = Plist.findString(xml, key: b"Label", &val)
/// n == 11 && val[0] == 'd'
/// ```
proven mod al.std.encoding.plist

/// Value kind tag for a parsed `PlistEntry`.
pub struct PlistKind: Sendable {
    pub static var none: u32 spec { effects no_alloc, no_recursion; ensures result == 0 } { 0 }
    pub static var string: u32 spec { effects no_alloc, no_recursion; ensures result == 1 } { 1 }
    pub static var integer: u32 spec { effects no_alloc, no_recursion; ensures result == 2 } { 2 }
    pub static var boolTrue: u32 spec { effects no_alloc, no_recursion; ensures result == 3 } { 3 }
    pub static var boolFalse: u32 spec { effects no_alloc, no_recursion; ensures result == 4 } { 4 }
    pub static var array: u32 spec { effects no_alloc, no_recursion; ensures result == 5 } { 5 }
    pub static var dict: u32 spec { effects no_alloc, no_recursion; ensures result == 6 } { 6 }
    pub static var data: u32 spec { effects no_alloc, no_recursion; ensures result == 7 } { 7 }
    pub static var real: u32 spec { effects no_alloc, no_recursion; ensures result == 8 } { 8 }
    pub static var date: u32 spec { effects no_alloc, no_recursion; ensures result == 9 } { 9 }
}

/// Zero-copy span descriptor for one top-level `<dict>` key-value entry in a plist.
pub struct PlistEntry: Sendable {
    pub let keyOff: usize
    pub let keyLen: usize
    pub let valOff: usize
    pub let valLen: usize
    pub let kind: u32
}

/// Read-only XML & binary (`bplist00`) property list parser.
pub struct Plist: Sendable {
    private static fun isWs(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } { b == ' ' || b == '\t' || b == '\n' || b == '\r' }

    private static fun sliceEq(_ data: Span<u8>, off: usize, len: usize, _ pat: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if len != pat.count || off > data.count || len > data.count -% off { return false }
        for i in 0..len { if data[off +% i] != pat[i] { return false } }
        true
    }

    private static fun findSubstr(_ data: Span<u8>, from: usize, _ pat: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if pat.count == 0 || from > data.count || data.count -% from < pat.count { return data.count +% 1 }
        let lim: usize = data.count -% pat.count +% 1
        var i: usize = from
        while i < lim limit data.count {
            if Plist.sliceEq(data, off: i, len: pat.count, pat) { return i }
            i +%= 1
        }
        data.count +% 1
    }

    private static fun skipWsAndMeta(_ data: Span<u8>, from: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = from
        while p < data.count limit data.count {
            if Plist.isWs(data[p]) { p +%= 1
                continue }
            if Plist.sliceEq(data, off: p, len: 4, b"<!--") {
                let end: usize = Plist.findSubstr(data, from: p +% 4, b"-->")
                if end > data.count { return data.count +% 1 }
                p = end +% 3
                continue
            }
            if Plist.sliceEq(data, off: p, len: 2, b"<?") || Plist.sliceEq(data, off: p, len: 2, b"<!") {
                let close: Span<u8> = data[p +% 1] == '?' ? b"?>" : b">"
                let end: usize = Plist.findSubstr(data, from: p +% 2, close)
                if end > data.count { return data.count +% 1 }
                p = end +% close.count
                continue
            }
            break
        }
        p
    }

    private static fun readOpenTag(_ data: Span<u8>, from: usize, nameOff: inout Span<usize>, nameLen: inout Span<usize>, selfClose: inout Span<bool>) -> usize
    spec { effects no_alloc, no_recursion; requires nameOff.count >= 1 && nameLen.count >= 1 && selfClose.count >= 1 } {
        if from >= data.count || data[from] != '<' { return data.count +% 1 }
        let gt: usize = Plist.findSubstr(data, from: from +% 1, b">")
        if gt > data.count || gt <= from +% 1 { return data.count +% 1 }
        selfClose[0] = data[gt -% 1] == '/'
        let ns: usize = from +% 1
        let lim: usize = selfClose[0] ? (gt -% 1) : gt
        var ne: usize = ns
        while ne < lim && !Plist.isWs(data[ne]) limit data.count { ne +%= 1 }
        nameOff[0] = ns
        nameLen[0] = ne -% ns
        gt +% 1
    }

    private static fun skipNestedContainer(_ data: Span<u8>, from: usize, openTag: Span<u8>, closeTag: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var depth: u32 = 1
        var p: usize = from
        while p < data.count && depth > 0 limit data.count {
            if data[p] != '<' { p +%= 1
                continue }
            if Plist.sliceEq(data, off: p, len: closeTag.count, closeTag) {
                depth -%= 1
                p +%= closeTag.count
                continue
            }
            if Plist.sliceEq(data, off: p, len: openTag.count, openTag) {
                let gt: usize = Plist.findSubstr(data, from: p +% 1, b">")
                if gt > data.count { return data.count +% 1 }
                if data[gt -% 1] != '/' { depth +%= 1 }
                p = gt +% 1
                continue
            }
            p +%= 1
        }
        depth == 0 ? p : (data.count +% 1)
    }

    private static fun tagKind(_ data: Span<u8>, off: usize, len: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if Plist.sliceEq(data, off: off, len: len, b"string") { return PlistKind.string }
        if Plist.sliceEq(data, off: off, len: len, b"integer") { return PlistKind.integer }
        if Plist.sliceEq(data, off: off, len: len, b"true") { return PlistKind.boolTrue }
        if Plist.sliceEq(data, off: off, len: len, b"false") { return PlistKind.boolFalse }
        if Plist.sliceEq(data, off: off, len: len, b"array") { return PlistKind.array }
        if Plist.sliceEq(data, off: off, len: len, b"dict") { return PlistKind.dict }
        if Plist.sliceEq(data, off: off, len: len, b"data") { return PlistKind.data }
        if Plist.sliceEq(data, off: off, len: len, b"real") { return PlistKind.real }
        Plist.sliceEq(data, off: off, len: len, b"date") ? PlistKind.date : PlistKind.none
    }

    private static fun closeTagBytes(_ kind: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        if kind == PlistKind.string { return b"</string>" }
        if kind == PlistKind.integer { return b"</integer>" }
        if kind == PlistKind.data { return b"</data>" }
        kind == PlistKind.real ? b"</real>" : b"</date>"
    }

    private static fun finishValueBody(_ data: Span<u8>, afterOpen: usize, kind: u32, vLen: inout Span<usize>) -> usize
    spec { effects no_alloc, no_recursion; requires vLen.count >= 1 } {
        if kind == PlistKind.boolTrue || kind == PlistKind.boolFalse {
            let ct: Span<u8> = kind == PlistKind.boolTrue ? b"</true>" : b"</false>"
            let end: usize = Plist.findSubstr(data, from: afterOpen, ct)
            return end <= data.count ? (end +% ct.count) : (data.count +% 1)
        }
        if kind == PlistKind.array || kind == PlistKind.dict {
            let ot: Span<u8> = kind == PlistKind.array ? b"<array" : b"<dict"
            let ct: Span<u8> = kind == PlistKind.array ? b"</array>" : b"</dict>"
            let end: usize = Plist.skipNestedContainer(data, from: afterOpen, openTag: ot, closeTag: ct)
            if end > data.count || end < afterOpen +% ct.count { return data.count +% 1 }
            vLen[0] = end -% ct.count -% afterOpen
            return end
        }
        let ct: Span<u8> = Plist.closeTagBytes(kind)
        let end: usize = Plist.findSubstr(data, from: afterOpen, ct)
        if end > data.count { return data.count +% 1 }
        vLen[0] = end -% afterOpen
        end +% ct.count
    }

    private static fun parseValue(_ data: Span<u8>, from: usize, vOff: inout Span<usize>, vLen: inout Span<usize>, kindOut: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires vOff.count >= 1 && vLen.count >= 1 && kindOut.count >= 1 } {
        var nOff = Span<usize>(stack: 1)
        var nLen = Span<usize>(stack: 1)
        var sc = Span<bool>(stack: 1)
        let afterOpen: usize = Plist.readOpenTag(data, from: from, &nOff, &nLen, &sc)
        if afterOpen > data.count { return data.count +% 1 }
        let kind: u32 = Plist.tagKind(data, off: nOff[0], len: nLen[0])
        if kind == PlistKind.none { return data.count +% 1 }
        kindOut[0] = kind
        vOff[0] = afterOpen
        vLen[0] = 0
        sc[0] ? afterOpen : Plist.finishValueBody(data, afterOpen: afterOpen, kind: kind, &vLen)
    }

    /// Returns `true` iff `data` has a valid XML `<plist>...</plist>` wrapper.
    pub static fun isXmlPlist(_ data: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        let open: usize = Plist.findSubstr(data, from: 0, b"<plist")
        open <= data.count && Plist.findSubstr(data, from: open +% 6, b"</plist>") <= data.count
    }

    private static fun parseDictBody(_ data: Span<u8>, start: usize, entries: inout Span<PlistEntry>, okOut: inout Span<bool>) -> usize
    spec { effects no_alloc, no_recursion; requires okOut.count >= 1 } {
        var p: usize = start
        var count: usize = 0
        var vOff = Span<usize>(stack: 1)
        var vLen = Span<usize>(stack: 1)
        var vKind = Span<u32>(stack: 1)
        while p < data.count limit data.count {
            p = Plist.skipWsAndMeta(data, from: p)
            if p > data.count { return 0 }
            if Plist.sliceEq(data, off: p, len: 7, b"</dict>") {
                let tail: usize = Plist.skipWsAndMeta(data, from: p +% 7)
                if tail <= data.count && Plist.sliceEq(data, off: tail, len: 8, b"</plist>") {
                    okOut[0] = true
                    return count
                }
                return 0
            }
            if !Plist.sliceEq(data, off: p, len: 5, b"<key>") { return 0 }
            let kStart: usize = p +% 5
            let kEnd: usize = Plist.findSubstr(data, from: kStart, b"</key>")
            if kEnd > data.count { return 0 }
            let valStart: usize = Plist.skipWsAndMeta(data, from: kEnd +% 6)
            if valStart > data.count { return 0 }
            p = Plist.parseValue(data, from: valStart, &vOff, &vLen, &vKind)
            if p > data.count { return 0 }
            if count < entries.count {
                entries[count] = PlistEntry(keyOff: kStart, keyLen: kEnd -% kStart, valOff: vOff[0], valLen: vLen[0], kind: vKind[0])
                count +%= 1
            }
        }
        0
    }

    /// Parses top-level `<dict>` entries from an Apple XML plist into `entries` (`okOut[0] = true` on valid XML).
    pub static fun parseXml(_ data: Span<u8>, entries: inout Span<PlistEntry>, okOut: inout Span<bool>) -> usize
    spec { effects no_alloc, no_recursion; requires okOut.count >= 1 } {
        okOut[0] = false
        let plistPos: usize = Plist.findSubstr(data, from: 0, b"<plist")
        if plistPos > data.count { return 0 }
        let plistGt: usize = Plist.findSubstr(data, from: plistPos +% 6, b">")
        if plistGt > data.count { return 0 }
        let dictStart: usize = Plist.skipWsAndMeta(data, from: plistGt +% 1)
        if dictStart > data.count { return 0 }
        if Plist.sliceEq(data, off: dictStart, len: 7, b"<dict/>") {
            okOut[0] = Plist.findSubstr(data, from: dictStart +% 7, b"</plist>") <= data.count
            return 0
        }
        if !Plist.sliceEq(data, off: dictStart, len: 6, b"<dict>") { return 0 }
        Plist.parseDictBody(data, start: dictStart +% 6, &entries, &okOut)
    }

    private static fun decodeXmlEntity(_ data: Span<u8>, at: usize, lim: usize, outByte: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires outByte.count >= 1 } {
        let rem: usize = lim -% at
        if rem >= 5 && Plist.sliceEq(data, off: at, len: 5, b"&amp;") { outByte[0] = '&'
            return 5 }
        if rem >= 4 && Plist.sliceEq(data, off: at, len: 4, b"&lt;") { outByte[0] = '<'
            return 4 }
        if rem >= 4 && Plist.sliceEq(data, off: at, len: 4, b"&gt;") { outByte[0] = '>'
            return 4 }
        if rem >= 6 && Plist.sliceEq(data, off: at, len: 6, b"&quot;") { outByte[0] = '"'
            return 6 }
        if rem >= 6 && Plist.sliceEq(data, off: at, len: 6, b"&apos;") { outByte[0] = '\''
            return 6 }
        outByte[0] = data[at]
        1
    }

    /// Decodes XML entity escapes in `data[off..off+len]` into `out`, returning written byte length.
    pub static fun decodeXmlText(_ data: Span<u8>, off: usize, len: usize, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if off > data.count || len > data.count -% off { return 0 }
        let lim: usize = off +% len
        var p: usize = off
        var w: usize = 0
        var dec = Span<u8>(stack: 1)
        while p < lim && w < out.count limit len {
            if data[p] == '&' { p +%= Plist.decodeXmlEntity(data, at: p, lim: lim, &dec)
                out[w] = dec[0] } else { out[w] = data[p]
                p +%= 1 }
            w +%= 1
        }
        w
    }

    private static fun readBeU64(_ data: Span<u8>, off: usize, width: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        if width == 0 || width > 8 || off > data.count || width > data.count -% off { return 0 }
        var v: u64 = 0
        for i in 0..width { v = (v << 8) | (data[off +% i] as u64) }
        v
    }

    /// Returns `true` iff `data` has a valid `bplist00` header and bounds-consistent 32-byte trailer.
    pub static fun isBinaryPlist(_ data: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if data.count < 40 || !Plist.sliceEq(data, off: 0, len: 8, b"bplist00") { return false }
        let tr: usize = data.count -% 32
        let offSize = data[tr +% 6] as usize
        let refSize = data[tr +% 7] as usize
        if offSize == 0 || offSize > 8 || refSize == 0 || refSize > 8 { return false }
        let numObj: u64 = Plist.readBeU64(data, off: tr +% 8, width: 8)
        let topObj: u64 = Plist.readBeU64(data, off: tr +% 16, width: 8)
        let offTbl: u64 = Plist.readBeU64(data, off: tr +% 24, width: 8)
        if numObj == 0 || topObj >= numObj || offTbl < 8 || offTbl > (tr as u64) { return false }
        numObj <= (((tr as u64) -% offTbl) / (offSize as u64))
    }

    private static fun bplistObjectOffset(_ data: Span<u8>, objRef: u64) -> usize
    spec { effects no_alloc, no_recursion } {
        let tr: usize = data.count -% 32
        let offSize = data[tr +% 6] as usize
        let numObj: u64 = Plist.readBeU64(data, off: tr +% 8, width: 8)
        let offTbl = Plist.readBeU64(data, off: tr +% 24, width: 8) as usize
        if objRef >= numObj { return data.count +% 1 }
        let objOff = Plist.readBeU64(data, off: offTbl +% ((objRef as usize) *% offSize), width: offSize) as usize
        objOff >= 8 && objOff < offTbl ? objOff : (data.count +% 1)
    }

    private static fun bplistAsciiSpan(_ data: Span<u8>, objOff: usize, outOff: inout Span<usize>, outLen: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires outOff.count >= 1 && outLen.count >= 1 } {
        if objOff >= data.count || (data[objOff] & 0xF0) != 0x50 { return false }
        let lo: u8 = data[objOff] & 0x0F
        if lo < 15 {
            let len = lo as usize
            if objOff +% 1 +% len > data.count { return false }
            outOff[0] = objOff +% 1
            outLen[0] = len
            return true
        }
        if objOff +% 2 >= data.count || (data[objOff +% 1] & 0xF0) != 0x10 { return false }
        let one: usize = 1
        let cntW = one << ((data[objOff +% 1] & 0x07) as usize)
        if cntW > 8 || objOff +% 2 +% cntW > data.count { return false }
        let len = Plist.readBeU64(data, off: objOff +% 2, width: cntW) as usize
        let sOff: usize = objOff +% 2 +% cntW
        if sOff > data.count || len > data.count -% sOff { return false }
        outOff[0] = sOff
        outLen[0] = len
        true
    }

    private static fun findBinaryValueOff(_ data: Span<u8>, key: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if !Plist.isBinaryPlist(data) { return data.count +% 1 }
        let tr: usize = data.count -% 32
        let refSize = data[tr +% 7] as usize
        let dictOff: usize = Plist.bplistObjectOffset(data, objRef: Plist.readBeU64(data, off: tr +% 16, width: 8))
        if dictOff >= data.count || (data[dictOff] & 0xF0) != 0xD0 || (data[dictOff] & 0x0F) == 15 { return data.count +% 1 }
        let cnt = (data[dictOff] & 0x0F) as usize
        let keysStart: usize = dictOff +% 1
        let valsStart: usize = keysStart +% (cnt *% refSize)
        if valsStart +% (cnt *% refSize) > data.count { return data.count +% 1 }
        var kOff = Span<usize>(stack: 1)
        var kLen = Span<usize>(stack: 1)
        for i in 0..cnt {
            let ko: usize = Plist.bplistObjectOffset(data, objRef: Plist.readBeU64(data, off: keysStart +% (i *% refSize), width: refSize))
            if Plist.bplistAsciiSpan(data, objOff: ko, &kOff, &kLen) && Plist.sliceEq(data, off: kOff[0], len: kLen[0], key) {
                return Plist.bplistObjectOffset(data, objRef: Plist.readBeU64(data, off: valsStart +% (i *% refSize), width: refSize))
            }
        }
        data.count +% 1
    }

    /// Looks up a string value by `key` in either an XML plist or binary `bplist00` root dictionary.
    pub static fun findString(_ data: Span<u8>, key: Span<u8>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if Plist.isBinaryPlist(data) {
            let vo: usize = Plist.findBinaryValueOff(data, key: key)
            var sOff = Span<usize>(stack: 1)
            var sLen = Span<usize>(stack: 1)
            if !Plist.bplistAsciiSpan(data, objOff: vo, &sOff, &sLen) { return 0 }
            let take: usize = sLen[0] <= out.count ? sLen[0] : out.count
            for i in 0..take { out[i] = data[sOff[0] +% i] }
            return take
        }
        var entries = Span<PlistEntry>(stack: 64)
        var ok = Span<bool>(stack: 1)
        let n: usize = Plist.parseXml(data, &entries, &ok)
        if !ok[0] { return 0 }
        for i in 0..n {
            let e: PlistEntry = entries[i]
            if e.kind == PlistKind.string && Plist.sliceEq(data, off: e.keyOff, len: e.keyLen, key) {
                return Plist.decodeXmlText(data, off: e.valOff, len: e.valLen, &out)
            }
        }
        0
    }

    private static fun parseDecimal(_ data: Span<u8>, off: usize, len: usize, okOut: inout Span<bool>) -> i64
    spec { effects no_alloc, no_recursion; requires okOut.count >= 1 } {
        if len == 0 || off > data.count || len > data.count -% off { return 0 }
        var p: usize = off
        let lim: usize = off +% len
        while p < lim && Plist.isWs(data[p]) limit len { p +%= 1 }
        if p >= lim { return 0 }
        let neg: bool = data[p] == '-'
        if neg || data[p] == '+' { p +%= 1 }
        var acc: u64 = 0
        var digits: usize = 0
        while p < lim && data[p] >= '0' && data[p] <= '9' limit len {
            acc = acc *% 10 +% ((data[p] -% '0') as u64)
            digits +%= 1
            p +%= 1
        }
        if digits == 0 { return 0 }
        okOut[0] = true
        neg ? (0 -% (acc as i64)) : (acc as i64)
    }

    /// Looks up a signed integer value by `key` in an XML or binary `bplist00` plist (`okOut[0] = true` on match).
    pub static fun findInt(_ data: Span<u8>, key: Span<u8>, okOut: inout Span<bool>) -> i64
    spec { effects no_alloc, no_recursion; requires okOut.count >= 1 } {
        okOut[0] = false
        if Plist.isBinaryPlist(data) {
            let vo: usize = Plist.findBinaryValueOff(data, key: key)
            if vo >= data.count || (data[vo] & 0xF0) != 0x10 { return 0 }
            let one: usize = 1
            let w = one << ((data[vo] & 0x07) as usize)
            if w > 8 || vo +% 1 +% w > data.count { return 0 }
            okOut[0] = true
            return Plist.readBeU64(data, off: vo +% 1, width: w) as i64
        }
        var entries = Span<PlistEntry>(stack: 64)
        var ok = Span<bool>(stack: 1)
        let n: usize = Plist.parseXml(data, &entries, &ok)
        if !ok[0] { return 0 }
        for i in 0..n {
            let e: PlistEntry = entries[i]
            if e.kind == PlistKind.integer && Plist.sliceEq(data, off: e.keyOff, len: e.keyLen, key) {
                return Plist.parseDecimal(data, off: e.valOff, len: e.valLen, &okOut)
            }
        }
        0
    }

    /// Looks up a boolean (`<true/>`/`<false/>` or binary `0x08`/`0x09`) by `key` (`okOut[0] = true` on match).
    pub static fun findBool(_ data: Span<u8>, key: Span<u8>, okOut: inout Span<bool>) -> bool
    spec { effects no_alloc, no_recursion; requires okOut.count >= 1 } {
        okOut[0] = false
        if Plist.isBinaryPlist(data) {
            let vo: usize = Plist.findBinaryValueOff(data, key: key)
            if vo >= data.count || (data[vo] != 0x08 && data[vo] != 0x09) { return false }
            okOut[0] = true
            return data[vo] == 0x09
        }
        var entries = Span<PlistEntry>(stack: 64)
        var ok = Span<bool>(stack: 1)
        let n: usize = Plist.parseXml(data, &entries, &ok)
        if !ok[0] { return false }
        for i in 0..n {
            let e: PlistEntry = entries[i]
            if (e.kind == PlistKind.boolTrue || e.kind == PlistKind.boolFalse)
                && Plist.sliceEq(data, off: e.keyOff, len: e.keyLen, key) {
                okOut[0] = true
                return e.kind == PlistKind.boolTrue
            }
        }
        false
    }

    /// Extracts `<string>` items from an XML `<array>` value for `key` into `(outOffs, outLens)`.
    pub static fun arrayStrings(_ data: Span<u8>, key: Span<u8>, outOffs: inout Span<usize>, outLens: inout Span<usize>) -> usize
    spec { effects no_alloc, no_recursion } {
        var entries = Span<PlistEntry>(stack: 64)
        var ok = Span<bool>(stack: 1)
        let n: usize = Plist.parseXml(data, &entries, &ok)
        if !ok[0] { return 0 }
        for i in 0..n {
            let e: PlistEntry = entries[i]
            if e.kind == PlistKind.array && Plist.sliceEq(data, off: e.keyOff, len: e.keyLen, key) {
                var p: usize = e.valOff
                let lim: usize = p +% e.valLen
                var cnt: usize = 0
                while p < lim limit e.valLen {
                    let sOpen: usize = Plist.findSubstr(data, from: p, b"<string>")
                    if sOpen >= lim { break }
                    let sEnd: usize = Plist.findSubstr(data, from: sOpen +% 8, b"</string>")
                    if sEnd >= lim { break }
                    if cnt < outOffs.count && cnt < outLens.count {
                        outOffs[cnt] = sOpen +% 8
                        outLens[cnt] = sEnd -% (sOpen +% 8)
                        cnt +%= 1
                    }
                    p = sEnd +% 9
                }
                return cnt
            }
        }
        0
    }
}
