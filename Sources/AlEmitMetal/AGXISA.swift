/// Apple GPU instruction-set generation declared by the low nibble of a Mach-O GPU `cpusubtype`.
public enum AGXISA: Sendable, Equatable, Hashable {
    /// Apple G13 & G14 (M1 and M2 families; byte-identical ISA across M1 and M2 Pro).
    case agx2
    /// Apple G15+ (M3, M4, M5 families; variable-length ISA with Dynamic Caching & HW RT `0x5f`).
    case agx3
    /// Unrecognised generation nibble.
    case unknown(UInt8)

    public init(cpuSubtype: UInt32) {
        switch cpuSubtype & 0x0f {
            case 2: self = .agx2
            case 3: self = .agx3
            case let other: self = .unknown(UInt8(other))
        }
    }
}

/// Named Apple GPU architecture from `MTLBinaryArchive` / `metal-tt` Mach-O headers.
public struct AGXArchitecture: Sendable, Equatable, Hashable {
    public let name: String
    public let subtype: UInt32
    public var isa: AGXISA { AGXISA(cpuSubtype: subtype) }

    public init(name: String, subtype: UInt32) {
        self.name = name
        self.subtype = subtype
    }

    public static let known: [AGXArchitecture] = [
        AGXArchitecture(name: "applegpu_g13d", subtype: 0x252),
        AGXArchitecture(name: "applegpu_g13g", subtype: 0x142),
        AGXArchitecture(name: "applegpu_g13s", subtype: 0x212),
        AGXArchitecture(name: "applegpu_g14d", subtype: 0x1f2),
        AGXArchitecture(name: "applegpu_g14g", subtype: 0x192),
        AGXArchitecture(name: "applegpu_g14s", subtype: 0x1b2),
        AGXArchitecture(name: "applegpu_g15d", subtype: 0x0b3),
        AGXArchitecture(name: "applegpu_g15g", subtype: 0x113),
        AGXArchitecture(name: "applegpu_g15s", subtype: 0x1a3),
        AGXArchitecture(name: "applegpu_g16g", subtype: 0x193),
        AGXArchitecture(name: "applegpu_g16s", subtype: 0x1d3),
        AGXArchitecture(name: "applegpu_g17d", subtype: 0x183),
        AGXArchitecture(name: "applegpu_g17g", subtype: 0x153),
        AGXArchitecture(name: "applegpu_g17p", subtype: 0x143),
        AGXArchitecture(name: "applegpu_g17s", subtype: 0x163),
        AGXArchitecture(name: "applegpu_g18g", subtype: 0x1c3),
        AGXArchitecture(name: "applegpu_g18m", subtype: 0x1f3),
        AGXArchitecture(name: "applegpu_g19p", subtype: 0x1e3)
    ]

    public static func named(subtype: UInt32) -> AGXArchitecture? {
        known.first { $0.subtype == subtype }
    }
}

/// Hardware-verified AGX3 (Apple G15+ / M3–M5) instruction decoder & encoder (ported from Basalt).
public enum AGX3Instruction: Sendable, Equatable {
    public enum FloatOp: Sendable, Equatable { case add, mul, max, min }
    public enum BitwiseOp: Sendable, Equatable { case xor, and, or }
    public enum MatrixDtype: Sendable, Equatable { case halfToFloat, halfToHalf, floatToFloat }
    public enum SimdReduceOp: Sendable, Equatable { case sum, product, min, max }
    public enum SimdShuffleMode: Sendable, Equatable { case simdXor, quadXor, broadcast }
    public enum BarrierScope: Sendable, Equatable { case threadgroup, device }

    case binaryFloatReg(op: FloatOp, srcA: UInt8, srcB: UInt8, negateSrcB: Bool)
    case binaryFloatImm(op: FloatOp, literal: UInt8, src: UInt8)
    case fma32(payload: [UInt8])
    case minMaxFloat(op: FloatOp, srcA: UInt8, srcB: UInt8)
    case bitwise(op: BitwiseOp, srcA: UInt8, srcB: UInt8)
    case simdgroupMma(dtype: MatrixDtype, raw: [UInt8])
    case simdReduce(op: SimdReduceOp, routing: [UInt8])
    case simdShuffle(mode: SimdShuffleMode, routing: [UInt8], lane: UInt8)
    case barrier(scope: BarrierScope)
    case deviceLoad(words: UInt8, raw: [UInt8])
    case deviceStore(words: UInt8, raw: [UInt8])
    case rayTrace(raw: [UInt8])
    case wait(mask: UInt8)
    case stop

    public static func floatLiteralValue(_ byte: UInt8) -> Float? {
        guard (byte & 0x81) == 0x81 else { return nil }
        let exp = UInt32((byte >> 4) & 0x7)
        let mant = Float((byte >> 1) & 0x7)
        if exp == 0 { return mant / 32.0 }
        let scale = Float(bitPattern: (124 + exp) << 23)
        return (1.0 + mant / 8.0) * scale
    }

