/// Iterative Hardened Binary `bplist00` Parser (`al.std.encoding.plist.bplist_parser`).
///
/// Supports the complete Apple `CFBinaryPList.c` wire specification (`0x00`/`0x08`/`0x09`, `0x10..0x14`
/// unsigned 1/2/4B + signed 8B + 16B `u64 > i64::MAX`, `0x22`/`0x23` reals, `0x33` Apple-epoch dates,
/// `0x4n` data, `0x5n` ASCII, `0x6n` strict/lossy UTF-16BE, `0x8n` UID width `n+1`, `0xAn`/`0xCn`/`0xDn`
/// with `>= 15` extended counts) using an explicit iterative work-stack (`no_recursion`), `O(1)` cycle
/// bitset (`CVE-2017-5545`), `PlistOptions` DAG-bomb caps, and `CWE-436` last-wins duplicate keys.
///
/// ```al
/// !PlistBinaryParser.isBinaryPlist(b"bplist00short")
/// ```
proven mod al.std.encoding.plist.bplist_parser

use al.std.collections.array
use al.std.encoding.plist.document
use al.std.math.float_math
use al.std.text.string
use al.std.text.substring

/// Validated `bplist00` 32-byte trailer header.
struct BplistTrailer: Sendable {
    let offSize: usize
    let refSize: usize
    let numObj: usize
    let topObj: usize
    let offTbl: usize
}

/// Hardened iterative Apple `bplist00` decoder.
pub struct PlistBinaryParser: Sendable {
    private static fun readBeU64(_ data: Span<u8>, off: usize, width: usize) -> u64
    spec { effects no_alloc, no_recursion } {
        if width == 0 || width > 8 || off > data.count || width > data.count -% off { return 0 }
        var v: u64 = 0
        for i in 0..width { v = (v << 8) | (data[off +% i] as u64) }
        v
    }

    private static fun isPow2Width(_ w: usize) -> bool
    spec { effects no_alloc, no_recursion } { w == 1 || w == 2 || w == 4 || w == 8 }

    private static fun parseTrailer(_ data: Span<u8>) throws(PlistError) -> BplistTrailer {
        if data.count < 40 { throw PlistError.invalidTrailer }
        let magic: Span<u8> = b"bplist00"
        for i in 0..8 { if data[i] != magic[i] { throw PlistError.invalidFormat } }
        let tr: usize = data.count -% 32
        let offSize = data[tr +% 6] as usize
        let refSize = data[tr +% 7] as usize
        if !PlistBinaryParser.isPow2Width(offSize) || !PlistBinaryParser.isPow2Width(refSize) { throw PlistError.invalidTrailer }
        let numObj: u64 = PlistBinaryParser.readBeU64(data, off: tr +% 8, width: 8)
        let topObj: u64 = PlistBinaryParser.readBeU64(data, off: tr +% 16, width: 8)
        let offTbl: u64 = PlistBinaryParser.readBeU64(data, off: tr +% 24, width: 8)
        if numObj == 0 || topObj >= numObj || offTbl < 8 || offTbl >= (tr as u64) { throw PlistError.invalidTrailer }
        let maxObjs: u64 = ((tr as u64) -% offTbl) / (offSize as u64)
        if numObj > maxObjs || numObj > 16_777_216 { throw PlistError.invalidTrailer }
        BplistTrailer(offSize: offSize, refSize: refSize, numObj: numObj as usize, topObj: topObj as usize, offTbl: offTbl as usize)
    }

    /// Returns `true` iff `data` has a valid `bplist00` header and bounds-consistent 32-byte trailer.
    pub static fun isBinaryPlist(_ data: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if data.count < 40 { return false }
        let magic: Span<u8> = b"bplist00"
        for i in 0..8 { if data[i] != magic[i] { return false } }
        let tr: usize = data.count -% 32
        let offSize = data[tr +% 6] as usize
        let refSize = data[tr +% 7] as usize
        if !PlistBinaryParser.isPow2Width(offSize) || !PlistBinaryParser.isPow2Width(refSize) { return false }
        let numObj: u64 = PlistBinaryParser.readBeU64(data, off: tr +% 8, width: 8)
        let topObj: u64 = PlistBinaryParser.readBeU64(data, off: tr +% 16, width: 8)
        let offTbl: u64 = PlistBinaryParser.readBeU64(data, off: tr +% 24, width: 8)
        if numObj == 0 || topObj >= numObj || offTbl < 8 || offTbl >= (tr as u64) { return false }
        numObj <= (((tr as u64) -% offTbl) / (offSize as u64))
    }

