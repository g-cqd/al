public import AlCheck
internal import AlParse
internal import Foundation

/// Compiles `target(ane)` `al` neural/tensor functions into Apple Neural Engine **MIL (`program(1.3)`)**
/// targeting every ANE generation from A11 (`h10`, 2017) through M6 (`h18g`), A20 (`h19`), and Watch S11+ (`m12`).
///
/// Enforces hardware-verified ANE invariants:
/// - Input/output surface indices follow strict **UTF-8 ASCII byte order** of MIL parameter identifiers.
/// - Float constants use exact **fixed-point spelling** (exponent notation refused to avoid silent 0-epsilons).
/// - Innermost FP16 tensor extents align to **32 elements (64-byte hardware stride)** (`surfaceByteCount`).
/// - Legacy A11–A13 (`h10`–`h12`) targets lower `Ane.silu(x)` to `mul(x, sigmoid(x))` under `ios15` opset.
public enum ANEMILEmitter {
    public struct Binding: Sendable, Equatable {
        public let name: String
        public let milIdentifier: String
        public let shape: [Int]

        /// Element count * 2 bytes (FP16).
        public var logicalByteCount: Int {
            shape.reduce(1, *) * 2
        }

        /// Hardware IOSurface byte count with 32-FP16 (64-byte) innermost stride alignment.
        public var surfaceByteCount: Int {
            guard let inner = shape.last else { return 0 }
            let paddedInner = ((inner + 31) / 32) * 32
            let outer = shape.dropLast().reduce(1, *)
            return outer * paddedInner * 2
        }
    }

    public struct EmittedMIL: Sendable, Equatable {
        public let text: String
        public let functionName: String
        public let target: ANEArchitecture
        public let opset: ANEMILOpset
        /// Inputs sorted in exact ANE surface-index order (UTF-8 ASCII byte order of `milIdentifier`).
        public let inputs: [Binding]
        public let outputs: [Binding]
    }

    private struct LowerState {
        var statements: [String] = []
        var env: [String: String] = [:]
        var nextTmp: Int = 0
        var defaultShape: [Int]
        var supportsNativeSiLU: Bool

        mutating func fresh(_ stem: String) -> String {
            nextTmp += 1
            return "\(stem)_\(nextTmp)"
        }
    }

    /// Emits Apple MIL `program(1.3)` for the first `target(ane)` function in `checked`.
    public static func emit(
        _ checked: CheckedModule,
        tensorShape: [Int] = [1, 64, 1, 16],
        target: ANEArchitecture = .defaultMac,
        opset: ANEMILOpset? = nil
    ) throws(MetalEmitError) -> EmittedMIL {
        guard let fn = findANEFunction(in: checked) else {
            throw MetalEmitError("no target(ane) function found in module '\(checked.module.name)'")
        }
        guard tensorShape.count == 4, tensorShape.allSatisfy({ $0 > 0 }) else {
            throw MetalEmitError("ANE MIL requires 4D NCHW shape [1, C, 1, S] with positive extents")
        }

        let resolvedOpset = opset ?? target.recommendedOpset
        let shapeStr = "[\(tensorShape.map(String.init).joined(separator: ", "))]"
        var rawInputs: [Binding] = []
        var state = LowerState(defaultShape: tensorShape, supportsNativeSiLU: target.supportsNativeSiLU)

        for p in fn.params {
            let ident = sanitizeMILIdentifier(p.name)
            rawInputs.append(Binding(name: p.name, milIdentifier: ident, shape: tensorShape))
            state.env[p.name] = ident
        }
        let sortedInputs = rawInputs.sorted { utf8Less($0.milIdentifier, $1.milIdentifier) }
        let paramSig =
            sortedInputs
            .map { "tensor<fp16, \(shapeStr)> \($0.milIdentifier)" }
            .joined(separator: ", ")

        let resultVar = try lowerBlock(fn.body, shapeStr: shapeStr, state: &state)
        let outBinding = Binding(name: "out", milIdentifier: resultVar, shape: tensorShape)

        let bodyLines = state.statements.map { "        \($0)" }.joined(separator: "\n")
        let buildInfo =
            "{{\"coremlc-component-MIL\", \"3510.2.1\"}, {\"coremlc-version\", \"3505.4.1\"}, "
            + "{\"coremltools-component-milinternal\", \"\"}, {\"coremltools-version\", \"9.0\"}}"
        let program = """
            program(1.3)
            [buildInfo = dict<string, string>(\(buildInfo))]
            {
                func main<\(resolvedOpset.rawValue)>(\(paramSig)) {
            \(bodyLines)
                } -> (\(resultVar));
            }
            """
        return EmittedMIL(
            text: program,
            functionName: fn.name,
            target: target,
            opset: resolvedOpset,
            inputs: sortedInputs,
            outputs: [outBinding]
        )
    }

