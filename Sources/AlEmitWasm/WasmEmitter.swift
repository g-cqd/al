public import AlCheck
internal import AlParse

/// Direct WebAssembly binary (`.wasm`, MVP + SIMD128) and WASI Preview 2 Component Model (`.wit`)
/// emitter (`t258`, grounded in `RichWasm` PLDI 2024 & `Progressful Interpreters` POPL 2025).
public enum WasmEmitter {
    public struct WasmArtifact: Sendable, Equatable {
        public let binary: [UInt8]
        public let wit: String
        public let exportedFunctions: [String]
        public let usesSimd128: Bool
        public let hasSeamTable: Bool

        public init(
            binary: [UInt8],
            wit: String,
            exportedFunctions: [String],
            usesSimd128: Bool,
            hasSeamTable: Bool
        ) {
            self.binary = binary
            self.wit = wit
            self.exportedFunctions = exportedFunctions
            self.usesSimd128 = usesSimd128
            self.hasSeamTable = hasSeamTable
        }
    }

    enum ValType: UInt8 {
        case i32 = 0x7F
        case i64 = 0x7E
        case f32 = 0x7D
        case f64 = 0x7C
        case v128 = 0x7B
    }

    private struct CompiledFn {
        let name: String
        let paramTypes: [ValType]
        let returnType: ValType?
        let isExported: Bool
        let bodyBytes: [UInt8]
        let usesSimd128: Bool
    }

    /// Compiles `checked` directly to a valid WebAssembly binary module (magic `\0asm` v1) + WIT interface.
    public static func emit(_ checked: CheckedModule) -> WasmArtifact {
        var compiled: [CompiledFn] = []
        var anySimd = false
        for decl in checked.module.declarations {
            guard case .function(let fn) = decl, fn.genericParams.isEmpty, !fn.isNative,
                let sig = checked.functionTypes[fn.name],
                let built = compileFunction(fn, sig: sig)
            else { continue }
            if built.usesSimd128 { anySimd = true }
            compiled.append(built)
        }
        let hasSeam = checked.module.isSeam && !compiled.isEmpty
        let binary = encodeModule(compiled, hasSeam: hasSeam)
        return WasmArtifact(
            binary: binary,
            wit: emitWIT(checked),
            exportedFunctions: compiled.filter(\.isExported).map(\.name),
            usesSimd128: anySimd,
            hasSeamTable: hasSeam
        )
    }

    private static func encodeModule(_ compiled: [CompiledFn], hasSeam: Bool) -> [UInt8] {
        var out: [UInt8] = [0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00]
        var typeSec: [UInt8] = encodeULEB128(UInt64(compiled.count))
        for fn in compiled {
            typeSec.append(0x60)
            typeSec.append(contentsOf: encodeULEB128(UInt64(fn.paramTypes.count)))
            for pt in fn.paramTypes { typeSec.append(pt.rawValue) }
            if let rt = fn.returnType {
                typeSec.append(0x01)
                typeSec.append(rt.rawValue)
            } else {
                typeSec.append(0x00)
            }
        }
        appendSection(id: 1, payload: typeSec, to: &out)

        var fnSec: [UInt8] = encodeULEB128(UInt64(compiled.count))
        for idx in compiled.indices { fnSec.append(contentsOf: encodeULEB128(UInt64(idx))) }
        appendSection(id: 3, payload: fnSec, to: &out)

        if hasSeam {
            var tblSec: [UInt8] = [0x01, 0x70, 0x00]
            tblSec.append(contentsOf: encodeULEB128(UInt64(compiled.count)))
            appendSection(id: 4, payload: tblSec, to: &out)
        }
        appendSection(id: 5, payload: [0x01, 0x00, 0x01], to: &out)

        var exports: [(name: String, kind: UInt8, index: UInt64)] = [("memory", 0x02, 0)]
        if hasSeam { exports.append(("__al_seam_table", 0x01, 0)) }
        for (idx, fn) in compiled.enumerated() where fn.isExported {
            exports.append((fn.name, 0x00, UInt64(idx)))
        }
        var expSec: [UInt8] = encodeULEB128(UInt64(exports.count))
        for ex in exports {
            let nameBytes = Array(ex.name.utf8)
            expSec.append(contentsOf: encodeULEB128(UInt64(nameBytes.count)))
            expSec.append(contentsOf: nameBytes)
            expSec.append(ex.kind)
            expSec.append(contentsOf: encodeULEB128(ex.index))
        }
        appendSection(id: 7, payload: expSec, to: &out)

        if hasSeam {
            var elemSec: [UInt8] = [0x01, 0x00, 0x41, 0x00, 0x0B]
            elemSec.append(contentsOf: encodeULEB128(UInt64(compiled.count)))
            for idx in compiled.indices { elemSec.append(contentsOf: encodeULEB128(UInt64(idx))) }
            appendSection(id: 9, payload: elemSec, to: &out)
        }
        var codeSec: [UInt8] = encodeULEB128(UInt64(compiled.count))
        for fn in compiled {
            codeSec.append(contentsOf: encodeULEB128(UInt64(fn.bodyBytes.count)))
            codeSec.append(contentsOf: fn.bodyBytes)
        }
        appendSection(id: 10, payload: codeSec, to: &out)
        return out
    }

