public import AlIR
public import Foundation

extension AlIRCodegen {
    private struct ANEEmitContext {
        let tensorShape: [Int]
        let shapeStr: String
        let supportsNativeSiLU: Bool
        var env: [AlIRValueID: String] = [:]
        var stmts: [String] = []
        var tmpCount: Int = 0
        var blobConstants: [(name: String, dtype: ANEWeightsBlob.BlobDataType, bytes: Data)] = []
        var pendingPatchRefs: [(placeholder: String, constName: String)] = []

        mutating func fresh(_ stem: String) -> String {
            tmpCount += 1
            return "\(stem)_\(tmpCount)"
        }
    }

    /// Partitions and lowers an optimized `AlIRFunction` to Apple Neural Engine MIL 1.3 + packed
    /// `ANEWeightsBlob` (`weights/weight.bin`) for any ANE generation from A11 (`h10`, 2017) through
    /// M6 (`h18g`), A20 (`h19`), and Watch S11+ (`m12`).
    public static func emitANE(
        _ fn: AlIRFunction,
        profile: TargetProfile,
        aneArch: ANEArchitecture,
        tensorShape: [Int] = [1, 64, 1, 32],
        quantizedWeightSamples: [String: [Float]] = [:],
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

        // Params consumed exclusively as quantized constant weights are omitted from runtime IOSurface inputs!
        let packedWeightNames = Set(quantizedWeightSamples.keys)
        let runtimeParams = fn.params
            .filter { !packedWeightNames.contains($0.name) }
            .sorted { ANEMILEmitter.utf8Less($0.name, $1.name) }
        let paramSig = runtimeParams.map { "tensor<fp16, \(shapeStr)> \($0.name)" }.joined(separator: ", ")

        var ctx = ANEEmitContext(
            tensorShape: tensorShape,
            shapeStr: shapeStr,
            supportsNativeSiLU: aneArch.supportsNativeSiLU
        )
        for p in fn.params { ctx.env[p.id] = p.name }

        var resultVar = runtimeParams.first?.name ?? "out"
        for inst in fn.instructions {
            if let emitted = try emitANEInst(inst, weightSamples: quantizedWeightSamples, into: &ctx) {
                resultVar = emitted
            }
        }

        let weightsData: Data
        var resolvedStmts = ctx.stmts
        if !ctx.blobConstants.isEmpty {
            let blob = ANEWeightsBlob(typedConstants: ctx.blobConstants)
            weightsData = blob.bytes
            for patch in ctx.pendingPatchRefs {
                let offset = blob.headerOffset(of: patch.constName) ?? 64
                resolvedStmts = resolvedStmts.map {
                    $0.replacingOccurrences(of: patch.placeholder, with: "\(offset)")
                }
            }
        } else {
            weightsData = Data()
        }

        let opset = aneArch.recommendedOpset
        let buildInfo =
            "{{\"coremlc-component-MIL\", \"3510.2.1\"}, {\"coremlc-version\", \"3505.4.1\"}, "
            + "{\"coremltools-component-milinternal\", \"\"}, {\"coremltools-version\", \"9.0\"}}"
        let body = resolvedStmts.map { "        \($0)" }.joined(separator: "\n")
        let mil = """
            program(1.3)
            [buildInfo = dict<string, string>(\(buildInfo))]
            {
                func main<\(opset.rawValue)>(\(paramSig)) {
            \(body)
                } -> (\(resultVar));
            }
            """
        return .offloadToANE(milText: mil, weights: weightsData, target: aneArch, opset: opset)
    }

