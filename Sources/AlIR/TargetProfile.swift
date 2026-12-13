/// Compute execution engine class for target-parametric lowering.
public enum ComputeEngine: String, Sendable, Equatable, Hashable {
    case cpu
    case gpu
    case ane
}

/// Hardware matrix/contraction primitive available on a target.
public enum MatrixUnit: String, Sendable, Equatable, Hashable {
    case none
    case neonDot
    case armSME
    case avx2FMA
    case wasmSimd128
    case simdgroupMatrix
    case metal4NeuralAccelerator
    case aneHardwareMatrix
}

/// Quantization data types natively accelerated by a target.
public enum QuantDType: String, Sendable, Equatable, Hashable {
    case fp16
    case bf16
    case int8PerChannel
    case int4Blockwise
}

/// Explicit numerical semantics separating integer formal proofs from FP/quantized rounding contracts.
public enum NumericContract: Sendable, Equatable, Hashable {
    /// Strict IEEE-754 ordering without reassociation.
    case strictIEEE
    /// Explicit opt-in fast-math contraction/reassociation.
    case fastMath
    /// Explicit differential tolerance contract (`|a - b| <= atol + rtol * |b|`).
    case approx(rtol: Double, atol: Double)
}

/// Declarative, measurement-backed hardware profile driving `AlIR` optimization and lowering
/// across CPU (ARM64 NEON/SME, x86-64 AVX2, WASM), Apple GPU (M1–M6, A13–A20), and ANE (A11–A20, M1–M6, S6–S11+).
public struct TargetProfile: Sendable, Equatable, Hashable {
    public let id: String
    public let machineCodeClass: String
    public let engine: ComputeEngine
    public let simdWidth: Int
    public let preferredTileM: Int
    public let preferredTileN: Int
    public let preferredTileK: Int
    public let minRowAlignmentBytes: Int
    public let supportsHardwareSimdReduce: Bool
    public let matrixUnit: MatrixUnit
    public let supportedQuantTypes: Set<QuantDType>
    public let minDispatchWorkFLOPs: UInt64
    public let fallbackProfileID: String?

    public init(
        id: String,
        machineCodeClass: String,
        engine: ComputeEngine,
        simdWidth: Int,
        preferredTileM: Int,
        preferredTileN: Int,
        preferredTileK: Int,
        minRowAlignmentBytes: Int,
        supportsHardwareSimdReduce: Bool,
        matrixUnit: MatrixUnit,
        supportedQuantTypes: Set<QuantDType>,
        minDispatchWorkFLOPs: UInt64,
        fallbackProfileID: String?
    ) {
        self.id = id
        self.machineCodeClass = machineCodeClass
        self.engine = engine
        self.simdWidth = simdWidth
        self.preferredTileM = preferredTileM
        self.preferredTileN = preferredTileN
        self.preferredTileK = preferredTileK
        self.minRowAlignmentBytes = minRowAlignmentBytes
        self.supportsHardwareSimdReduce = supportsHardwareSimdReduce
        self.matrixUnit = matrixUnit
        self.supportedQuantTypes = supportedQuantTypes
        self.minDispatchWorkFLOPs = minDispatchWorkFLOPs
        self.fallbackProfileID = fallbackProfileID
    }
}

extension TargetProfile {
    // MARK: - CPU Profiles

    public static let cpuArm64M1ToM3 = Self(
        id: "arm64_m1_m3",
        machineCodeClass: "arm64-neon",
        engine: .cpu,
        simdWidth: 4,
        preferredTileM: 8,
        preferredTileN: 8,
        preferredTileK: 32,
        minRowAlignmentBytes: 16,
        supportsHardwareSimdReduce: true,
        matrixUnit: .neonDot,
        supportedQuantTypes: [.fp16, .int8PerChannel],
        minDispatchWorkFLOPs: 0,
        fallbackProfileID: nil
    )

