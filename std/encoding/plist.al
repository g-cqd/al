/// Apple Property List Facade (`al.std.encoding.plist` — backed by `al.std.encoding.plist.mod`).
///
/// Re-exports the full `BSOTA-49` modular XML 1.0 + binary `bplist00` + OpenStep/ASCII codec
/// (`PlistCodec`, `PlistDocument`, `PlistKind`, `PlistError`, `PlistOptions`, `PlistFormat`) while
/// preserving 100% source compatibility with the fast read-only `Plist.*` lookup API.
///
/// ```al
/// let xml: Span<u8> = b"<plist version=\"1.0\"><dict><key>Label</key><string>dev.al.demo</string></dict></plist>"
/// var val = Span<u8>(stack: 64)
/// let n: usize = Plist.findString(xml, key: b"Label", &val)
/// n == 11 && val[0] == 'd'
/// ```
proven mod al.std.encoding.plist

use al.std.encoding.plist.bplist_parser
use al.std.encoding.plist.bplist_writer
use al.std.encoding.plist.document
use al.std.encoding.plist.mod
use al.std.encoding.plist.openstep_parser
use al.std.encoding.plist.openstep_writer
use al.std.encoding.plist.xml_parser
use al.std.encoding.plist.xml_writer
use al.std.text.string
use al.std.text.text_stream

/// Zero-copy span descriptor for one top-level `<dict>` key-value entry in an XML plist (`TextOutputStreamable`, `Sendable`).
pub struct PlistEntry: TextOutputStreamable, Sendable {
    pub let keyOff: usize
    pub let keyLen: usize
    pub let valOff: usize
    pub let valLen: usize
    pub let kind: u32

    /// `TextOutputStreamable`: formats `"PlistEntry(key=<off>+<len>, val=<off>+<len>, kind=<k>)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var b0 = Span<u8>(stack: 16)
        var b1 = Span<u8>(stack: 16)
        var b2 = Span<u8>(stack: 16)
        var b3 = Span<u8>(stack: 16)
        var bk = Span<u8>(stack: 16)
        let n0: usize = TextFormatBuf.formatU64(self.keyOff as u64, into: &b0)
        let n1: usize = TextFormatBuf.formatU64(self.keyLen as u64, into: &b1)
        let n2: usize = TextFormatBuf.formatU64(self.valOff as u64, into: &b2)
        let n3: usize = TextFormatBuf.formatU64(self.valLen as u64, into: &b3)
        let nk: usize = TextFormatBuf.formatU64(self.kind as u64, into: &bk)
        out.write(text: b"PlistEntry(key=") && out.write(text: b0[0..n0]) && out.write(text: b"+") && out.write(text: b1[0..n1])
            && out.write(text: b", val=") && out.write(text: b2[0..n2]) && out.write(text: b"+") && out.write(text: b3[0..n3])
            && out.write(text: b", kind=") && out.write(text: bk[0..nk]) && out.write(text: b")")
    }

    /// Formats this plist entry descriptor into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// Compact diagnostic summary of a parsed Apple Property List (`TextOutputStreamable`, `Equatable`, `Sendable`, `0`-alloc).
pub struct PlistSummary: Equatable, TextOutputStreamable, Sendable {
    /// Detected wire format (`PlistFormat.xml`, `.binary`, `.openStep`, `.unknown`).
    pub let format: u8
    /// Total parsed AST nodes (`0` if invalid/empty).
    pub let nodeCount: usize
    /// Root node kind (`PlistKind.*`).
    pub let rootKind: u32

    private static fun formatName(_ fmt: u8) -> Span<u8> spec { effects no_alloc, no_recursion } {
        switch fmt {
            case 1 { b"xml" }
            case 2 { b"binary" }
            case 3 { b"openStep" }
            default { b"unknown" }
        }
    }

    private static fun kindName(_ k: u32) -> Span<u8> spec { effects no_alloc, no_recursion } {
        switch k {
            case 1 { b"string" }
            case 2 { b"int" }
            case 3, 4 { b"bool" }
            case 5 { b"array" }
            case 6 { b"dict" }
            case 7 { b"data" }
            case 8 { b"real" }
            case 9 { b"date" }
            case 10 { b"null" }
            case 11 { b"uint" }
            case 12 { b"uid" }
            case 13 { b"set" }
            default { b"none" }
        }
    }

