/// Modular Apple Property List Package (`al.std.encoding.plist.mod` — `BSOTA-49`).
///
/// Auto-detects, parses, mutates, and serializes Apple XML 1.0, binary `bplist00`, and OpenStep
/// ASCII property lists with zero-leak RAII `PlistDocument`, strict UTF-16BE surrogate validation,
/// `NSKeyedArchiver` `UID` support, iterative DAG-bomb/cycle defenses, and `CWE-436` last-wins keys.
///
/// ```al
/// var doc: PlistDocument = try PlistCodec.parse(b"<plist version=\"1.0\"><dict><key>k</key><integer>7</integer></dict></plist>")
/// defer { doc.release() }
/// var ok = Span<bool>(stack: 1)
/// doc.getInt(doc.root, key: b"k", &ok) == 7 && ok[0] == true
/// ```
proven mod al.std.encoding.plist.mod

use al.std.encoding.plist.bplist_parser
use al.std.encoding.plist.bplist_writer
use al.std.encoding.plist.document
use al.std.encoding.plist.openstep_parser
use al.std.encoding.plist.openstep_writer
use al.std.encoding.plist.xml_parser
use al.std.encoding.plist.xml_writer
use al.std.text.string

/// Unified auto-detecting Apple Property List codec (XML 1.0 + binary `bplist00` + OpenStep/ASCII).
pub struct PlistCodec: Sendable {
    private static fun hasBplistMagic(_ data: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        let m: Span<u8> = b"bplist00"
        if data.count < 8 { return false }
        for i in 0..8 { if data[i] != m[i] { return false } }
        true
    }

    private static fun isWs(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } { b == ' ' || b == '\t' || b == '\n' || b == '\r' }

    private static fun skipBomAndWs(_ data: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = (data.count >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF) ? 3 : 0
        while p < data.count && PlistCodec.isWs(data[p]) limit data.count { p +%= 1 }
        p
    }

    /// Detects the wire format of `data` (`PlistFormat.binary`, `.xml`, `.openStep`, or `.unknown`).
    pub static fun detectFormat(_ data: Span<u8>) -> u8
    spec { effects no_alloc, no_recursion } {
        if PlistCodec.hasBplistMagic(data) { return PlistFormat.binary }
        let p: usize = PlistCodec.skipBomAndWs(data)
        if p >= data.count { return PlistFormat.unknown }
        if data[p] == '<' && p +% 1 < data.count {
            let nxt: u8 = data[p +% 1]
            if nxt == '?' || nxt == '!' || nxt == 'p' { return PlistFormat.xml }
        }
        PlistFormat.openStep
    }

    /// Auto-detects format and parses `data` into a `linear` `PlistDocument`.
    pub static fun parse(_ data: Span<u8>, options: PlistOptions = PlistOptions.defaults()) throws(PlistError) -> PlistDocument {
        let fmt: u8 = PlistCodec.detectFormat(data)
        if fmt == PlistFormat.binary { return try PlistBinaryParser.parse(data, options: options) }
        if fmt == PlistFormat.xml { return try PlistXmlParser.parse(data, options: options) }
        if fmt == PlistFormat.openStep { return try PlistOpenStepParser.parse(data, options: options) }
        throw PlistError.invalidFormat
    }

    /// Parses an Apple XML 1.0 plist explicitly.
    pub static fun parseXml(_ data: Span<u8>, options: PlistOptions = PlistOptions.defaults()) throws(PlistError) -> PlistDocument {
        try PlistXmlParser.parse(data, options: options)
    }

    /// Parses a binary `bplist00` plist explicitly.
    pub static fun parseBinary(_ data: Span<u8>, options: PlistOptions = PlistOptions.defaults()) throws(PlistError) -> PlistDocument {
        try PlistBinaryParser.parse(data, options: options)
    }

    /// Parses an OpenStep / ASCII plist explicitly.
    pub static fun parseOpenStep(_ data: Span<u8>, options: PlistOptions = PlistOptions.defaults()) throws(PlistError) -> PlistDocument {
        try PlistOpenStepParser.parse(data, options: options)
    }

    /// Serializes `doc` to canonical Apple XML 1.0 plist bytes.
    pub static fun toXml(_ doc: PlistDocument, pretty: bool = true) -> String { PlistXmlWriter.encode(doc, pretty: pretty) }

    /// Serializes `doc` to canonical deduplicated Apple `bplist00` bytes.
    pub static fun toBinary(_ doc: PlistDocument) -> String
    spec { effects io.rng } { PlistBinaryWriter.encode(doc) }

    /// Serializes `doc` to canonical OpenStep / ASCII plist bytes.
    pub static fun toOpenStep(_ doc: PlistDocument, pretty: bool = true) -> String { PlistOpenStepWriter.encode(doc, pretty: pretty) }
}