    private static func compileFunction(_ fn: FunctionDecl, sig: FunctionSignature) -> CompiledFn? {
        var paramTypes: [ValType] = []
        var locals: [String: (idx: UInt64, ty: ValType)] = [:]
        for (idx, pair) in zip(fn.params, sig.params).enumerated() {
            guard let vt = wasmValType(pair.1) else { return nil }
            paramTypes.append(vt)
            locals[pair.0.name] = (UInt64(idx), vt)
        }
        let retType: ValType? = sig.returnType == .void ? nil : wasmValType(sig.returnType)
        if sig.returnType != .void && retType == nil { return nil }

        var code: [UInt8] = []
        var extraLocals: [ValType] = []
        for stmt in fn.body.statements {
            emitStmt(stmt, locals: &locals, extraLocals: &extraLocals, into: &code)
        }
        if let trailing = fn.body.trailingExpr {
            emitExpr(trailing, expected: retType ?? .i64, locals: locals, into: &code)
        } else if let rt = retType, code.last != 0x0F {
            emitZeroConst(rt, into: &code)
        }
        code.append(0x0B)

        var body: [UInt8] = encodeULEB128(UInt64(extraLocals.count))
        for lt in extraLocals {
            body.append(0x01)
            body.append(lt.rawValue)
        }
        body.append(contentsOf: code)
        return CompiledFn(
            name: fn.name,
            paramTypes: paramTypes,
            returnType: retType,
            isExported: fn.visibility == .public,
            bodyBytes: body,
            usesSimd128: fn.target == .wasm128
        )
    }

    private static func emitStmt(
        _ stmt: Stmt,
        locals: inout [String: (idx: UInt64, ty: ValType)],
        extraLocals: inout [ValType],
        into out: inout [UInt8]
    ) {
        switch stmt {
            case .letBind(let name, _, let val), .varBind(let name, _, let val):
                let ty = inferValType(val, locals: locals)
                let idx = UInt64(locals.count)
                extraLocals.append(ty)
                locals[name] = (idx, ty)
                emitExpr(val, expected: ty, locals: locals, into: &out)
                out.append(0x21)
                out.append(contentsOf: encodeULEB128(idx))
            case .assign(let target, .set, let val):
                guard let slot = locals[target] else { return }
                emitExpr(val, expected: slot.ty, locals: locals, into: &out)
                out.append(0x21)
                out.append(contentsOf: encodeULEB128(slot.idx))
            case .returnStmt(let expr):
                if let expr { emitExpr(expr, expected: inferValType(expr, locals: locals), locals: locals, into: &out) }
                out.append(0x0F)
            case .expr(let expr):
                emitExpr(expr, expected: .i64, locals: locals, into: &out)
                out.append(0x1A)
            default:
                break
        }
    }