    /// Hand-rolled locale-safe fixed-point MIL spelling (never uses C-locale `String(format:)` so
    /// decimal-comma locales cannot corrupt MIL syntax); returns `nil` when exponent notation is needed.
    public static func fixedPointLiteral(_ value: Double) -> String? {
        guard value.isFinite else { return nil }
        let absV = abs(value)
        if absV != 0.0 && (absV < 1e-6 || absV >= 1e9) { return nil }
        let scale = 1_000_000.0
        let scaled = (value * scale).rounded()
        guard scaled.isFinite, abs(scaled) < 9.2e18 else { return nil }
        let mag = UInt64(abs(scaled))
        let whole = mag / 1_000_000
        var frac = String(mag % 1_000_000)
        if frac.count < 6 { frac = String(repeating: "0", count: 6 - frac.count) + frac }
        let sign = (scaled < 0) ? "-" : ""
        return "\(sign)\(whole).\(frac)"
    }

    /// Exact C-style UTF-8 byte order matching ANEC's surface-index sorting (`MILBinding.precedes`).
    public static func utf8Less(_ lhs: String, _ rhs: String) -> Bool {
        var l = lhs.utf8.makeIterator()
        var r = rhs.utf8.makeIterator()
        while true {
            switch (l.next(), r.next()) {
                case (nil, nil): return false
                case (nil, _): return true
                case (_, nil): return false
                case (let a?, let b?): if a != b { return a < b }
            }
        }
    }

    private static func findANEFunction(in checked: CheckedModule) -> FunctionDecl? {
        for decl in checked.module.declarations.dropFirst(checked.module.localDeclStartIndex) {
            if case .function(let fn) = decl, fn.target == .ane { return fn }
            if case .structDecl(let sd) = decl {
                if let m = sd.methods.first(where: { $0.target == .ane }) { return m }
            }
        }
        return nil
    }

    private static func lowerBlock(
        _ block: BlockExpr,
        shapeStr: String,
        state: inout LowerState
    ) throws(MetalEmitError) -> String {
        var last = state.env.values.first ?? "x"
        for stmt in block.statements {
            switch stmt {
                case .letBind(let name, _, let val), .varBind(let name, _, let val):
                    let v = try lowerExpr(val, shapeStr: shapeStr, state: &state)
                    state.env[name] = v
                    last = v
                case .returnStmt(let val?):
                    return try lowerExpr(val, shapeStr: shapeStr, state: &state)
                default:
                    continue
            }
        }
        if let trailing = block.trailingExpr {
            last = try lowerExpr(trailing, shapeStr: shapeStr, state: &state)
        }
        return last
    }

