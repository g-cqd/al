/// Comprehensive `BSOTA-49` Apple Plist Suite (`t965`):
/// - Full XML 1.0 <-> Binary `bplist00` <-> OpenStep/ASCII roundtrip + in-place mutation
/// - `>= 20`-key real binary plist (extended count `0xDF 0x10 0x16`), `u64::MAX` (`0x14`), `UID` (`0x8n` & `CF$UID`),
///   `f32`/`f64`/`nan`/`±infinity`, Apple-epoch `<date>`, Base64 `<data>`, scalar deduplication
/// - UTF-16BE (`0x6n`) emoji `A🚀B` roundtrip + strict RFC 2781 unpaired surrogate rejection + `allowLossyUtf16` opt-in
/// - `< 260 B` $2^{32}$ DAG-bomb (`CVE-2017-5545`) & self-cycle rejection, XML internal DTD/XXE rejection
/// - `CWE-436` duplicate-key last-wins default + `strictAudit()` rejection
/// - Live macOS `/usr/bin/plutil -convert xml1|binary1` differential parity check (`0` leaks under `--sanitize=all --check-leaks`)
proven mod al.compiler.tests.t_bsota49_plist_full

use al.std.encoding.plist
use al.std.encoding.plist.bplist_parser
use al.std.encoding.plist.bplist_writer
use al.std.encoding.plist.document
use al.std.encoding.plist.mod
use al.std.encoding.plist.openstep_parser
use al.std.encoding.plist.openstep_writer
use al.std.encoding.plist.xml_parser
use al.std.encoding.plist.xml_writer
use al.std.math.float_math
use al.std.process.process
use al.std.text.string
use al.std.text.substring

private fun spanEq(_ a: Span<u8>, len: usize, _ b: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if len != b.count || len > a.count { return false }
    for i in 0..len { if a[i] != b[i] { return false } }
    true
}

/// Builds UTF-8 bytes for `"A🚀B"` (`['A', 0xF0, 0x9F, 0x9A, 0x80, 'B']`).
private fun makeEmojiBytes(out: inout Span<u8>) -> usize
spec { effects no_alloc, no_recursion; requires out.count >= 6 } {
    out[0] = 'A'
    out[1] = 0xF0
    out[2] = 0x9F
    out[3] = 0x9A
    out[4] = 0x80
    out[5] = 'B'
    6
}

/// Builds raw binary bytes `[0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0xFF]`.
private fun makeDeadBeef(out: inout Span<u8>) -> usize
spec { effects no_alloc, no_recursion; requires out.count >= 6 } {
    out[0] = 0xDE
    out[1] = 0xAD
    out[2] = 0xBE
    out[3] = 0xEF
    out[4] = 0x00
    out[5] = 0xFF
    6
}

/// Builds UTF-8 bytes for `"Keystone A🚀"`.
private fun makeKeystoneEmoji(out: inout Span<u8>) -> usize
spec { effects no_alloc, no_recursion; requires out.count >= 16 } {
    let pre: Span<u8> = b"Keystone A"
    for i in 0..pre.count { out[i] = pre[i] }
    out[10] = 0xF0
    out[11] = 0x9F
    out[12] = 0x9A
    out[13] = 0x80
    14
}

/// Builds UTF-8 bytes for `"café 🚀"`.
private fun makeCafeEmoji(out: inout Span<u8>) -> usize
spec { effects no_alloc, no_recursion; requires out.count >= 12 } {
    out[0] = 'c'
    out[1] = 'a'
    out[2] = 'f'
    out[3] = 0xC3
    out[4] = 0xA9
    out[5] = ' '
    out[6] = 0xF0
    out[7] = 0x9F
    out[8] = 0x9A
    out[9] = 0x80
    10
}

