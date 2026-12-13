/// Apple GPU instruction-set generation declared by the low nibble of a Mach-O GPU `cpusubtype`.
public enum AGXISA: Sendable, Equatable, Hashable {
    /// Apple G12–G14 & G15 phone (A13–A16, M1–M2 families).
    case agx2
    /// Apple G15+ (M3–M6, A17 Pro–A19 Pro; variable-length ISA with Dynamic Caching & HW RT).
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

/// Metal GPU feature family tier (`MTLGPUFamily.apple6` .. `.apple11`).
public enum AGXGPUFamily: Int, Sendable, Equatable, Hashable, Comparable {
    case apple6 = 6  // A13 (G12)
    case apple7 = 7  // A14, M1 (G13)
    case apple8 = 8  // A15, A16, M2 (G14, G15p)
    case apple9 = 9  // A17 Pro, A18, M3, M4 (G15g/s/d, G16, G17p)
    case apple10 = 10  // A19 Pro, M5 (G17g/s/d, G18p — per-core Neural Accelerators)
    case apple11 = 11  // M6 / next-gen (G18g/m, G19p — fixed-8B FP32 ALU + Neural Accelerators)

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Empirically verified Apple Silicon GPU machine-code equivalence classes across macOS and iOS.
/// Parts within the same revision emit bit-for-bit identical `__TEXT,__text` machine code.
public enum AGXRevision: String, Sendable, Equatable, Hashable {
    /// A13 (`g12p`): AGX2 without hardware `simd_sum` (software reduction expansion).
    case agx2Legacy = "agx2-legacy"
    /// A14–A16 (`g13p`/`g14p`/`g15p`) & M1–M2 (`g13g/s/d`, `g14g/s/d`): unified AGX2 ISA.
    case agx2Unified = "agx2-unified"
    /// Base M3 (`g15g`): AGX3 with explicit `06 04`/`06 80` + `06 00`×3 scoreboard waits.
    case agx3RevA = "agx3-revA"
    /// M3 Pro/Max (`g15s/d`), M4 (`g16g/s`), A17 Pro (`g16p`), A18 (`g17p`): AGX3 without scoreboard sleds.
    case agx3RevB = "agx3-revB"
    /// M5 family (`g17g/s/d`), A19 Pro (`g18p`): compact 8B `0f`/`2f` ld/st, `29 00` ALU, `27 51` barrier, Neural Accelerators.
    case agx3RevC = "agx3-revC"
    /// M6 / next-gen (`g18g`, `g18m`, `g19p`): fixed 8B `e5`/`ed`/`a5`/`f5` FP32 ALU, `08 00` nop, `08 04` stop, Neural Accelerators.
    case agx3RevD = "agx3-revD"
    /// Unclassified subtype.
    case unknown

    public static func classify(subtype: UInt32) -> Self {
        if let arch = AGXArchitecture.named(subtype: subtype) { return arch.revision }
        switch subtype & 0x0f {
            case 2: return .agx2Unified
            case 3: return .agx3RevB
            default: return .unknown
        }
    }
}

/// Named Apple GPU architecture from `MTLBinaryArchive` / `metal-tt` Mach-O headers with hardware capability profile.
public struct AGXArchitecture: Sendable, Equatable, Hashable {
    public let name: String
    public let subtype: UInt32
    public let revision: AGXRevision
    public let gpuFamily: AGXGPUFamily
    public let isPhoneOnly: Bool

    public var isa: AGXISA { AGXISA(cpuSubtype: subtype) }
    public var supportsDynamicCaching: Bool { gpuFamily >= .apple9 }
    public var supportsHardwareRaytracing: Bool { gpuFamily >= .apple9 }
    public var supportsNeuralAccelerators: Bool { gpuFamily >= .apple10 }

    public init(
        name: String,
        subtype: UInt32,
        revision: AGXRevision,
        gpuFamily: AGXGPUFamily,
        isPhoneOnly: Bool = false
    ) {
        self.name = name
        self.subtype = subtype
        self.revision = revision
        self.gpuFamily = gpuFamily
        self.isPhoneOnly = isPhoneOnly
    }

