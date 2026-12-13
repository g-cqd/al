public import AlCheck
internal import AlParse
internal import Foundation

/// Direct `al` -> x86-64 + 256-bit AVX2 machine-code compiler (System V AMD64 ABI).
public enum X64Emitter {
    static let argRegs: [X64Reg] = [.rdi, .rsi, .rdx, .rcx, .r8, .r9]
    static let scratchRegs: [X64Reg] = [.rax, .r10, .r11, .rcx, .r8, .r9]

    struct LocalReg {
        let reg: X64Reg
        let type: AlType
        let lenReg: X64Reg?
    }

    struct CodegenState {
        var asm = X64Assembler()
        var locals: [String: LocalReg] = [:]
        var nextScratch: Int = 0
        var labelCounter: Int = 0
        var usesAvx2: Bool = false
        var usesLfence: Bool = false

        mutating func allocScratch() -> X64Reg {
            let reg = X64Emitter.scratchRegs[nextScratch % X64Emitter.scratchRegs.count]
            nextScratch += 1
            return reg
        }

        mutating func freshLabel(_ prefix: String) -> String {
            labelCounter += 1
            return ".\(prefix)_\(labelCounter)"
        }
    }

    public static func emit(_ checked: CheckedModule) throws(X64EmitError) -> X64Module {
        let fnPairs: [(FunctionDecl, FunctionSignature)] = checked.module.declarations.compactMap { decl in
            guard case .function(let fn) = decl, let sig = checked.functionTypes[fn.name] else { return nil }
            return (fn, sig)
        }
        let modName = checked.module.name.joined(separator: ".")
        if fnPairs.count >= 4 {
            final class ResultBox: @unchecked Sendable {
                private let lock = NSLock()
                var items: [X64Function?]
                var firstError: X64EmitError?
                init(count: Int) { self.items = Array(repeating: nil, count: count) }
                func set(_ i: Int, _ val: X64Function) {
                    lock.lock()
                    items[i] = val
                    lock.unlock()
                }
                func setError(_ err: X64EmitError) {
                    lock.lock()
                    if firstError == nil { firstError = err }
                    lock.unlock()
                }
            }
            let box = ResultBox(count: fnPairs.count)
            DispatchQueue.concurrentPerform(iterations: fnPairs.count) { idx in
                let (fn, sig) = fnPairs[idx]
                do {
                    box.set(idx, try compileFunction(fn, sig: sig))
                } catch let err as X64EmitError {
                    box.setError(err)
                } catch {
                    box.setError(X64EmitError("\(error)"))
                }
            }
            if let err = box.firstError { throw err }
            return X64Module(moduleName: modName, functions: box.items.compactMap(\.self))
        }
        var compiled: [X64Function] = []
        for (fn, sig) in fnPairs {
            compiled.append(try compileFunction(fn, sig: sig))
        }
        return X64Module(moduleName: modName, functions: compiled)
    }

    private static func compileFunction(_ fn: FunctionDecl, sig: FunctionSignature) throws(X64EmitError) -> X64Function
    {
        if let avxFn = tryEmitAvx2Kernel(fn, sig: sig) {
            return avxFn
        }

        var state = CodegenState()
        var argIdx = 0
        for (param, ty) in zip(fn.params, sig.params) {
            guard argIdx < argRegs.count else { throw X64EmitError("too many parameters for System V ABI") }
            if case .span = ty.unwrappedSecret {
                guard argIdx + 1 < argRegs.count else { throw X64EmitError("too many parameters for Span") }
                state.locals[param.name] = LocalReg(reg: argRegs[argIdx], type: ty, lenReg: argRegs[argIdx + 1])
                argIdx += 2
            } else {
                state.locals[param.name] = LocalReg(reg: argRegs[argIdx], type: ty, lenReg: nil)
                argIdx += 1
            }
        }

        let isCT = fn.spec?.effects.contains(.constantTime) ?? false
        let retReg = try emitBlock(fn.body, targetType: sig.returnType, state: &state)
        if sig.returnType != .void, retReg != .rax {
            state.asm.movReg(.rax, retReg, is64: is64Bit(sig.returnType))
        }
        if isCT {
            state.asm.lfence()
            state.usesLfence = true
        }
        state.asm.ret()
        try state.asm.resolveBranches()

        return buildFunction(
            name: fn.name,
            asm: state.asm,
            usesAvx2: state.usesAvx2,
            usesLfence: state.usesLfence
        )
    }

    static func buildFunction(name: String, asm: X64Assembler, usesAvx2: Bool, usesLfence: Bool) -> X64Function {
        let formatted = asm.lines.map { line -> String in
            if line.length == 0 { return line.text }
            let slice = asm.bytes[line.offset ..< (line.offset + line.length)]
            let hex =
                slice.map { b -> String in
                    let s = String(b, radix: 16, uppercase: false)
                    return s.count == 1 ? "0\(s)" : s
                }
                .joined(separator: " ")
            let pad = hex.count < 20 ? String(repeating: " ", count: 20 - hex.count) : " "
            let addr = hexPad(UInt64(line.offset), width: 4)
            return "  \(addr):  \(hex)\(pad)\(line.text)"
        }
        return X64Function(
            name: name,
            bytes: asm.bytes,
            disassemblyLines: formatted,
            usesAvx2: usesAvx2,
            usesLfence: usesLfence
        )
    }

    static func is64Bit(_ ty: AlType) -> Bool {
        switch ty.unwrappedSecret {
            case .u64, .i64, .usize: return true
            default: return false
        }
    }

    private static func hexPad(_ value: UInt64, width: Int) -> String {
        let raw = String(value, radix: 16, uppercase: false)
        return raw.count >= width ? raw : String(repeating: "0", count: width - raw.count) + raw
    }
}