    private static func emitANEInst(
        _ inst: AlIRInst,
        weightSamples: [String: [Float]],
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
                    weightSamples: weightSamples,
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
        weightSamples: [String: [Float]],
        into ctx: inout ANEEmitContext
    ) -> String {
        let channels = ctx.tensorShape[1]
        var cur: String
        if let q = rhsQuant, q.dtype == .int8PerChannel || q.dtype == .int4Blockwise {
            let rawWeights = weightSamples[rhs] ?? [Float](repeating: 0.25, count: channels * channels)
            let wName = emitQuantizedConvWeight(
                stem: rhs,
                dtype: q.dtype,
                weights: rawWeights,
                channels: channels,
                into: &ctx
            )
            cur = emitPointwiseConv1x1(lhs: lhs, weight: wName, into: &ctx)
        } else {
            let fFlag = ctx.fresh("tflag")
            ctx.stmts.append("bool \(fFlag) = const()[name=string(\"\(fFlag)\"), val=bool(false)];")
            cur = ctx.fresh("matmul")
            ctx.stmts.append(
                "tensor<fp16, \(ctx.shapeStr)> \(cur) = matmul(transpose_x=\(fFlag), transpose_y=\(fFlag), x=\(lhs), y=\(rhs))[name=string(\"\(cur)\")];"
            )
        }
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

    /// Emits hardware-verified INT8 (`constexpr_affine_dequantize`) or INT4 (`constexpr_blockwise_shift_scale`)
    /// `BLOBFILE` weight constants pointing at 4 KiB-aligned `ANEWeightsBlob` headers.
    private static func emitQuantizedConvWeight(
        stem: String,
        dtype: QuantDType,
        weights: [Float],
        channels: Int,
        into ctx: inout ANEEmitContext
    ) -> String {
        let wID = ctx.fresh("w_\(stem)")
        let qConstName = "\(wID)_q"
        let sConstName = "\(wID)_s"
        let qPlaceholder = "__OFF_\(qConstName)__"
        let sPlaceholder = "__OFF_\(sConstName)__"
        ctx.pendingPatchRefs.append((qPlaceholder, qConstName))
        ctx.pendingPatchRefs.append((sPlaceholder, sConstName))

        let wShape = "[\(channels), \(channels), 1, 1]"
        let path = ANEWeightsBlob.weightsPath
        if dtype == .int4Blockwise {
            let (packed, scales) = ANEWeightsBlob.quantizeInt4PerChannel(weights: weights, outChannels: channels)
            ctx.blobConstants.append((qConstName, .int4, packed))
            ctx.blobConstants.append((sConstName, .fp16, scales))
            let dID = ctx.fresh("d4")
            let sID = ctx.fresh("s4")
            ctx.stmts.append(
                "tensor<int4, \(wShape)> \(dID) = const()[name=string(\"\(dID)\"), val=tensor<int4, \(wShape)>(BLOBFILE(path=string(\"\(path)\"), offset=uint64(\(qPlaceholder))))];"
            )
            ctx.stmts.append(
                "tensor<fp16, [\(channels), 1, 1, 1]> \(sID) = const()[name=string(\"\(sID)\"), val=tensor<fp16, [\(channels), 1, 1, 1]>(BLOBFILE(path=string(\"\(path)\"), offset=uint64(\(sPlaceholder))))];"
            )
            ctx.stmts.append(
                "tensor<fp16, \(wShape)> \(wID) = constexpr_blockwise_shift_scale(data=\(dID), scale=\(sID))[name=string(\"\(wID)\")];"
            )
        } else {
            let (quant, scales) = ANEWeightsBlob.quantizeInt8PerChannel(weights: weights, outChannels: channels)
            ctx.blobConstants.append((qConstName, .int8, quant))
            ctx.blobConstants.append((sConstName, .fp16, scales))
            ctx.stmts.append(
                "tensor<fp16, \(wShape)> \(wID) = constexpr_affine_dequantize()[axis=int32(0), name=string(\"\(wID)\"), quantized_data=tensor<int8, \(wShape)>(BLOBFILE(path=string(\"\(path)\"), offset=uint64(\(qPlaceholder)))), scale=tensor<fp16, [\(channels)]>(BLOBFILE(path=string(\"\(path)\"), offset=uint64(\(sPlaceholder)))), zero_point=int8(0)];"
            )
        }
        return wID
    }

    private static func emitPointwiseConv1x1(lhs: String, weight: String, into ctx: inout ANEEmitContext) -> String {
        let pt = ctx.fresh("pt")
        let st = ctx.fresh("st")
        let pd = ctx.fresh("pd")
        let dl = ctx.fresh("dl")
        let gr = ctx.fresh("gr")
        let out = ctx.fresh("conv")
        ctx.stmts.append("string \(pt) = const()[name=string(\"\(pt)\"), val=string(\"valid\")];")
        ctx.stmts.append("tensor<int32, [2]> \(st) = const()[name=string(\"\(st)\"), val=tensor<int32, [2]>([1, 1])];")
        ctx.stmts.append(
            "tensor<int32, [4]> \(pd) = const()[name=string(\"\(pd)\"), val=tensor<int32, [4]>([0, 0, 0, 0])];"
        )
        ctx.stmts.append("tensor<int32, [2]> \(dl) = const()[name=string(\"\(dl)\"), val=tensor<int32, [2]>([1, 1])];")
        ctx.stmts.append("int32 \(gr) = const()[name=string(\"\(gr)\"), val=int32(1)];")
        ctx.stmts.append(
            "tensor<fp16, \(ctx.shapeStr)> \(out) = conv(dilations=\(dl), groups=\(gr), pad=\(pd), pad_type=\(pt), strides=\(st), weight=\(weight), x=\(lhs))[name=string(\"\(out)\")];"
        )
        return out
    }
}