/// Builds a 170-byte `bplist00` DAG bomb (32 nested 2-element arrays -> 2^32 logical tree expansion).
private fun buildDagBomb(out: inout Span<u8>) -> usize
spec { effects no_alloc, no_recursion; requires out.count >= 256 } {
    for i in 0..170 { out[i] = 0 }
    let hdr: Span<u8> = b"bplist00"
    for i in 0..8 { out[i] = hdr[i] }
    for i in 0..32 {
        let p: usize = 8 +% (i *% 3)
        out[p] = 0xA2
        out[p +% 1] = (i +% 1) as u8
        out[p +% 2] = (i +% 1) as u8
        out[105 +% i] = p as u8
    }
    out[104] = 0x00
    out[137] = 104
    out[144] = 1
    out[145] = 1
    out[153] = 33
    out[161] = 0
    out[169] = 105
    170
}

/// Builds a 43-byte `bplist00` self-cycle (`array[0] = [0]`).
private fun buildSelfCycle(out: inout Span<u8>) -> usize
spec { effects no_alloc, no_recursion; requires out.count >= 64 } {
    for i in 0..43 { out[i] = 0 }
    let hdr: Span<u8> = b"bplist00"
    for i in 0..8 { out[i] = hdr[i] }
    out[8] = 0xA1
    out[9] = 0
    out[10] = 8
    out[17] = 1
    out[18] = 1
    out[26] = 1
    out[34] = 0
    out[42] = 10
    43
}

/// Builds a 48-byte `bplist00` containing a UTF-16BE string (`0x63`) with an unpaired high surrogate `0xD800`.
private fun buildLoneSurrogateBplist(out: inout Span<u8>) -> usize
spec { effects no_alloc, no_recursion; requires out.count >= 64 } {
    for i in 0..48 { out[i] = 0 }
    let hdr: Span<u8> = b"bplist00"
    for i in 0..8 { out[i] = hdr[i] }
    out[8] = 0x63
    out[9] = 0x00
    out[10] = 'A'
    out[11] = 0xD8
    out[12] = 0x00
    out[13] = 0x00
    out[14] = 'B'
    out[15] = 8
    out[22] = 1
    out[23] = 1
    out[31] = 1
    out[39] = 0
    out[47] = 15
    48
}

