/// Verified Zero-Copy On-Disk GGUF v2/v3 Binary Reader (`proven mod al.std.ml.gguf_loader`).
///
/// Parses real `.gguf` metadata KV pairs (`general.alignment`, `*.block_count`, `*.embedding_length`,
/// `*.attention.head_count`, `*.attention.head_count_kv`, etc.) and tensor descriptor tables with full
/// Basalt anti-DoS count ceilings and §4.4 per-tensor `general.alignment` enforcement, returning verified
/// file-byte spans ready for direct zero-copy `KQuant.matVecQ4K` / `BlockDequant.dotQ4ZeroF32` / `NnOps.matVecQ8Zero`.
///
/// ```al
/// expect(GgufLoader.ggmlTypeToScheme(12) == 22 && GgufLoader.ggmlTypeToScheme(2) == 10 && GgufLoader.ggmlTypeToScheme(999) == 99)
/// ```
proven mod al.std.ml.gguf_loader

use al.std.core.endian
use al.std.io.mmap
use al.std.ml.gguf_safetensors
use al.std.ml.quant_types
use al.std.text.string
use al.std.text.text_stream

/// Summary of a parsed GGUF v2/v3 file layout (`TextOutputStreamable`, `Sendable`).
pub struct GgufParsedLayout: TextOutputStreamable, Sendable {
    /// `true` iff magic, version, metadata walk, and data-section alignment all succeeded.
    pub let ok: bool
    /// GGUF version (`2` or `3`).
    pub let version: u32
    /// Number of tensor descriptors in the file.
    pub let tensorCount: u64
    /// Number of metadata key-value pairs in the file.
    pub let metadataCount: u64
    /// Byte offset where the tensor descriptor table starts.
    pub let tensorTableOffset: u64
    /// `general.alignment` (default `32`, multiple of `8`).
    pub let alignment: u64
    /// Aligned byte offset where the tensor payload section starts.
    pub let dataOffset: u64
    /// Total file size in bytes.
    pub let fileBytes: u64

    private static fun appendLit(_ lit: Span<u8>, dst: inout Span<u8>, at pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = pos
        for i in 0..lit.count {
            if p >= dst.count { return dst.count +% 1 }
            dst[p] = lit[i]
            p +%= 1
        }
        p
    }

    private static fun appendLabeledU64(_ label: Span<u8>, _ val: u64, dst: inout Span<u8>, at pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = GgufParsedLayout.appendLit(label, &dst, at: pos)
        if p > dst.count { return dst.count +% 1 }
        var nb = Span<u8>(stack: 24)
        let n: usize = TextFormatBuf.formatU64(val, into: &nb)
        GgufParsedLayout.appendLit(nb[0..n], &dst, at: p)
    }

    /// `TextOutputStreamable`: formats GGUF version, tensor/meta counts, alignment, and offsets (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        if !self.ok { return out.write(text: b"GgufLayout(invalid)") }
        var buf = Span<u8>(stack: 128)
        var p: usize = GgufParsedLayout.appendLabeledU64(b"GgufLayout(v", self.version as u64, &buf, at: 0)
        p = GgufParsedLayout.appendLabeledU64(b" tensors=", self.tensorCount, &buf, at: p)
        p = GgufParsedLayout.appendLabeledU64(b" meta=", self.metadataCount, &buf, at: p)
        p = GgufParsedLayout.appendLabeledU64(b" align=", self.alignment, &buf, at: p)
        p = GgufParsedLayout.appendLabeledU64(b" dataOff=", self.dataOffset, &buf, at: p)
        p = GgufParsedLayout.appendLabeledU64(b" bytes=", self.fileBytes, &buf, at: p)
        p = GgufParsedLayout.appendLit(b")", &buf, at: p)
        p <= buf.count && out.write(text: buf[0..p])
    }

    /// Formats this GGUF layout summary into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }
}

