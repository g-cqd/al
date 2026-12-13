public import AlCheck
internal import AlParse

/// Lowers a typechecked `CheckedModule` into unified `AlIR` with attached `FormalSAT`-proven integer facts.
public enum AlIRLower {
    /// Lowers `checked` into `AlIR`. Pass `verifiedFunctions` from `AlVerify.Verifier` to restrict
    /// `requires`-derived integer range/divisibility proof propagation strictly to formally verified functions.
    public static func lower(
        _ checked: CheckedModule,
        defaultTensorShape: [Int] = [1, 64, 1, 32],
        verifiedFunctions: Set<String>? = nil
    ) -> AlIRModule {
        let start = checked.module.localDeclStartIndex
        var functions: [AlIRFunction] = []
        for decl in checked.module.declarations.dropFirst(start) {
            if case .function(let fn) = decl, !fn.isNative, fn.genericParams.isEmpty,
                let sig = checked.functionTypes[fn.name]
            {
                let allowContractProofs = verifiedFunctions?.contains(fn.name) ?? true
                functions.append(
                    lowerFunction(
                        fn,
                        sig: sig,
                        defaultShape: defaultTensorShape,
                        propagateRequiresProofs: allowContractProofs
                    )
                )
            }
        }
        return AlIRModule(name: checked.module.name.joined(separator: "."), functions: functions)
    }

    private struct Builder {
        var nextID: Int = 1
        var insts: [AlIRInst] = []
        var env: [String: AlIRValueID] = [:]
        var isANE: Bool
        var defaultShape: [SymDim]

        mutating func allocID() -> AlIRValueID {
            let id = AlIRValueID(nextID)
            nextID += 1
            return id
        }

        mutating func emit(_ type: AlIRType, _ op: AlIROp, proofs: Set<ProofFact> = []) -> AlIRValueID {
            let id = allocID()
            insts.append(AlIRInst(id: id, type: type, op: op, proofs: proofs))
            return id
        }
    }

    private static func lowerFunction(
        _ fn: FunctionDecl,
        sig: FunctionSignature,
        defaultShape: [Int],
        propagateRequiresProofs: Bool
    ) -> AlIRFunction {
        let engine: ComputeEngine =
            switch fn.target {
                case .metal, .agx2, .agx3: .gpu
                case .ane: .ane
                default: .cpu
            }
        let symShape = defaultShape.map(SymDim.constant)
        let contractFacts = propagateRequiresProofs ? extractRequiresProofs(fn.spec?.requires ?? []) : [:]
        var builder = Builder(isANE: engine == .ane, defaultShape: symShape)
        var params: [AlIRParam] = []

        for (p, ty) in zip(fn.params, sig.params) {
            let id = builder.allocID()
            var (irTy, proofs) = lowerParamType(name: p.name, type: ty, engine: engine, shape: symShape)
            if let extra = contractFacts[p.name] {
                proofs.formUnion(extra)
            }
            if case .span(let elem, .symbol(let symName, let lo, _), let layout) = irTy,
                let div = extractDivisibility(from: proofs)
            {
                irTy = .span(
                    element: elem,
                    length: .symbol(name: symName, lowerBound: max(lo, div), divisibleBy: div),
                    layout: layout
                )
            }
            params.append(AlIRParam(id: id, name: p.name, type: irTy, isMutable: p.mode == .mut, proofs: proofs))
            builder.env[p.name] = id
        }
        let retVal = lowerBlock(fn.body, into: &builder)
        if let retVal {
            _ = builder.emit(.void, .returnValue(retVal))
        }
        let flops = estimateFLOPs(builder.insts, shape: defaultShape)
        return AlIRFunction(
            name: fn.name,
            preferredEngine: engine,
            numericContract: engine == .ane ? .approx(rtol: 1e-2, atol: 1e-2) : .fastMath,
            params: params,
            returnType: lowerScalarType(sig.returnType),
            instructions: builder.insts,
            estimatedFLOPs: flops
        )
    }