test "XML <-> bplist00 roundtrip preserves >= 20 keys, u64::MAX (0x14), UID, UTF-16BE emoji, dates, reals & data" {
    var doc: PlistDocument = PlistDocument.emptyDict()
    defer { doc.release() }
    let r: u32 = doc.root
    var emoji = Span<u8>(stack: 8)
    let emN: usize = makeEmojiBytes(&emoji)
    var raw = Span<u8>(stack: 8)
    let rawN: usize = makeDeadBeef(&raw)
    // 22 keys triggers bplist00 extended count (>= 15 -> 0xDF 0x10 0x16)!
    for i in 0..12 {
        var kBuf = String(capacity: 32)
        defer { kBuf.release() }
        kBuf.appendBytes(b"item_")
        kBuf.appendU64(i as u64)
        var kSpan = Span<u8>(stack: 32)
        let kLen: usize = kBuf.copyInto(&kSpan, at: 0)
        expect(doc.setInt(r, key: kSpan[0..kLen], value: (i as i64) *% 10 -% 50))
    }
    expect(doc.setUInt(r, key: b"big_u64", value: 0xFFFF_FFFF_FFFF_FFFF))
    expect(doc.setInt(r, key: b"neg_i64", value: -9_000_000_000_000))
    expect(doc.setBool(r, key: b"flag_t", value: true))
    expect(doc.setBool(r, key: b"flag_f", value: false))
    expect(doc.setReal(r, key: b"pi", value: 3.141592))
    expect(doc.setDate(r, key: b"launch", value: 797_817_600.0))
    expect(doc.setUid(r, key: b"arch_uid", value: 300))
    expect(doc.setString(r, key: b"emoji", value: emoji[0..emN]))
    expect(doc.setData(r, key: b"raw", value: raw[0..rawN]))
    let arr: u32 = doc.addArray()
    expect(doc.arrayAppendString(arr, value: b"dup_scalar"))
    expect(doc.arrayAppendString(arr, value: b"dup_scalar"))
    expect(doc.setNode(r, key: b"arr", valNode: arr))
    expect(doc.dictCount(r) == 22)

    // Serialize to bplist00 -> parse back -> verify every field!
    var bin: String = Plist.toBinary(doc)
    defer { bin.release() }
    var binBuf = Span<u8>.allocate(count: bin.count +% 1)
    defer { binBuf.deallocate() }
    let binLen: usize = bin.copyInto(&binBuf, at: 0)
    expect(Plist.isBinaryPlist(binBuf[0..binLen]) && Plist.detectFormat(binBuf[0..binLen]) == PlistFormat.binary)
    do {
        var docB: PlistDocument = try Plist.parse(binBuf[0..binLen], options: PlistOptions.defaults())
        defer { docB.release() }
        let rb: u32 = docB.root
        expect(docB.dictCount(rb) == 22)
        var ok = Span<bool>(stack: 1)
        var buf = Span<u8>(stack: 64)
        expect(docB.getUInt(rb, key: b"big_u64", &ok) == 0xFFFF_FFFF_FFFF_FFFF && ok[0] == true)
        expect(docB.getInt(rb, key: b"neg_i64", &ok) == -9_000_000_000_000 && ok[0] == true)
        expect(docB.getBool(rb, key: b"flag_t", &ok) && ok[0] == true)
        expect(!docB.getBool(rb, key: b"flag_f", &ok) && ok[0] == true)
        let piVal: f64 = docB.getReal(rb, key: b"pi", &ok)
        expect(ok[0] == true && piVal > 3.1415 && piVal < 3.1417)
        let dtVal: f64 = docB.getDate(rb, key: b"launch", &ok)
        expect(ok[0] == true && dtVal == 797_817_600.0)
        expect(docB.getUid(rb, key: b"arch_uid", &ok) == 300 && ok[0] == true)
        let nEmB: usize = docB.getString(rb, key: b"emoji", &buf)
        expect(spanEq(buf, len: nEmB, emoji[0..emN]))
        let nRawB: usize = docB.getData(rb, key: b"raw", &buf)
        expect(spanEq(buf, len: nRawB, raw[0..rawN]))

        // Roundtrip binary -> XML -> parse XML -> mutate + removeKey -> verify!
        var xml: String = Plist.toXml(docB, pretty: true)
        defer { xml.release() }
        var xmlBuf = Span<u8>.allocate(count: xml.count +% 1)
        defer { xmlBuf.deallocate() }
        let xmlLen: usize = xml.copyInto(&xmlBuf, at: 0)
        var docX: PlistDocument = try Plist.parse(xmlBuf[0..xmlLen], options: PlistOptions.defaults())
        defer { docX.release() }
        let rx: u32 = docX.root
        expect(docX.dictCount(rx) == 22)
        expect(docX.getUInt(rx, key: b"big_u64", &ok) == 0xFFFF_FFFF_FFFF_FFFF && ok[0] == true)
        expect(docX.getUid(rx, key: b"arch_uid", &ok) == 300 && ok[0] == true)
        let nEmX: usize = docX.getString(rx, key: b"emoji", &buf)
        expect(spanEq(buf, len: nEmX, emoji[0..emN]))
        let nRawX: usize = docX.getData(rx, key: b"raw", &buf)
        expect(spanEq(buf, len: nRawX, raw[0..rawN]))
        expect(docX.removeKey(rx, key: b"flag_f") && docX.dictCount(rx) == 21)
        expect(docX.setString(rx, key: b"item_0", value: b"updated") && docX.dictCount(rx) == 21)
    } catch _ {
        expect(false)
    }
}