    public static func encodeFloatLiteral(_ value: Float) -> UInt8? {
        guard value.isFinite, value.sign == .plus else { return nil }
        for idx: UInt8 in 0 ..< 64 {
            let byte = 0x81 | (idx << 1)
            if floatLiteralValue(byte)?.bitPattern == value.bitPattern { return byte }
        }
        return nil
    }

    public static func decode(_ bytes: [UInt8], at offset: Int) -> (AGX3Instruction, Int)? {
        decodeControlAndSimd(bytes, at: offset)
            ?? decodeMemoryAndMatrix(bytes, at: offset)
            ?? decodeALU(bytes, at: offset)
    }

    public func encode() -> [UInt8] {
        switch self {
            case .binaryFloatReg(let op, let a, let b, let neg):
                return [0x09, a, op == .mul ? 0x1d : 0x1c, b, 0x00, neg ? 0xc8 : 0xc0]
            case .binaryFloatImm(let op, let lit, let src):
                return [0x09, lit, op == .mul ? 0x15 : 0x14, src, 0x80, 0xc0]
            case .fma32(let payload):
                return [0x09] + payload + [0xc0]
            case .minMaxFloat(let op, let a, let b):
                return [0x12, a, 0x1e, b, op == .min ? 0x01 : 0x00, 0xc0]
            case .bitwise(let op, let a, let b):
                let tup = encodeBitwiseBytes(op)
                return [0x0b, a, tup.0, b, tup.1, tup.2, 0x00, 0x80, 0x00, 0x00]
            case .simdgroupMma(_, let raw), .deviceLoad(_, let raw), .deviceStore(_, let raw), .rayTrace(let raw):
                return raw
            case .simdReduce(let op, let r):
                let tup = encodeSimdReduceBytes(op)
                return [tup.0, tup.1, r[0], r[1], r[2], r[3], tup.2, 0x12]
            case .simdShuffle(let mode, let r, let lane):
                let pair = encodeSimdShuffleBytes(mode)
                return [pair.0, pair.1, r[0], r[1], r[2], r[3], lane << 1, 0x2c, 0x04, 0x00]
            case .barrier(let scope):
                return scope == .threadgroup
                    ? [0x07, 0x04, 0x54, 0x61, 0x09, 0x00]
                    : [0x07, 0x04, 0x54, 0x85, 0x08, 0x00]
            case .wait(let mask): return [0x06, mask]
            case .stop: return [0x0e, 0x00]
        }
    }

    private func encodeBitwiseBytes(_ op: BitwiseOp) -> (UInt8, UInt8, UInt8) {
        switch op {
            case .xor: return (0x1e, 0x02, 0x08)
            case .and: return (0x1f, 0x00, 0x00)
            case .or: return (0x1f, 0x02, 0x08)
        }
    }

    private func encodeSimdReduceBytes(_ op: SimdReduceOp) -> (UInt8, UInt8, UInt8) {
        switch op {
            case .sum: return (0x3f, 0x06, 0x14)
            case .product: return (0xbf, 0x06, 0x14)
            case .min: return (0xbf, 0x05, 0x08)
            case .max: return (0xbf, 0x07, 0x08)
        }
    }

    private func encodeSimdShuffleBytes(_ mode: SimdShuffleMode) -> (UInt8, UInt8) {
        switch mode {
            case .simdXor: return (0xc7, 0x04)
            case .quadXor: return (0xc7, 0x00)
            case .broadcast: return (0x47, 0x04)
        }
    }

    private static func decodeControlAndSimd(_ b: [UInt8], at i: Int) -> (AGX3Instruction, Int)? {
        let rem = b.count - i
        guard rem >= 2 else { return nil }
        if b[i] == 0x0e, b[i + 1] == 0x00 { return (.stop, 2) }
        if b[i] == 0x06 { return (.wait(mask: b[i + 1]), 2) }
        if rem >= 6, b[i] == 0x07, b[i + 1] == 0x04, b[i + 2] == 0x54, b[i + 5] == 0x00 {
            if b[i + 3] == 0x61, b[i + 4] == 0x09 { return (.barrier(scope: .threadgroup), 6) }
            if b[i + 3] == 0x85, b[i + 4] == 0x08 { return (.barrier(scope: .device), 6) }
        }
        if rem >= 8, b[i + 7] == 0x12, let op = decodeSimdReduceOp(b[i], b[i + 1], b[i + 6]) {
            return (.simdReduce(op: op, routing: Array(b[(i + 2) ..< (i + 6)])), 8)
        }
        if rem >= 10, b[i + 7] == 0x2c, b[i + 8] == 0x04, b[i + 9] == 0x00, (b[i + 6] & 1) == 0,
            let mode = decodeSimdShuffleMode(b[i], b[i + 1])
        {
            return (.simdShuffle(mode: mode, routing: Array(b[(i + 2) ..< (i + 6)]), lane: b[i + 6] >> 1), 10)
        }
        return nil
    }

