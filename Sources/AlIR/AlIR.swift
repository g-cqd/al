/// Symbolic dimension supporting both compile-time constants and runtime dimensions with
/// `FormalSAT`-proven lower bounds and divisibility guarantees.
public enum SymDim: Sendable, Equatable, Hashable {
    case constant(Int)
    case symbol(name: String, lowerBound: Int, divisibleBy: Int?)

    public var staticValue: Int? {
        if case .constant(let n) = self { return n }
        return nil
    }

    public func isProvenDivisible(by factor: Int) -> Bool {
        switch self {
            case .constant(let n):
                return AlIRContracts.isConstantDivisible(value: n, factor: factor)
            case .symbol(_, let lo, let div):
                return div.map { AlIRContracts.isSymbolicDivisible(lowerBound: lo, knownDivisor: $0, factor: factor) }
                    ?? false
        }
    }
}

/// Explicit memory layout attached to tensor/span SSA values.
public struct MemLayout: Sendable, Equatable, Hashable {
    public enum Order: String, Sendable, Equatable, Hashable {
        case rowMajor
        case colMajor
        case nchw
        case nhwc
    }

    public enum AddressSpace: String, Sendable, Equatable, Hashable {
        case host
        case device
        case threadgroup
        case constant
        case ioSurface
    }

    public let order: Order
    public let addressSpace: AddressSpace
    public let rowAlignmentBytes: Int

    public init(order: Order = .rowMajor, addressSpace: AddressSpace = .device, rowAlignmentBytes: Int = 4) {
        self.order = order
        self.addressSpace = addressSpace
        self.rowAlignmentBytes = rowAlignmentBytes
    }
}

/// Integer/memory proof facts propagated from `FormalSAT` / `AlCheck` into `AlIR`.
/// Strictly governs integer bounds, aliasing, alignment, and overflow — never FP rounding.
public enum ProofFact: Sendable, Equatable, Hashable {
    case nonNull
    case noAlias
    case range(min: Int64, max: Int64)
    case aligned(bytes: Int)
    case divisibleBy(Int)
    case nonOverflow32
}

/// Scalar and structured tensor/span types in unified `AlIR`.
public indirect enum AlIRType: Sendable, Equatable, Hashable {
    case void
    case bool
    case i32
    case u32
    case i64
    case f16
    case f32
    case f64
    case span(element: Self, length: SymDim, layout: MemLayout)
    case tensor(element: Self, shape: [SymDim], layout: MemLayout)
}

/// SSA value identifier inside an `AlIRFunction`.
public struct AlIRValueID: Sendable, Equatable, Hashable, CustomStringConvertible {
    public let rawValue: Int
    public var description: String { "%v\(rawValue)" }
    public init(_ rawValue: Int) { self.rawValue = rawValue }
}

/// Elementwise activation / unary / binary op usable both standalone and inside fused epilogues.
public enum AlIRElemOp: String, Sendable, Equatable, Hashable {
    case add
    case sub
    case mul
    case fma
    case relu
    case silu
    case gelu
    case sigmoid
    case tanh
    case exp
    case abs
    case rsqrt
}

/// Reduction operator for structured `reduce` ops.
public enum AlIRReduceOp: String, Sendable, Equatable, Hashable {
    case sum
    case product
    case min
    case max
}

/// Quantization specification fused into `contract` weights or standalone `quantDequant`.
public struct AlIRQuantSpec: Sendable, Equatable, Hashable {
    public let dtype: QuantDType
    public let axis: Int
    public let groupSize: Int?

    public init(dtype: QuantDType, axis: Int = 0, groupSize: Int? = nil) {
        self.dtype = dtype
        self.axis = axis
        self.groupSize = groupSize
    }
}

/// Structured fused epilogue stage attached to a `contract` or `reduce` op.
public enum AlIREpilogueStage: Sendable, Equatable, Hashable {
    case biasAdd(AlIRValueID)
    case activation(AlIRElemOp)
}