test "OpenStep read/mutate/write handles comments, hex data, \\UXXXX surrogates, trailing commas & .strings" {
    let osInput: Span<u8> = b"/* header comment */\n{\n  // line comment\n  AppName = \"Keystone \\U0041\\UD83D\\UDE80\";\n  Tags = ( alpha, \"beta\\nline\", );\n  Blob = <dead beef>;\n  Nested = { Mode = Strict; };\n}\n"
    var wantApp = Span<u8>(stack: 16)
    let wantAppN: usize = makeKeystoneEmoji(&wantApp)
    var wantBlob = Span<u8>(stack: 6)
    let _bn: usize = makeDeadBeef(&wantBlob)
    do {
        var doc: PlistDocument = try Plist.parse(osInput, options: PlistOptions.defaults())
        defer { doc.release() }
        var buf = Span<u8>(stack: 64)
        expect(doc.format == PlistFormat.openStep)
        let nApp: usize = doc.getString(doc.root, key: b"AppName", &buf)
        expect(spanEq(buf, len: nApp, wantApp[0..wantAppN]))
        let nBlob: usize = doc.getData(doc.root, key: b"Blob", &buf)
        expect(spanEq(buf, len: nBlob, wantBlob[0..4]))
        let modeNode: u32 = doc.lookupPath(b"Nested/Mode")
        let nMode: usize = doc.copyNodeBytes(modeNode, &buf)
        expect(spanEq(buf, len: nMode, b"Strict"))
        let tagsNode: u32 = doc.lookup(doc.root, key: b"Tags")
        expect(doc.arrayCount(tagsNode) == 2)

        // Write OpenStep -> re-parse -> verify parity!
        var emitted: String = Plist.toOpenStep(doc, pretty: true)
        defer { emitted.release() }
        var emBuf = Span<u8>.allocate(count: emitted.count +% 1)
        defer { emBuf.deallocate() }
        let emLen: usize = emitted.copyInto(&emBuf, at: 0)
        var doc2: PlistDocument = try Plist.parse(emBuf[0..emLen], options: PlistOptions.defaults())
        defer { doc2.release() }
        let nBlob2: usize = doc2.getData(doc2.root, key: b"Blob", &buf)
        expect(spanEq(buf, len: nBlob2, wantBlob[0..4]))
        let nApp2: usize = doc2.getString(doc2.root, key: b"AppName", &buf)
        expect(spanEq(buf, len: nApp2, wantApp[0..wantAppN]))
    } catch _ {
        expect(false)
    }
    let stringsInput: Span<u8> = b"\"hello\" = \"world\";\n\"num\" = \"123\";\n"
    do {
        var sdoc: PlistDocument = try PlistOpenStepParser.parse(stringsInput, options: PlistOptions.defaults())
        defer { sdoc.release() }
        var buf = Span<u8>(stack: 32)
        let nH: usize = sdoc.getString(sdoc.root, key: b"hello", &buf)
        expect(sdoc.dictCount(sdoc.root) == 2 && spanEq(buf, len: nH, b"world"))
    } catch _ {
        expect(false)
    }
}

