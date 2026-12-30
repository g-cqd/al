/// Verified Hugging Face Weight Loader & Zero-Copy Safetensors Reader (`proven mod al.std.ml.hf_loader`).
///
/// Bridges the `proven mod` `mmap` boundary (`al.std.io.mmap`) with the pure Safetensors &
/// `config.json` validators (`al.std.ml.gguf_safetensors`, `al.std.ml.hf_config`), converting real on-disk
/// `F32`, `F16`, and `BF16` tensors into contiguous `f32` `Span`s with strict bounds and alignment checks.
///
/// ```al
/// let missing: HfModelConfig = HfWeightLoader.loadConfigFile("/tmp/nonexistent_al_hf_cfg.json")
/// expect(!missing.ok)
/// ```
proven mod al.std.ml.hf_loader

use al.std.core.endian
use al.std.io.mmap
use al.std.ml.gguf_safetensors
use al.std.ml.hf_config

/// Result of reading a raw Safetensors header from a mapped file.
pub struct MappedSafetensorsHeader: Sendable {
    /// `true` iff the file header passed all bounds, JSON, and even-`dataOffset` checks.
    pub let ok: bool
    /// Exact JSON header byte length.
    pub let headerBytes: usize
    /// Byte offset where the tensor data section starts (`8 + headerBytes`).
    pub let dataOffset: u64
    /// Total file size in bytes.
    pub let fileBytes: u64
}

/// `al` Hugging Face file loader for `config.json` and zero-copy `.safetensors` archives.
pub struct HfWeightLoader: Sendable {
    /// Reads and validates a Hugging Face `config.json` directly from disk via `MappedWeightFile`
    /// (zero heap allocations for configs `<= 4 KiB`).
    pub static fun loadConfigFile(_ path: Str) -> HfModelConfig
    spec { effects io.fs, io.mmap } {
        let mapped: MappedWeightFile = MappedWeightFile.openReadOnlyShared(path)
        if !mapped.isMapped || mapped.byteCount == 0 || mapped.byteCount > 65_536 {
            let _u: bool = mapped.unmap()
            return HfConfigParser.parseConfigJson(b"")
        }
        let len: usize = mapped.byteCount
        if len <= 4096 {
            var stk = Span<u8>(stack: 4096)
            let ok: bool = mapped.readInto(offset: 0, &stk, count: len)
            let _u: bool = mapped.unmap()
            return ok ? HfConfigParser.parseConfigJson(stk[0..len]) : HfConfigParser.parseConfigJson(b"")
        }
        var buf = Span<u8>(heap: len)
        let readOk: bool = mapped.readInto(offset: 0, &buf, count: len)
        let _u: bool = mapped.unmap()
        readOk ? HfConfigParser.parseConfigJson(buf) : HfConfigParser.parseConfigJson(b"")
    }

    /// Validates the 8-byte length prefix & header framing of an already-mapped `.safetensors` file.
    pub static fun inspectSafetensors(_ mapped: MappedWeightFile) -> MappedSafetensorsHeader {
        if !mapped.isMapped || mapped.byteCount < 10 {
            return MappedSafetensorsHeader(ok: false, headerBytes: 0, dataOffset: 0, fileBytes: 0)
        }
        var prefix = Span<u8>(stack: 16)
        if !mapped.readInto(offset: 0, &prefix, count: 9) {
            return MappedSafetensorsHeader(ok: false, headerBytes: 0, dataOffset: 0, fileBytes: 0)
        }
        let fBytes = mapped.byteCount as u64
        let sh: SafetensorsHeaderCheck = WeightFormatValidator.validateSafetensorsHeader(prefix, fileBytes: fBytes)
        if !sh.ok || sh.headerBytes > 65_536 {
            return MappedSafetensorsHeader(ok: false, headerBytes: 0, dataOffset: 0, fileBytes: fBytes)
        }
        MappedSafetensorsHeader(ok: true, headerBytes: sh.headerBytes as usize, dataOffset: sh.dataOffset, fileBytes: fBytes)
    }

