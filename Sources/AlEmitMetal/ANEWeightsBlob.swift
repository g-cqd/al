public import Foundation

/// Hardware-verified Apple Neural Engine `weights/weight.bin` binary container (matches `BasaltANE`):
/// - Storage v1 (FP16): `u32 version=1` at `+0`, `u32 dtype=2` at `+4`; per-tensor header at `+64 + 64*i`
///   with `u32 magic=0xDEAD_BEEF`, `u32 version=1`, `u64 byteCount`, `u64 absoluteDataOffset`.
/// - Storage v2 (typed `fp16`/`int8`/`int4`): `u32 count` at `+0`, `u32 storageVersion=2` at `+4`;
///   per-tensor header at `+64 + 64*i` with `u32 magic=0xDEAD_BEEF`, `u32 dtypeTag`, `u64 byteCount`, `u64 offset`.
/// - Both the header table and every tensor payload are aligned to 4 KiB pages.
/// - `BLOBFILE(offset=uint64(...))` MUST point to the tensor's header offset (`+64 + 64*i`), never its payload.
public struct ANEWeightsBlob: Sendable, Equatable {
    public enum BlobDataType: UInt32, Sendable, Equatable {
        case fp16 = 1
        case fp32 = 2
        case int8 = 4
        case int4 = 8
        case uint4 = 11
    }

    public static let weightsPath = "@model_path/weights/weight.bin"
    public static let magic: UInt32 = 0xdead_beef
    private static let versionTag: UInt32 = 1
    private static let storageVersion2: UInt32 = 2
    private static let float16DataTypeTag: UInt32 = 2
    private static let headerTableOffset = 64
    private static let headerStride = 64
    private static let dataAlignment = 4096

    public let bytes: Data
    private let headerOffsets: [String: UInt64]

    public var byteCount: Int { bytes.count }

    /// Packs v1 FP16 weight constants (`BLOBFILE` offsets point at each 64-byte `0xDEAD_BEEF` header).
    public init(constants: [(name: String, bytes: Data)]) {
        let tableEnd = Self.headerTableOffset + Self.headerStride * max(constants.count, 1)
        let dataStart = Self.align(tableEnd)
        var total = dataStart
        for c in constants { total += Self.align(c.bytes.count) }

        var buffer = Data()
        buffer.reserveCapacity(max(total, dataStart))
        Self.appendU32(Self.versionTag, to: &buffer)
        Self.appendU32(Self.float16DataTypeTag, to: &buffer)
        Self.pad(&buffer, to: Self.headerTableOffset)

        var offsets: [String: UInt64] = [:]
        var cursor = dataStart
        for (idx, c) in constants.enumerated() {
            let header = Self.headerTableOffset + Self.headerStride * idx
            Self.pad(&buffer, to: header)
            Self.appendU32(Self.magic, to: &buffer)
            Self.appendU32(Self.versionTag, to: &buffer)
            Self.appendU64(UInt64(c.bytes.count), to: &buffer)
            Self.appendU64(UInt64(cursor), to: &buffer)
            offsets[c.name] = UInt64(header)
            cursor += Self.align(c.bytes.count)
        }
        cursor = dataStart
        Self.pad(&buffer, to: dataStart)
        for c in constants {
            Self.pad(&buffer, to: cursor)
            buffer.append(c.bytes)
            cursor += Self.align(c.bytes.count)
        }
        Self.pad(&buffer, to: max(total, dataStart))
        self.bytes = buffer
        self.headerOffsets = offsets
    }