    /// `TextOutputStreamable`: formats `"Plist(format=<fmt>, nodes=<n>, root=<kind>)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var nb = Span<u8>(stack: 24)
        let nn: usize = TextFormatBuf.formatU64(self.nodeCount as u64, into: &nb)
        out.write(text: b"Plist(format=") && out.write(text: PlistSummary.formatName(self.format))
            && out.write(text: b", nodes=") && out.write(text: nb[0..nn])
            && out.write(text: b", root=") && out.write(text: PlistSummary.kindName(self.rootKind))
            && out.write(text: b")")
    }

    /// Formats this plist summary into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// Unified Apple Property List facade (full `PlistDocument` read/mutate/write + one-shot lookups).
pub struct Plist: Sendable {
    /// Returns `true` iff `data` has a valid XML `<plist>...</plist>` wrapper.
    pub static fun isXmlPlist(_ data: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } { PlistXmlParser.isXmlPlist(data) }

    /// Returns `true` iff `data` has a valid `bplist00` header and bounds-consistent 32-byte trailer.
    pub static fun isBinaryPlist(_ data: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } { PlistBinaryParser.isBinaryPlist(data) }

    /// Detects the wire format of `data` (`PlistFormat.xml`, `.binary`, `.openStep`, or `.unknown`).
    pub static fun detectFormat(_ data: Span<u8>) -> u8
    spec { effects no_alloc, no_recursion } { PlistCodec.detectFormat(data) }

    /// Auto-detects and parses XML 1.0, binary `bplist00`, or OpenStep ASCII into a `linear` `PlistDocument`.
    pub static fun parse(_ data: Span<u8>, options: PlistOptions = PlistOptions.defaults()) throws(PlistError) -> PlistDocument {
        try PlistCodec.parse(data, options: options)
    }

    /// Serializes `doc` into canonical Apple XML 1.0 plist bytes.
    pub static fun toXml(_ doc: PlistDocument, pretty: bool = true) -> String { PlistCodec.toXml(doc, pretty: pretty) }

    /// Serializes `doc` into canonical deduplicated Apple `bplist00` bytes.
    pub static fun toBinary(_ doc: PlistDocument) -> String
    spec { effects io.rng } { PlistCodec.toBinary(doc) }

    /// Serializes `doc` into canonical OpenStep / ASCII plist bytes.
    pub static fun toOpenStep(_ doc: PlistDocument, pretty: bool = true) -> String { PlistCodec.toOpenStep(doc, pretty: pretty) }

    /// Parses top-level `<dict>` entries from an Apple XML plist into `entries` (`okOut[0] = true` on valid XML).
    pub static fun parseXml(_ data: Span<u8>, entries: inout Span<PlistEntry>, okOut: inout Span<bool>) -> usize
    spec { requires okOut.count >= 1 } {
        okOut[0] = false
        do {
            var doc: PlistDocument = try PlistXmlParser.parse(data, options: PlistOptions.defaults())
            defer { doc.release() }
            if doc.nodeKind(doc.root) != PlistKind.dict { return 0 }
            let n: usize = doc.dictCount(doc.root)
            let cap: usize = n <= entries.count ? n : entries.count
            if cap > 0 {
                var ks = Span<u32>.allocate(count: n)
                var vs = Span<u32>.allocate(count: n)
                defer { ks.deallocate()
                    vs.deallocate() }
                let got: usize = doc.collectDictEntries(doc.root, &ks, &vs)
                let lim: usize = got <= entries.count ? got : entries.count
                for i in 0..lim {
                    let kn: PlistNode = doc.nodeAt(ks[i])
                    let vn: PlistNode = doc.nodeAt(vs[i])
                    entries[i] = PlistEntry(
                        keyOff: kn.payload as usize, keyLen: kn.count as usize,
                        valOff: vn.payload as usize, valLen: vn.count as usize, kind: vn.kind as u32
                    )
                }
            }
            okOut[0] = true
            return cap
        } catch _ {
            return 0
        }
    }

    /// Looks up a string value by `key` in XML, binary `bplist00`, or OpenStep root dictionary.
    pub static fun findString(_ data: Span<u8>, key: Span<u8>, out: inout Span<u8>) -> usize {
        do {
            var doc: PlistDocument = try PlistCodec.parse(data, options: PlistOptions.defaults())
            defer { doc.release() }
            return doc.getString(doc.root, key: key, &out)
        } catch _ {
            return 0
        }
    }