    public static let known: [Self] = [
        // AGX2-Legacy (A13)
        Self(name: "applegpu_g12p", subtype: 0x0d2, revision: .agx2Legacy, gpuFamily: .apple6, isPhoneOnly: true),
        // AGX2-Unified (A14–A16, M1–M2)
        Self(name: "applegpu_g13p", subtype: 0x122, revision: .agx2Unified, gpuFamily: .apple7, isPhoneOnly: true),
        Self(name: "applegpu_g13g", subtype: 0x142, revision: .agx2Unified, gpuFamily: .apple7),
        Self(name: "applegpu_g13s", subtype: 0x212, revision: .agx2Unified, gpuFamily: .apple7),
        Self(name: "applegpu_g13d", subtype: 0x252, revision: .agx2Unified, gpuFamily: .apple7),
        Self(name: "applegpu_g14p", subtype: 0x172, revision: .agx2Unified, gpuFamily: .apple8, isPhoneOnly: true),
        Self(name: "applegpu_g14g", subtype: 0x192, revision: .agx2Unified, gpuFamily: .apple8),
        Self(name: "applegpu_g14s", subtype: 0x1b2, revision: .agx2Unified, gpuFamily: .apple8),
        Self(name: "applegpu_g14d", subtype: 0x1f2, revision: .agx2Unified, gpuFamily: .apple8),
        Self(name: "applegpu_g15p", subtype: 0x262, revision: .agx2Unified, gpuFamily: .apple8, isPhoneOnly: true),
        // AGX3-RevA (Base M3)
        Self(name: "applegpu_g15g", subtype: 0x113, revision: .agx3RevA, gpuFamily: .apple9),
        // AGX3-RevB (M3 Pro/Max, M4, A17 Pro, A18)
        Self(name: "applegpu_g15s", subtype: 0x1a3, revision: .agx3RevB, gpuFamily: .apple9),
        Self(name: "applegpu_g15d", subtype: 0x0b3, revision: .agx3RevB, gpuFamily: .apple9),
        Self(name: "applegpu_g16p", subtype: 0x1b3, revision: .agx3RevB, gpuFamily: .apple9, isPhoneOnly: true),
        Self(name: "applegpu_g16g", subtype: 0x193, revision: .agx3RevB, gpuFamily: .apple9),
        Self(name: "applegpu_g16s", subtype: 0x1d3, revision: .agx3RevB, gpuFamily: .apple9),
        Self(name: "applegpu_g17p", subtype: 0x143, revision: .agx3RevB, gpuFamily: .apple9),
        // AGX3-RevC (M5 family, A19 Pro — Apple10 with per-core Neural Accelerators)
        Self(name: "applegpu_g17g", subtype: 0x153, revision: .agx3RevC, gpuFamily: .apple10),
        Self(name: "applegpu_g17s", subtype: 0x163, revision: .agx3RevC, gpuFamily: .apple10),
        Self(name: "applegpu_g17d", subtype: 0x183, revision: .agx3RevC, gpuFamily: .apple10),
        Self(name: "applegpu_g18p", subtype: 0x173, revision: .agx3RevC, gpuFamily: .apple10, isPhoneOnly: true),
        // AGX3-RevD (M6 / next-gen — Apple11 with fixed-8B FP32 ALU + Neural Accelerators)
        Self(name: "applegpu_g18g", subtype: 0x1c3, revision: .agx3RevD, gpuFamily: .apple11),
        Self(name: "applegpu_g18m", subtype: 0x1f3, revision: .agx3RevD, gpuFamily: .apple11),
        Self(name: "applegpu_g19p", subtype: 0x1e3, revision: .agx3RevD, gpuFamily: .apple11, isPhoneOnly: true)
    ]

    public static func named(subtype: UInt32) -> Self? {
        known.first { $0.subtype == subtype }
    }

    public static func named(_ name: String) -> Self? {
        known.first { $0.name == name }
    }