/// Unified SSA instruction set housing BOTH scalar/control-flow ops AND structured
/// parallel/contraction/reduction/quantization ops in one IR (no two-IR split).
public enum AlIROp: Sendable, Equatable {
    case constFloat(Double)
    case constInt(Int64)
    case load(buffer: AlIRValueID, index: AlIRValueID, checked: Bool)
    case store(buffer: AlIRValueID, index: AlIRValueID, value: AlIRValueID, checked: Bool)
    case boundsCheck(index: AlIRValueID, bound: SymDim)
    case scalarUnary(op: AlIRElemOp, operand: AlIRValueID)
    case scalarBinary(op: AlIRElemOp, lhs: AlIRValueID, rhs: AlIRValueID)
    case scalarFMA(a: AlIRValueID, b: AlIRValueID, c: AlIRValueID)
    case simdReduce(op: AlIRReduceOp, operand: AlIRValueID)
    case barrier(deviceScope: Bool)
    /// Structured tensor/matrix contraction `C = A × B` with optional fused weight dequant & epilogue.
    case contract(
        lhs: AlIRValueID,
        rhs: AlIRValueID,
        m: SymDim,
        n: SymDim,
        k: SymDim,
        rhsQuant: AlIRQuantSpec?,
        epilogue: [AlIREpilogueStage],
        staticExtentSliced: Bool
    )
    /// Explicit weight/activation quantization or dequantization.
    case quantDequant(input: AlIRValueID, spec: AlIRQuantSpec)
    /// Dimension permutation (eligible for inverse cancellation).
    case transpose(input: AlIRValueID, perm: [Int])
    /// Tensor tile slice (upgraded to `isStaticExtent = true` when `FormalSAT` proves tile divisibility).
    case slice(input: AlIRValueID, tileExtents: [Int], isStaticExtent: Bool)
    /// Structured tensor elementwise op (eligible for producer-consumer epilogue fusion).
    case tensorElem(op: AlIRElemOp, inputs: [AlIRValueID])
    case returnValue(AlIRValueID?)
}

/// One SSA instruction node with its result ID, result type, and `FormalSAT` proof facts.
public struct AlIRInst: Sendable, Equatable {
    public let id: AlIRValueID
    public let type: AlIRType
    public var op: AlIROp
    public var proofs: Set<ProofFact>

    public init(id: AlIRValueID, type: AlIRType, op: AlIROp, proofs: Set<ProofFact> = []) {
        self.id = id
        self.type = type
        self.op = op
        self.proofs = proofs
    }
}

/// Function parameter in `AlIR`.
public struct AlIRParam: Sendable, Equatable {
    public let id: AlIRValueID
    public let name: String
    public let type: AlIRType
    public let isMutable: Bool
    public let proofs: Set<ProofFact>

    public init(id: AlIRValueID, name: String, type: AlIRType, isMutable: Bool = false, proofs: Set<ProofFact> = []) {
        self.id = id
        self.name = name
        self.type = type
        self.isMutable = isMutable
        self.proofs = proofs
    }
}

/// Single function in unified `AlIR`.
public struct AlIRFunction: Sendable, Equatable {
    public let name: String
    public let preferredEngine: ComputeEngine
    public let numericContract: NumericContract
    public let params: [AlIRParam]
    public let returnType: AlIRType
    public var instructions: [AlIRInst]
    public let estimatedFLOPs: UInt64

    public init(
        name: String,
        preferredEngine: ComputeEngine,
        numericContract: NumericContract = .fastMath,
        params: [AlIRParam],
        returnType: AlIRType,
        instructions: [AlIRInst],
        estimatedFLOPs: UInt64 = 0
    ) {
        self.name = name
        self.preferredEngine = preferredEngine
        self.numericContract = numericContract
        self.params = params
        self.returnType = returnType
        self.instructions = instructions
        self.estimatedFLOPs = estimatedFLOPs
    }

    /// Stable FNV-1a semantic fingerprint used by content-addressed binary artifact caches.
    public func semanticHashHex() -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        let text = "\(name)|\(preferredEngine.rawValue)|\(params)|\(instructions)"
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x0000_0100_0000_01b3
        }
        var hex = String(hash, radix: 16)
        while hex.count < 16 { hex = "0" + hex }
        return hex
    }
}

/// Top-level `AlIR` module ready for target-independent and `TargetProfile`-parameterized passes.
public struct AlIRModule: Sendable, Equatable {
    public let name: String
    public var functions: [AlIRFunction]

    public init(name: String, functions: [AlIRFunction]) {
        self.name = name
        self.functions = functions
    }
}
