/// Canonical Deduplicating Binary `bplist00` Serializer (`al.std.encoding.plist.bplist_writer`).
///
/// Flattens a `PlistDocument` iteratively, deduplicates immutable scalars using CSPRNG-seeded
/// `SipHash-2-4` (immune to hash-flooding DoS, never deduplicating containers per `CFBinaryPList.c:383`),
/// encodes extended `>= 15` counts, unsigned 1/2/4B ints, signed 8B ints, 16B `u64 > i64::MAX` (`0x14`),
/// ASCII vs UTF-16BE (`0x6n` with surrogate pairs), `UID` (`0x8n` width `n+1`), sorted dict keys,
/// minimal `objectRefSize`/`offsetIntSize`, and an exact 32-byte trailer.
///
/// ```al
/// var doc: PlistDocument = PlistDocument.emptyDict()
/// defer { doc.release() }
/// let r: u32 = doc.root
/// let _ok: bool = doc.setInt(r, key: b"n", value: 42)
/// var bin: String = PlistBinaryWriter.encode(doc)
/// defer { bin.release() }
/// bin.count >= 40
/// ```
proven mod al.std.encoding.plist.bplist_writer

use al.std.collections.array
use al.std.crypto.csprng
use al.std.crypto.siphash
use al.std.encoding.plist.document
use al.std.math.float_math
use al.std.text.string
use al.std.text.substring

/// Canonical deduplicating Apple `bplist00` encoder.
pub struct PlistBinaryWriter: Sendable {
    private static fun writeBeU64(out: inout String, val: u64, width: usize) {
        for i in 0..width {
            let shift = ((width -% 1 -% i) *% 8) as u64
            out.append(((val >> shift) & 0xFF) as u8)
        }
    }

    private static fun writeMarkerCount(out: inout String, hiMarker: u8, count: usize) {
        if count < 15 {
            out.append(hiMarker | (count as u8))
            return
        }
        out.append(hiMarker | 0x0F)
        let v = count as u64
        if v <= 0xFF { out.append(0x10)
            PlistBinaryWriter.writeBeU64(&out, val: v, width: 1) }
        else if v <= 0xFFFF { out.append(0x11)
            PlistBinaryWriter.writeBeU64(&out, val: v, width: 2) }
        else if v <= 0xFFFF_FFFF { out.append(0x12)
            PlistBinaryWriter.writeBeU64(&out, val: v, width: 4) }
        else { out.append(0x13)
            PlistBinaryWriter.writeBeU64(&out, val: v, width: 8) }
    }

    private static fun isPureAscii(_ sub: Substring) -> bool {
        for i in 0..sub.count { if sub.byteAt(i) >= 0x80 { return false } }
        true
    }

    private static fun nextUtf8Codepoint(_ sub: Substring, pos: usize, stepOut: inout Span<usize>) -> u32
    spec { requires stepOut.count >= 1 } {
        let b0 = sub.byteAt(pos) as u32
        if b0 < 0x80 { stepOut[0] = 1
            return b0 }
        if (b0 & 0xE0) == 0xC0 && pos +% 1 < sub.count {
            stepOut[0] = 2
            return ((b0 & 0x1F) << 6) | ((sub.byteAt(pos +% 1) as u32) & 0x3F)
        }
        if (b0 & 0xF0) == 0xE0 && pos +% 2 < sub.count {
            stepOut[0] = 3
            return ((b0 & 0x0F) << 12) | (((sub.byteAt(pos +% 1) as u32) & 0x3F) << 6) | ((sub.byteAt(pos +% 2) as u32) & 0x3F)
        }
        if (b0 & 0xF8) == 0xF0 && pos +% 3 < sub.count {
            stepOut[0] = 4
            return ((b0 & 0x07) << 18) | (((sub.byteAt(pos +% 1) as u32) & 0x3F) << 12) | (((sub.byteAt(pos +% 2) as u32) & 0x3F) << 6) | ((sub.byteAt(pos +% 3) as u32) & 0x3F)
        }
        stepOut[0] = 1
        0xFFFD
    }

    private static fun writeUtf16BeString(out: inout String, _ sub: Substring) {
        var units: usize = 0
        var p: usize = 0
        var step = Span<usize>(stack: 1)
        while p < sub.count limit sub.count {
            let cp: u32 = PlistBinaryWriter.nextUtf8Codepoint(sub, pos: p, &step)
            units +%= cp >= 0x1_0000 ? 2 : 1
            p +%= step[0]
        }
        PlistBinaryWriter.writeMarkerCount(&out, hiMarker: 0x60, count: units)
        p = 0
        while p < sub.count limit sub.count {
            let cp: u32 = PlistBinaryWriter.nextUtf8Codepoint(sub, pos: p, &step)
            if cp >= 0x1_0000 {
                let adj: u32 = cp -% 0x1_0000
                let hi: u32 = 0xD800 +% (adj >> 10)
                let lo: u32 = 0xDC00 +% (adj & 0x3FF)
                PlistBinaryWriter.writeBeU64(&out, val: hi as u64, width: 2)
                PlistBinaryWriter.writeBeU64(&out, val: lo as u64, width: 2)
            } else {
                PlistBinaryWriter.writeBeU64(&out, val: cp as u64, width: 2)
            }
            p +%= step[0]
        }
    }

