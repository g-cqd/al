internal import AlCheck
internal import AlParse
internal import CAlBootstrap

extension WasmEmitter {
    static func wasmValType(_ ty: AlType) -> UInt8 {
        switch ty.unwrappedSecret {
            case .u64, .i64: return valI64
            default: return valI32
        }
    }

    static func flattenParams(_ params: [AlType]) -> [UInt8] {
        var out: [UInt8] = []
        for ty in params {
            if case .span = ty.unwrappedSecret {
                out.append(valI32)
                out.append(valI32)
            } else {
                out.append(wasmValType(ty))
            }
        }
        return out
    }

    static func resolveScalar(_ ty: TypeExpr) -> AlType {
        switch ty {
            case .secret(let inner), .untrusted(let inner), .linear(let inner), .optional(let inner):
                return resolveScalar(inner)
            case .named(let name, _):
                switch name {
                    case "bool": return .bool
                    case "u8": return .u8
                    case "u16": return .u16
                    case "u32": return .u32
                    case "u64": return .u64
                    case "usize": return .usize
                    case "i64": return .i64
                    default: return .i32
                }
            default:
                return .i32
        }
    }

    static func inferType(_ expr: Expr, locals: [String: LocalSlot], hint: AlType) -> AlType {
        if case .ident(let name) = expr, let slot = locals[name] { return slot.type }
        return hint
    }

    static func appendSection(id: UInt8, body: [UInt8], to out: inout [UInt8]) {
        out.append(id)
        appendULEB(UInt32(body.count), to: &out)
        out.append(contentsOf: body)
    }

    static func appendName(_ name: String, to out: inout [UInt8]) {
        let bytes = Array(name.utf8)
        appendULEB(UInt32(bytes.count), to: &out)
        out.append(contentsOf: bytes)
    }

    static func appendULEB(_ value: UInt32, to out: inout [UInt8]) {
        var buf = [UInt8](repeating: 0, count: 5)
        let n = buf.withUnsafeMutableBufferPointer { ptr in
            Int(al_wasm_encode_uleb(value, al_span_u8(ptr: ptr.baseAddress, count: ptr.count)))
        }
        out.append(contentsOf: buf.prefix(n))
    }

    static func appendSLEB(_ value: Int64, to out: inout [UInt8]) {
        var buf = [UInt8](repeating: 0, count: 10)
        let n = buf.withUnsafeMutableBufferPointer { ptr in
            Int(al_wasm_encode_sleb(value, al_span_u8(ptr: ptr.baseAddress, count: ptr.count)))
        }
        out.append(contentsOf: buf.prefix(n))
    }
}
