/// Wave 83 (`t1062` / `BSOTA-56 W83-B`): `TextOutputStream` & Buffer-Free Ergonomics for
/// `SpanPatch` (`std/encoding/span_patch.al`), `PlistXmlWriter` (`std/encoding/plist/xml_writer.al`),
/// and `PlistOpenStepWriter` (`std/encoding/plist/openstep_writer.al`) (`proven mod`, `0` leaks).
proven mod compiler.tests.t_bsota56_plist_patch_stream

use al.std.encoding.plist.document
use al.std.encoding.plist.openstep_writer
use al.std.encoding.plist.xml_writer
use al.std.encoding.span_patch
use al.std.text.string
use al.std.text.text_stream

private fun buildSamplePlist() -> PlistDocument {
    var doc: PlistDocument = PlistDocument.emptyDict()
    let r: u32 = doc.root
    let _k1: bool = doc.setString(r, key: b"Label", value: b"dev.al.keystone")
    let _k2: bool = doc.setBool(r, key: b"RunAtLoad", value: true)
    let _k3: bool = doc.setInt(r, key: b"Port", value: 8443)
    let _k4: bool = doc.setData(r, key: b"Token", value: b"al!")
    doc
}

suite "BSOTA-56 W83-B — SpanPatch, PlistXmlWriter & PlistOpenStepWriter TextOutputStream Parity" {
    test "SpanPatch.writeApplied (TextSpanSink 0-alloc + String) & applyString preserve comments and reject overlaps" {
        let src: Span<u8> = b"# Header comment\n[package]\nname = \"demo\"\nversion = \"0.1.0\" # keep!\n"
        let want: Span<u8> = b"# Header comment\n[package]\nname = \"keystone\"\nversion = \"0.83.0\" # keep!\n"

        var patch = SpanPatch()
        defer { patch.release() }
        expect(patch.addReplace(start: 52, end: 57, replacement: b"0.83.0"))
        expect(patch.addReplace(start: 35, end: 39, replacement: b"keystone"))

        // 1. Zero-alloc TextSpanSink streaming
        var sb = Span<u8>(stack: 128)
        var sink = TextSpanSink(buffer: sb)
        expect(patch.writeApplied(to: &sink, src) && sink.written == want)

        // 2. String TextOutputStream streaming
        var strSink = String(capacity: 128)
        defer { strSink.release() }
        expect(patch.writeApplied(to: &strSink, src) && strSink.utf8 == want)

        // 3. Buffer-free applyString returning String?
        if let applied = patch.applyString(src) {
            expect(applied.utf8 == want)
            applied.release()
        } else { expect(false) }

        // 4. Overlapping & OOB patches fail closed leaving sink untouched & returning nil
        var bad = SpanPatch()
        defer { bad.release() }
        let _a: bool = bad.addReplace(start: 5, end: 15, replacement: b"X")
        let _b: bool = bad.addReplace(start: 10, end: 20, replacement: b"Y")
        var untouchedBuf = Span<u8>(stack: 64)
        var untouched = TextSpanSink(buffer: untouchedBuf)
        expect(!bad.writeApplied(to: &untouched, src) && untouched.count == 0)
        expect(bad.applyString(src) == nil)
    }

    test "PlistXmlWriter.write(to:) (TextSpanSink + String) & toString match PlistXmlWriter.encode byte-for-byte" {
        var doc: PlistDocument = buildSamplePlist()
        defer { doc.release() }

        var refXml: String = PlistXmlWriter.encode(doc, pretty: true)
        defer { refXml.release() }
        expect(refXml.count > 180)

        var sb = Span<u8>(stack: 1024)
        var sink = TextSpanSink(buffer: sb)
        expect(PlistXmlWriter.write(to: &sink, doc, pretty: true) && sink.written == refXml.utf8)

        var strOut = String(capacity: 512)
        defer { strOut.release() }
        expect(PlistXmlWriter.write(to: &strOut, doc, pretty: true) && strOut.utf8 == refXml.utf8)

        if let sOpt = PlistXmlWriter.toString(doc, pretty: true) {
            expect(sOpt.utf8 == refXml.utf8)
            sOpt.release()
        } else { expect(false) }

        // Empty/unrooted document fails closed cleanly
        var emptyDoc = PlistDocument()
        defer { emptyDoc.release() }
        var emptyBuf = Span<u8>(stack: 32)
        var emptySink = TextSpanSink(buffer: emptyBuf)
        expect(!PlistXmlWriter.write(to: &emptySink, emptyDoc) && emptySink.count == 0)
        expect(PlistXmlWriter.toString(emptyDoc) == nil)
    }

    test "PlistOpenStepWriter.write(to:) (TextSpanSink + String) & toString match PlistOpenStepWriter.encode byte-for-byte" {
        var doc: PlistDocument = buildSamplePlist()
        defer { doc.release() }

        var refTxt: String = PlistOpenStepWriter.encode(doc, pretty: true)
        defer { refTxt.release() }
        expect(refTxt.count > 40)

        var sb = Span<u8>(stack: 512)
        var sink = TextSpanSink(buffer: sb)
        expect(PlistOpenStepWriter.write(to: &sink, doc, pretty: true) && sink.written == refTxt.utf8)

        var strOut = String(capacity: 256)
        defer { strOut.release() }
        expect(PlistOpenStepWriter.write(to: &strOut, doc, pretty: true) && strOut.utf8 == refTxt.utf8)

        if let sOpt = PlistOpenStepWriter.toString(doc, pretty: true) {
            expect(sOpt.utf8 == refTxt.utf8)
            sOpt.release()
        } else { expect(false) }

        var emptyDoc = PlistDocument()
        defer { emptyDoc.release() }
        var emptyBuf = Span<u8>(stack: 32)
        var emptySink = TextSpanSink(buffer: emptyBuf)
        expect(!PlistOpenStepWriter.write(to: &emptySink, emptyDoc) && emptySink.count == 0)
        expect(PlistOpenStepWriter.toString(emptyDoc) == nil)
    }
}