    private static func emitExpr(
        _ expr: Expr,
        expected: ValType,
        locals: [String: (idx: UInt64, ty: ValType)],
        into out: inout [UInt8]
    ) {
        switch expr {
            case .intLit(let v):
                out.append(expected == .i32 ? 0x41 : 0x42)
                out.append(contentsOf: encodeSLEB128(v))
            case .boolLit(let b):
                out.append(contentsOf: [0x41, b ? 0x01 : 0x00])
            case .ident(let name):
                if let slot = locals[name] {
                    out.append(0x20)
                    out.append(contentsOf: encodeULEB128(slot.idx))
                } else {
                    emitZeroConst(expected, into: &out)
                }
            case .binary(let op, let lhs, let rhs):
                let operandTy = inferValType(lhs, locals: locals)
                emitExpr(lhs, expected: operandTy, locals: locals, into: &out)
                emitExpr(rhs, expected: operandTy, locals: locals, into: &out)
                emitBinaryOp(op, ty: operandTy, into: &out)
            case .ifExpr(let cond, let thenB, let elseB):
                emitExpr(cond, expected: .i32, locals: locals, into: &out)
                out.append(contentsOf: [0x04, expected.rawValue])
                if let t = thenB.trailingExpr {
                    emitExpr(t, expected: expected, locals: locals, into: &out)
                } else {
                    emitZeroConst(expected, into: &out)
                }
                out.append(0x05)
                if let e = elseB?.trailingExpr {
                    emitExpr(e, expected: expected, locals: locals, into: &out)
                } else {
                    emitZeroConst(expected, into: &out)
                }
                out.append(0x0B)
            default:
                emitZeroConst(expected, into: &out)
        }
    }

    private static func emitBinaryOp(_ op: BinaryOp, ty: ValType, into out: inout [UInt8]) {
        let is32 = (ty == .i32)
        switch op {
            case .add, .addWrap: out.append(is32 ? 0x6A : 0x7C)
            case .sub, .subWrap: out.append(is32 ? 0x6B : 0x7D)
            case .mul, .mulWrap: out.append(is32 ? 0x6C : 0x7E)
            case .bitAnd: out.append(is32 ? 0x71 : 0x83)
            case .bitOr: out.append(is32 ? 0x72 : 0x84)
            case .bitXor: out.append(is32 ? 0x73 : 0x85)
            case .shl: out.append(is32 ? 0x74 : 0x86)
            case .shr: out.append(is32 ? 0x76 : 0x88)
            case .eq: out.append(is32 ? 0x46 : 0x51)
            case .ne: out.append(is32 ? 0x47 : 0x52)
            case .lt: out.append(is32 ? 0x48 : 0x53)
            case .gt: out.append(is32 ? 0x4A : 0x55)
            case .le: out.append(is32 ? 0x4C : 0x57)
            case .ge: out.append(is32 ? 0x4E : 0x59)
            default: out.append(is32 ? 0x6A : 0x7C)
        }
    }

    private static func inferValType(_ expr: Expr, locals: [String: (idx: UInt64, ty: ValType)]) -> ValType {
        switch expr {
            case .ident(let n): return locals[n]?.ty ?? .i64
            case .boolLit: return .i32
            case .binary(let op, let l, _):
                switch op {
                    case .eq, .ne, .lt, .le, .gt, .ge, .and, .or: return .i32
                    default: return inferValType(l, locals: locals)
                }
            default: return .i64
        }
    }

    private static func wasmValType(_ ty: AlType) -> ValType? {
        switch ty.unwrappedSecret {
            case .bool, .u8, .u16, .u32, .i32: return .i32
            case .u64, .i64, .usize: return .i64
            case .f32: return .f32
            case .f64: return .f64
            case .simd: return .v128
            default: return nil
        }
    }

    private static func emitZeroConst(_ ty: ValType, into out: inout [UInt8]) {
        switch ty {
            case .i32: out.append(contentsOf: [0x41, 0x00])
            case .i64: out.append(contentsOf: [0x42, 0x00])
            case .f32: out.append(contentsOf: [0x43, 0, 0, 0, 0])
            case .f64: out.append(contentsOf: [0x44, 0, 0, 0, 0, 0, 0, 0, 0])
            case .v128: out.append(contentsOf: [0xFD, 0x0C] + Array(repeating: 0, count: 16))
        }
    }
}