    /// Looks up a signed integer value by `key` in XML or binary `bplist00` (`okOut[0] = true` on match).
    pub static fun findInt(_ data: Span<u8>, key: Span<u8>, okOut: inout Span<bool>) -> i64
    spec { requires okOut.count >= 1 } {
        okOut[0] = false
        do {
            var doc: PlistDocument = try PlistCodec.parse(data, options: PlistOptions.defaults())
            defer { doc.release() }
            return doc.getInt(doc.root, key: key, &okOut)
        } catch _ {
            return 0
        }
    }

    /// Looks up a boolean value by `key` in XML or binary `bplist00` (`okOut[0] = true` on match).
    pub static fun findBool(_ data: Span<u8>, key: Span<u8>, okOut: inout Span<bool>) -> bool
    spec { requires okOut.count >= 1 } {
        okOut[0] = false
        do {
            var doc: PlistDocument = try PlistCodec.parse(data, options: PlistOptions.defaults())
            defer { doc.release() }
            return doc.getBool(doc.root, key: key, &okOut)
        } catch _ {
            return false
        }
    }

    /// Extracts `<string>` items from an XML `<array>` value for `key` into `(outOffs, outLens)` (byte spans in `data`).
    pub static fun arrayStrings(_ data: Span<u8>, key: Span<u8>, outOffs: inout Span<usize>, outLens: inout Span<usize>) -> usize {
        do {
            var doc: PlistDocument = try PlistCodec.parse(data, options: PlistOptions.defaults())
            defer { doc.release() }
            let arrId: u32 = doc.lookup(doc.root, key: key)
            if doc.nodeKind(arrId) != PlistKind.array { return 0 }
            let cnt: usize = doc.arrayCount(arrId)
            var w: usize = 0
            for i in 0..cnt {
                if w >= outOffs.count || w >= outLens.count { break }
                let cid: u32 = doc.arrayItemAt(arrId, index: i)
                if doc.nodeKind(cid) == PlistKind.string {
                    let cn: PlistNode = doc.nodeAt(cid)
                    outOffs[w] = cn.payload as usize
                    outLens[w] = cn.count as usize
                    w +%= 1
                }
            }
            return w
        } catch _ {
            return 0
        }
    }

    /// Builds a `TextOutputStreamable` `PlistSummary` from an existing `PlistDocument`.
    pub static fun summarizeDocument(_ doc: PlistDocument, format: u8 = PlistFormat.unknown) -> PlistSummary
    spec { effects no_alloc, no_recursion } {
        let rk: u32 = doc.root != PlistDocument.noNode ? doc.nodeKind(doc.root) : PlistKind.none
        PlistSummary(format: format, nodeCount: doc.nodeCount, rootKind: rk)
    }

    /// Auto-detects format & parses `data` into a compact `PlistSummary` (releases temp doc -> `0` leaks).
    pub static fun summarize(_ data: Span<u8>) -> PlistSummary {
        let fmt: u8 = PlistCodec.detectFormat(data)
        do {
            var doc: PlistDocument = try PlistCodec.parse(data, options: PlistOptions.defaults())
            defer { doc.release() }
            return Plist.summarizeDocument(doc, format: fmt)
        } catch _ {
            return PlistSummary(format: fmt, nodeCount: 0, rootKind: PlistKind.none)
        }
    }

    /// Streams canonical Apple XML 1.0 plist bytes straight into any `TextOutputStream`.
    pub static fun writeXml(to out: inout some TextOutputStream, _ doc: PlistDocument, pretty: bool = true) -> bool {
        var encoded: String = PlistXmlWriter.encode(doc, pretty: pretty)
        defer { encoded.release() }
        !encoded.isEmpty && out.write(text: encoded.utf8)
    }

    /// Streams canonical OpenStep / ASCII plist bytes straight into any `TextOutputStream`.
    pub static fun writeOpenStep(to out: inout some TextOutputStream, _ doc: PlistDocument, pretty: bool = true) -> bool {
        var encoded: String = PlistOpenStepWriter.encode(doc, pretty: pretty)
        defer { encoded.release() }
        !encoded.isEmpty && out.write(text: encoded.utf8)
    }
}