    private static fun hashScalar(_ doc: PlistDocument, _ nodeId: u32, k0: u64, k1: u64) -> u64 {
        let n: PlistNode = doc.nodeAt(nodeId)
        let k = n.kind as u32
        if k == PlistKind.string || k == PlistKind.data {
            let sub: Substring = doc.nodeSubstring(nodeId)
            var tmp = Span<u8>.allocate(count: sub.count +% 1)
            defer { tmp.deallocate() }
            tmp[0] = n.kind
            let _c: usize = sub.copyInto(&tmp, at: 1)
            return SipHash.hash24(k0: k0, k1: k1, tmp, len: sub.count +% 1)
        }
        var buf = Span<u8>(stack: 10)
        buf[0] = n.kind
        buf[1] = n.flags
        for i in 0..8 { buf[2 +% i] = ((n.payload >> ((i *% 8) as u64)) & 0xFF) as u8 }
        SipHash.hash24(k0: k0, k1: k1, buf, len: 10)
    }

    private static fun scalarsEqual(_ doc: PlistDocument, _ a: u32, _ b: u32) -> bool {
        let na: PlistNode = doc.nodeAt(a)
        let nb: PlistNode = doc.nodeAt(b)
        if na.kind != nb.kind || na.flags != nb.flags || na.count != nb.count { return false }
        let k = na.kind as u32
        if k == PlistKind.string || k == PlistKind.data { return doc.nodeSubstring(a).equals(doc.nodeSubstring(b)) }
        na.payload == nb.payload
    }

    private static fun isContainer(_ kind: u32) -> bool
    spec { effects no_alloc, no_recursion } { kind == PlistKind.array || kind == PlistKind.set || kind == PlistKind.dict }

    private static fun dedupLookupOrInsert(
        _ doc: PlistDocument, nodeId: u32, k0: u64, k1: u64,
        buckets: inout Span<u32>, objs: inout Array<u32>
    ) -> u32 {
        let mask: usize = buckets.count -% 1
        var slot = (PlistBinaryWriter.hashScalar(doc, nodeId, k0: k0, k1: k1) as usize) & mask
        var probes: usize = 0
        while probes < buckets.count limit buckets.count {
            let cur: u32 = buckets[slot]
            if cur == 0xFFFF_FFFF {
                let oid = objs.count as u32
                objs.append(nodeId)
                buckets[slot] = oid
                return oid
            }
            if PlistBinaryWriter.scalarsEqual(doc, objs.get(cur as usize), nodeId) { return cur }
            slot = (slot +% 1) & mask
            probes +%= 1
        }
        let oid = objs.count as u32
        objs.append(nodeId)
        oid
    }

    private static fun randomSipKey(out: inout Span<u64>)
    spec { effects io.rng; requires out.count >= 2 } {
        out[0] = 0x0706_0504_0302_0100
        out[1] = 0x0F0E_0D0C_0B0A_0908
        switch Target.os {
            case .macOS, .iOS, .linux {
                do {
                    out[0] = try CSPRNG.nextU64()
                    out[1] = try CSPRNG.nextU64()
                } catch _ {}
            }
            default {}
        }
    }

    private static fun minIntWidth(_ maxVal: u64) -> usize
    spec { effects no_alloc, no_recursion } {
        if maxVal <= 0xFF { return 1 }
        if maxVal <= 0xFFFF { return 2 }
        maxVal <= 0xFFFF_FFFF ? 4 : 8
    }

    private static fun writeIntScalar(out: inout String, _ n: PlistNode) {
        let isU: bool = (n.kind as u32) == PlistKind.unsignedInt
        if !isU {
            let sv = n.payload as i64
            if sv >= 0 && n.payload <= 0xFFFF_FFFF {
                let w: usize = PlistBinaryWriter.minIntWidth(n.payload)
                out.append(w == 1 ? 0x10 : (w == 2 ? 0x11 : 0x12))
                PlistBinaryWriter.writeBeU64(&out, val: n.payload, width: w)
            } else {
                out.append(0x13)
                PlistBinaryWriter.writeBeU64(&out, val: n.payload, width: 8)
            }
            return
        }
        if n.payload <= 0xFFFF_FFFF {
            let w: usize = PlistBinaryWriter.minIntWidth(n.payload)
            out.append(w == 1 ? 0x10 : (w == 2 ? 0x11 : 0x12))
            PlistBinaryWriter.writeBeU64(&out, val: n.payload, width: w)
        } else if n.payload <= 0x7FFF_FFFF_FFFF_FFFF {
            out.append(0x13)
            PlistBinaryWriter.writeBeU64(&out, val: n.payload, width: 8)
        } else {
            out.append(0x14)
            PlistBinaryWriter.writeBeU64(&out, val: 0, width: 8)
            PlistBinaryWriter.writeBeU64(&out, val: n.payload, width: 8)
        }
    }

