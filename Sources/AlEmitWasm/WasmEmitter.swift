public import AlCheck
internal import AlParse

/// Direct, zero-dependency WebAssembly 1.0 binary encoder for `al-0`.
public enum WasmEmitter {
    static let valI32: UInt8 = 0x7F
    static let valI64: UInt8 = 0x7E

    struct CompiledEntry {
        let decl: FunctionDecl
        let sig: FunctionSignature
    }

    struct LocalSlot {
        let index: UInt32
        let type: AlType
        let lenIndex: UInt32?
    }

    struct FnCompiler {
        var locals: [String: LocalSlot] = [:]
        var extraLocalTypes: [UInt8] = []
        var nextLocalIndex: UInt32 = 0
        var code: [UInt8] = []

        mutating func allocLocal(name: String, type: AlType) -> UInt32 {
            let idx = nextLocalIndex
            nextLocalIndex += 1
            extraLocalTypes.append(wasmValType(type))
            locals[name] = LocalSlot(index: idx, type: type, lenIndex: nil)
            return idx
        }

        mutating func emit(_ byte: UInt8) { code.append(byte) }
        mutating func emitLocalGet(_ idx: UInt32) {
            code.append(0x20)
            appendULEB(idx, to: &code)
        }
        mutating func emitLocalSet(_ idx: UInt32) {
            code.append(0x21)
            appendULEB(idx, to: &code)
        }
        mutating func emitI32Const(_ v: Int32) {
            code.append(0x41)
            appendSLEB(Int64(v), to: &code)
        }
        mutating func emitI64Const(_ v: Int64) {
            code.append(0x42)
            appendSLEB(v, to: &code)
        }
    }

    public static func emit(_ checked: CheckedModule) throws(WasmEmitError) -> [UInt8] {
        var functions: [CompiledEntry] = []
        for decl in checked.module.declarations {
            if case .function(let fn) = decl, let sig = checked.functionTypes[fn.name] {
                functions.append(CompiledEntry(decl: fn, sig: sig))
            }
        }

        var wasm: [UInt8] = [0x00, 0x61, 0x73, 0x6D, 0x01, 0x00, 0x00, 0x00]
        appendTypeSection(functions, to: &wasm)
        appendFunctionSection(count: functions.count, to: &wasm)
        appendMemorySection(to: &wasm)
        appendExportSection(functions, to: &wasm)
        try appendCodeSection(functions, to: &wasm)
        return wasm
    }

    private static func appendTypeSection(_ functions: [CompiledEntry], to wasm: inout [UInt8]) {
        var sec: [UInt8] = []
        appendULEB(UInt32(functions.count), to: &sec)
        for entry in functions {
            sec.append(0x60)
            let flatParams = flattenParams(entry.sig.params)
            appendULEB(UInt32(flatParams.count), to: &sec)
            sec.append(contentsOf: flatParams)
            if entry.sig.returnType == .void {
                sec.append(0x00)
            } else {
                sec.append(0x01)
                sec.append(wasmValType(entry.sig.returnType))
            }
        }
        appendSection(id: 0x01, body: sec, to: &wasm)
    }

    private static func appendFunctionSection(count: Int, to wasm: inout [UInt8]) {
        var sec: [UInt8] = []
        appendULEB(UInt32(count), to: &sec)
        for idx in 0 ..< count { appendULEB(UInt32(idx), to: &sec) }
        appendSection(id: 0x03, body: sec, to: &wasm)
    }

    private static func appendMemorySection(to wasm: inout [UInt8]) {
        var sec: [UInt8] = []
        appendULEB(1, to: &sec)
        sec.append(0x00)
        appendULEB(1, to: &sec)
        appendSection(id: 0x05, body: sec, to: &wasm)
    }

    private static func appendExportSection(_ functions: [CompiledEntry], to wasm: inout [UInt8]) {
        let pubFuncs = functions.enumerated().filter { $0.element.decl.isPublic }
        var sec: [UInt8] = []
        appendULEB(UInt32(pubFuncs.count + 1), to: &sec)
        appendName("memory", to: &sec)
        sec.append(0x02)
        appendULEB(0, to: &sec)
        for (idx, entry) in pubFuncs {
            appendName(entry.decl.name, to: &sec)
            sec.append(0x00)
            appendULEB(UInt32(idx), to: &sec)
        }
        appendSection(id: 0x07, body: sec, to: &wasm)
    }

    private static func appendCodeSection(_ functions: [CompiledEntry], to wasm: inout [UInt8]) throws(WasmEmitError) {
        var sec: [UInt8] = []
        appendULEB(UInt32(functions.count), to: &sec)
        for entry in functions {
            let bodyBytes = try compileFunction(entry.decl, sig: entry.sig)
            appendULEB(UInt32(bodyBytes.count), to: &sec)
            sec.append(contentsOf: bodyBytes)
        }
        appendSection(id: 0x0A, body: sec, to: &wasm)
    }
}