/// Verified GGUF tensor lookup result with absolute file offset and GGML type tag (`TextOutputStreamable`, `Sendable`).
pub struct GgufTensorEntry: TextOutputStreamable, Sendable {
    /// `true` iff tensor name matched and its `[fileOffset .. fileOffset + byteCount)` passed alignment & file-bounds checks.
    pub let ok: bool
    /// GGML type ID (`0=F32`, `1=F16`, `2=Q4_0`, `3=Q4_1`, `8=Q8_0`, `12=Q4_K`, `14=Q6_K`, `30=BF16`).
    pub let ggmlType: u32
    /// Mapped `QuantSchemeId` tag (`0=F32`, `1=F16`, `2=BF16`, `10=Q4_0`, `11=Q4_1`, `14=Q8_0`, `22=Q4_K`, `24=Q6_K`).
    pub let schemeId: u32
    /// Total scalar elements (`product(dims)`).
    pub let elementCount: u64
    /// Absolute byte offset in the `.gguf` file (`dataOffset + relOffset`).
    pub let fileOffset: u64
    /// Exact byte length of the quantized or dense tensor payload.
    pub let byteCount: u64

    /// `TextOutputStreamable`: formats GGML type, scheme, element count, offset, and byte length (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        if !self.ok { return out.write(text: b"GgufTensor(invalid)") }
        var bG = Span<u8>(stack: 16)
        var bS = Span<u8>(stack: 16)
        var bE = Span<u8>(stack: 24)
        var bO = Span<u8>(stack: 24)
        var bB = Span<u8>(stack: 24)
        let nG: usize = TextFormatBuf.formatU64(self.ggmlType as u64, into: &bG)
        let nS: usize = TextFormatBuf.formatU64(self.schemeId as u64, into: &bS)
        let nE: usize = TextFormatBuf.formatU64(self.elementCount, into: &bE)
        let nO: usize = TextFormatBuf.formatU64(self.fileOffset, into: &bO)
        let nB: usize = TextFormatBuf.formatU64(self.byteCount, into: &bB)
        out.write(text: b"GgufTensor(ggml=") && out.write(text: bG[0..nG])
            && out.write(text: b" scheme=") && out.write(text: bS[0..nS])
            && out.write(text: b" elems=") && out.write(text: bE[0..nE])
            && out.write(text: b" off=") && out.write(text: bO[0..nO])
            && out.write(text: b" bytes=") && out.write(text: bB[0..nB]) && out.write(text: b")")
    }

    /// Formats this GGUF tensor entry into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }
}

/// `al` GGUF v2/v3 binary cursor & tensor lookup reader over `MappedWeightFile`.
pub struct GgufLoader: Sendable {
    private static fun readU32(_ buf: Span<u8>, at off: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 4 <= buf.count && buf.count <= 1_000_000_000
    } {
        Endian.loadLE32(buf, at: off)
    }

    private static fun readU64(_ buf: Span<u8>, at off: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 8 <= buf.count && buf.count <= 1_000_000_000
    } {
        Endian.loadLE64(buf, at: off)
    }

    private static fun bytesEqual(_ buf: Span<u8>, off: usize, len: usize, _ lit: Span<u8>) -> bool {
        if len != lit.count || off > buf.count || buf.count -% off < len {
            return false
        }
        for i in 0..len {
            if buf[off +% i] != lit[i] {
                return false
            }
        }
        true
    }

    /// Maps a GGUF `ggml_type` integer to `QuantSchemeId` (`99` if unrecognized).
    pub static fun ggmlTypeToScheme(_ ggmlType: u32) -> u32 {
        if ggmlType == 0 {
            return 0
        }
        if ggmlType == 1 {
            return 1
        }
        if ggmlType == 30 {
            return 2
        }
        if ggmlType == 2 {
            return 10
        }
        if ggmlType == 3 {
            return 11
        }
        if ggmlType == 8 {
            return 14
        }
        if ggmlType == 12 {
            return 22
        }
        ggmlType == 14 ? 24 : 99
    }