    public static let cpuArm64M4Plus = Self(
        id: "arm64_m4_plus",
        machineCodeClass: "arm64-sme",
        engine: .cpu,
        simdWidth: 16,
        preferredTileM: 16,
        preferredTileN: 16,
        preferredTileK: 32,
        minRowAlignmentBytes: 64,
        supportsHardwareSimdReduce: true,
        matrixUnit: .armSME,
        supportedQuantTypes: [.fp16, .bf16, .int8PerChannel],
        minDispatchWorkFLOPs: 0,
        fallbackProfileID: "arm64_m1_m3"
    )

    public static let cpuX86_64AVX2 = Self(
        id: "x86_64_avx2",
        machineCodeClass: "x86_64-avx2",
        engine: .cpu,
        simdWidth: 8,
        preferredTileM: 6,
        preferredTileN: 16,
        preferredTileK: 32,
        minRowAlignmentBytes: 32,
        supportsHardwareSimdReduce: true,
        matrixUnit: .avx2FMA,
        supportedQuantTypes: [.fp16, .int8PerChannel],
        minDispatchWorkFLOPs: 0,
        fallbackProfileID: nil
    )

    public static let cpuWasmSimd128 = Self(
        id: "wasm32_simd128",
        machineCodeClass: "wasm32-simd128",
        engine: .cpu,
        simdWidth: 4,
        preferredTileM: 4,
        preferredTileN: 4,
        preferredTileK: 16,
        minRowAlignmentBytes: 16,
        supportsHardwareSimdReduce: false,
        matrixUnit: .wasmSimd128,
        supportedQuantTypes: [],
        minDispatchWorkFLOPs: 0,
        fallbackProfileID: nil
    )

    // MARK: - Apple GPU Profiles (All 6 Byte-Identical Machine-Code Classes)

    public static let gpuAGX2LegacyA13 = Self(
        id: "applegpu_g12p",
        machineCodeClass: "agx2-legacy",
        engine: .gpu,
        simdWidth: 32,
        preferredTileM: 8,
        preferredTileN: 8,
        preferredTileK: 8,
        minRowAlignmentBytes: 16,
        supportsHardwareSimdReduce: false,
        matrixUnit: .none,
        supportedQuantTypes: [.fp16],
        minDispatchWorkFLOPs: 4_096,
        fallbackProfileID: "arm64_m1_m3"
    )

    public static let gpuAGX2Unified = Self(
        id: "applegpu_g14s",
        machineCodeClass: "agx2-unified",
        engine: .gpu,
        simdWidth: 32,
        preferredTileM: 32,
        preferredTileN: 32,
        preferredTileK: 16,
        minRowAlignmentBytes: 16,
        supportsHardwareSimdReduce: true,
        matrixUnit: .simdgroupMatrix,
        supportedQuantTypes: [.fp16, .int8PerChannel],
        minDispatchWorkFLOPs: 8_192,
        fallbackProfileID: "arm64_m1_m3"
    )

    public static let gpuAGX3RevAM3 = Self(
        id: "applegpu_g15g",
        machineCodeClass: "agx3-revA",
        engine: .gpu,
        simdWidth: 32,
        preferredTileM: 32,
        preferredTileN: 32,
        preferredTileK: 32,
        minRowAlignmentBytes: 16,
        supportsHardwareSimdReduce: true,
        matrixUnit: .simdgroupMatrix,
        supportedQuantTypes: [.fp16, .bf16, .int8PerChannel],
        minDispatchWorkFLOPs: 8_192,
        fallbackProfileID: "applegpu_g14s"
    )

    public static let gpuAGX3RevBM4A17 = Self(
        id: "applegpu_g16g",
        machineCodeClass: "agx3-revB",
        engine: .gpu,
        simdWidth: 32,
        preferredTileM: 32,
        preferredTileN: 32,
        preferredTileK: 32,
        minRowAlignmentBytes: 16,
        supportsHardwareSimdReduce: true,
        matrixUnit: .simdgroupMatrix,
        supportedQuantTypes: [.fp16, .bf16, .int8PerChannel],
        minDispatchWorkFLOPs: 8_192,
        fallbackProfileID: "applegpu_g15g"
    )