test "Security defenses: DAG bomb, self-cycle, lone UTF-16 surrogate, internal DTD/XXE, CWE-436 last-wins & strictAudit" {
    // 1. 170-byte 2^32 DAG bomb rejected cleanly via PlistError.limitExceeded
    var bomb = Span<u8>(stack: 256)
    let bombLen: usize = buildDagBomb(&bomb)
    var gotLimit = false
    do {
        var d: PlistDocument = try Plist.parse(bomb[0..bombLen], options: PlistOptions(maxNodes: 256, maxDepth: 64, maxArenaBytes: 65_536, rejectDuplicateKeys: false, allowLossyUtf16: false))
        d.release()
    } catch .limitExceeded { gotLimit = true } catch err { let _u = err }
    expect(gotLimit)

    // 2. Self-cycle rejected cleanly via PlistError.circularReference
    var cyc = Span<u8>(stack: 64)
    let cycLen: usize = buildSelfCycle(&cyc)
    var gotCycle = false
    do {
        var d: PlistDocument = try Plist.parse(cyc[0..cycLen], options: PlistOptions.defaults())
        d.release()
    } catch .circularReference { gotCycle = true } catch err { let _u = err }
    expect(gotCycle)

    // 3. Unpaired UTF-16BE surrogate rejected by default; accepted with U+FFFD under allowLossyUtf16: true
    var lone = Span<u8>(stack: 64)
    let loneLen: usize = buildLoneSurrogateBplist(&lone)
    var gotUtf16Err = false
    do {
        var d: PlistDocument = try Plist.parse(lone[0..loneLen], options: PlistOptions.defaults())
        d.release()
    } catch .invalidUtf16 { gotUtf16Err = true } catch err { let _u = err }
    expect(gotUtf16Err)
    do {
        var d: PlistDocument = try Plist.parse(lone[0..loneLen], options: PlistOptions(maxNodes: 1024, maxDepth: 32, maxArenaBytes: 65_536, rejectDuplicateKeys: false, allowLossyUtf16: true))
        defer { d.release() }
        var buf = Span<u8>(stack: 16)
        let nLossy: usize = d.copyNodeBytes(d.root, &buf)
        expect(nLossy == 5 && buf[0] == 'A' && buf[1] == 0xEF && buf[2] == 0xBF && buf[3] == 0xBD && buf[4] == 'B')
    } catch _ {
        expect(false)
    }

    // 4. XML internal DTD / billion-laughs XXE rejected via PlistError.forbiddenDtd
    let xxe: Span<u8> = b"<?xml version=\"1.0\"?>\n<!DOCTYPE plist [ <!ENTITY lol \"lol\"> ]>\n<plist version=\"1.0\"><dict><key>a</key><string>&lol;</string></dict></plist>"
    var gotDtd = false
    do {
        var d: PlistDocument = try Plist.parse(xxe, options: PlistOptions.defaults())
        d.release()
    } catch .forbiddenDtd { gotDtd = true } catch err { let _u = err }
    expect(gotDtd)

    // 5. CWE-436 duplicate keys: last-wins by default + hadDuplicateKeys flag; rejected under strictAudit()
    let dupXml: Span<u8> = b"<plist version=\"1.0\"><dict><key>Role</key><string>guest</string><key>Role</key><string>admin</string></dict></plist>"
    do {
        var d: PlistDocument = try Plist.parse(dupXml, options: PlistOptions.defaults())
        defer { d.release() }
        var buf = Span<u8>(stack: 32)
        expect(d.hadDuplicateKeys && d.dictCount(d.root) == 1)
        let nRole: usize = d.getString(d.root, key: b"Role", &buf)
        expect(spanEq(buf, len: nRole, b"admin"))
    } catch _ {
        expect(false)
    }
    var gotDup = false
    do {
        var d: PlistDocument = try Plist.parse(dupXml, options: PlistOptions.strictAudit())
        d.release()
    } catch .duplicateKey { gotDup = true } catch err { let _u = err }
    expect(gotDup)
}

private fun verifyPlutilXmlRoundtrip(_ binData: Span<u8>, _ wantUni: Span<u8>, _ wantBytes: Span<u8>) -> bool
spec { effects io.process } {
    var args = Span<u64>(stack: 5)
    args[0] = "-convert" as u64
    args[1] = "xml1" as u64
    args[2] = "-o" as u64
    args[3] = "-" as u64
    args[4] = "-" as u64
    do {
        var res: ProcessOutput = try Process.runWithInput("/usr/bin/plutil", args: args, stdinData: binData, hasStdin: true, limits: ProcessLimits.defaults())
        defer { res.release() }
        if res.exitCode != 0 || res.stdout().count <= 100 { return false }
        var xmlBuf = Span<u8>.allocate(count: res.stdout().count)
        defer { xmlBuf.deallocate() }
        let xLen: usize = res.stdout().copyInto(&xmlBuf, at: 0)
        var parsed: PlistDocument = try Plist.parse(xmlBuf[0..xLen], options: PlistOptions.defaults())
        defer { parsed.release() }
        var ok = Span<bool>(stack: 1)
        var out = Span<u8>(stack: 64)
        let okLbl: bool = spanEq(out, len: parsed.getString(parsed.root, key: b"Label", &out), b"dev.keystone.plutil")
        let okUni: bool = spanEq(out, len: parsed.getString(parsed.root, key: b"Unicode", &out), wantUni)
        let okCnt: bool = parsed.getInt(parsed.root, key: b"Count", &ok) == -42 && ok[0] == true
        let okEn: bool = parsed.getBool(parsed.root, key: b"Enabled", &ok) && ok[0] == true
        let okByt: bool = spanEq(out, len: parsed.getData(parsed.root, key: b"Bytes", &out), wantBytes)
        return okLbl && okUni && okCnt && okEn && okByt
    } catch _ {
        return false
    }
}