    private static func lowerParamType(
        name: String,
        type: AlType,
        engine: ComputeEngine,
        shape: [SymDim]
    ) -> (AlIRType, Set<ProofFact>) {
        if engine == .ane {
            let layout = MemLayout(order: .nchw, addressSpace: .ioSurface, rowAlignmentBytes: 64)
            return (.tensor(element: .f16, shape: shape, layout: layout), [.nonNull, .noAlias, .aligned(bytes: 64)])
        }
        if case .span(let elem) = type.unwrappedSecret {
            let addr: MemLayout.AddressSpace = engine == .gpu ? .device : .host
            let layout = MemLayout(order: .rowMajor, addressSpace: addr, rowAlignmentBytes: 16)
            return (
                .span(
                    element: lowerScalarType(elem),
                    length: .symbol(name: "\(name)_len", lowerBound: 1, divisibleBy: nil),
                    layout: layout
                ),
                [.nonNull, .noAlias]
            )
        }
        if name == "gid" || name == "tid" || name == "tgid" || name == "lane" {
            return (.u32, [.range(min: 0, max: Int64(UInt32.max)), .nonOverflow32])
        }
        return (lowerScalarType(type), [])
    }

    private static func lowerScalarType(_ ty: AlType) -> AlIRType {
        switch ty.unwrappedSecret {
            case .void: return .void
            case .bool: return .bool
            case .i32: return .i32
            case .u32: return .u32
            case .i64, .u64, .usize: return .i64
            case .f32: return .f32
            case .f64: return .f64
            default: return .i32
        }
    }

    private static func lowerBlock(_ block: BlockExpr, into b: inout Builder) -> AlIRValueID? {
        var last: AlIRValueID?
        for stmt in block.statements {
            switch stmt {
                case .letBind(let name, _, let val), .varBind(let name, _, let val):
                    let v = lowerExpr(val, into: &b)
                    b.env[name] = v
                    last = v
                case .indexAssign(let buf, let idxExpr, let val):
                    if let bufID = b.env[buf] {
                        let idx = lowerExpr(idxExpr, into: &b)
                        let v = lowerExpr(val, into: &b)
                        _ = b.emit(.void, .store(buffer: bufID, index: idx, value: v, checked: true))
                    }
                case .expr(let e):
                    last = lowerExpr(e, into: &b)
                case .returnStmt(let e?):
                    return lowerExpr(e, into: &b)
                default:
                    continue
            }
        }
        if let tail = block.trailingExpr {
            last = lowerExpr(tail, into: &b)
        }
        return last
    }

    private static func lowerExpr(_ expr: Expr, into b: inout Builder) -> AlIRValueID {
        let resTy: AlIRType =
            b.isANE
            ? .tensor(
                element: .f16,
                shape: b.defaultShape,
                layout: MemLayout(order: .nchw, addressSpace: .ioSurface, rowAlignmentBytes: 64)
            )
            : .f32
        switch expr {
            case .ident(let n):
                return b.env[n] ?? b.emit(.f32, .constFloat(0.0))
            case .floatLit(let d):
                return b.emit(.f32, .constFloat(d))
            case .intLit(let n):
                return b.emit(.i64, .constInt(n))
            case .index(.ident(let buf), let idxExpr):
                let bufID = b.env[buf] ?? AlIRValueID(0)
                let idx = lowerExpr(idxExpr, into: &b)
                return b.emit(.f32, .load(buffer: bufID, index: idx, checked: true))
            case .binary(let op, let lhs, let rhs):
                let l = lowerExpr(lhs, into: &b)
                let r = lowerExpr(rhs, into: &b)
                let elemOp: AlIRElemOp =
                    switch op {
                        case .sub, .subWrap, .subSat: .sub
                        case .mul, .mulWrap, .mulSat: .mul
                        default: .add
                    }
                return b.isANE
                    ? b.emit(resTy, .tensorElem(op: elemOp, inputs: [l, r]))
                    : b.emit(.f32, .scalarBinary(op: elemOp, lhs: l, rhs: r))
            case .call(.member(.ident("Gpu"), let opName), _, let args):
                return lowerGpuCall(opName, args: args, into: &b)
            case .call(.member(.ident("Ane"), let opName), _, let args):
                return lowerAneCall(opName, args: args, resTy: resTy, into: &b)
            default:
                return b.emit(.f32, .constFloat(0.0))
        }
    }