    private static fun objectOffset(_ data: Span<u8>, _ tr: BplistTrailer, refIdx: usize) throws(PlistError) -> usize {
        if refIdx >= tr.numObj { throw PlistError.invalidTrailer }
        let pos: usize = tr.offTbl +% (refIdx *% tr.offSize)
        let off = PlistBinaryParser.readBeU64(data, off: pos, width: tr.offSize) as usize
        if off < 8 || off >= tr.offTbl { throw PlistError.invalidTrailer }
        off
    }

    private static fun readCount(_ data: Span<u8>, objOff: usize, lim: usize, payloadOut: inout Span<usize>) throws(PlistError) -> usize
    spec { requires payloadOut.count >= 1 } {
        let lo: u8 = data[objOff] & 0x0F
        if lo < 15 {
            payloadOut[0] = objOff +% 1
            return lo as usize
        }
        if objOff +% 2 > lim { throw PlistError.unexpectedEof }
        let intMarker: u8 = data[objOff +% 1]
        if (intMarker & 0xF0) != 0x10 || (intMarker & 0x0F) > 3 { throw PlistError.invalidMarker }
        let one: usize = 1
        let w = one << ((intMarker & 0x0F) as usize)
        if w > lim -% (objOff +% 2) { throw PlistError.unexpectedEof }
        let cnt: u64 = PlistBinaryParser.readBeU64(data, off: objOff +% 2, width: w)
        if cnt > (lim as u64) { throw PlistError.limitExceeded }
        payloadOut[0] = objOff +% 2 +% w
        cnt as usize
    }

    private static fun appendUtf8Codepoint(buf: inout String, cp: u32) {
        if cp < 0x80 {
            buf.append(cp as u8)
        } else if cp < 0x800 {
            buf.append((0xC0 | (cp >> 6)) as u8)
            buf.append((0x80 | (cp & 0x3F)) as u8)
        } else if cp < 0x1_0000 {
            buf.append((0xE0 | (cp >> 12)) as u8)
            buf.append((0x80 | ((cp >> 6) & 0x3F)) as u8)
            buf.append((0x80 | (cp & 0x3F)) as u8)
        } else {
            buf.append((0xF0 | (cp >> 18)) as u8)
            buf.append((0x80 | ((cp >> 12) & 0x3F)) as u8)
            buf.append((0x80 | ((cp >> 6) & 0x3F)) as u8)
            buf.append((0x80 | (cp & 0x3F)) as u8)
        }
    }

    private static fun decodeUtf16Be(
        _ data: Span<u8>, start: usize, units: usize, allowLossy: bool, maxArena: usize, doc: inout PlistDocument
    ) throws(PlistError) -> u32 {
        var tmp = String(capacity: 64)
        defer { tmp.release() }
        var i: usize = 0
        while i < units limit units {
            let p: usize = start +% (i *% 2)
            let cu: u32 = ((data[p] as u32) << 8) | (data[p +% 1] as u32)
            if cu >= 0xD800 && cu <= 0xDBFF {
                if i +% 1 < units {
                    let p2: usize = p +% 2
                    let cu2: u32 = ((data[p2] as u32) << 8) | (data[p2 +% 1] as u32)
                    if cu2 >= 0xDC00 && cu2 <= 0xDFFF {
                        let cp: u32 = 0x1_0000 +% (((cu -% 0xD800) << 10) | (cu2 -% 0xDC00))
                        PlistBinaryParser.appendUtf8Codepoint(&tmp, cp: cp)
                        i +%= 2
                        continue
                    }
                }
                if !allowLossy { throw PlistError.invalidUtf16 }
                PlistBinaryParser.appendUtf8Codepoint(&tmp, cp: 0xFFFD)
                i +%= 1
                continue
            }
            if cu >= 0xDC00 && cu <= 0xDFFF {
                if !allowLossy { throw PlistError.invalidUtf16 }
                PlistBinaryParser.appendUtf8Codepoint(&tmp, cp: 0xFFFD)
                i +%= 1
                continue
            }
            PlistBinaryParser.appendUtf8Codepoint(&tmp, cp: cu)
            i +%= 1
        }
        if doc.arenaBytes +% tmp.count > maxArena { throw PlistError.limitExceeded }
        let sub: Substring = tmp.asSubstring()
        doc.addStringSub(sub)
    }