    private static func lowerExpr(
        _ expr: Expr,
        shapeStr: String,
        state: inout LowerState
    ) throws(MetalEmitError) -> String {
        switch expr {
            case .ident(let n):
                return state.env[n] ?? sanitizeMILIdentifier(n)
            case .floatLit(let d):
                guard let spelled = fixedPointLiteral(d) else {
                    throw MetalEmitError("ANE MIL refuses float literal \(d) requiring exponent notation")
                }
                let id = state.fresh("c")
                state.statements.append("fp16 \(id) = const()[name=string(\"\(id)\"), val=fp16(\(spelled))];")
                return id
            case .intLit(let n):
                let id = state.fresh("c")
                state.statements.append("fp16 \(id) = const()[name=string(\"\(id)\"), val=fp16(\(n).000000)];")
                return id
            case .binary(let op, let lhs, let rhs):
                let l = try lowerExpr(lhs, shapeStr: shapeStr, state: &state)
                let r = try lowerExpr(rhs, shapeStr: shapeStr, state: &state)
                let milOp: String
                switch op {
                    case .add, .addWrap, .addSat: milOp = "add"
                    case .sub, .subWrap, .subSat: milOp = "sub"
                    case .mul, .mulWrap, .mulSat: milOp = "mul"
                    default: throw MetalEmitError("unsupported ANE MIL binary operator '\(op)'")
                }
                let out = state.fresh(milOp)
                state.statements.append(
                    "tensor<fp16, \(shapeStr)> \(out) = \(milOp)(x=\(l), y=\(r))[name=string(\"\(out)\")];"
                )
                return out
            case .call(.member(.ident("Ane"), let opName), _, let args):
                return try lowerAneOp(opName: opName, args: args, shapeStr: shapeStr, state: &state)
            default:
                throw MetalEmitError("unsupported expression in target(ane) MIL lowering")
        }
    }

    private static func lowerAneOp(
        opName: String,
        args: [CallArg],
        shapeStr: String,
        state: inout LowerState
    ) throws(MetalEmitError) -> String {
        switch opName {
            case "silu" where args.count >= 1 && !state.supportsNativeSiLU:
                let x = try lowerExpr(args[0].value, shapeStr: shapeStr, state: &state)
                let sig = state.fresh("sig")
                let out = state.fresh("silu")
                state.statements.append(
                    "tensor<fp16, \(shapeStr)> \(sig) = sigmoid(x=\(x))[name=string(\"\(sig)\")];"
                )
                state.statements.append(
                    "tensor<fp16, \(shapeStr)> \(out) = mul(x=\(x), y=\(sig))[name=string(\"\(out)\")];"
                )
                return out
            case "relu", "sigmoid", "tanh", "silu", "gelu", "exp", "abs",
                "rsqrt" where args.count >= 1:
                let x = try lowerExpr(args[0].value, shapeStr: shapeStr, state: &state)
                let out = state.fresh(opName)
                state.statements.append(
                    "tensor<fp16, \(shapeStr)> \(out) = \(opName)(x=\(x))[name=string(\"\(out)\")];"
                )
                return out
            case "softmax" where args.count >= 1:
                let x = try lowerExpr(args[0].value, shapeStr: shapeStr, state: &state)
                let ax = state.fresh("ax")
                state.statements.append("int32 \(ax) = const()[name=string(\"\(ax)\"), val=int32(1)];")
                let out = state.fresh("softmax")
                state.statements.append(
                    "tensor<fp16, \(shapeStr)> \(out) = softmax(axis=\(ax), x=\(x))[name=string(\"\(out)\")];"
                )
                return out
            case "matmul" where args.count >= 2:
                let x = try lowerExpr(args[0].value, shapeStr: shapeStr, state: &state)
                let y = try lowerExpr(args[1].value, shapeStr: shapeStr, state: &state)
                let fConst = state.fresh("tflag")
                state.statements.append("bool \(fConst) = const()[name=string(\"\(fConst)\"), val=bool(false)];")
                let out = state.fresh("matmul")
                state.statements.append(
                    "tensor<fp16, \(shapeStr)> \(out) = matmul(transpose_x=\(fConst), transpose_y=\(fConst), x=\(x), y=\(y))[name=string(\"\(out)\")];"
                )
                return out
            default:
                throw MetalEmitError("unsupported Ane.\(opName) op in MIL emitter")
        }
    }

    private static func sanitizeMILIdentifier(_ raw: String) -> String {
        let reserved: Set<String> = [
            "main", "const", "conv", "matmul", "add", "sub", "mul", "relu", "sigmoid",
            "tanh", "silu", "gelu", "softmax", "tensor", "fp16", "fp32", "int32", "bool"
        ]
        return reserved.contains(raw) ? "p_\(raw)" : raw
    }
}