    /// Scalar byte width for GGUF metadata value type (`0..=12`, excluding strings/arrays).
    private static fun scalarTypeBytes(_ valType: u32) -> usize {
        if valType == 0 || valType == 1 || valType == 7 {
            return 1
        }
        if valType == 2 || valType == 3 {
            return 2
        }
        if valType == 4 || valType == 5 || valType == 6 {
            return 4
        }
        (valType == 10 || valType == 11 || valType == 12) ? 8 : 0
    }

    private static fun skipMetaArray(_ hdr: Span<u8>, pos: inout Span<usize>) -> bool {
        let p: usize = pos[0]
        if p +% 12 > hdr.count {
            return false
        }
        let elemTy: u32 = GgufLoader.readU32(hdr, at: p)
        let count = GgufLoader.readU64(hdr, at: p +% 4) as usize
        pos[0] = p +% 12
        let elemW: usize = GgufLoader.scalarTypeBytes(elemTy)
        if elemW > 0 {
            if count > (hdr.count -% pos[0]) / elemW {
                return false
            }
            pos[0] = pos[0] +% count *% elemW
            return true
        }
        if elemTy != 8 {
            return false
        }
        for _i in 0..count {
            if !GgufLoader.skipMetaValue(hdr, valType: 8, &pos) {
                return false
            }
        }
        true
    }

    /// Advances `pos[0]` past one GGUF metadata value of type `valType`; returns `false` on truncation/bad type.
    private static fun skipMetaValue(_ hdr: Span<u8>, valType: u32, pos: inout Span<usize>) -> bool {
        let p: usize = pos[0]
        if valType == 8 {
            if p +% 8 > hdr.count {
                return false
            }
            let sLen = GgufLoader.readU64(hdr, at: p) as usize
            if sLen > hdr.count -% (p +% 8) {
                return false
            }
            pos[0] = p +% 8 +% sLen
            return true
        }
        if valType == 9 {
            return GgufLoader.skipMetaArray(hdr, &pos)
        }
        let w: usize = GgufLoader.scalarTypeBytes(valType)
        if w == 0 || p +% w > hdr.count {
            return false
        }
        pos[0] = p +% w
        true
    }

    private static fun walkMetadata(_ hdrBuf: Span<u8>, mCnt: usize, pos: inout Span<usize>, outAlign: inout Span<u64>) -> bool {
        for _m in 0..mCnt {
            if pos[0] +% 8 > hdrBuf.count {
                return false
            }
            let kLen = GgufLoader.readU64(hdrBuf, at: pos[0]) as usize
            let kOff: usize = pos[0] +% 8
            if kLen > hdrBuf.count -% kOff || kOff +% kLen +% 4 > hdrBuf.count {
                return false
            }
            let vType: u32 = GgufLoader.readU32(hdrBuf, at: kOff +% kLen)
            pos[0] = kOff +% kLen +% 4
            if vType == 4 && GgufLoader.bytesEqual(hdrBuf, off: kOff, len: kLen, b"general.alignment") && pos[0] +% 4 <= hdrBuf.count {
                outAlign[0] = GgufLoader.readU32(hdrBuf, at: pos[0]) as u64
            }
            if !GgufLoader.skipMetaValue(hdrBuf, valType: vType, &pos) {
                return false
            }
        }
        true
    }

    private static fun skipTensorTable(_ hdrBuf: Span<u8>, tCnt: usize, pos: inout Span<usize>) -> bool {
        for _t in 0..tCnt {
            if pos[0] +% 8 > hdrBuf.count {
                return false
            }
            let nLen = GgufLoader.readU64(hdrBuf, at: pos[0]) as usize
            let afterName: usize = pos[0] +% 8 +% nLen
            if nLen > 4096 || afterName +% 4 > hdrBuf.count {
                return false
            }
            let rank = GgufLoader.readU32(hdrBuf, at: afterName) as usize
            if rank > 4 || afterName +% 4 +% rank *% 8 +% 12 > hdrBuf.count {
                return false
            }
            pos[0] = afterName +% 4 +% rank *% 8 +% 12
        }
        true
    }

