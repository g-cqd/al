public import AlIR

extension AlIRCodegen {
    private struct ANEEmitContext {
        let shapeStr: String
        let supportsNativeSiLU: Bool
        var env: [AlIRValueID: String] = [:]
        var stmts: [String] = []
        var tmpCount: Int = 0

        mutating func fresh(_ stem: String) -> String {
            tmpCount += 1
            return "\(stem)_\(tmpCount)"
        }
    }

    /// Partitions and lowers an optimized `AlIRFunction` to Apple Neural Engine MIL 1.3 for any
    /// ANE generation from A11 (`h10`, 2017) through M6 (`h18g`), A20 (`h19`), and Watch S11+ (`m12`).
    public static func emitANE(
        _ fn: AlIRFunction,
        profile: TargetProfile,
        aneArch: ANEArchitecture,
        tensorShape: [Int] = [1, 64, 1, 32],
        ignoreDispatchFloor: Bool = false
    ) throws(MetalEmitError) -> ANEPlacementDecision {
        if !ignoreDispatchFloor, fn.estimatedFLOPs < profile.minDispatchWorkFLOPs {
            return .keepOnHostOrGPU(
                reason: "estimatedFLOPs \(fn.estimatedFLOPs) < ANE dispatch floor \(profile.minDispatchWorkFLOPs)"
            )
        }
        guard tensorShape.count == 4, tensorShape.allSatisfy({ $0 > 0 }) else {
            throw MetalEmitError("ANE MIL requires positive 4D NCHW shape")
        }
        let shapeStr = "[\(tensorShape.map(String.init).joined(separator: ", "))]"
        let sortedParams = fn.params.sorted { ANEMILEmitter.utf8Less($0.name, $1.name) }
        let paramSig = sortedParams.map { "tensor<fp16, \(shapeStr)> \($0.name)" }.joined(separator: ", ")

        var ctx = ANEEmitContext(shapeStr: shapeStr, supportsNativeSiLU: aneArch.supportsNativeSiLU)
        for p in fn.params { ctx.env[p.id] = p.name }

        var resultVar = sortedParams.first?.name ?? "out"
        for inst in fn.instructions {
            if let emitted = try emitANEInst(inst, into: &ctx) {
                resultVar = emitted
            }
        }

        let opset = aneArch.recommendedOpset
        let buildInfo =
            "{{\"coremlc-component-MIL\", \"3510.2.1\"}, {\"coremlc-version\", \"3505.4.1\"}, "
            + "{\"coremltools-component-milinternal\", \"\"}, {\"coremltools-version\", \"9.0\"}}"
        let body = ctx.stmts.map { "        \($0)" }.joined(separator: "\n")
        let mil = """
            program(1.3)
            [buildInfo = dict<string, string>(\(buildInfo))]
            {
                func main<\(opset.rawValue)>(\(paramSig)) {
            \(body)
                } -> (\(resultVar));
            }
            """
        return .offloadToANE(milText: mil, target: aneArch, opset: opset)
    }

    private static func emitANEInst(
        _ inst: AlIRInst,
        into ctx: inout ANEEmitContext
    ) throws(MetalEmitError) -> String? {
        switch inst.op {
            case .constFloat(let d):
                guard let lit = ANEMILEmitter.fixedPointLiteral(d) else {
                    throw MetalEmitError("ANE MIL refuses float literal \(d) requiring exponent notation")
                }
                let id = ctx.fresh("c")
                ctx.stmts.append("fp16 \(id) = const()[name=string(\"\(id)\"), val=fp16(\(lit))];")
                ctx.env[inst.id] = id
                return nil
            case .tensorElem(let op, let inputs):
                let out = emitANETensorElem(op: op, inputs: inputs.compactMap { ctx.env[$0] }, into: &ctx)
                ctx.env[inst.id] = out
                return out
            case .contract(let lhs, let rhs, _, _, _, let rhsQuant, let epilogue, _):
                let out = emitANEContract(
                    lhs: ctx.env[lhs] ?? "x",
                    rhs: ctx.env[rhs] ?? "y",
                    rhsQuant: rhsQuant,
                    epilogue: epilogue,
                    into: &ctx
                )
                ctx.env[inst.id] = out
                return out
            case .returnValue(let v?):
                return ctx.env[v]
            default:
                return nil
        }
    }

    private static func emitANETensorElem(
        op: AlIRElemOp,
        inputs: [String],
        into ctx: inout ANEEmitContext
    ) -> String {
        if op == .silu, !ctx.supportsNativeSiLU, let x = inputs.first {
            let sig = ctx.fresh("sig")
            let out = ctx.fresh("silu")
            ctx.stmts.append("tensor<fp16, \(ctx.shapeStr)> \(sig) = sigmoid(x=\(x))[name=string(\"\(sig)\")];")
            ctx.stmts.append("tensor<fp16, \(ctx.shapeStr)> \(out) = mul(x=\(x), y=\(sig))[name=string(\"\(out)\")];")
            return out
        }
        if inputs.count >= 2, op == .add || op == .sub || op == .mul {
            let out = ctx.fresh(op.rawValue)
            ctx.stmts.append(
                "tensor<fp16, \(ctx.shapeStr)> \(out) = \(op.rawValue)(x=\(inputs[0]), y=\(inputs[1]))[name=string(\"\(out)\")];"
            )
            return out
        }
        let x = inputs.first ?? "x"
        let out = ctx.fresh(op.rawValue)
        ctx.stmts.append("tensor<fp16, \(ctx.shapeStr)> \(out) = \(op.rawValue)(x=\(x))[name=string(\"\(out)\")];")
        return out
    }

    private static func emitANEContract(
        lhs: String,
        rhs: String,
        rhsQuant: AlIRQuantSpec?,
        epilogue: [AlIREpilogueStage],
        into ctx: inout ANEEmitContext
    ) -> String {
        var effectiveRHS = rhs
        if let q = rhsQuant {
            let note = q.dtype == .int4Blockwise ? "constexpr_blockwise_shift_scale" : "constexpr_affine_dequantize"
            let deq = ctx.fresh("deq")
            ctx.stmts.append("// hardware-quantized weight (\(note), axis=\(q.axis))")
            ctx.stmts.append("tensor<fp16, \(ctx.shapeStr)> \(deq) = identity(x=\(rhs))[name=string(\"\(deq)\")];")
            effectiveRHS = deq
        }
        let fFlag = ctx.fresh("tflag")
        ctx.stmts.append("bool \(fFlag) = const()[name=string(\"\(fFlag)\"), val=bool(false)];")
        var cur = ctx.fresh("matmul")
        ctx.stmts.append(
            "tensor<fp16, \(ctx.shapeStr)> \(cur) = matmul(transpose_x=\(fFlag), transpose_y=\(fFlag), x=\(lhs), y=\(effectiveRHS))[name=string(\"\(cur)\")];"
        )
        for stage in epilogue {
            switch stage {
                case .biasAdd(let biasID):
                    cur = emitANETensorElem(op: .add, inputs: [cur, ctx.env[biasID] ?? "bias"], into: &ctx)
                case .activation(let act):
                    cur = emitANETensorElem(op: act, inputs: [cur], into: &ctx)
            }
        }
        return cur
    }
}