    /// Resolves friendly chip aliases (`m1`..`m6`, `m4-pro`, `m5-pro`, `a15`..`a19`) or exact `applegpu_*` names.
    public static func resolveArchName(_ aliasOrArch: String) -> String {
        switch aliasOrArch.lowercased() {
            case "m1": return "applegpu_g13g"
            case "m1-pro": return "applegpu_g13s"
            case "m1-max": return "applegpu_g13d"
            case "m2": return "applegpu_g14g"
            case "m2-pro": return "applegpu_g14s"
            case "m2-max": return "applegpu_g14d"
            case "m3": return "applegpu_g15g"
            case "m3-pro": return "applegpu_g15s"
            case "m3-max": return "applegpu_g15d"
            case "m4": return "applegpu_g16g"
            case "m4-pro": return "applegpu_g16s"
            case "m5": return "applegpu_g17g"
            case "m5-pro": return "applegpu_g17s"
            case "m5-max": return "applegpu_g17d"
            case "m6": return "applegpu_g18g"
            case "a13": return "applegpu_g12p"
            case "a14": return "applegpu_g13p"
            case "a15": return "applegpu_g14p"
            case "a16": return "applegpu_g15p"
            case "a17", "a17-pro": return "applegpu_g16p"
            case "a18", "a18-pro": return "applegpu_g17p"
            case "a19", "a19-pro": return "applegpu_g18p"
            case "a20", "g19p": return "applegpu_g19p"
            default: return aliasOrArch
        }
    }
}

/// Hardware-verified AGX3 (M3–M6, A17 Pro–A19 Pro) instruction decoder & encoder across RevA, RevB, RevC, and RevD.
public enum AGX3Instruction: Sendable, Equatable {
    public enum FloatOp: Sendable, Equatable { case add, mul, max, min }
    public enum BitwiseOp: Sendable, Equatable { case xor, and, or }
    public enum MatrixDtype: Sendable, Equatable { case halfToFloat, halfToHalf, floatToFloat }
    public enum SimdReduceOp: Sendable, Equatable { case sum, product, min, max }
    public enum SimdShuffleMode: Sendable, Equatable { case simdXor, quadXor, broadcast }
    public enum BarrierScope: Sendable, Equatable { case threadgroup, device }

    // RevA / RevB (M3, M4, A17 Pro, A18) encodings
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

    // RevC (M5, A19 Pro) & RevD (M6, G19p) encodings
    case barrierCompact(scope: BarrierScope)
    case simdReduceRevC(op: SimdReduceOp, raw: [UInt8])
    case simdReduceRevD(op: SimdReduceOp, routing: [UInt8])
    case simdShuffleRevCD(raw: [UInt8])
    case simdgroupMmaRevCD(raw: [UInt8])
    case binaryFloatRevD(op: FloatOp, srcA: UInt8, srcB: UInt8, negateSrcB: Bool)
    case binaryFloatImmRevD(literal: UInt8, src: UInt8)
    case fma32RevD(srcA: UInt8, srcB: UInt8, tail: [UInt8])
    case minMaxFloatRevD(op: FloatOp)
    case bitwiseRevD(op: BitwiseOp, raw: [UInt8])
    case deviceLoadRevC(words: UInt8, raw: [UInt8])
    case deviceStoreRevC(words: UInt8, raw: [UInt8])
    case deviceLoadRevD(words: UInt8, raw: [UInt8])
    case deviceStoreRevD(words: UInt8, raw: [UInt8])
    case memoryWaitRevC
    case memoryWaitRevD
    case nopRevD
    case stopRevD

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

    public static func decode(
        _ bytes: [UInt8],
        at offset: Int,
        revision: AGXRevision = .agx3RevA
    ) -> (Self, Int)? {
        switch revision {
            case .agx3RevC:
                return decodeRevC(bytes, at: offset)
            case .agx3RevD:
                return decodeRevD(bytes, at: offset)
            default:
                return decodeControlAndSimd(bytes, at: offset)
                    ?? decodeMemoryAndMatrix(bytes, at: offset)
                    ?? decodeALU(bytes, at: offset)
        }
    }

    public func encode() -> [UInt8] {
        if let revCD = encodeRevCD() { return revCD }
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
            default: return []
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
}