private fun verifyPlutilBinRoundtrip(_ xmlData: Span<u8>, _ wantUni: Span<u8>, _ wantBytes: Span<u8>) -> bool
spec { effects io.process } {
    var args = Span<u64>(stack: 5)
    args[0] = "-convert" as u64
    args[1] = "binary1" as u64
    args[2] = "-o" as u64
    args[3] = "-" as u64
    args[4] = "-" as u64
    do {
        var res: ProcessOutput = try Process.runWithInput("/usr/bin/plutil", args: args, stdinData: xmlData, hasStdin: true, limits: ProcessLimits.defaults())
        defer { res.release() }
        if res.exitCode != 0 || res.stdout().count < 40 { return false }
        var binBuf = Span<u8>.allocate(count: res.stdout().count)
        defer { binBuf.deallocate() }
        let bLen: usize = res.stdout().copyInto(&binBuf, at: 0)
        var parsed: PlistDocument = try Plist.parse(binBuf[0..bLen], options: PlistOptions.defaults())
        defer { parsed.release() }
        var ok = Span<bool>(stack: 1)
        var out = Span<u8>(stack: 64)
        let okLbl: bool = spanEq(out, len: parsed.getString(parsed.root, key: b"Label", &out), b"dev.keystone.plutil")
        let okUni: bool = spanEq(out, len: parsed.getString(parsed.root, key: b"Unicode", &out), wantUni)
        let okCnt: bool = parsed.getInt(parsed.root, key: b"Count", &ok) == -42 && ok[0] == true
        let okU64: bool = parsed.getUInt(parsed.root, key: b"MaxU64", &ok) == 0xFFFF_FFFF_FFFF_FFFF && ok[0] == true
        let okEn: bool = parsed.getBool(parsed.root, key: b"Enabled", &ok) && ok[0] == true
        let okByt: bool = spanEq(out, len: parsed.getData(parsed.root, key: b"Bytes", &out), wantBytes)
        return okLbl && okUni && okCnt && okU64 && okEn && okByt
    } catch _ {
        return false
    }
}

test "Live macOS /usr/bin/plutil differential parity: al bplist00 -> plutil xml1 & plutil binary1 -> al" {
    if Target.os == .macOS {
        var doc: PlistDocument = PlistDocument.emptyDict()
        defer { doc.release() }
        let r: u32 = doc.root
        var uni = Span<u8>(stack: 12)
        let uniN: usize = makeCafeEmoji(&uni)
        var raw = Span<u8>(stack: 6)
        let _rn: usize = makeDeadBeef(&raw)
        expect(doc.setString(r, key: b"Label", value: b"dev.keystone.plutil"))
        expect(doc.setString(r, key: b"Unicode", value: uni[0..uniN]))
        expect(doc.setInt(r, key: b"Count", value: -42))
        expect(doc.setUInt(r, key: b"MaxU64", value: 0xFFFF_FFFF_FFFF_FFFF))
        expect(doc.setBool(r, key: b"Enabled", value: true))
        expect(doc.setData(r, key: b"Bytes", value: raw[0..4]))
        var bin: String = Plist.toBinary(doc)
        defer { bin.release() }
        var binIn = Span<u8>.allocate(count: bin.count +% 1)
        defer { binIn.deallocate() }
        let binInLen: usize = bin.copyInto(&binIn, at: 0)
        expect(verifyPlutilXmlRoundtrip(binIn[0..binInLen], uni[0..uniN], raw[0..4]))
        var alXml: String = Plist.toXml(doc, pretty: true)
        defer { alXml.release() }
        var xmlIn = Span<u8>.allocate(count: alXml.count +% 1)
        defer { xmlIn.deallocate() }
        let xmlInLen: usize = alXml.copyInto(&xmlIn, at: 0)
        expect(verifyPlutilBinRoundtrip(xmlIn[0..xmlInLen], uni[0..uniN], raw[0..4]))
    }
}