    private static fun decodeInt(_ data: Span<u8>, objOff: usize, lim: usize, doc: inout PlistDocument) throws(PlistError) -> u32 {
        let lo: u8 = data[objOff] & 0x0F
        if lo > 4 { throw PlistError.invalidMarker }
        let one: usize = 1
        let w = one << (lo as usize)
        if w > lim -% (objOff +% 1) { throw PlistError.unexpectedEof }
        if lo == 4 {
            let hi64: u64 = PlistBinaryParser.readBeU64(data, off: objOff +% 1, width: 8)
            let lo64: u64 = PlistBinaryParser.readBeU64(data, off: objOff +% 9, width: 8)
            if hi64 != 0 { throw PlistError.invalidMarker }
            return lo64 > 0x7FFF_FFFF_FFFF_FFFF ? doc.addUInt(lo64) : doc.addInt(lo64 as i64)
        }
        let v: u64 = PlistBinaryParser.readBeU64(data, off: objOff +% 1, width: w)
        doc.addInt(v as i64)
    }

    private static fun decodeRealOrDate(_ data: Span<u8>, objOff: usize, lim: usize, doc: inout PlistDocument) throws(PlistError) -> u32 {
        let m: u8 = data[objOff]
        if m == 0x22 {
            if 4 > lim -% (objOff +% 1) { throw PlistError.unexpectedEof }
            let bits = PlistBinaryParser.readBeU64(data, off: objOff +% 1, width: 4) as u32
            return doc.addReal(Math.bitsToF32(bits) as f64, wasF32: true)
        }
        if m == 0x23 || m == 0x33 {
            if 8 > lim -% (objOff +% 1) { throw PlistError.unexpectedEof }
            let bits: u64 = PlistBinaryParser.readBeU64(data, off: objOff +% 1, width: 8)
            let v: f64 = Math.bitsToF64(bits)
            return m == 0x23 ? doc.addReal(v, wasF32: false) : doc.addDate(v)
        }
        throw PlistError.invalidMarker
    }

    private static fun decodeUid(_ data: Span<u8>, objOff: usize, lim: usize, doc: inout PlistDocument) throws(PlistError) -> u32 {
        let w: usize = ((data[objOff] & 0x0F) as usize) +% 1
        if w > lim -% (objOff +% 1) { throw PlistError.unexpectedEof }
        if w > 4 {
            for i in 0..(w -% 4) { if data[objOff +% 1 +% i] != 0 { throw PlistError.invalidMarker } }
            let v = PlistBinaryParser.readBeU64(data, off: objOff +% 1 +% (w -% 4), width: 4) as u32
            return doc.addUid(v)
        }
        let v = PlistBinaryParser.readBeU64(data, off: objOff +% 1, width: w) as u32
        doc.addUid(v)
    }

    private static fun decodeBytesOrString(
        _ data: Span<u8>, objOff: usize, lim: usize, _ opts: PlistOptions, doc: inout PlistDocument
    ) throws(PlistError) -> u32 {
        let hi: u8 = data[objOff] & 0xF0
        var pOff = Span<usize>(stack: 1)
        let cnt: usize = try PlistBinaryParser.readCount(data, objOff: objOff, lim: lim, &pOff)
        let start: usize = pOff[0]
        if hi == 0x40 || hi == 0x50 {
            if cnt > lim -% start { throw PlistError.unexpectedEof }
            if doc.arenaBytes +% cnt > opts.maxArenaBytes { throw PlistError.limitExceeded }
            let slice: Span<u8> = data[start..(start +% cnt)]
            return hi == 0x40 ? doc.addData(slice) : doc.addString(slice)
        }
        if hi == 0x60 {
            if cnt > (lim -% start) / 2 { throw PlistError.unexpectedEof }
            return try PlistBinaryParser.decodeUtf16Be(data, start: start, units: cnt, allowLossy: opts.allowLossyUtf16, maxArena: opts.maxArenaBytes, &doc)
        }
        throw PlistError.invalidMarker
    }

