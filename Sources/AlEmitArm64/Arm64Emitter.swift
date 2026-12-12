public import AlCheck
internal import AlParse

/// Direct `al` -> ARM64 + NEON machine-code compiler (zero C, zero clang, zero LLVM).
public enum Arm64Emitter {
    struct LocalReg {
        let reg: Arm64Reg
        let type: AlType
        let lenReg: Arm64Reg?
    }

    struct CodegenState {
        var asm = Arm64Assembler()
        var locals: [String: LocalReg] = [:]
        var nextTempReg: UInt32 = 8
        var labelCounter: Int = 0
        var usesNeon: Bool = false
        var usesCSDB: Bool = false

        mutating func allocScratch() -> Arm64Reg {
            let reg = Arm64Reg(nextTempReg)
            nextTempReg += 1
            if nextTempReg > 15 { nextTempReg = 9 }
            return reg
        }

        mutating func freshLabel(_ prefix: String) -> String {
            labelCounter += 1
            return ".\(prefix)_\(labelCounter)"
        }
    }

    public static func emit(_ checked: CheckedModule) throws(Arm64EmitError) -> Arm64Module {
        var compiled: [Arm64Function] = []
        for decl in checked.module.declarations {
            guard case .function(let fn) = decl, let sig = checked.functionTypes[fn.name] else { continue }
            compiled.append(try compileFunction(fn, sig: sig))
        }
        return Arm64Module(moduleName: checked.module.name.joined(separator: "."), functions: compiled)
    }

    private static func compileFunction(
        _ fn: FunctionDecl,
        sig: FunctionSignature
    ) throws(Arm64EmitError) -> Arm64Function {
        // Fast-path: direct 128-bit NEON machine code for Span<u8> byte scan & constant-time ct_eq!
        if let neonFn = tryEmitNeonKernel(fn, sig: sig) {
            return neonFn
        }

        var state = CodegenState()
        var argReg: UInt32 = 0
        for (param, ty) in zip(fn.params, sig.params) {
            if case .span = ty.unwrappedSecret {
                state.locals[param.name] = LocalReg(reg: Arm64Reg(argReg), type: ty, lenReg: Arm64Reg(argReg + 1))
                argReg += 2
            } else {
                state.locals[param.name] = LocalReg(reg: Arm64Reg(argReg), type: ty, lenReg: nil)
                argReg += 1
            }
        }
        state.nextTempReg = max(argReg + 1, 8)

        let isCT = fn.spec?.effects.contains(.constantTime) ?? false
        let retReg = try emitBlock(fn.body, targetType: sig.returnType, state: &state)
        if sig.returnType != .void, retReg != .x0 {
            state.asm.movReg(.x0, retReg, is64: is64Bit(sig.returnType))
        }
        if isCT {
            state.asm.csdb()
            state.usesCSDB = true
        }
        state.asm.ret()
        try state.asm.resolveBranches()

        return Arm64Function(
            name: fn.name,
            instructions: state.asm.instructions,
            disassembly: state.asm.disassembly,
            usesNeon: state.usesNeon,
            usesConstantTimeBarrier: state.usesCSDB
        )
    }

    static func is64Bit(_ ty: AlType) -> Bool {
        switch ty.unwrappedSecret {
            case .u64, .i64, .usize: return true
            default: return false
        }
    }
}