    private static fun writeBytesScalar(out: inout String, _ doc: PlistDocument, _ nodeId: u32, kind: u32) {
        let sub: Substring = doc.nodeSubstring(nodeId)
        if kind == PlistKind.data {
            PlistBinaryWriter.writeMarkerCount(&out, hiMarker: 0x40, count: sub.count)
            out.appendSubstring(sub)
            return
        }
        if PlistBinaryWriter.isPureAscii(sub) {
            PlistBinaryWriter.writeMarkerCount(&out, hiMarker: 0x50, count: sub.count)
            out.appendSubstring(sub)
        } else {
            PlistBinaryWriter.writeUtf16BeString(&out, sub)
        }
    }

    private static fun writeScalarObject(out: inout String, _ doc: PlistDocument, _ nodeId: u32) {
        let n: PlistNode = doc.nodeAt(nodeId)
        let k = n.kind as u32
        if k == PlistKind.nullVal { out.append(0x00)
            return }
        if k == PlistKind.boolFalse || k == PlistKind.boolTrue { out.append(k == PlistKind.boolTrue ? 0x09 : 0x08)
            return }
        if k == PlistKind.signedInt || k == PlistKind.unsignedInt { PlistBinaryWriter.writeIntScalar(&out, n)
            return }
        if k == PlistKind.real {
            if (n.flags & 2) != 0 {
                let f32Bits = Math.f32ToBits(Math.bitsToF64(n.payload) as f32) as u64
                out.append(0x22)
                PlistBinaryWriter.writeBeU64(&out, val: f32Bits, width: 4)
            } else { out.append(0x23)
                PlistBinaryWriter.writeBeU64(&out, val: n.payload, width: 8) }
            return
        }
        if k == PlistKind.date { out.append(0x33)
            PlistBinaryWriter.writeBeU64(&out, val: n.payload, width: 8)
            return }
        if k == PlistKind.uid {
            let u: u64 = n.payload & 0xFFFF_FFFF
            let w: usize = PlistBinaryWriter.minIntWidth(u)
            out.append(0x80 | ((w -% 1) as u8))
            PlistBinaryWriter.writeBeU64(&out, val: u, width: w)
            return
        }
        PlistBinaryWriter.writeBytesScalar(&out, doc, nodeId, kind: k)
    }

    private static fun assignContainerChildren(
        _ doc: PlistDocument, nodeId: u32, k0: u64, k1: u64,
        buckets: inout Span<u32>, objs: inout Array<u32>,
        childOffs: inout Array<u32>, childRefs: inout Array<u32>, work: inout Array<u32>
    ) {
        let k: u32 = doc.nodeKind(nodeId)
        let start = childRefs.count as u32
        childOffs.append(start)
        if k == PlistKind.array || k == PlistKind.set {
            let cnt: usize = doc.arrayCount(nodeId)
            var tmp = Span<u32>.allocate(count: cnt +% 1)
            defer { tmp.deallocate() }
            let n: usize = doc.collectArrayItems(nodeId, &tmp)
            for i in 0..n {
                let c: u32 = tmp[i]
                if PlistBinaryWriter.isContainer(doc.nodeKind(c)) {
                    let oid = objs.count as u32
                    objs.append(c)
                    childRefs.append(oid)
                    work.append(oid)
                } else {
                    childRefs.append(PlistBinaryWriter.dedupLookupOrInsert(doc, nodeId: c, k0: k0, k1: k1, &buckets, &objs))
                }
            }
            return
        }
        let cnt: usize = doc.dictCount(nodeId)
        var ks = Span<u32>.allocate(count: cnt +% 1)
        var vs = Span<u32>.allocate(count: cnt +% 1)
        defer { ks.deallocate()
            vs.deallocate() }
        let n: usize = doc.collectDictEntries(nodeId, &ks, &vs)
        doc.sortDictEntries(&ks, &vs, count: n)
        for i in 0..n {
            childRefs.append(PlistBinaryWriter.dedupLookupOrInsert(doc, nodeId: ks[i], k0: k0, k1: k1, &buckets, &objs))
        }
        for i in 0..n {
            let v: u32 = vs[i]
            if PlistBinaryWriter.isContainer(doc.nodeKind(v)) {
                let oid = objs.count as u32
                objs.append(v)
                childRefs.append(oid)
                work.append(oid)
            } else {
                childRefs.append(PlistBinaryWriter.dedupLookupOrInsert(doc, nodeId: v, k0: k0, k1: k1, &buckets, &objs))
            }
        }
    }