    /// Reads the raw JSON header bytes of a mapped `.safetensors` file into `outJson[0..hdr.headerBytes)`.
    pub static fun readHeaderJson(_ mapped: MappedWeightFile, _ hdr: MappedSafetensorsHeader, outJson: inout Span<u8>) -> bool {
        if !hdr.ok || hdr.headerBytes > outJson.count {
            return false
        }
        mapped.readInto(offset: 8, &outJson, count: hdr.headerBytes)
    }

    /// Reads little-endian IEEE-754 `f32` bit pattern from `buf[off..off+4)`, backed by [[Endian.loadLE32]].
    private static fun readU32LE(_ buf: Span<u8>, at off: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 4 <= buf.count && buf.count <= 1_000_000_000
    } {
        Endian.loadLE32(buf, at: off)
    }

    private static fun readU16LE(_ buf: Span<u8>, at off: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 2 <= buf.count && buf.count <= 1_000_000_000
    } {
        Endian.loadLE16(buf, at: off)
    }

    private static fun decodeRawToF32(_ raw: Span<u8>, dtype: u32, count: usize, dst: inout Span<f32>, dstOff: usize) {
        if dtype == 0 {
            var i: usize = 0
            while i +% 4 <= count limit 16_777_216 {
                let bOff: usize = i *% 4
                let v = Simd4<f32>.make(
                    Math.bitsToF32(HfWeightLoader.readU32LE(raw, at: bOff)),
                    Math.bitsToF32(HfWeightLoader.readU32LE(raw, at: bOff +% 4)),
                    Math.bitsToF32(HfWeightLoader.readU32LE(raw, at: bOff +% 8)),
                    Math.bitsToF32(HfWeightLoader.readU32LE(raw, at: bOff +% 12))
                )
                v.store(&dst, at: dstOff +% i)
                i +%= 4
            }
            while i < count limit 4 {
                dst[dstOff +% i] = Math.bitsToF32(HfWeightLoader.readU32LE(raw, at: i *% 4))
                i +%= 1
            }
            return
        }
        if dtype == 1 {
            var i: usize = 0
            while i +% 4 <= count limit 16_777_216 {
                Simd4<f32>.loadF16(raw, at: i *% 2).store(&dst, at: dstOff +% i)
                i +%= 4
            }
            while i < count limit 4 {
                dst[dstOff +% i] = Math.f16BitsToF32(HfWeightLoader.readU16LE(raw, at: i *% 2))
                i +%= 1
            }
            return
        }
        var i: usize = 0
        while i +% 4 <= count limit 16_777_216 {
            let bOff: usize = i *% 2
            let v = Simd4<f32>.make(
                Math.bitsToF32((HfWeightLoader.readU16LE(raw, at: bOff) as u32) << 16),
                Math.bitsToF32((HfWeightLoader.readU16LE(raw, at: bOff +% 2) as u32) << 16),
                Math.bitsToF32((HfWeightLoader.readU16LE(raw, at: bOff +% 4) as u32) << 16),
                Math.bitsToF32((HfWeightLoader.readU16LE(raw, at: bOff +% 6) as u32) << 16)
            )
            v.store(&dst, at: dstOff +% i)
            i +%= 4
        }
        while i < count limit 4 {
            dst[dstOff +% i] = Math.bitsToF32((HfWeightLoader.readU16LE(raw, at: i *% 2) as u32) << 16)
            i +%= 1
        }
    }

    private static fun readAndDecodeRaw(
        _ mapped: MappedWeightFile, offset: usize, nBytes: usize, dtype: u8, count: usize, dst: inout Span<f32>, dstOff: usize
    ) -> bool {
        if nBytes <= 4096 {
            var stk = Span<u8>(stack: 4096)
            if !mapped.readInto(offset: offset, &stk, count: nBytes) { return false }
            HfWeightLoader.decodeRawToF32(stk, dtype: dtype, count: count, &dst, dstOff: dstOff)
            return true
        }
        var raw = Span<u8>(heap: nBytes)
        if !mapped.readInto(offset: offset, &raw, count: nBytes) { return false }
        HfWeightLoader.decodeRawToF32(raw, dtype: dtype, count: count, &dst, dstOff: dstOff)
        true
    }

