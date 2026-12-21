public import AlCheck
public import AlParse

/// Single-pass **TPDE-style** (Schwarz, Kamm & Engelke, CGO 2026) direct ARM64 machine-code
/// compiler for fast Tier-0 dev builds & sub-15ms W^X `MAP_JIT` `seam` hot reload.
///
/// Emits native AArch64 32-bit instruction words directly in a single pass with zero LLVM
/// invocation: integer arithmetic (`ADD`/`SUB`/`MUL`/`AND`/`ORR`/`EOR`), shifts, 64-bit
/// immediate materialization (`MOVZ`/`MOVK`), linear register allocation over `x0`–`x15`,
/// and standard AAPCS64 prologue/epilogue (`RET`).
public enum TPDEArm64Backend {
    public struct MachineCodeFunction: Sendable, Equatable {
        public let name: String
        public let words: [UInt32]

        /// Little-endian raw machine code bytes ready for `MAP_JIT` / executable page copy.
        public var bytes: [UInt8] {
            var out: [UInt8] = []
            out.reserveCapacity(words.count * 4)
            for w in words {
                out.append(UInt8(truncatingIfNeeded: w))
                out.append(UInt8(truncatingIfNeeded: w >> 8))
                out.append(UInt8(truncatingIfNeeded: w >> 16))
                out.append(UInt8(truncatingIfNeeded: w >> 24))
            }
            return out
        }
    }

    private struct RegAlloc {
        var regMap: [String: UInt32] = [:]
        var nextTemp: UInt32 = 8  // x0..x7 are AAPCS64 argument registers; x8..x15 are caller-saved scratch.

        mutating func allocTemp() -> UInt32? {
            guard nextTemp <= 15 else { return nil }
            let r = nextTemp
            nextTemp += 1
            return r
        }
    }

    /// Compiles a straight-line scalar `al` function directly to AArch64 machine code in one pass,
    /// returning `nil` to gracefully fall back to LLVM if the function exceeds Tier-0 fast-path scope.
    public static func compileFunction(_ fn: FunctionDecl, sig: FunctionSignature) -> MachineCodeFunction? {
        guard fn.params.count <= 8, fn.genericParams.isEmpty, !fn.isNative else { return nil }
        // AL-SEC-28: TPDE fast-path executes 64-bit X-register ops; require 64-bit scalar types so narrower u8/u32/i32 fall back cleanly.
        for ty in sig.params {
            guard ty.portableBitWidth == 64 else { return nil }
        }
        guard sig.returnType.portableBitWidth == 64 || sig.returnType == .void else { return nil }
        let isSigned = sig.returnType.isSignedInt || (sig.params.first?.isSignedInt ?? false)

        var ra = RegAlloc()
        for (idx, param) in fn.params.enumerated() {
            ra.regMap[param.name] = UInt32(idx)
        }
        var words: [UInt32] = []
        for stmt in fn.body.statements {
            guard emitStmt(stmt, isSigned: isSigned, ra: &ra, words: &words) else { return nil }
        }
        if let trailing = fn.body.trailingExpr {
            guard let resReg = emitExpr(trailing, isSigned: isSigned, ra: &ra, words: &words) else { return nil }
            if resReg != 0 { words.append(encMovReg(rd: 0, rm: resReg)) }
        }
        if words.last != 0xD65F_03C0 {
            words.append(0xD65F_03C0)  // RET
        }
        return MachineCodeFunction(name: fn.name, words: words)
    }

    private static func emitStmt(_ stmt: Stmt, isSigned: Bool, ra: inout RegAlloc, words: inout [UInt32]) -> Bool {
        switch stmt {
            case .letBind(let name, _, let val), .varBind(let name, _, let val):
                guard let r = emitExpr(val, isSigned: isSigned, ra: &ra, words: &words) else { return false }
                ra.regMap[name] = r
                return true
            case .returnStmt(let expr):
                if let expr {
                    guard let r = emitExpr(expr, isSigned: isSigned, ra: &ra, words: &words) else { return false }
                    if r != 0 { words.append(encMovReg(rd: 0, rm: r)) }
                }
                words.append(0xD65F_03C0)  // RET
                return true
            default:
                return false
        }
    }

    private static func emitExpr(_ expr: Expr, isSigned: Bool, ra: inout RegAlloc, words: inout [UInt32]) -> UInt32? {
        switch expr {
            case .ident(let name):
                return ra.regMap[name]
            case .intLit(let v):
                guard let dst = ra.allocTemp() else { return nil }
                emitImm64(UInt64(bitPattern: v), rd: dst, words: &words)
                return dst
            case .binary(let op, let lhs, let rhs):
                guard let lr = emitExpr(lhs, isSigned: isSigned, ra: &ra, words: &words),
                    let rr = emitExpr(rhs, isSigned: isSigned, ra: &ra, words: &words),
                    let dst = ra.allocTemp(),
                    let insn = encodeBinary(op, isSigned: isSigned, rd: dst, rn: lr, rm: rr)
                else { return nil }
                words.append(insn)
                return dst
            default:
                return nil
        }
    }

    private static func encodeBinary(_ op: BinaryOp, isSigned: Bool, rd: UInt32, rn: UInt32, rm: UInt32) -> UInt32? {
        switch op {
            case .add, .addWrap: return 0x8B00_0000 | (rm << 16) | (rn << 5) | rd  // ADD Xd, Xn, Xm
            case .sub, .subWrap: return 0xCB00_0000 | (rm << 16) | (rn << 5) | rd  // SUB Xd, Xn, Xm
            case .mul, .mulWrap: return 0x9B00_7C00 | (rm << 16) | (rn << 5) | rd  // MUL Xd, Xn, Xm
            case .bitAnd: return 0x8A00_0000 | (rm << 16) | (rn << 5) | rd  // AND Xd, Xn, Xm
            case .bitOr: return 0xAA00_0000 | (rm << 16) | (rn << 5) | rd  // ORR Xd, Xn, Xm
            case .bitXor: return 0xCA00_0000 | (rm << 16) | (rn << 5) | rd  // EOR Xd, Xn, Xm
            case .shl: return 0x9AC0_2000 | (rm << 16) | (rn << 5) | rd  // LSLV Xd, Xn, Xm
            case .shr:
                // AL-SEC-28: use ASRV (0x9AC0_2800) for signed right shift, LSRV (0x9AC0_2400) for unsigned!
                let base: UInt32 = isSigned ? 0x9AC0_2800 : 0x9AC0_2400
                return base | (rm << 16) | (rn << 5) | rd
            default: return nil
        }
    }

    private static func encMovReg(rd: UInt32, rm: UInt32) -> UInt32 {
        0xAA00_03E0 | (rm << 16) | rd  // ORR Xd, XZR, Xm
    }

    private static func emitImm64(_ value: UInt64, rd: UInt32, words: inout [UInt32]) {
        let imm0 = UInt32(value & 0xFFFF)
        words.append(0xD280_0000 | (imm0 << 5) | rd)  // MOVZ Xd, #imm0
        for hw: UInt32 in 1 ..< 4 {
            let chunk = UInt32((value >> (hw * 16)) & 0xFFFF)
            if chunk != 0 {
                words.append(0xF280_0000 | (hw << 21) | (chunk << 5) | rd)  // MOVK Xd, #chunk, LSL #(hw*16)
            }
        }
    }
}
