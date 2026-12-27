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

/// Zero-copy span descriptor for one top-level `<dict>` key-value entry in an XML plist.
pub struct PlistEntry: Sendable {
    pub let keyOff: usize
    pub let keyLen: usize
    pub let valOff: usize
    pub let valLen: usize
    pub let kind: u32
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
}