    private static fun failLayout() -> GgufParsedLayout {
        GgufParsedLayout(ok: false, version: 0, tensorCount: 0, metadataCount: 0, tensorTableOffset: 0, alignment: 32, dataOffset: 0, fileBytes: 0)
    }

    private static fun failTensor() -> GgufTensorEntry {
        GgufTensorEntry(ok: false, ggmlType: 0, schemeId: 99, elementCount: 0, fileOffset: 0, byteCount: 0)
    }

    /// Parses GGUF header, walks metadata (extracting `general.alignment`), skips tensor descriptors,
    /// and computes the exact aligned `dataOffset` from a header buffer `hdrBuf` (`hdrBuf.count <= fileBytes`).
    pub static fun parseLayoutFromBuffer(_ hdrBuf: Span<u8>, fileBytes: u64) -> GgufParsedLayout {
        let gh: GgufHeaderCheck = WeightFormatValidator.validateGgufHeader(hdrBuf, fileBytes: fileBytes)
        if !gh.ok {
            return GgufLoader.failLayout()
        }
        var pos = Span<usize>(stack: 1)
        pos[0] = 24
        var alignSlot = Span<u64>(stack: 1)
        alignSlot[0] = 32
        if !GgufLoader.walkMetadata(hdrBuf, mCnt: gh.metadataCount as usize, &pos, &alignSlot) {
            return GgufLoader.failLayout()
        }
        let tableOff = pos[0] as u64
        if !GgufLoader.skipTensorTable(hdrBuf, tCnt: gh.tensorCount as usize, &pos) {
            return GgufLoader.failLayout()
        }
        let dOff: u64 = WeightFormatValidator.alignUpChecked(offset: pos[0] as u64, alignment: alignSlot[0])
        if dOff == 0 || dOff > fileBytes {
            return GgufLoader.failLayout()
        }
        GgufParsedLayout(
            ok: true, version: gh.version, tensorCount: gh.tensorCount, metadataCount: gh.metadataCount,
            tensorTableOffset: tableOff, alignment: alignSlot[0], dataOffset: dOff, fileBytes: fileBytes
        )
    }

    private static fun buildVerifiedTensor(
        _ hdrBuf: Span<u8>, _ layout: GgufParsedLayout, dimsOff: usize, rank: usize, ggmlTy: u32, relOff: u64
    ) -> GgufTensorEntry {
        var elems: u64 = 1
        for d in 0..rank {
            elems = elems *% GgufLoader.readU64(hdrBuf, at: dimsOff +% d *% 8)
        }
        let scheme: u32 = GgufLoader.ggmlTypeToScheme(ggmlTy)
        let bc: TensorByteCheck = QuantTypes.checkedTensorBytes(scheme: scheme, elements: elems)
        if scheme == 99 || !bc.ok {
            return GgufLoader.failTensor()
        }
        let sp: VerifiedTensorSpan = WeightFormatValidator.validateGgufTensorSpan(
            dataOffset: layout.dataOffset, tensorOffset: relOff, byteCount: bc.bytes,
            alignment: layout.alignment, fileBytes: layout.fileBytes
        )
        if !sp.ok {
            return GgufLoader.failTensor()
        }
        GgufTensorEntry(
            ok: true, ggmlType: ggmlTy, schemeId: scheme, elementCount: elems,
            fileOffset: sp.fileOffset, byteCount: sp.byteCount
        )
    }