    private static fun decodeScalar(
        _ data: Span<u8>, objOff: usize, lim: usize, _ opts: PlistOptions, doc: inout PlistDocument
    ) throws(PlistError) -> u32 {
        let m: u8 = data[objOff]
        let hi: u8 = m & 0xF0
        if m == 0x00 { return doc.addNull() }
        if m == 0x08 || m == 0x09 { return doc.addBool(m == 0x09) }
        if hi == 0x10 { return try PlistBinaryParser.decodeInt(data, objOff: objOff, lim: lim, &doc) }
        if hi == 0x20 || hi == 0x30 { return try PlistBinaryParser.decodeRealOrDate(data, objOff: objOff, lim: lim, &doc) }
        if hi == 0x80 { return try PlistBinaryParser.decodeUid(data, objOff: objOff, lim: lim, &doc) }
        try PlistBinaryParser.decodeBytesOrString(data, objOff: objOff, lim: lim, opts, &doc)
    }

    private static fun bitGet(_ bits: Span<u64>, idx: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let w: usize = idx >> 6
        w < bits.count && ((bits[w] >> (idx & 63)) & 1) != 0
    }
    private static fun bitSet(bits: inout Span<u64>, idx: usize, val: bool)
    spec { effects no_alloc, no_recursion } {
        let w: usize = idx >> 6
        if w >= bits.count { return }
        let mask: u64 = (1 as u64) << (idx & 63)
        bits[w] = val ? (bits[w] | mask) : (bits[w] & (0xFFFF_FFFF_FFFF_FFFF ^ mask))
    }

    private static fun nextChildRef(_ data: Span<u8>, _ tr: BplistTrailer, kind: u8, base: usize, total: usize, step: usize) -> usize {
        if kind == 0xD0 {
            let pairIdx: usize = step >> 1
            let refOff: usize = (step & 1) == 0 ? (base +% (pairIdx *% tr.refSize)) : (base +% ((total +% pairIdx) *% tr.refSize))
            return PlistBinaryParser.readBeU64(data, off: refOff, width: tr.refSize) as usize
        }
        PlistBinaryParser.readBeU64(data, off: base +% (step *% tr.refSize), width: tr.refSize) as usize
    }

    // Frame stride-7 layout in `frames`: [objRef, nodeId, kind, base, count, step, pendingKey]
    private static fun pushContainer(
        _ data: Span<u8>, _ tr: BplistTrailer, curRef: usize, objOff: usize, maxD: usize,
        _ options: PlistOptions, inStack: inout Span<u64>, frames: inout Span<u64>,
        spBox: inout Span<usize>, doc: inout PlistDocument
    ) throws(PlistError) {
        let hi: u8 = data[objOff] & 0xF0
        let sp: usize = spBox[0]
        if PlistBinaryParser.bitGet(inStack, idx: curRef) { throw PlistError.circularReference }
        if sp >= maxD { throw PlistError.limitExceeded }
        var pOff = Span<usize>(stack: 1)
        let cnt: usize = try PlistBinaryParser.readCount(data, objOff: objOff, lim: tr.offTbl, &pOff)
        let slots: usize = hi == 0xD0 ? 2 : 1
        if cnt > (tr.offTbl -% pOff[0]) / (slots *% tr.refSize) { throw PlistError.unexpectedEof }
        let nodeId: u32 = hi == 0xA0 ? doc.addArray() : (hi == 0xC0 ? doc.addSet() : doc.addDict())
        if sp == 0 { doc.root = nodeId } else {
            try PlistBinaryParser.attachFrameChild(&doc, &frames, depth: sp -% 1, childNode: nodeId, rejectDup: options.rejectDuplicateKeys)
        }
        PlistBinaryParser.bitSet(&inStack, idx: curRef, val: true)
        let f: usize = sp *% 7
        frames[f] = curRef as u64
        frames[f +% 1] = nodeId as u64
        frames[f +% 2] = hi as u64
        frames[f +% 3] = pOff[0] as u64
        frames[f +% 4] = cnt as u64
        frames[f +% 5] = 0
        frames[f +% 6] = PlistDocument.noNode as u64
        spBox[0] = sp +% 1
    }