    public static let gpuAGX3RevCM5A19 = Self(
        id: "applegpu_g17g",
        machineCodeClass: "agx3-revC",
        engine: .gpu,
        simdWidth: 32,
        preferredTileM: 64,
        preferredTileN: 64,
        preferredTileK: 32,
        minRowAlignmentBytes: 32,
        supportsHardwareSimdReduce: true,
        matrixUnit: .metal4NeuralAccelerator,
        supportedQuantTypes: [.fp16, .bf16, .int8PerChannel, .int4Blockwise],
        minDispatchWorkFLOPs: 8_192,
        fallbackProfileID: "applegpu_g16g"
    )

    public static let gpuAGX3RevDM6A20 = Self(
        id: "applegpu_g18g",
        machineCodeClass: "agx3-revD",
        engine: .gpu,
        simdWidth: 32,
        preferredTileM: 64,
        preferredTileN: 64,
        preferredTileK: 32,
        minRowAlignmentBytes: 32,
        supportsHardwareSimdReduce: true,
        matrixUnit: .metal4NeuralAccelerator,
        supportedQuantTypes: [.fp16, .bf16, .int8PerChannel, .int4Blockwise],
        minDispatchWorkFLOPs: 8_192,
        fallbackProfileID: "applegpu_g17g"
    )

    // MARK: - Apple Neural Engine Profiles (A11 2017 -> M6 / A20 / Watch S11+)

    public static let aneLegacyA11ToA13 = Self(
        id: "ane_h10_h12",
        machineCodeClass: "ane-legacy-mil",
        engine: .ane,
        simdWidth: 0,
        preferredTileM: 0,
        preferredTileN: 0,
        preferredTileK: 0,
        minRowAlignmentBytes: 64,
        supportsHardwareSimdReduce: false,
        matrixUnit: .aneHardwareMatrix,
        supportedQuantTypes: [.fp16],
        minDispatchWorkFLOPs: 262_144,
        fallbackProfileID: "arm64_m1_m3"
    )

    public static let aneGen13M1A14 = Self(
        id: "ane_h13g",
        machineCodeClass: "ane-h13",
        engine: .ane,
        simdWidth: 0,
        preferredTileM: 0,
        preferredTileN: 0,
        preferredTileK: 0,
        minRowAlignmentBytes: 64,
        supportsHardwareSimdReduce: false,
        matrixUnit: .aneHardwareMatrix,
        supportedQuantTypes: [.fp16, .int8PerChannel, .int4Blockwise],
        minDispatchWorkFLOPs: 524_288,
        fallbackProfileID: "ane_h10_h12"
    )

    public static let aneGen14To15M2M3 = Self(
        id: "ane_h15g",
        machineCodeClass: "ane-h15",
        engine: .ane,
        simdWidth: 0,
        preferredTileM: 0,
        preferredTileN: 0,
        preferredTileK: 0,
        minRowAlignmentBytes: 64,
        supportsHardwareSimdReduce: false,
        matrixUnit: .aneHardwareMatrix,
        supportedQuantTypes: [.fp16, .int8PerChannel, .int4Blockwise],
        minDispatchWorkFLOPs: 524_288,
        fallbackProfileID: "ane_h13g"
    )

    public static let aneGen16To17M4M5 = Self(
        id: "ane_h16g_h17g",
        machineCodeClass: "ane-h16-h17",
        engine: .ane,
        simdWidth: 0,
        preferredTileM: 0,
        preferredTileN: 0,
        preferredTileK: 0,
        minRowAlignmentBytes: 64,
        supportsHardwareSimdReduce: false,
        matrixUnit: .aneHardwareMatrix,
        supportedQuantTypes: [.fp16, .int8PerChannel, .int4Blockwise],
        minDispatchWorkFLOPs: 524_288,
        fallbackProfileID: "ane_h15g"
    )