    /// Looks up tensor `targetName` inside the parsed GGUF header buffer and enforces Basalt §4.4 alignment + file bounds.
    pub static fun findTensor(_ hdrBuf: Span<u8>, _ layout: GgufParsedLayout, targetName: Span<u8>) -> GgufTensorEntry {
        if !layout.ok {
            return GgufLoader.failTensor()
        }
        var p = layout.tensorTableOffset as usize
        let tCnt = layout.tensorCount as usize
        for _t in 0..tCnt {
            if p +% 8 > hdrBuf.count {
                return GgufLoader.failTensor()
            }
            let nLen = GgufLoader.readU64(hdrBuf, at: p) as usize
            let nOff: usize = p +% 8
            if nLen > 4096 || nOff +% nLen +% 4 > hdrBuf.count {
                return GgufLoader.failTensor()
            }
            let rank = GgufLoader.readU32(hdrBuf, at: nOff +% nLen) as usize
            let dimsOff: usize = nOff +% nLen +% 4
            if rank > 4 || dimsOff +% rank *% 8 +% 12 > hdrBuf.count {
                return GgufLoader.failTensor()
            }
            let matched: bool = GgufLoader.bytesEqual(hdrBuf, off: nOff, len: nLen, targetName)
            let ggmlTy: u32 = GgufLoader.readU32(hdrBuf, at: dimsOff +% rank *% 8)
            let relOff: u64 = GgufLoader.readU64(hdrBuf, at: dimsOff +% rank *% 8 +% 4)
            p = dimsOff +% rank *% 8 +% 12
            if matched {
                return GgufLoader.buildVerifiedTensor(hdrBuf, layout, dimsOff: dimsOff, rank: rank, ggmlTy: ggmlTy, relOff: relOff)
            }
        }
        GgufLoader.failTensor()
    }
}

test "GgufLoader parses real GGUF v3 binary metadata, tensor descriptors & verifies Q4_K placement" {
    // Build a real valid GGUF v3 file on disk:
    // 24B header (v3, 1 tensor, 1 metadata "general.alignment" = 32), tensor "blk.0.attn_q.weight" (256 elems, Q4_K=12, relOff=0)
    var img = Span<u8>(stack: 320)
    // Magic "GGUF", ver=3, tensorCount=1, metadataCount=1
    img[0] = 0x47
    img[1] = 0x47
    img[2] = 0x55
    img[3] = 0x46
    img[4] = 3
    img[8] = 1
    img[16] = 1
    // Metadata key "general.alignment" (len=17) at offset 24
    let key: Span<u8> = b"general.alignment"
    img[24] = 17
    for i in 0..17 {
        img[32 +% i] = key[i]
    }
    // valType=4 (u32) at 49, value=32 at 53 -> ends at 57
    img[49] = 4
    img[53] = 32
    // Tensor descriptor at 57: name "blk.0.attn_q.weight" (len=19)
    let tName: Span<u8> = b"blk.0.attn_q.weight"
    img[57] = 19
    for i in 0..19 {
        img[65 +% i] = tName[i]
    }
    // rank=1 at 84, dim0=256 at 88, ggmlType=12 (Q4_K) at 96, relOff=0 at 100 -> ends at 108 -> align32 => dataOffset=128
    img[84] = 1
    img[88] = 0
    img[89] = 1
    img[96] = 12
    // Data section [128 .. 128 + 144 = 272] <= 320
    let path: Str = "/tmp/al_gguf_loader_test.gguf"
    expect(MappedWeightFile.writeRawFile(path, img))
    let mapped: MappedWeightFile = MappedWeightFile.openReadOnlyShared(path)
    expect(mapped.isMapped && mapped.byteCount == 320)
    var hdr = Span<u8>(stack: 128)
    expect(mapped.readInto(offset: 0, &hdr, count: 128))
    let layout: GgufParsedLayout = GgufLoader.parseLayoutFromBuffer(hdr, fileBytes: mapped.byteCount as u64)
    expect(layout.ok && layout.version == 3 && layout.alignment == 32 && layout.dataOffset == 128)
    let ent: GgufTensorEntry = GgufLoader.findTensor(hdr, layout, targetName: tName)
    let _u: bool = mapped.unmap()
    let _rm: bool = MappedWeightFile.removeFile(path)
    expect(ent.ok && ent.ggmlType == 12 && ent.schemeId == 22 && ent.elementCount == 256 && ent.fileOffset == 128 && ent.byteCount == 144)
}