    /// Loads one verified `F32`, `F16`, or `BF16` tensor from `mapped` into `dst[dstOff .. dstOff + count)` as `f32`
    /// (zero heap allocations for tensors `<= 4 KiB`).
    pub static fun loadTensorAsF32(
        _ mapped: MappedWeightFile,
        _ entry: HfSafetensorsEntry,
        dst: inout Span<f32>,
        dstOff: usize
    ) -> bool {
        if !entry.ok || entry.byteCount == 0 || entry.byteCount > 67_108_864 {
            return false
        }
        let nBytes = entry.byteCount as usize
        let elemWidth: usize = entry.dtype == 0 ? 4 : (entry.dtype == 1 || entry.dtype == 2 ? 2 : 0)
        if elemWidth == 0 || (nBytes % elemWidth) != 0 {
            return false
        }
        let count: usize = nBytes / elemWidth
        if dstOff > dst.count || dst.count -% dstOff < count {
            return false
        }
        HfWeightLoader.readAndDecodeRaw(mapped, offset: entry.fileOffset as usize, nBytes: nBytes, dtype: entry.dtype, count: count, &dst, dstOff: dstOff)
    }
}

test "HfWeightLoader loads real F16/BF16/F32 tensors from mapped Safetensors & config.json" {
    let cfgPath: Str = "/tmp/al_hf_loader_cfg.json"
    let cfgBytes: Span<u8> = b"{\"model_type\":\"qwen2\",\"hidden_size\":16,\"num_hidden_layers\":1,\"num_attention_heads\":4,\"num_key_value_heads\":2,\"intermediate_size\":32,\"vocab_size\":8}"
    expect(MappedWeightFile.writeRawFile(cfgPath, cfgBytes))
    let cfg: HfModelConfig = HfWeightLoader.loadConfigFile(cfgPath)
    let _rmC: bool = MappedWeightFile.removeFile(cfgPath)
    expect(cfg.ok && cfg.family == 2 && cfg.hiddenSize == 16 && cfg.numKvHeads == 2)

    // Build a real Safetensors file with 2 F16 weights (1.0=0x3C00, -2.5=0xC100) and 2 BF16 weights (1.0=0x3F80, -3.5=0xC060)
    // Header length = 120 bytes (even -> dataOffset = 128, 8-byte aligned)
    let hdr: Span<u8> = b"{\"w_f16\":{\"dtype\":\"F16\",\"shape\":[2],\"data_offsets\":[0,4]},\"w_bf16\":{\"dtype\":\"BF16\",\"shape\":[2],\"data_offsets\":[4,8]}}   "
    let hLen: usize = hdr.count
    var img = Span<u8>(heap: 8 +% hLen +% 8)
    img[0] = (hLen & 0xFF) as u8
    img[1] = ((hLen >> 8) & 0xFF) as u8
    for i in 0..hLen {
        img[8 +% i] = hdr[i]
    }
    let dBase: usize = 8 +% hLen
    img[dBase] = 0x00
    img[dBase +% 1] = 0x3C
    img[dBase +% 2] = 0x00
    img[dBase +% 3] = 0xC1
    img[dBase +% 4] = 0x80
    img[dBase +% 5] = 0x3F
    img[dBase +% 6] = 0x60
    img[dBase +% 7] = 0xC0
    let stPath: Str = "/tmp/al_hf_loader_test.safetensors"
    expect(MappedWeightFile.writeRawFile(stPath, img))

    let mapped: MappedWeightFile = MappedWeightFile.openReadOnlyShared(stPath)
    let meta: MappedSafetensorsHeader = HfWeightLoader.inspectSafetensors(mapped)
    expect(meta.ok && meta.headerBytes == hLen)
    var hBuf = Span<u8>(heap: meta.headerBytes)
    expect(HfWeightLoader.readHeaderJson(mapped, meta, &hBuf))
    let e16: HfSafetensorsEntry = HfConfigParser.lookupSafetensorsTensor(hBuf, dataOffset: meta.dataOffset, fileBytes: meta.fileBytes, tensorName: b"w_f16")
    let eBf: HfSafetensorsEntry = HfConfigParser.lookupSafetensorsTensor(hBuf, dataOffset: meta.dataOffset, fileBytes: meta.fileBytes, tensorName: b"w_bf16")
    expect(e16.ok && eBf.ok)

    var out = Span<f32>(stack: 4)
    expect(HfWeightLoader.loadTensorAsF32(mapped, e16, &out, dstOff: 0))
    expect(HfWeightLoader.loadTensorAsF32(mapped, eBf, &out, dstOff: 2))
    let _u: bool = mapped.unmap()
    let _rmS: bool = MappedWeightFile.removeFile(stPath)
    expect(out[0] == 1.0 && out[1] == -2.5 && out[2] == 1.0 && out[3] == -3.5)

    // Verify 4-wide NEON + tail path for BF16/F32 in HfWeightLoader (6 elements = 1 SIMD vector + 2 tail)
    // Header length must be even so dataOffset = 8 + hLen2 is 8-byte aligned (120 bytes).
    let hdr2: Span<u8> = b"{\"w_bf6\":{\"dtype\":\"BF16\",\"shape\":[6],\"data_offsets\":[0,12]},\"w_f32\":{\"dtype\":\"F32\",\"shape\":[4],\"data_offsets\":[12,28]}} "
    let hLen2: usize = hdr2.count
    var img2 = Span<u8>(heap: 8 +% hLen2 +% 28)
    img2[0] = (hLen2 & 0xFF) as u8
    img2[1] = ((hLen2 >> 8) & 0xFF) as u8
    for i in 0..hLen2 {
        img2[8 +% i] = hdr2[i]
    }
    let d2: usize = 8 +% hLen2
    // 6 BF16 values: 1.0, -3.5, 2.0, -0.5, 8.0, -1.0
    img2[d2 +% 0] = 0x80
    img2[d2 +% 1] = 0x3F
    img2[d2 +% 2] = 0x60
    img2[d2 +% 3] = 0xC0
    img2[d2 +% 4] = 0x00
    img2[d2 +% 5] = 0x40
    img2[d2 +% 6] = 0x00
    img2[d2 +% 7] = 0xBF
    img2[d2 +% 8] = 0x00
    img2[d2 +% 9] = 0x41
    img2[d2 +% 10] = 0x80
    img2[d2 +% 11] = 0xBF
    // 4 F32 values: 1.0 (0x3F800000), -2.0 (0xC0000000), 3.0 (0x40400000), 0.5 (0x3F000000)
    let _e0: usize = Endian.storeLE32(&img2, at: d2 +% 12, 0x3F80_0000)
    let _e1: usize = Endian.storeLE32(&img2, at: d2 +% 16, 0xC000_0000)
    let _e2: usize = Endian.storeLE32(&img2, at: d2 +% 20, 0x4040_0000)
    let _e3: usize = Endian.storeLE32(&img2, at: d2 +% 24, 0x3F00_0000)
    let stPath2: Str = "/tmp/al_hf_loader_simd_test.safetensors"
    expect(MappedWeightFile.writeRawFile(stPath2, img2))
    let mapped2: MappedWeightFile = MappedWeightFile.openReadOnlyShared(stPath2)
    let meta2: MappedSafetensorsHeader = HfWeightLoader.inspectSafetensors(mapped2)
    expect(meta2.ok)
    var hBuf2 = Span<u8>(heap: meta2.headerBytes)
    expect(HfWeightLoader.readHeaderJson(mapped2, meta2, &hBuf2))
    let eBf6: HfSafetensorsEntry = HfConfigParser.lookupSafetensorsTensor(hBuf2, dataOffset: meta2.dataOffset, fileBytes: meta2.fileBytes, tensorName: b"w_bf6")
    let eF32: HfSafetensorsEntry = HfConfigParser.lookupSafetensorsTensor(hBuf2, dataOffset: meta2.dataOffset, fileBytes: meta2.fileBytes, tensorName: b"w_f32")
    var out2 = Span<f32>(stack: 10)
    expect(HfWeightLoader.loadTensorAsF32(mapped2, eBf6, &out2, dstOff: 0))
    expect(HfWeightLoader.loadTensorAsF32(mapped2, eF32, &out2, dstOff: 6))
    let _u2: bool = mapped2.unmap()
    let _rm2: bool = MappedWeightFile.removeFile(stPath2)
    expect(out2[0] == 1.0 && out2[1] == -3.5 && out2[2] == 2.0 && out2[3] == -0.5 && out2[4] == 8.0 && out2[5] == -1.0)
    expect(out2[6] == 1.0 && out2[7] == -2.0 && out2[8] == 3.0 && out2[9] == 0.5)
}
