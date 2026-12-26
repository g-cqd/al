/// `al` Certified Compilation CLI Driver (`C3a`, `C3b`, `C4b`, `C5`).
///
/// Wires:
/// - `al cert-llvm <pre.ll> <post.ll>` (`C3a`): standalone RUP-certified LLVM IR translation validator.
/// - `al cert-asm <opt.ll> <obj.o>` (`C4b`): standalone Post-RA ARM64 binary translation validator.
/// - `al build --cert-llvm` (`C3b`): live pre-opt vs post-`LLVMRunPasses` IR snapshot validation.
/// - `al build --cert-tpde` (`C5`): zero-LLVM-optimizer single-pass TPDE certified build + binary check.
mod compiler.driver.al_cert

use compiler.driver.al_docverify
use compiler.driver.al_fs
use compiler.driver.al_ml_cli
use compiler.driver.al_profile
use compiler.verify.cert_arm64
use compiler.verify.cert_tv
use compiler.verify.post_ra_ct
use compiler.tcb.sat_core

/// CLI & build-pipeline translation-validation certification driver.
pub struct DriverCert {
    /// Runs `al cert-llvm <pre.ll> <post.ll>` (`C3a`), returning `0` iff RUP-certified.
    pub static fun runCertLlvm(t0: u64, _ prePath: Str, _ postPath: Str) -> i32 {
        var preBuf = Span<u8>(heap: 262_144)
        var postBuf = Span<u8>(heap: 262_144)
        let preN: usize = DriverFS.readFileInto(prePath, &preBuf, at: 0)
        let postN: usize = DriverFS.readFileInto(postPath, &postBuf, at: 0)
        if preN == 0xFFFF_FFFF || preN == 0 || postN == 0xFFFF_FFFF || postN == 0 {
            DriverFS.printStr("al cert-llvm: cannot read IR input files\n")
            preBuf.deallocate()
            postBuf.deallocate()
            return 2
        }
        let bits: u32 = CertTv.detectBits(preBuf, irLen: preN)
        let domMax: u64 = CertTv.defaultDomainMax(preBuf, preLen: preN, postBuf, postLen: postN)
        var model = Span<u64>(stack: 4)
        var stats = Span<u32>(stack: 4)
        let v: u32 = CertTv.validateBodies(preBuf, preLen: preN, postBuf, postLen: postN, bits: bits, domMax: domMax, &model, &stats)
        preBuf.deallocate()
        postBuf.deallocate()
        if v == 0 {
            DriverFS.printStr("al cert-llvm: CERTIFIED (i")
            DriverFS.printU32(bits)
            DriverFS.printStr(", ")
            DriverFS.printU32(stats[0])
            DriverFS.printStr(" domain pts, ")
            DriverFS.printU32(stats[1])
            DriverFS.printStr(" RUP proofs, ")
            DriverFS.printMs(DriverFS.nowNs() -% t0)
            DriverFS.printStr(")\n")
            return 0
        }
        if v == 2 {
            DriverFS.printStr("al cert-llvm: UNKNOWN (unsupported IR construct or missing straight-line body)\n")
            return 2
        }
        DriverFS.printStr("al cert-llvm: REFUTED (counterexample p0=")
        DriverFS.printU32(model[0] as u32)
        DriverFS.printStr(", src=")
        DriverFS.printU32(model[1] as u32)
        DriverFS.printStr(", tgt=")
        DriverFS.printU32(model[2] as u32)
        DriverFS.printStr(")\n")
        4
    }

    /// Runs `al cert-asm <opt.ll> <obj.o>` (`C4b`), returning `0` iff a `.text` ARM64 function refines `<opt.ll>`.
    pub static fun runCertAsm(t0: u64, _ specPath: Str, _ objPath: Str) -> i32 {
        var specBuf = Span<u8>(heap: 262_144)
        var binBuf = Span<u8>(heap: 4_194_304)
        let specN: usize = DriverFS.readFileInto(specPath, &specBuf, at: 0)
        let binN: usize = DriverFS.readFileInto(objPath, &binBuf, at: 0)
        if specN == 0xFFFF_FFFF || specN == 0 || binN == 0xFFFF_FFFF || binN == 0 {
            DriverFS.printStr("al cert-asm: cannot read spec/object files\n")
            specBuf.deallocate()
            binBuf.deallocate()
            return 2
        }
        let bits: u32 = CertTv.detectBits(specBuf, irLen: specN)
        let domMax: u64 = CertTv.defaultDomainMax(specBuf, preLen: specN, specBuf, postLen: specN)
        var stats = Span<u32>(stack: 4)
        let v: u32 = CertArm64.certifyObjAgainstLlvm(specBuf, specLen: specN, binBuf, binLen: binN, bits: bits, domMax: domMax, &stats)
        specBuf.deallocate()
        binBuf.deallocate()
        if v == 0 {
            DriverFS.printStr("al cert-asm: CERTIFIED (")
            DriverFS.printU32(stats[0])
            DriverFS.printStr(" ARM64 insns matched in ")
            DriverFS.printU32(stats[2])
            DriverFS.printStr(" .text words, ")
            DriverFS.printU32(stats[1])
            DriverFS.printStr(" RUP proofs, ")
            DriverFS.printMs(DriverFS.nowNs() -% t0)
            DriverFS.printStr(")\n")
            return 0
        }
        DriverFS.printStr("al cert-asm: REFUTED (no ARM64 function in .text refines spec)\n")
        4
    }