    private static fun attachFrameChild(
        doc: inout PlistDocument, frames: inout Span<u64>, depth: usize, childNode: u32, rejectDup: bool
    ) throws(PlistError) {
        let f: usize = depth *% 7
        let pKind = frames[f +% 2] as u8
        let pNode = frames[f +% 1] as u32
        if pKind == 0xA0 || pKind == 0xC0 {
            let _ok: bool = doc.arrayAppend(pNode, childNode)
            return
        }
        let pk = frames[f +% 6] as u32
        if pk == PlistDocument.noNode {
            if doc.nodeKind(childNode) != PlistKind.string { throw PlistError.nonStringDictKey }
            frames[f +% 6] = childNode as u64
            return
        }
        frames[f +% 6] = PlistDocument.noNode as u64
        if !doc.dictPutNode(pNode, keyNode: pk, valNode: childNode, rejectDuplicate: rejectDup) {
            throw PlistError.duplicateKey
        }
    }

    private static fun materializeRef(
        _ data: Span<u8>, _ tr: BplistTrailer, curRef: usize, maxD: usize,
        _ options: PlistOptions, inStack: inout Span<u64>, frames: inout Span<u64>,
        spBox: inout Span<usize>, doc: inout PlistDocument
    ) throws(PlistError) {
        let objOff: usize = try PlistBinaryParser.objectOffset(data, tr, refIdx: curRef)
        let hi: u8 = data[objOff] & 0xF0
        if hi == 0xA0 || hi == 0xC0 || hi == 0xD0 {
            try PlistBinaryParser.pushContainer(data, tr, curRef: curRef, objOff: objOff, maxD: maxD, options, &inStack, &frames, &spBox, &doc)
            return
        }
        let sNode: u32 = try PlistBinaryParser.decodeScalar(data, objOff: objOff, lim: tr.offTbl, options, &doc)
        if spBox[0] == 0 { doc.root = sNode } else {
            try PlistBinaryParser.attachFrameChild(&doc, &frames, depth: spBox[0] -% 1, childNode: sNode, rejectDup: options.rejectDuplicateKeys)
        }
    }

    /// Parses a binary `bplist00` buffer into a `linear` `PlistDocument` (iterative, DAG-bomb & cycle safe).
    pub static fun parse(_ data: Span<u8>, options: PlistOptions = PlistOptions.defaults()) throws(PlistError) -> PlistDocument {
        let tr: BplistTrailer = try PlistBinaryParser.parseTrailer(data)
        let maxD: usize = (options.maxDepth as usize) <= 512 ? (options.maxDepth as usize) : 512
        let dynCap: usize = tr.numObj *% 16 +% 4096
        let maxN: usize = (options.maxNodes as usize) < dynCap ? (options.maxNodes as usize) : dynCap
        var doc = PlistDocument(format: PlistFormat.binary)
        defer(on_error) { doc.release() }
        var inStack = Span<u64>.allocate(count: (tr.numObj +% 63) / 64)
        defer { inStack.deallocate() }
        var frames = Span<u64>.allocate(count: (maxD +% 2) *% 7)
        defer { frames.deallocate() }
        var spBox = Span<usize>(stack: 1)
        var curRef: usize = tr.topObj
        var haveCur = true
        var steps: usize = 0
        let maxSteps: usize = maxN *% 4 +% 16
        while (haveCur || spBox[0] > 0) && steps < maxSteps limit maxSteps {
            steps +%= 1
            if haveCur {
                haveCur = false
                if doc.nodeCount >= maxN { throw PlistError.limitExceeded }
                try PlistBinaryParser.materializeRef(data, tr, curRef: curRef, maxD: maxD, options, &inStack, &frames, &spBox, &doc)
            } else {
                let top: usize = spBox[0] -% 1
                let f: usize = top *% 7
                let fKind = frames[f +% 2] as u8
                let fCnt = frames[f +% 4] as usize
                let fStep = frames[f +% 5] as usize
                let totalSteps: usize = fKind == 0xD0 ? (fCnt *% 2) : fCnt
                if fStep < totalSteps {
                    curRef = PlistBinaryParser.nextChildRef(data, tr, kind: fKind, base: frames[f +% 3] as usize, total: fCnt, step: fStep)
                    frames[f +% 5] = (fStep +% 1) as u64
                    haveCur = true
                } else {
                    PlistBinaryParser.bitSet(&inStack, idx: frames[f] as usize, val: false)
                    spBox[0] = top
                }
            }
        }
        if haveCur || spBox[0] > 0 { throw PlistError.limitExceeded }
        doc
    }
}
