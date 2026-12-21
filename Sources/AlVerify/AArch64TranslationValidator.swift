/// Bounded AArch64 instruction-sequence translation validator modeled on
/// **Translation Validation for LLVM’s AArch64 Backend** (Berger et al., OOPSLA 2025) and
/// **Minotaur** (Liu, Mada & Regehr, OOPSLA 2024).
///
/// Lifts straight-line 64-bit AArch64 instruction words (`ADD`/`SUB`/`MUL`/`AND`/`ORR`/`EOR`/
/// `LSLV`/`LSRV`/`MOVZ`/`MOVK`/`RET`) back into `QF_BV` SMT-LIB2 bitvector equations and proves
/// via our pure-`al` `SmtSolver` + `RupChecker` (`CAlBootstrap.al_smt_check_certified`) that the emitted machine code
/// computes the exact same bitvector result in `x0` as a reference `QF_BV` specification!
public struct AArch64ValidationReport: Sendable, Equatable {
    public let verified: Bool
    public let rupCertified: Bool
    public let instructionsLifted: Int
    public let detail: String

    public init(verified: Bool, rupCertified: Bool, instructionsLifted: Int, detail: String) {
        self.verified = verified
        self.rupCertified = rupCertified
        self.instructionsLifted = instructionsLifted
        self.detail = detail
    }
}

public enum AArch64TranslationValidator {
    /// Proves that executing the AArch64 machine words `words` on symbolic inputs `x0..x(paramCount-1)`
    /// produces `x0 == specFormula` for ALL 64-bit input tuples, independently RUP-certified!
    public static func validate(
        words: [UInt32],
        paramCount: Int,
        specFormula: String,
        stepBudget: Int = 5_000_000
    ) -> AArch64ValidationReport {
        var decls: [String] = []
        var asserts: [String] = []
        var regs: [UInt32: String] = [31: "#x0000000000000000"]
        for i in 0 ..< min(8, max(0, paramCount)) {
            let name = "x\(i)"
            decls.append("(declare-const \(name) (_ BitVec 64))")
            regs[UInt32(i)] = name
        }

        var nextID = 0
        func fresh(_ prefix: String) -> String {
            nextID += 1
            return "\(prefix)_\(nextID)"
        }

        var lifted = 0
        for word in words {
            if word == 0xD65F_03C0 { break }  // RET
            guard let (rd, smtExpr) = liftWord(word, regs: regs) else {
                return AArch64ValidationReport(
                    verified: false,
                    rupCertified: false,
                    instructionsLifted: lifted,
                    detail: "unsupported AArch64 encoding 0x\(String(word, radix: 16))"
                )
            }
            lifted += 1
            if rd != 31 {
                let sym = fresh("r\(rd)")
                decls.append("(declare-const \(sym) (_ BitVec 64))")
                asserts.append("(assert (= \(sym) \(smtExpr)))")
                regs[rd] = sym
            }
        }

        let finalX0 = regs[0] ?? "#x0000000000000000"
        var script = "(set-logic QF_BV)\n"
        script += decls.joined(separator: "\n") + "\n"
        if !asserts.isEmpty { script += asserts.joined(separator: "\n") + "\n" }
        script += "(assert (not (= \(finalX0) \(specFormula))))\n(check-sat)\n"

        let res = Verifier.invokePureAlSMT(script: script, certifyRUP: true, stepBudget: stepBudget)
        switch res.code {
            case 0:
                return AArch64ValidationReport(
                    verified: true,
                    rupCertified: true,
                    instructionsLifted: lifted,
                    detail: "unsat+rup_verified (vars=\(res.numVars), rup_words=\(res.rupSteps))"
                )
            case 1:
                return AArch64ValidationReport(
                    verified: false,
                    rupCertified: false,
                    instructionsLifted: lifted,
                    detail: "counterexample_sat (model_vars=\(res.model.count))"
                )
            case 3:
                return AArch64ValidationReport(
                    verified: false,
                    rupCertified: false,
                    instructionsLifted: lifted,
                    detail: "rup_certificate_rejected"
                )
            default:
                return AArch64ValidationReport(
                    verified: false,
                    rupCertified: false,
                    instructionsLifted: lifted,
                    detail: "solver_error:unknown_or_budget_exceeded"
                )
        }
    }

    private static func liftWord(_ w: UInt32, regs: [UInt32: String]) -> (rd: UInt32, smt: String)? {
        let rd = w & 0x1F
        let rn = (w >> 5) & 0x1F
        let rm = (w >> 16) & 0x1F
        let rnExpr = regs[rn] ?? "#x0000000000000000"
        let rmExpr = regs[rm] ?? "#x0000000000000000"

        // MOVZ Xd, #imm16, LSL #(hw*16)
        if (w & 0xFF80_0000) == 0xD280_0000 {
            let hw = UInt64((w >> 21) & 0x3)
            let imm = UInt64((w >> 5) & 0xFFFF) << (hw * 16)
            return (rd, bv64Hex(imm))
        }
        // MOVK Xd, #imm16, LSL #(hw*16)
        if (w & 0xFF80_0000) == 0xF280_0000 {
            let hw = UInt64((w >> 21) & 0x3)
            let imm = UInt64((w >> 5) & 0xFFFF) << (hw * 16)
            let keepMask = ~(UInt64(0xFFFF) << (hw * 16))
            let prev = regs[rd] ?? "#x0000000000000000"
            return (rd, "(bvor (bvand \(prev) \(bv64Hex(keepMask))) \(bv64Hex(imm)))")
        }
        // Register-register 64-bit ALU ops (unshifted):
        let opMask: UInt32 = 0xFFE0_FC00
        switch w & opMask {
            case 0x8B00_0000: return (rd, "(bvadd \(rnExpr) \(rmExpr))")  // ADD
            case 0xCB00_0000: return (rd, "(bvsub \(rnExpr) \(rmExpr))")  // SUB
            case 0x9B00_7C00: return (rd, "(bvmul \(rnExpr) \(rmExpr))")  // MUL
            case 0x8A00_0000: return (rd, "(bvand \(rnExpr) \(rmExpr))")  // AND
            case 0xAA00_0000: return (rd, "(bvor \(rnExpr) \(rmExpr))")  // ORR / MOV
            case 0xCA00_0000: return (rd, "(bvxor \(rnExpr) \(rmExpr))")  // EOR
            case 0x9AC0_2000: return (rd, "(bvshl \(rnExpr) (bvand \(rmExpr) #x000000000000003f))")  // LSLV
            case 0x9AC0_2400: return (rd, "(bvlshr \(rnExpr) (bvand \(rmExpr) #x000000000000003f))")  // LSRV
            default: return nil
        }
    }

    private static func bv64Hex(_ v: UInt64) -> String {
        let hex = String(v, radix: 16)
        let pad = String(repeating: "0", count: max(0, 16 - hex.count))
        return "#x\(pad)\(hex)"
    }
}