    private static func decodeSimdReduceOp(_ b0: UInt8, _ b1: UInt8, _ b6: UInt8) -> SimdReduceOp? {
        switch (b0, b1, b6) {
            case (0x3f, 0x06, 0x14): return .sum
            case (0xbf, 0x06, 0x14): return .product
            case (0xbf, 0x05, 0x08): return .min
            case (0xbf, 0x07, 0x08): return .max
            default: return nil
        }
    }

    private static func decodeSimdShuffleMode(_ b0: UInt8, _ b1: UInt8) -> SimdShuffleMode? {
        switch (b0, b1) {
            case (0xc7, 0x04): return .simdXor
            case (0xc7, 0x00): return .quadXor
            case (0x47, 0x04): return .broadcast
            default: return nil
        }
    }

    private static func decodeMemoryAndMatrix(_ b: [UInt8], at i: Int) -> (AGX3Instruction, Int)? {
        let rem = b.count - i
        if rem >= 14, b[i] == 0x67, b[i + 6] == 0x20, b[i + 5] == 1 || b[i + 5] == 2 || b[i + 5] == 4 {
            return (.deviceLoad(words: b[i + 5], raw: Array(b[i ..< (i + 14)])), 14)
        }
        if rem >= 14, b[i] == 0xe7, b[i + 6] == 0x21, b[i + 5] == 1 || b[i + 5] == 2 || b[i + 5] == 4 {
            return (.deviceStore(words: b[i + 5], raw: Array(b[i ..< (i + 14)])), 14)
        }
        if rem >= 14, b[i] == 0x5f, b[i + 1] == 0x02, b[i + 2] == 0x04 || b[i + 2] == 0x54 || b[i + 2] == 0x56 {
            return (.rayTrace(raw: Array(b[i ..< (i + 14)])), 14)
        }
        if rem >= 12, b[i] == 0xcf, (b[i + 2] & 0xfc) == 0x54,
            let dtype = decodeMatrixDtype(b[i + 1], b[i + 5] & 0x0c, b[i + 11])
        {
            return (.simdgroupMma(dtype: dtype, raw: Array(b[i ..< (i + 12)])), 12)
        }
        return nil
    }

    private static func decodeMatrixDtype(_ b1: UInt8, _ b5: UInt8, _ b11: UInt8) -> MatrixDtype? {
        switch (b1, b5, b11) {
            case (0x02, 0x08, 0x01): return .halfToFloat
            case (0x00, 0x08, 0x00): return .halfToHalf
            case (0x02, 0x04, 0x01): return .floatToFloat
            default: return nil
        }
    }

    private static func decodeALU(_ b: [UInt8], at i: Int) -> (AGX3Instruction, Int)? {
        let rem = b.count - i
        if rem >= 8, b[i] == 0x09, b[i + 2] == 0x1e, b[i + 7] == 0xc0 {
            return (.fma32(payload: Array(b[(i + 1) ..< (i + 7)])), 8)
        }
        if rem >= 6, b[i] == 0x09 {
            return decodeFloat09(b, at: i)
        }
        if rem >= 6, b[i] == 0x12, b[i + 2] == 0x1e, b[i + 5] == 0xc0, b[i + 4] == 0x00 || b[i + 4] == 0x01 {
            return (.minMaxFloat(op: b[i + 4] == 0x01 ? .min : .max, srcA: b[i + 1], srcB: b[i + 3]), 6)
        }
        if rem >= 10, b[i] == 0x0b, b[i + 6] == 0x00, b[i + 7] == 0x80,
            let op = decodeBitwiseOp(b[i + 2], b[i + 4], b[i + 5])
        {
            return (.bitwise(op: op, srcA: b[i + 1], srcB: b[i + 3]), 10)
        }
        return nil
    }

    private static func decodeFloat09(_ b: [UInt8], at i: Int) -> (AGX3Instruction, Int)? {
        let b2 = b[i + 2]
        let b4 = b[i + 4]
        let b5 = b[i + 5]
        if b2 == 0x1c || b2 == 0x1d, b4 == 0x00, (b5 & 0xf7) == 0xc0 {
            return (
                .binaryFloatReg(
                    op: b2 == 0x1d ? .mul : .add,
                    srcA: b[i + 1],
                    srcB: b[i + 3],
                    negateSrcB: (b5 & 0x08) != 0
                ),
                6
            )
        }
        if b2 == 0x14 || b2 == 0x15, b4 == 0x80, b5 == 0xc0, floatLiteralValue(b[i + 1]) != nil {
            return (.binaryFloatImm(op: b2 == 0x15 ? .mul : .add, literal: b[i + 1], src: b[i + 3]), 6)
        }
        return nil
    }

    private static func decodeBitwiseOp(_ b2: UInt8, _ b4: UInt8, _ b5: UInt8) -> BitwiseOp? {
        switch (b2, b4, b5) {
            case (0x1e, 0x02, 0x08): return .xor
            case (0x1f, 0x00, 0x00): return .and
            case (0x1f, 0x02, 0x08): return .or
            default: return nil
        }
    }
}
