internal import AlCheck
internal import AlParse

/// Hardware-accelerated & portable constant-time SIMD crypto intrinsics:
/// - `Simd4<u32>.bswap()` / `Simd2<u64>.bswap()` -> `@llvm.bswap.v4i32` / `v2i64` (ARM64 `rev32.16b` / `rev64.16b`)
/// - `Simd4<u32>.sha256h/sha256h2/sha256su0/sha256su1` -> ARMv8.2-A `@llvm.aarch64.crypto.sha256*` on ARM64,
///   and bit-exact branchless constant-time internal LLVM IR helpers on non-ARM64 targets (`x86_64`, etc.).
extension LLVMEmitter {
    static func emitSimdCryptoOp(
        _ op: SimdOperand,
        method: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String? {
        switch method {
            case "bswap":
                guard (op.lanes == 4 && op.elem == .u32) || (op.lanes == 2 && op.elem == .u64) else { return op.lhs }
                let intr = "llvm.bswap.v\(op.lanes)\(op.eTy)"
                ir.runtime.simdIntrinsics.insert("declare \(op.vTy) @\(intr)(\(op.vTy)) nounwind readnone")
                let res = ir.fresh("vbswap")
                ir.emit("\(res) = call \(op.vTy) @\(intr)(\(op.vTy) \(op.lhs))")
                return res
            case "sha256su0":
                guard op.lanes == 4, op.elem == .u32, let w1Expr = args.first?.value else { return op.lhs }
                let w1 = emitExpr(w1Expr, hint: op.simdTy, into: &ir)
                let res = ir.fresh("vsha_su0")
                if isArm64Platform(ir.platform) {
                    ir.runtime.simdIntrinsics.insert(
                        "declare <4 x i32> @llvm.aarch64.crypto.sha256su0(<4 x i32>, <4 x i32>) nounwind readnone"
                    )
                    ir.emit(
                        "\(res) = call <4 x i32> @llvm.aarch64.crypto.sha256su0(<4 x i32> \(op.lhs), <4 x i32> \(w1))"
                    )
                } else {
                    ir.runtime.simdIntrinsics.insert(
                        "declare <4 x i32> @llvm.fshr.v4i32(<4 x i32>, <4 x i32>, <4 x i32>) nounwind readnone"
                    )
                    ir.runtime.simdHelpers["__al_sha256su0"] = portableSha256Su0HelperIR()
                    ir.emit("\(res) = call <4 x i32> @__al_sha256su0(<4 x i32> \(op.lhs), <4 x i32> \(w1))")
                }
                return res
            case "sha256su1":
                guard op.lanes == 4, op.elem == .u32, args.count >= 2 else { return op.lhs }
                let w2 = emitExpr(args[0].value, hint: op.simdTy, into: &ir)
                let w3 = emitExpr(args[1].value, hint: op.simdTy, into: &ir)
                let res = ir.fresh("vsha_su1")
                if isArm64Platform(ir.platform) {
                    ir.runtime.simdIntrinsics.insert(
                        "declare <4 x i32> @llvm.aarch64.crypto.sha256su1(<4 x i32>, <4 x i32>, <4 x i32>) nounwind readnone"
                    )
                    ir.emit(
                        "\(res) = call <4 x i32> @llvm.aarch64.crypto.sha256su1(<4 x i32> \(op.lhs), <4 x i32> \(w2), <4 x i32> \(w3))"
                    )
                } else {
                    ir.runtime.bitIntrinsics.insert("declare i32 @llvm.fshr.i32(i32, i32, i32) nounwind readnone")
                    ir.runtime.simdHelpers["__al_sha256su1"] = portableSha256Su1HelperIR()
                    ir.emit(
                        "\(res) = call <4 x i32> @__al_sha256su1(<4 x i32> \(op.lhs), <4 x i32> \(w2), <4 x i32> \(w3))"
                    )
                }
                return res
            case "sha256h", "sha256h2":
                guard op.lanes == 4, op.elem == .u32, args.count >= 2 else { return op.lhs }
                let arg1 = emitExpr(args[0].value, hint: op.simdTy, into: &ir)
                let wk = emitExpr(args[1].value, hint: op.simdTy, into: &ir)
                let isH2 = method == "sha256h2"
                let res = ir.fresh(isH2 ? "vsha_h2" : "vsha_h")
                if isArm64Platform(ir.platform) {
                    let intr = isH2 ? "llvm.aarch64.crypto.sha256h2" : "llvm.aarch64.crypto.sha256h"
                    ir.runtime.simdIntrinsics.insert(
                        "declare <4 x i32> @\(intr)(<4 x i32>, <4 x i32>, <4 x i32>) nounwind readnone"
                    )
                    ir.emit(
                        "\(res) = call <4 x i32> @\(intr)(<4 x i32> \(op.lhs), <4 x i32> \(arg1), <4 x i32> \(wk))"
                    )
                } else {
                    let sym = isH2 ? "__al_sha256h2" : "__al_sha256h"
                    ir.runtime.bitIntrinsics.insert("declare i32 @llvm.fshr.i32(i32, i32, i32) nounwind readnone")
                    ir.runtime.simdHelpers[sym] = portableSha256RoundsHelperIR(isH2: isH2)
                    ir.emit(
                        "\(res) = call <4 x i32> @\(sym)(<4 x i32> \(op.lhs), <4 x i32> \(arg1), <4 x i32> \(wk))"
                    )
                }
                return res
            case "aese", "aesd", "aesmc", "aesimc":
                return emitSimdAesOp(op, method: method, args: args, into: &ir)
            case "pmull", "pmull_hi":
                return emitSimdPmullOp(op, method: method, args: args, into: &ir)
            default:
                return nil
        }
    }

    /// 64×64 -> 128-bit carry-less polynomial multiplication (`GF(2)[x]`) for AES-GCM GHASH.
    /// - ARM64: lowers directly to `@llvm.aarch64.neon.pmull64(i64, i64)` (single `PMULL` / `PMULL2` instruction!).
    /// - Non-ARM64 (`x86_64`, etc.): lowers to a branchless, zero-table constant-time 64-step GF(2) helper.
    private static func emitSimdPmullOp(
        _ op: SimdOperand,
        method: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String {
        guard op.lanes == 2, op.elem == .u64, let rhsExpr = args.first?.value else { return op.lhs }
        let rhs = emitExpr(rhsExpr, hint: op.simdTy, into: &ir)
        let lane = method == "pmull_hi" ? 1 : 0
        let a = ir.fresh("pmull_a")
        let b = ir.fresh("pmull_b")
        let res = ir.fresh("vpmull")
        ir.emit("\(a) = extractelement <2 x i64> \(op.lhs), i32 \(lane)")
        ir.emit("\(b) = extractelement <2 x i64> \(rhs), i32 \(lane)")
        if isArm64Platform(ir.platform) {
            ir.runtime.simdIntrinsics.insert(
                "declare <16 x i8> @llvm.aarch64.neon.pmull64(i64, i64) nounwind readnone"
            )
            let raw = ir.fresh("pmull_raw")
            ir.emit("\(raw) = call <16 x i8> @llvm.aarch64.neon.pmull64(i64 \(a), i64 \(b))")
            ir.emit("\(res) = bitcast <16 x i8> \(raw) to <2 x i64>")
        } else {
            ir.runtime.simdHelpers["__al_pmull64"] = portablePmull64HelperIR()
            ir.emit("\(res) = call <2 x i64> @__al_pmull64(i64 \(a), i64 \(b))")
        }
        return res
    }

    /// Constant-time, branchless 64×64 -> 128-bit carry-less polynomial multiply in `GF(2)[x]`.
    private static func portablePmull64HelperIR() -> String {
        var lines: [String] = [
            "define internal <2 x i64> @__al_pmull64(i64 %a, i64 %b) nounwind readnone speculative_load_hardening {",
            "entry:",
            "  %a128 = zext i64 %a to i128",
            "  %b128 = zext i64 %b to i128"
        ]
        var acc = "0"
        for i in 0 ..< 64 {
            let bit = "%bit\(i)"
            let msk = "%msk\(i)"
            let sh = "%sh\(i)"
            let term = "%t\(i)"
            let nextAcc = "%acc\(i)"
            if i == 0 {
                lines.append("  \(bit) = and i128 %b128, 1")
                lines.append("  \(msk) = sub i128 0, \(bit)")
                lines.append("  \(nextAcc) = and i128 %a128, \(msk)")
            } else {
                lines.append("  %bs\(i) = lshr i128 %b128, \(i)")
                lines.append("  \(bit) = and i128 %bs\(i), 1")
                lines.append("  \(msk) = sub i128 0, \(bit)")
                lines.append("  \(sh) = shl i128 %a128, \(i)")
                lines.append("  \(term) = and i128 \(sh), \(msk)")
                lines.append("  \(nextAcc) = xor i128 \(acc), \(term)")
            }
            acc = nextAcc
        }
        lines.append("  %lo = trunc i128 \(acc) to i64")
        lines.append("  %hi128 = lshr i128 \(acc), 64")
        lines.append("  %hi = trunc i128 %hi128 to i64")
        lines.append("  %v0 = insertelement <2 x i64> poison, i64 %lo, i32 0")
        lines.append("  %v1 = insertelement <2 x i64> %v0, i64 %hi, i32 1")
        lines.append("  ret <2 x i64> %v1")
        lines.append("}")
        return lines.joined(separator: "\n")
    }

    private static func emitSimdAesOp(
        _ op: SimdOperand,
        method: String,
        args: [CallArg],
        into ir: inout IRBuilder
    ) -> String {
        guard op.lanes == 16, op.elem == .u8 else { return op.lhs }
        if method == "aese" || method == "aesd" {
            guard let keyExpr = args.first?.value else { return op.lhs }
            let keyVal = emitExpr(keyExpr, hint: op.simdTy, into: &ir)
            let isDec = method == "aesd"
            let res = ir.fresh(isDec ? "vaesd" : "vaese")
            if isArm64Platform(ir.platform) {
                let intr = isDec ? "llvm.aarch64.crypto.aesd" : "llvm.aarch64.crypto.aese"
                ir.runtime.simdIntrinsics.insert(
                    "declare <16 x i8> @\(intr)(<16 x i8>, <16 x i8>) nounwind readnone"
                )
                ir.emit("\(res) = call <16 x i8> @\(intr)(<16 x i8> \(op.lhs), <16 x i8> \(keyVal))")
            } else {
                let sym = isDec ? "__al_aesd" : "__al_aese"
                ir.runtime.simdIntrinsics.insert(
                    "declare <16 x i8> @llvm.fshl.v16i8(<16 x i8>, <16 x i8>, <16 x i8>) nounwind readnone"
                )
                ir.runtime.simdHelpers["__al_aes_gf_mul"] = portableAesGfMulHelperIR()
                ir.runtime.simdHelpers["__al_aes_gf_inv"] = portableAesGfInvHelperIR()
                ir.runtime.simdHelpers[sym] = portableAesRoundHelperIR(isDec: isDec)
                ir.emit("\(res) = call <16 x i8> @\(sym)(<16 x i8> \(op.lhs), <16 x i8> \(keyVal))")
            }
            return res
        }
        let isInv = method == "aesimc"
        let res = ir.fresh(isInv ? "vaesimc" : "vaesmc")
        if isArm64Platform(ir.platform) {
            let intr = isInv ? "llvm.aarch64.crypto.aesimc" : "llvm.aarch64.crypto.aesmc"
            ir.runtime.simdIntrinsics.insert("declare <16 x i8> @\(intr)(<16 x i8>) nounwind readnone")
            ir.emit("\(res) = call <16 x i8> @\(intr)(<16 x i8> \(op.lhs))")
        } else {
            let sym = isInv ? "__al_aesimc" : "__al_aesmc"
            ir.runtime.simdHelpers["__al_aesmc"] = portableAesMcHelperIR()
            if isInv { ir.runtime.simdHelpers["__al_aesimc"] = portableAesImcHelperIR() }
            ir.emit("\(res) = call <16 x i8> @\(sym)(<16 x i8> \(op.lhs))")
        }
        return res
    }

    /// Constant-time, zero-table-lookup vectorized GF(2^8) multiplication (`x^8+x^4+x^3+x+1`, `0x1b`) over 16 lanes.
    private static func portableAesGfMulHelperIR() -> String {
        let splat1 = "<i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1, i8 1>"
        let splat7 = "<i8 7, i8 7, i8 7, i8 7, i8 7, i8 7, i8 7, i8 7, i8 7, i8 7, i8 7, i8 7, i8 7, i8 7, i8 7, i8 7>"
        let splat1b =
            "<i8 27, i8 27, i8 27, i8 27, i8 27, i8 27, i8 27, i8 27, i8 27, i8 27, i8 27, i8 27, i8 27, i8 27, i8 27, i8 27>"
        var lines: [String] = [
            "define internal <16 x i8> @__al_aes_gf_mul(<16 x i8> %a0, <16 x i8> %b0) nounwind readnone speculative_load_hardening {",
            "entry:"
        ]
        var (a, b, p) = ("%a0", "%b0", "zeroinitializer")
        for i in 0 ..< 8 {
            lines.append("  %bit\(i) = shl <16 x i8> \(b), \(splat7)")
            lines.append("  %msk\(i) = ashr <16 x i8> %bit\(i), \(splat7)")
            lines.append("  %term\(i) = and <16 x i8> \(a), %msk\(i)")
            lines.append("  %p\(i) = xor <16 x i8> \(p), %term\(i)")
            p = "%p\(i)"
            if i < 7 {
                lines.append("  %hi\(i) = ashr <16 x i8> \(a), \(splat7)")
                lines.append("  %red\(i) = and <16 x i8> %hi\(i), \(splat1b)")
                lines.append("  %sh\(i) = shl <16 x i8> \(a), \(splat1)")
                lines.append("  %na\(i) = xor <16 x i8> %sh\(i), %red\(i)")
                lines.append("  %nb\(i) = lshr <16 x i8> \(b), \(splat1)")
                a = "%na\(i)"
                b = "%nb\(i)"
            }
        }
        lines.append("  ret <16 x i8> \(p)")
        lines.append("}")
        return lines.joined(separator: "\n")
    }

    /// Constant-time GF(2^8) multiplicative inverse `x^254` (`inv(0) = 0`) via 11-step Fermat addition chain.
    private static func portableAesGfInvHelperIR() -> String {
        """
        define internal <16 x i8> @__al_aes_gf_inv(<16 x i8> %x) nounwind readnone speculative_load_hardening {
        entry:
          %x2 = call <16 x i8> @__al_aes_gf_mul(<16 x i8> %x, <16 x i8> %x)
          %x3 = call <16 x i8> @__al_aes_gf_mul(<16 x i8> %x2, <16 x i8> %x)
          %x6 = call <16 x i8> @__al_aes_gf_mul(<16 x i8> %x3, <16 x i8> %x3)
          %x12 = call <16 x i8> @__al_aes_gf_mul(<16 x i8> %x6, <16 x i8> %x6)
          %x15 = call <16 x i8> @__al_aes_gf_mul(<16 x i8> %x12, <16 x i8> %x3)
          %x30 = call <16 x i8> @__al_aes_gf_mul(<16 x i8> %x15, <16 x i8> %x15)
          %x60 = call <16 x i8> @__al_aes_gf_mul(<16 x i8> %x30, <16 x i8> %x30)
          %x120 = call <16 x i8> @__al_aes_gf_mul(<16 x i8> %x60, <16 x i8> %x60)
          %x240 = call <16 x i8> @__al_aes_gf_mul(<16 x i8> %x120, <16 x i8> %x120)
          %x252 = call <16 x i8> @__al_aes_gf_mul(<16 x i8> %x240, <16 x i8> %x12)
          %x254 = call <16 x i8> @__al_aes_gf_mul(<16 x i8> %x252, <16 x i8> %x2)
          ret <16 x i8> %x254
        }
        """
    }

    /// Portable constant-time ARMv8 `AESE` (`AddRoundKey -> ShiftRows -> SubBytes`) or
    /// `AESD` (`AddRoundKey -> InvShiftRows -> InvSubBytes`) with ZERO table lookups.
    private static func portableAesRoundHelperIR(isDec: Bool) -> String {
        func splat(_ v: Int) -> String {
            "<" + Array(repeating: "i8 \(v)", count: 16).joined(separator: ", ") + ">"
        }
        let sym = isDec ? "__al_aesd" : "__al_aese"
        let shiftMask =
            isDec
            ? "<i32 0, i32 13, i32 10, i32 7, i32 4, i32 1, i32 14, i32 11, i32 8, i32 5, i32 2, i32 15, i32 12, i32 9, i32 6, i32 3>"
            : "<i32 0, i32 5, i32 10, i32 15, i32 4, i32 9, i32 14, i32 3, i32 8, i32 13, i32 2, i32 7, i32 12, i32 1, i32 6, i32 11>"
        if !isDec {
            return """
                define internal <16 x i8> @\(sym)(<16 x i8> %s, <16 x i8> %k) nounwind readnone speculative_load_hardening {
                entry:
                  %ark = xor <16 x i8> %s, %k
                  %sr = shufflevector <16 x i8> %ark, <16 x i8> poison, <16 x i32> \(shiftMask)
                  %inv = call <16 x i8> @__al_aes_gf_inv(<16 x i8> %sr)
                  %r1 = call <16 x i8> @llvm.fshl.v16i8(<16 x i8> %inv, <16 x i8> %inv, <16 x i8> \(splat(1)))
                  %r2 = call <16 x i8> @llvm.fshl.v16i8(<16 x i8> %inv, <16 x i8> %inv, <16 x i8> \(splat(2)))
                  %r3 = call <16 x i8> @llvm.fshl.v16i8(<16 x i8> %inv, <16 x i8> %inv, <16 x i8> \(splat(3)))
                  %r4 = call <16 x i8> @llvm.fshl.v16i8(<16 x i8> %inv, <16 x i8> %inv, <16 x i8> \(splat(4)))
                  %x1 = xor <16 x i8> %inv, %r1
                  %x2 = xor <16 x i8> %x1, %r2
                  %x3 = xor <16 x i8> %x2, %r3
                  %x4 = xor <16 x i8> %x3, %r4
                  %out = xor <16 x i8> %x4, \(splat(0x63))
                  ret <16 x i8> %out
                }
                """
        }
        return """
            define internal <16 x i8> @\(sym)(<16 x i8> %s, <16 x i8> %k) nounwind readnone speculative_load_hardening {
            entry:
              %ark = xor <16 x i8> %s, %k
              %sr = shufflevector <16 x i8> %ark, <16 x i8> poison, <16 x i32> \(shiftMask)
              %r1 = call <16 x i8> @llvm.fshl.v16i8(<16 x i8> %sr, <16 x i8> %sr, <16 x i8> \(splat(1)))
              %r3 = call <16 x i8> @llvm.fshl.v16i8(<16 x i8> %sr, <16 x i8> %sr, <16 x i8> \(splat(3)))
              %r6 = call <16 x i8> @llvm.fshl.v16i8(<16 x i8> %sr, <16 x i8> %sr, <16 x i8> \(splat(6)))
              %x1 = xor <16 x i8> %r1, %r3
              %x2 = xor <16 x i8> %x1, %r6
              %aff = xor <16 x i8> %x2, \(splat(5))
              %out = call <16 x i8> @__al_aes_gf_inv(<16 x i8> %aff)
              ret <16 x i8> %out
            }
            """
    }

    /// Portable constant-time ARMv8 `AESMC` (`MixColumns`) over all 4 columns in parallel.
    private static func portableAesMcHelperIR() -> String {
        func splat(_ v: Int) -> String {
            "<" + Array(repeating: "i8 \(v)", count: 16).joined(separator: ", ") + ">"
        }
        return """
            define internal <16 x i8> @__al_aesmc(<16 x i8> %s) nounwind readnone speculative_load_hardening {
            entry:
              %r1 = shufflevector <16 x i8> %s, <16 x i8> poison, <16 x i32> <i32 1, i32 2, i32 3, i32 0, i32 5, i32 6, i32 7, i32 4, i32 9, i32 10, i32 11, i32 8, i32 13, i32 14, i32 15, i32 12>
              %r2 = shufflevector <16 x i8> %s, <16 x i8> poison, <16 x i32> <i32 2, i32 3, i32 0, i32 1, i32 6, i32 7, i32 4, i32 5, i32 10, i32 11, i32 8, i32 9, i32 14, i32 15, i32 12, i32 13>
              %r3 = shufflevector <16 x i8> %s, <16 x i8> poison, <16 x i32> <i32 3, i32 0, i32 1, i32 2, i32 7, i32 4, i32 5, i32 6, i32 11, i32 8, i32 9, i32 10, i32 15, i32 12, i32 13, i32 14>
              %t = xor <16 x i8> %s, %r1
              %hi = ashr <16 x i8> %t, \(splat(7))
              %red = and <16 x i8> %hi, \(splat(27))
              %sh = shl <16 x i8> %t, \(splat(1))
              %xt = xor <16 x i8> %sh, %red
              %a1 = xor <16 x i8> %xt, %r1
              %a2 = xor <16 x i8> %a1, %r2
              %out = xor <16 x i8> %a2, %r3
              ret <16 x i8> %out
            }
            """
    }

    /// Portable constant-time ARMv8 `AESIMC` (`InvMixColumns(s) = MixColumns(s ^ xtime^2(s ^ r2))`).
    private static func portableAesImcHelperIR() -> String {
        func splat(_ v: Int) -> String {
            "<" + Array(repeating: "i8 \(v)", count: 16).joined(separator: ", ") + ">"
        }
        return """
            define internal <16 x i8> @__al_aesimc(<16 x i8> %s) nounwind readnone speculative_load_hardening {
            entry:
              %r2 = shufflevector <16 x i8> %s, <16 x i8> poison, <16 x i32> <i32 2, i32 3, i32 0, i32 1, i32 6, i32 7, i32 4, i32 5, i32 10, i32 11, i32 8, i32 9, i32 14, i32 15, i32 12, i32 13>
              %d = xor <16 x i8> %s, %r2
              %h1 = ashr <16 x i8> %d, \(splat(7))
              %m1 = and <16 x i8> %h1, \(splat(27))
              %s1 = shl <16 x i8> %d, \(splat(1))
              %x1 = xor <16 x i8> %s1, %m1
              %h2 = ashr <16 x i8> %x1, \(splat(7))
              %m2 = and <16 x i8> %h2, \(splat(27))
              %s2 = shl <16 x i8> %x1, \(splat(1))
              %x2 = xor <16 x i8> %s2, %m2
              %pre = xor <16 x i8> %s, %x2
              %out = call <16 x i8> @__al_aesmc(<16 x i8> %pre)
              ret <16 x i8> %out
            }
            """
    }

    private static func isArm64Platform(_ platform: TargetPlatform) -> Bool {
        platform == .darwinArm64 || platform == .iosArm64 || platform == .iosArm64Simulator
    }

    /// Portable constant-time LLVM IR equivalent of ARMv8 `SHA256SU0` (`w0 + sigma0(ext(w0, w1, 1))`).
    static func portableSha256Su0HelperIR() -> String {
        """
        define internal <4 x i32> @__al_sha256su0(<4 x i32> %w0, <4 x i32> %w1) nounwind readnone speculative_load_hardening {
        entry:
          %t = shufflevector <4 x i32> %w0, <4 x i32> %w1, <4 x i32> <i32 1, i32 2, i32 3, i32 4>
          %r7 = call <4 x i32> @llvm.fshr.v4i32(<4 x i32> %t, <4 x i32> %t, <4 x i32> <i32 7, i32 7, i32 7, i32 7>)
          %r18 = call <4 x i32> @llvm.fshr.v4i32(<4 x i32> %t, <4 x i32> %t, <4 x i32> <i32 18, i32 18, i32 18, i32 18>)
          %s3 = lshr <4 x i32> %t, <i32 3, i32 3, i32 3, i32 3>
          %x0 = xor <4 x i32> %r7, %r18
          %s0 = xor <4 x i32> %x0, %s3
          %out = add <4 x i32> %w0, %s0
          ret <4 x i32> %out
        }
        """
    }

    /// Portable constant-time LLVM IR equivalent of ARMv8 `SHA256SU1`.
    static func portableSha256Su1HelperIR() -> String {
        func sigma1(_ x: String, _ id: String) -> String {
            """
              %r17_\(id) = call i32 @llvm.fshr.i32(i32 \(x), i32 \(x), i32 17)
              %r19_\(id) = call i32 @llvm.fshr.i32(i32 \(x), i32 \(x), i32 19)
              %s10_\(id) = lshr i32 \(x), 10
              %x_\(id) = xor i32 %r17_\(id), %r19_\(id)
              %sig_\(id) = xor i32 %x_\(id), %s10_\(id)
            """
        }
        return """
            define internal <4 x i32> @__al_sha256su1(<4 x i32> %w0, <4 x i32> %w2, <4 x i32> %w3) nounwind readnone speculative_load_hardening {
            entry:
              %t0 = shufflevector <4 x i32> %w2, <4 x i32> %w3, <4 x i32> <i32 1, i32 2, i32 3, i32 4>
              %base = add <4 x i32> %w0, %t0
              %b0 = extractelement <4 x i32> %base, i32 0
              %b1 = extractelement <4 x i32> %base, i32 1
              %b2 = extractelement <4 x i32> %base, i32 2
              %b3 = extractelement <4 x i32> %base, i32 3
              %w3_2 = extractelement <4 x i32> %w3, i32 2
              %w3_3 = extractelement <4 x i32> %w3, i32 3
            \(sigma1("%w3_2", "0"))
              %o0 = add i32 %b0, %sig_0
            \(sigma1("%w3_3", "1"))
              %o1 = add i32 %b1, %sig_1
            \(sigma1("%o0", "2"))
              %o2 = add i32 %b2, %sig_2
            \(sigma1("%o1", "3"))
              %o3 = add i32 %b3, %sig_3
              %v0 = insertelement <4 x i32> poison, i32 %o0, i32 0
              %v1 = insertelement <4 x i32> %v0, i32 %o1, i32 1
              %v2 = insertelement <4 x i32> %v1, i32 %o2, i32 2
              %v3 = insertelement <4 x i32> %v2, i32 %o3, i32 3
              ret <4 x i32> %v3
            }
            """
    }

    /// Portable constant-time LLVM IR equivalent of ARMv8 `SHA256H` (`isH2 == false`) and `SHA256H2` (`isH2 == true`).
    static func portableSha256RoundsHelperIR(isH2: Bool) -> String {
        let sym = isH2 ? "__al_sha256h2" : "__al_sha256h"
        let abcdParam = isH2 ? "%arg1" : "%arg0"
        let efghParam = isH2 ? "%arg0" : "%arg1"
        var lines: [String] = [
            "define internal <4 x i32> @\(sym)(<4 x i32> %arg0, <4 x i32> %arg1, <4 x i32> %wk) nounwind readnone speculative_load_hardening {",
            "entry:",
            "  %a0 = extractelement <4 x i32> \(abcdParam), i32 0",
            "  %b0 = extractelement <4 x i32> \(abcdParam), i32 1",
            "  %c0 = extractelement <4 x i32> \(abcdParam), i32 2",
            "  %d0 = extractelement <4 x i32> \(abcdParam), i32 3",
            "  %e0 = extractelement <4 x i32> \(efghParam), i32 0",
            "  %f0 = extractelement <4 x i32> \(efghParam), i32 1",
            "  %g0 = extractelement <4 x i32> \(efghParam), i32 2",
            "  %h0 = extractelement <4 x i32> \(efghParam), i32 3"
        ]
        var (a, b, c, d) = ("%a0", "%b0", "%c0", "%d0")
        var (e, f, g, h) = ("%e0", "%f0", "%g0", "%h0")
        for r in 0 ..< 4 {
            lines.append("  %wk\(r) = extractelement <4 x i32> %wk, i32 \(r)")
            lines.append("  %s1a_\(r) = call i32 @llvm.fshr.i32(i32 \(e), i32 \(e), i32 6)")
            lines.append("  %s1b_\(r) = call i32 @llvm.fshr.i32(i32 \(e), i32 \(e), i32 11)")
            lines.append("  %s1c_\(r) = call i32 @llvm.fshr.i32(i32 \(e), i32 \(e), i32 25)")
            lines.append("  %s1x_\(r) = xor i32 %s1a_\(r), %s1b_\(r)")
            lines.append("  %S1_\(r) = xor i32 %s1x_\(r), %s1c_\(r)")
            lines.append("  %ch1_\(r) = and i32 \(e), \(f)")
            lines.append("  %ne_\(r) = xor i32 \(e), -1")
            lines.append("  %ch2_\(r) = and i32 %ne_\(r), \(g)")
            lines.append("  %ch_\(r) = xor i32 %ch1_\(r), %ch2_\(r)")
            lines.append("  %t1a_\(r) = add i32 \(h), %S1_\(r)")
            lines.append("  %t1b_\(r) = add i32 %t1a_\(r), %ch_\(r)")
            lines.append("  %t1_\(r) = add i32 %t1b_\(r), %wk\(r)")
            lines.append("  %s0a_\(r) = call i32 @llvm.fshr.i32(i32 \(a), i32 \(a), i32 2)")
            lines.append("  %s0b_\(r) = call i32 @llvm.fshr.i32(i32 \(a), i32 \(a), i32 13)")
            lines.append("  %s0c_\(r) = call i32 @llvm.fshr.i32(i32 \(a), i32 \(a), i32 22)")
            lines.append("  %s0x_\(r) = xor i32 %s0a_\(r), %s0b_\(r)")
            lines.append("  %S0_\(r) = xor i32 %s0x_\(r), %s0c_\(r)")
            lines.append("  %m1_\(r) = and i32 \(a), \(b)")
            lines.append("  %m2_\(r) = and i32 \(a), \(c)")
            lines.append("  %m3_\(r) = and i32 \(b), \(c)")
            lines.append("  %mx_\(r) = xor i32 %m1_\(r), %m2_\(r)")
            lines.append("  %maj_\(r) = xor i32 %mx_\(r), %m3_\(r)")
            lines.append("  %t2_\(r) = add i32 %S0_\(r), %maj_\(r)")
            lines.append("  %na_\(r) = add i32 %t1_\(r), %t2_\(r)")
            lines.append("  %ne2_\(r) = add i32 \(d), %t1_\(r)")
            (h, g, f, e) = (g, f, e, "%ne2_\(r)")
            (d, c, b, a) = (c, b, a, "%na_\(r)")
        }
        let res = isH2 ? [e, f, g, h] : [a, b, c, d]
        lines.append("  %r0 = insertelement <4 x i32> poison, i32 \(res[0]), i32 0")
        lines.append("  %r1 = insertelement <4 x i32> %r0, i32 \(res[1]), i32 1")
        lines.append("  %r2 = insertelement <4 x i32> %r1, i32 \(res[2]), i32 2")
        lines.append("  %r3 = insertelement <4 x i32> %r2, i32 \(res[3]), i32 3")
        lines.append("  ret <4 x i32> %r3")
        lines.append("}")
        return lines.joined(separator: "\n")
    }
}
