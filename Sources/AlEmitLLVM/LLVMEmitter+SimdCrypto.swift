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
            default:
                return nil
        }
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