    public static let aneGen18Mac19M6A20 = Self(
        id: "ane_h18g_h19",
        machineCodeClass: "ane-h18g-h19",
        engine: .ane,
        simdWidth: 0,
        preferredTileM: 0,
        preferredTileN: 0,
        preferredTileK: 0,
        minRowAlignmentBytes: 64,
        supportsHardwareSimdReduce: false,
        matrixUnit: .aneHardwareMatrix,
        supportedQuantTypes: [.fp16, .bf16, .int8PerChannel, .int4Blockwise],
        minDispatchWorkFLOPs: 524_288,
        fallbackProfileID: "ane_h16g_h17g"
    )

    public static let allStandard: [Self] = [
        cpuArm64M1ToM3, cpuArm64M4Plus, cpuX86_64AVX2, cpuWasmSimd128,
        gpuAGX2LegacyA13, gpuAGX2Unified, gpuAGX3RevAM3, gpuAGX3RevBM4A17, gpuAGX3RevCM5A19, gpuAGX3RevDM6A20,
        aneLegacyA11ToA13, aneGen13M1A14, aneGen14To15M2M3, aneGen16To17M4M5, aneGen18Mac19M6A20
    ]

    /// Maps an Apple GPU architecture alias (`m1`..`m6`, `a13`..`a20`, `applegpu_*`) to its `TargetProfile`.
    public static func forGPU(_ aliasOrArch: String) -> Self {
        switch aliasOrArch.lowercased() {
            case "a13", "applegpu_g12p": return gpuAGX2LegacyA13
            case "a14", "a15", "a16", "m1", "m1-pro", "m1-max", "m2", "m2-pro", "m2-max",
                "applegpu_g13p", "applegpu_g13g", "applegpu_g13s", "applegpu_g13d",
                "applegpu_g14p", "applegpu_g14g", "applegpu_g14s", "applegpu_g14d", "applegpu_g15p":
                return gpuAGX2Unified
            case "m3", "applegpu_g15g": return gpuAGX3RevAM3
            case "m3-pro", "m3-max", "m4", "m4-pro", "a17", "a17-pro", "a18", "a18-pro",
                "applegpu_g15s", "applegpu_g15d", "applegpu_g16p", "applegpu_g16g",
                "applegpu_g16s", "applegpu_g17p":
                return gpuAGX3RevBM4A17
            case "m5", "m5-pro", "m5-max", "a19", "a19-pro",
                "applegpu_g17g", "applegpu_g17s", "applegpu_g17d", "applegpu_g18p":
                return gpuAGX3RevCM5A19
            case "m6", "a20", "applegpu_g18g", "applegpu_g18m", "applegpu_g19p":
                return gpuAGX3RevDM6A20
            default:
                return gpuAGX3RevBM4A17
        }
    }
}

/// Cross-architecture differential numerical oracle validating FP16/FP32/INT8/INT4 outputs
/// against an FP64 reference under explicit `@approx(rtol, atol)` tolerance contracts.
public enum NumericalOracle {
    public struct DiffReport: Sendable, Equatable {
        public let passed: Bool
        public let maxAbsError: Double
        public let maxRelError: Double
        public let firstMismatchIndex: Int?
    }

    public static func compare(
        actual: [Float],
        reference: [Double],
        contract: NumericContract
    ) -> DiffReport {
        guard actual.count == reference.count else {
            return DiffReport(passed: false, maxAbsError: .infinity, maxRelError: .infinity, firstMismatchIndex: 0)
        }
        let (rtol, atol): (Double, Double) =
            switch contract {
                case .strictIEEE: (0.0, 0.0)
                case .fastMath: (1e-5, 1e-6)
                case .approx(let r, let a): (r, a)
            }
        var maxAbs = 0.0
        var maxRel = 0.0
        var firstBad: Int?
        for idx in 0 ..< actual.count {
            let a = Double(actual[idx])
            let r = reference[idx]
            let err = abs(a - r)
            let denom = max(abs(r), 1e-12)
            let rel = err / denom
            if err > maxAbs { maxAbs = err }
            if rel > maxRel { maxRel = rel }
            if err > atol + rtol * abs(r), firstBad == nil { firstBad = idx }
        }
        return DiffReport(
            passed: firstBad == nil,
            maxAbsError: maxAbs,
            maxRelError: maxRel,
            firstMismatchIndex: firstBad
        )
    }
}