    /// Packs v2 typed constants (`fp16`, `int8`, `int4`) for `constexpr_affine_dequantize` /
    /// `constexpr_blockwise_shift_scale`.
    public init(typedConstants: [(name: String, dtype: BlobDataType, bytes: Data)]) {
        let tableEnd = Self.headerTableOffset + Self.headerStride * max(typedConstants.count, 1)
        let dataStart = Self.align(tableEnd)
        var total = dataStart
        for c in typedConstants { total += Self.align(c.bytes.count) }

        var buffer = Data()
        buffer.reserveCapacity(max(total, dataStart))
        Self.appendU32(UInt32(typedConstants.count), to: &buffer)
        Self.appendU32(Self.storageVersion2, to: &buffer)
        Self.pad(&buffer, to: Self.headerTableOffset)

        var offsets: [String: UInt64] = [:]
        var cursor = dataStart
        for (idx, c) in typedConstants.enumerated() {
            let header = Self.headerTableOffset + Self.headerStride * idx
            Self.pad(&buffer, to: header)
            Self.appendU32(Self.magic, to: &buffer)
            Self.appendU32(c.dtype.rawValue, to: &buffer)
            Self.appendU64(UInt64(c.bytes.count), to: &buffer)
            Self.appendU64(UInt64(cursor), to: &buffer)
            offsets[c.name] = UInt64(header)
            cursor += Self.align(c.bytes.count)
        }
        cursor = dataStart
        Self.pad(&buffer, to: dataStart)
        for c in typedConstants {
            Self.pad(&buffer, to: cursor)
            buffer.append(c.bytes)
            cursor += Self.align(c.bytes.count)
        }
        Self.pad(&buffer, to: max(total, dataStart))
        self.bytes = buffer
        self.headerOffsets = offsets
    }

    public func headerOffset(of name: String) -> UInt64? { headerOffsets[name] }

    /// Per-channel symmetric INT8 quantization along axis 0 (`[Cout, Cin, 1, 1]` -> int8 payload + fp16 scales).
    public static func quantizeInt8PerChannel(
        weights: [Float],
        outChannels: Int
    ) -> (quantized: Data, scalesFP16: Data) {
        let cols = max(weights.count / max(outChannels, 1), 1)
        var qBytes = [UInt8](repeating: 0, count: outChannels * cols)
        var scaleBytes = Data(capacity: outChannels * 2)
        for c in 0 ..< outChannels {
            let base = c * cols
            var maxAbs: Float = 0
            for j in 0 ..< cols where base + j < weights.count {
                maxAbs = max(maxAbs, abs(weights[base + j]))
            }
            let scale = maxAbs > 0 ? maxAbs / 127.0 : 1.0
            let inv = scale > 0 ? 1.0 / scale : 0.0
            appendFP16(scale, to: &scaleBytes)
            for j in 0 ..< cols where base + j < weights.count {
                let q = Int8(clamping: Int((weights[base + j] * inv).rounded()))
                qBytes[base + j] = UInt8(bitPattern: q)
            }
        }
        return (Data(qBytes), scaleBytes)
    }

    /// Per-channel symmetric INT4 quantization packed 2 nibbles/byte (`[-7, 7]` signed int4 + fp16 scales).
    public static func quantizeInt4PerChannel(
        weights: [Float],
        outChannels: Int
    ) -> (packedNibbles: Data, scalesFP16: Data) {
        let cols = max(weights.count / max(outChannels, 1), 1)
        let totalElems = outChannels * cols
        var nibbles = [UInt8](repeating: 0, count: (totalElems + 1) / 2)
        var scaleBytes = Data(capacity: outChannels * 2)
        for c in 0 ..< outChannels {
            let base = c * cols
            var maxAbs: Float = 0
            for j in 0 ..< cols where base + j < weights.count {
                maxAbs = max(maxAbs, abs(weights[base + j]))
            }
            let scale = maxAbs > 0 ? maxAbs / 7.0 : 1.0
            let inv = scale > 0 ? 1.0 / scale : 0.0
            appendFP16(scale, to: &scaleBytes)
            for j in 0 ..< cols where base + j < weights.count {
                let idx = base + j
                let q = max(-7, min(7, Int((weights[idx] * inv).rounded())))
                let nib = UInt8(bitPattern: Int8(q)) & 0x0f
                if (idx & 1) == 0 {
                    nibbles[idx >> 1] |= nib
                } else {
                    nibbles[idx >> 1] |= (nib << 4)
                }
            }
        }
        return (Data(nibbles), scaleBytes)
    }

    private static func align(_ value: Int) -> Int {
        (value + dataAlignment - 1) & ~(dataAlignment - 1)
    }

    private static func pad(_ data: inout Data, to target: Int) {
        if target > data.count {
            data.append(Data(count: target - data.count))
        }
    }

    private static func appendU32(_ v: UInt32, to data: inout Data) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendU64(_ v: UInt64, to data: inout Data) {
        var le = v.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    private static func appendFP16(_ v: Float, to data: inout Data) {
        let h = Float16(v)
        var bits = h.bitPattern.littleEndian
        withUnsafeBytes(of: &bits) { data.append(contentsOf: $0) }
    }
}