    private static func lowerGpuCall(_ opName: String, args: [CallArg], into b: inout Builder) -> AlIRValueID {
        let matTy = AlIRType.tensor(
            element: .f16,
            shape: b.defaultShape,
            layout: MemLayout(order: .rowMajor, addressSpace: .device, rowAlignmentBytes: 16)
        )
        switch opName {
            case "fma" where args.count >= 3:
                return b.emit(
                    .f32,
                    .scalarFMA(
                        a: lowerExpr(args[0].value, into: &b),
                        b: lowerExpr(args[1].value, into: &b),
                        c: lowerExpr(args[2].value, into: &b)
                    )
                )
            case "matmul" where args.count >= 2:
                let lhs = lowerExpr(args[0].value, into: &b)
                let rhs = lowerExpr(args[1].value, into: &b)
                let dimM = b.defaultShape.count >= 2 ? b.defaultShape[1] : .constant(64)
                let dimN = b.defaultShape.last ?? .constant(64)
                return b.emit(
                    matTy,
                    .contract(
                        lhs: lhs,
                        rhs: rhs,
                        m: dimM,
                        n: dimN,
                        k: dimM,
                        rhsQuant: nil,
                        epilogue: [],
                        staticExtentSliced: false
                    )
                )
            case "relu", "silu", "gelu", "sigmoid", "tanh", "abs":
                if let elem = AlIRElemOp(rawValue: opName), args.count >= 1 {
                    return b.emit(matTy, .tensorElem(op: elem, inputs: [lowerExpr(args[0].value, into: &b)]))
                }
                return b.emit(.void, .constInt(0))
            case "simd_sum" where args.count >= 1:
                return b.emit(.f32, .simdReduce(op: .sum, operand: lowerExpr(args[0].value, into: &b)))
            case "simd_min" where args.count >= 1:
                return b.emit(.f32, .simdReduce(op: .min, operand: lowerExpr(args[0].value, into: &b)))
            case "simd_max" where args.count >= 1:
                return b.emit(.f32, .simdReduce(op: .max, operand: lowerExpr(args[0].value, into: &b)))
            case "barrier":
                return b.emit(.void, .barrier(deviceScope: false))
            default:
                return b.emit(.void, .constInt(0))
        }
    }

    private static func lowerAneCall(
        _ opName: String,
        args: [CallArg],
        resTy: AlIRType,
        into b: inout Builder
    ) -> AlIRValueID {
        if opName == "matmul", args.count >= 2 {
            let x = lowerExpr(args[0].value, into: &b)
            let y = lowerExpr(args[1].value, into: &b)
            let dimM = b.defaultShape.count >= 2 ? b.defaultShape[1] : .constant(64)
            let dimN = b.defaultShape.last ?? .constant(32)
            return b.emit(
                resTy,
                .contract(
                    lhs: x,
                    rhs: y,
                    m: dimM,
                    n: dimN,
                    k: dimM,
                    rhsQuant: nil,
                    epilogue: [],
                    staticExtentSliced: false
                )
            )
        }
        if let elem = AlIRElemOp(rawValue: opName), args.count >= 1 {
            return b.emit(resTy, .tensorElem(op: elem, inputs: [lowerExpr(args[0].value, into: &b)]))
        }
        return b.emit(resTy, .constFloat(0.0))
    }

    private static func estimateFLOPs(_ insts: [AlIRInst], shape: [Int]) -> UInt64 {
        let elems = UInt64(max(shape.reduce(1, *), 1))
        var total: UInt64 = 0
        for inst in insts {
            switch inst.op {
                case .contract(_, _, let m, let n, let k, _, _, _):
                    let mv = UInt64(m.staticValue ?? 64)
                    let nv = UInt64(n.staticValue ?? 64)
                    let kv = UInt64(k.staticValue ?? 64)
                    total &+= 2 &* mv &* nv &* kv
                case .tensorElem:
                    total &+= elems
                case .scalarFMA:
                    total &+= 2
                case .scalarBinary, .scalarUnary, .simdReduce:
                    total &+= 1
                default:
                    break
            }
        }
        return total
    }
}