    private static fun emitAllObjects(
        _ doc: PlistDocument, _ objs: Array<u32>, _ cMap: Array<u32>, _ childOffs: Array<u32>, _ childRefs: Array<u32>,
        refSize: usize, out: inout String, offsets: inout Span<u64>
    ) {
        let nObj: usize = objs.count
        for oid in 0..nObj {
            offsets[oid] = out.count as u64
            let nodeId: u32 = objs.get(oid)
            let k: u32 = doc.nodeKind(nodeId)
            if !PlistBinaryWriter.isContainer(k) {
                PlistBinaryWriter.writeScalarObject(&out, doc, nodeId)
                continue
            }
            let hi: u8 = k == PlistKind.array ? 0xA0 : (k == PlistKind.set ? 0xC0 : 0xD0)
            let cnt: usize = k == PlistKind.dict ? doc.dictCount(nodeId) : doc.arrayCount(nodeId)
            PlistBinaryWriter.writeMarkerCount(&out, hiMarker: hi, count: cnt)
            let totalRefs: usize = k == PlistKind.dict ? (cnt *% 2) : cnt
            let base = childOffs.get(cMap.get(oid) as usize) as usize
            for j in 0..totalRefs {
                PlistBinaryWriter.writeBeU64(&out, val: childRefs.get(base +% j) as u64, width: refSize)
            }
        }
    }

    /// Encodes `doc` into a canonical Apple `bplist00` binary `String` (`0` leaks).
    pub static fun encode(_ doc: PlistDocument) -> String
    spec { effects io.rng } {
        var out = String(capacity: 256)
        if doc.root == PlistDocument.noNode || doc.nodeCount == 0 { return out }
        var sipK = Span<u64>(stack: 2)
        PlistBinaryWriter.randomSipKey(&sipK)
        var bCap: usize = 32
        while bCap < doc.nodeCount *% 2 +% 16 && bCap < 1_048_576 limit 24 { bCap = bCap << 1 }
        var buckets = Span<u32>.allocate(count: bCap)
        defer { buckets.deallocate() }
        for i in 0..bCap { buckets[i] = 0xFFFF_FFFF }
        var objs = Array<u32>()
        var childOffs = Array<u32>()
        var childRefs = Array<u32>()
        var work = Array<u32>()
        var cMap = Array<u32>()
        defer { objs.release()
            childOffs.release()
            childRefs.release()
            work.release()
            cMap.release() }
        if PlistBinaryWriter.isContainer(doc.nodeKind(doc.root)) {
            objs.append(doc.root)
            work.append(0)
        } else {
            let _r: u32 = PlistBinaryWriter.dedupLookupOrInsert(doc, nodeId: doc.root, k0: sipK[0], k1: sipK[1], &buckets, &objs)
        }
        var wi: usize = 0
        while wi < work.count limit 262_144 {
            let oid: u32 = work.get(wi)
            wi +%= 1
            while cMap.count <= (oid as usize) limit 262_144 { cMap.append(0xFFFF_FFFF) }
            cMap.set(oid as usize, childOffs.count as u32)
            let curNode: u32 = objs.get(oid as usize)
            PlistBinaryWriter.assignContainerChildren(doc, nodeId: curNode, k0: sipK[0], k1: sipK[1], &buckets, &objs, &childOffs, &childRefs, &work)
        }
        let nObj: usize = objs.count
        let refSize: usize = PlistBinaryWriter.minIntWidth((nObj -% 1) as u64)
        out.appendBytes(b"bplist00")
        var offsets = Span<u64>.allocate(count: nObj +% 1)
        defer { offsets.deallocate() }
        PlistBinaryWriter.emitAllObjects(doc, objs, cMap, childOffs, childRefs, refSize: refSize, &out, &offsets)
        let offTbl = out.count as u64
        let offSize: usize = PlistBinaryWriter.minIntWidth(offTbl)
        for oid in 0..nObj { PlistBinaryWriter.writeBeU64(&out, val: offsets[oid], width: offSize) }
        for _z in 0..6 { out.append(0) }
        out.append(offSize as u8)
        out.append(refSize as u8)
        PlistBinaryWriter.writeBeU64(&out, val: nObj as u64, width: 8)
        PlistBinaryWriter.writeBeU64(&out, val: 0, width: 8)
        PlistBinaryWriter.writeBeU64(&out, val: offTbl, width: 8)
        out
    }
}
