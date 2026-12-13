public import AlCheck
internal import AlParse
internal import Foundation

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
        var nextSavedReg: UInt32 = 20
        var labelCounter: Int = 0
        var usesNeon: Bool = false
        var usesCSDB: Bool = false
        var hasFrame: Bool = false
        var callRelocs: [Arm64CallReloc] = []
        var rodataRelocs: [Arm64RodataReloc] = []
        var rodata: [UInt8] = []
        var fnSigs: [String: FunctionSignature] = [:]

        mutating func allocScratch() -> Arm64Reg {
            let reg = Arm64Reg(nextTempReg)
            nextTempReg += 1
            if nextTempReg > 15 { nextTempReg = 9 }
            return reg
        }

        mutating func allocLocal() -> Arm64Reg {
            if hasFrame && nextSavedReg <= 22 {
                let reg = Arm64Reg(nextSavedReg)
                nextSavedReg += 1
                return reg
            }
            return allocScratch()
        }

        mutating func internString(_ text: String) -> (offset: Int, length: Int) {
            let bytes = Array(text.utf8)
            let off = rodata.count
            rodata.append(contentsOf: bytes)
            rodata.append(0)
            return (off, bytes.count)
        }

        mutating func freshLabel(_ prefix: String) -> String {
            labelCounter += 1
            return ".\(prefix)_\(labelCounter)"
        }
    }

    public static func emit(_ checked: CheckedModule) throws(Arm64EmitError) -> Arm64Module {
        let fnPairs: [(FunctionDecl, FunctionSignature)] = checked.module.declarations.compactMap { decl in
            guard case .function(let fn) = decl, let sig = checked.functionTypes[fn.name] else { return nil }
            return (fn, sig)
        }
        let modName = checked.module.name.joined(separator: ".")
        let fnSigs = checked.functionTypes

        // TPDE / Zig-AArch64 style parallel per-function codegen when module has >= 4 functions,
        // with deterministic declaration-order merge and exact rodata relocation rebasing!
        if fnPairs.count >= 4 {
            final class ResultBox: @unchecked Sendable {
                private let lock = NSLock()
                var items: [(Arm64Function, [UInt8])?]
                var firstError: Arm64EmitError?
                init(count: Int) { self.items = Array(repeating: nil, count: count) }
                func set(_ i: Int, _ val: (Arm64Function, [UInt8])) {
                    lock.lock()
                    items[i] = val
                    lock.unlock()
                }
                func setError(_ err: Arm64EmitError) {
                    lock.lock()
                    if firstError == nil { firstError = err }
                    lock.unlock()
                }
            }
            let box = ResultBox(count: fnPairs.count)
            DispatchQueue.concurrentPerform(iterations: fnPairs.count) { idx in
                let (fn, sig) = fnPairs[idx]
                do {
                    let compiled = try compileFunction(fn, sig: sig, fnSigs: fnSigs, rodata: [])
                    box.set(idx, compiled)
                } catch let err as Arm64EmitError {
                    box.setError(err)
                } catch {
                    box.setError(Arm64EmitError("\(error)"))
                }
            }
            if let err = box.firstError { throw err }

            var compiled: [Arm64Function] = []
            compiled.reserveCapacity(fnPairs.count)
            var mergedRodata: [UInt8] = []
            for entry in box.items {
                guard let (fnObj, localRodata) = entry else { continue }
                let baseOff = mergedRodata.count
                mergedRodata.append(contentsOf: localRodata)
                if baseOff == 0 || fnObj.rodataRelocs.isEmpty {
                    compiled.append(fnObj)
                } else {
                    let rebased = fnObj.rodataRelocs.map {
                        Arm64RodataReloc(insnIndex: $0.insnIndex, reg: $0.reg, rodataOffset: $0.rodataOffset + baseOff)
                    }
                    compiled.append(
                        Arm64Function(
                            name: fnObj.name,
                            instructions: fnObj.instructions,
                            disassembly: fnObj.disassembly,
                            usesNeon: fnObj.usesNeon,
                            usesConstantTimeBarrier: fnObj.usesConstantTimeBarrier,
                            callRelocs: fnObj.callRelocs,
                            rodataRelocs: rebased
                        )
                    )
                }
            }
            return Arm64Module(moduleName: modName, functions: compiled, rodata: mergedRodata)
        }

        var compiled: [Arm64Function] = []
        var rodata: [UInt8] = []
        for (fn, sig) in fnPairs {
            let (armFn, updatedRodata) = try compileFunction(
                fn,
                sig: sig,
                fnSigs: fnSigs,
                rodata: rodata
            )
            compiled.append(armFn)
            rodata = updatedRodata
        }
        return Arm64Module(moduleName: modName, functions: compiled, rodata: rodata)
    }

    private static func compileFunction(
        _ fn: FunctionDecl,
        sig: FunctionSignature,
        fnSigs: [String: FunctionSignature],
        rodata: [UInt8]
    ) throws(Arm64EmitError) -> (Arm64Function, [UInt8]) {
        if let neonFn = tryEmitNeonKernel(fn, sig: sig) {
            return (neonFn, rodata)
        }

        let needsFrame = blockContainsCall(fn.body)
        var state = CodegenState()
        state.hasFrame = needsFrame
        state.rodata = rodata
        state.fnSigs = fnSigs

        if needsFrame {
            state.asm.emitPrologue()
        }

        var argReg: UInt32 = 0
        for (param, ty) in zip(fn.params, sig.params) {
            if case .span = ty.unwrappedSecret {
                state.locals[param.name] = LocalReg(reg: Arm64Reg(argReg), type: ty, lenReg: Arm64Reg(argReg + 1))
                argReg += 2
            } else if needsFrame, ty == .structType("ConsoleCap") {
                state.asm.movReg(.x19, Arm64Reg(argReg), is64: true)
                state.locals[param.name] = LocalReg(reg: .x19, type: ty, lenReg: nil)
                argReg += 1
            } else if needsFrame {
                let saved = state.allocLocal()
                state.asm.movReg(saved, Arm64Reg(argReg), is64: true)
                state.locals[param.name] = LocalReg(reg: saved, type: ty, lenReg: nil)
                argReg += 1
            } else {
                state.locals[param.name] = LocalReg(reg: Arm64Reg(argReg), type: ty, lenReg: nil)
                argReg += 1
            }
        }
        state.nextTempReg = max(argReg + 1, 8)

        let isCT = fn.spec?.effects.contains(.constantTime) ?? false
        if isCT {
            state.asm.msrDIT(true)
        }
        let retReg = try emitBlock(fn.body, targetType: sig.returnType, state: &state)
        if sig.returnType != .void, retReg != .x0 {
            state.asm.movReg(.x0, retReg, is64: is64Bit(sig.returnType))
        }
        if isCT {
            state.asm.csdb()
            state.asm.msrDIT(false)
            state.usesCSDB = true
        }
        if needsFrame {
            state.asm.emitEpilogue()
        }
        state.asm.ret()
        try state.asm.resolveBranches()

        let fnObj = Arm64Function(
            name: fn.name,
            instructions: state.asm.instructions,
            disassembly: state.asm.disassembly,
            usesNeon: state.usesNeon,
            usesConstantTimeBarrier: state.usesCSDB,
            callRelocs: state.callRelocs,
            rodataRelocs: state.rodataRelocs
        )
        return (fnObj, state.rodata)
    }

    private static func blockContainsCall(_ block: BlockExpr) -> Bool {
        for stmt in block.statements {
            switch stmt {
                case .ghostBind:
                    break
                case .letBind(_, _, let v), .asyncLetBind(_, _, let v), .varBind(_, _, let v),
                    .assign(_, _, let v), .memberAssign(_, _, _, let v), .expr(let v):
                    if exprContainsCall(v) { return true }
                case .indexAssign(_, let i, let v):
                    if exprContainsCall(i) || exprContainsCall(v) { return true }
                case .returnStmt(let v):
                    if let v, exprContainsCall(v) { return true }
                case .breakStmt, .continueStmt:
                    break
                case .forRange(let l):
                    if blockContainsCall(l.body) { return true }
                case .forIn(let l):
                    if exprContainsCall(l.collection) || blockContainsCall(l.body) { return true }
                case .forCond(let l):
                    if blockContainsCall(l.body) { return true }
                case .deferStmt(_, let b):
                    if blockContainsCall(b) { return true }
                case .throwStmt(let e):
                    if exprContainsCall(e) { return true }
            }
        }
        return block.trailingExpr.map(exprContainsCall) ?? false
    }

    private static func exprContainsCall(_ expr: Expr) -> Bool {
        switch expr {
            case .call: return true
            case .unary(_, let i), .cast(let i, _), .moveExpr(let i), .mutExpr(let i), .tryExpr(let i),
                .tryPropagate(let i):
                return exprContainsCall(i)
            case .doCatch(let b, _, let c):
                return blockContainsCall(b) || blockContainsCall(c)
            case .binary(_, let l, let r): return exprContainsCall(l) || exprContainsCall(r)
            case .ifExpr(let c, let t, let e):
                return exprContainsCall(c) || blockContainsCall(t) || (e.map(blockContainsCall) ?? false)
            case .block(let b): return blockContainsCall(b)
            default: return false
        }
    }

    static func is64Bit(_ ty: AlType) -> Bool {
        switch ty.unwrappedSecret {
            case .u64, .i64, .usize: return true
            default: return false
        }
    }
}
