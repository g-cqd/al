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
use al.std.ml.low_prec_fp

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

    private static fun scalePow2Loop(_ v: f32, exp: i32) -> f32 {
        var mag: f32 = v
        var e: i32 = exp
        while e >= 16 limit 16 {
            mag *= 65536.0
            e -= 16
        }
        while e <= -16 limit 16 {
            mag *= 0.0000152587890625
            e += 16
        }
        while e > 0 limit 16 {
            mag *= 2.0
            e -= 1
        }
        while e < 0 limit 16 {
            mag *= 0.5
            e += 1
        }
        mag
    }

    private static fun f32BitsToFloat(_ bits: u32) -> f32 {
        let neg: bool = (bits & 0x8000_0000) != 0
        let exp: u32 = (bits >> 23) & 0xFF
        let frac: u32 = bits & 0x7F_FFFF
        if exp == 0 {
            if frac == 0 {
                return neg ? -0.0 : 0.0
            }
            let mag: f32 = HfWeightLoader.scalePow2Loop(frac as f32, exp: -149)
            return neg ? (0.0 - mag) : mag
        }
        if exp == 0xFF {
            if frac == 0 {
                let inf: f32 = 1.0 / 0.0
                return neg ? (0.0 - inf) : inf
            }
            return 0.0 / 0.0
        }
        let mag: f32 = HfWeightLoader.scalePow2Loop((8_388_608 +% frac) as f32, exp: (exp as i32) - 150)
        neg ? (0.0 - mag) : mag
    }

    private static fun decodeRawToF32(_ raw: Span<u8>, dtype: u32, count: usize, dst: inout Span<f32>, dstOff: usize) {
        if dtype == 0 {
            for i in 0..count {
                dst[dstOff +% i] = HfWeightLoader.f32BitsToFloat(HfWeightLoader.readU32LE(raw, at: i *% 4))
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
        for i in 0..count {
            dst[dstOff +% i] = LowPrecFp.bf16ToF32(HfWeightLoader.readU16LE(raw, at: i *% 2))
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
}