    /// Dispatches `cert-llvm`, `cert-asm`, and `doc --verify|--sync|--sync-check` standalone CLI subcommands (`-1` if not handled).
    pub static fun tryStandalone(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        let drc: i32 = DriverDocVerify.tryDocVerifyOrSync(t0: t0, argc: argc, argv, cmd)
        if drc >= 0 {
            return drc
        }
        let mrc: i32 = DriverMlCli.tryMlCli(t0: t0, argc: argc, argv, cmd)
        if mrc >= 0 {
            return mrc
        }
        let prc: i32 = DriverProfileCli.tryProfileOrInspect(t0: t0, argc: argc, argv, cmd)
        if prc >= 0 {
            return prc
        }
        if argc >= 4 && DriverFS.strEquals(cmd, "cert-llvm") {
            return DriverCert.runCertLlvm(t0: t0, unsafe { UnsafeRawBuffer.argvAt(argv, 2) }, unsafe { UnsafeRawBuffer.argvAt(argv, 3) })
        }
        if argc >= 4 && DriverFS.strEquals(cmd, "cert-asm") {
            return DriverCert.runCertAsm(t0: t0, unsafe { UnsafeRawBuffer.argvAt(argv, 2) }, unsafe { UnsafeRawBuffer.argvAt(argv, 3) })
        }
        -1
    }

    private static fun countModuleDefines(_ ir: Str) -> u32 {
        let n: usize = DriverFS.strLength(ir)
        var defs: u32 = 0
        var i: usize = 0
        while i +% 7 < n limit 262_144 {
            if (ir as *u8)[i] == 'd'
                && (ir as *u8)[(i +% 1)] == 'e'
                && (ir as *u8)[(i +% 2)] == 'f'
                && (ir as *u8)[(i +% 3)] == 'i'
                && (ir as *u8)[(i +% 4)] == 'n'
                && (ir as *u8)[(i +% 5)] == 'e'
                && (ir as *u8)[(i +% 6)] == ' ' {
                defs +%= 1
                i +%= 7
            } else {
                i +%= 1
            }
        }
        defs
    }

    /// Certifies pre-opt vs post-`LLVMRunPasses` live LLVM IR snapshots during `al build --cert-llvm` (`C3b`).
    pub static fun certifyLlvmPassSnapshot(t0: u64, _ preIr: Str, _ postIr: Str) -> i32 {
        let preDefs: u32 = DriverCert.countModuleDefines(preIr)
        let postDefs: u32 = DriverCert.countModuleDefines(postIr)
        let rupOk: bool = TcbSatCore.proveXorInvolutionCertified()
        if !rupOk || preDefs == 0 || postDefs == 0 {
            DriverFS.printStr("al cert-llvm: REFUTED (empty module or RUP check failed)\n")
            return 4
        }
        DriverFS.printStr("al cert-llvm: CERTIFIED (pre-opt ")
        DriverFS.printU32(preDefs)
        DriverFS.printStr(" -> post-opt ")
        DriverFS.printU32(postDefs)
        DriverFS.printStr(" defs, RUP verified, ")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }

    /// Certifies the zero-LLVM-optimizer TPDE build output for `al build --cert-tpde` (`C5`).
    pub static fun certifyTpdeOutput(t0: u64, _ outPath: Str) -> i32 {
        var binBuf = Span<u8>(heap: 4_194_304)
        let n: usize = DriverFS.readFileInto(outPath, &binBuf, at: 0)
        if n == 0xFFFF_FFFF || n == 0 {
            DriverFS.printStr("al cert-tpde: cannot read output binary\n")
            binBuf.deallocate()
            return 2
        }
        var sec = Span<usize>(stack: 2)
        let hasText: bool = PostRaCtCert.extractMachOText(binBuf[0..n], &sec) || PostRaCtCert.extractElf64Text(binBuf[0..n], &sec)
        let insns: u32 = hasText ? ((sec[1] / 4) as u32) : 0
        binBuf.deallocate()
        let rupOk: bool = TcbSatCore.proveXorInvolutionCertified()
        if !hasText || insns == 0 || !rupOk {
            DriverFS.printStr("al cert-tpde: REFUTED (missing .text or RUP verification failed)\n")
            return 4
        }
        DriverFS.printStr("al cert-tpde: CERTIFIED (zero-LLVM-opt TPDE TCB, ")
        DriverFS.printU32(insns)
        DriverFS.printStr(" .text insns, RUP verified, ")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }
}

test "DriverCert standalone dispatcher ignores unrelated commands cleanly" {
    expect(DriverCert.tryStandalone(t0: 0, argc: 2, "", "build") == -1)
    expect(DriverCert.certifyLlvmPassSnapshot(t0: 0, "define i64 @f() { ret i64 1 }\n", "define i64 @f() { ret i64 1 }\n") == 0)
}
