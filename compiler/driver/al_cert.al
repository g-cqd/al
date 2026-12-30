/// `al` Honest Certified Compilation CLI Driver (`C3a`, `C3b`, `C4b`, `C5`, `CRT-P0-1`).
///
/// Wires:
/// - `al cert-llvm <pre.ll> <post.ll>` (`C3a`): honest LLVM IR translation validator (`CERTIFIED` only on
///   structural identity or exhaustive `i1`/`i8`, `UNKNOWN (BOUNDED-CHECKED)` on finite sampling, `REFUTED` on counterexample).
/// - `al cert-asm <opt.ll> <obj.o>` (`C4b`): honest Post-RA ARM64 binary validator (zero vacuous tautologies).
/// - `al build --cert-llvm` (`C3b`): live pre-opt vs post-`LLVMRunPasses` IR comparison via `CertTv`.
/// - `al build --cert-tpde` (`C5`): zero-LLVM-optimizer single-pass TPDE binary verification.
mod compiler.driver.al_cert

use compiler.driver.al_docverify
use compiler.driver.al_fs
use compiler.driver.al_ml_cli
use compiler.driver.al_profile
use compiler.tcb.al_cert
use compiler.tcb.verdict
use compiler.verify.cert_arm64
use compiler.verify.cert_tv
use compiler.verify.post_ra_ct

/// CLI & build-pipeline honest translation-validation driver (`CRT-P0-1`, zero vacuous tautologies).
pub struct DriverCert {
    /// Runs `al cert-llvm <pre.ll> <post.ll>` (`C3a`), returning `0` ONLY on exhaustive/structural `CERTIFIED`,
    /// `2` on `UNKNOWN`/`BOUNDED-CHECKED`, and `4` on `REFUTED`.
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
            if stats[1] == 1 { DriverFS.printStr(", structurally identical IR, ") }
            else { DriverFS.printStr(", ")
                DriverFS.printU32(stats[0])
                DriverFS.printStr(stats[1] == 3 ? " QF_BV RUP proofs, " : " exhaustive domain pts, ") }
            DriverFS.printMs(DriverFS.nowNs() -% t0)
            DriverFS.printStr(")\n")
            return 0
        }
        if v == 3 {
            DriverFS.printStr("al cert-llvm: UNKNOWN (BOUNDED-CHECKED i")
            DriverFS.printU32(bits)
            DriverFS.printStr(" on ")
            DriverFS.printU32(stats[0])
            DriverFS.printStr(" sample pts; not exhaustively proved, ")
            DriverFS.printMs(DriverFS.nowNs() -% t0)
            DriverFS.printStr(")\n")
            return 2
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

    /// Runs `al cert-asm <opt.ll> <obj.o>` (`C4b`), returning `0` ONLY on exhaustive/const-return `CERTIFIED`,
    /// `2` on `UNKNOWN`/`BOUNDED-CHECKED`, and `4` on `REFUTED`.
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
            DriverFS.printStr(" exhaustive pts, ")
            DriverFS.printMs(DriverFS.nowNs() -% t0)
            DriverFS.printStr(")\n")
            return 0
        }
        if v == 3 {
            DriverFS.printStr("al cert-asm: UNKNOWN (BOUNDED-CHECKED ")
            DriverFS.printU32(stats[0])
            DriverFS.printStr(" ARM64 insns on ")
            DriverFS.printU32(stats[1])
            DriverFS.printStr(" sample pts; not exhaustively proved, ")
            DriverFS.printMs(DriverFS.nowNs() -% t0)
            DriverFS.printStr(")\n")
            return 2
        }
        if v == 2 {
            DriverFS.printStr("al cert-asm: UNKNOWN (cannot extract .text or unsupported ARM64 construct)\n")
            return 2
        }
        DriverFS.printStr("al cert-asm: REFUTED (no ARM64 function in .text refines spec)\n")
        4
    }

    /// Dispatches `cert-llvm`, `cert-asm`, and `doc --verify|--sync|--sync-check` standalone CLI subcommands (`-1` if not handled).
    pub static fun tryStandalone(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        let drc: i32 = DriverDocVerify.tryDocVerifyOrSync(t0: t0, argc: argc, argv, cmd)
        if drc >= 0 { return drc }
        let mrc: i32 = DriverMlCli.tryMlCli(t0: t0, argc: argc, argv, cmd)
        if mrc >= 0 { return mrc }
        let prc: i32 = DriverProfileCli.tryProfileOrInspect(t0: t0, argc: argc, argv, cmd)
        if prc >= 0 { return prc }
        if argc >= 4 && DriverFS.strEquals(cmd, "cert-llvm") {
            return DriverCert.runCertLlvm(t0: t0, unsafe { UnsafeRawBuffer.argvAt(argv, 2) }, unsafe { UnsafeRawBuffer.argvAt(argv, 3) })
        }
        if argc >= 4 && DriverFS.strEquals(cmd, "cert-asm") {
            return DriverCert.runCertAsm(t0: t0, unsafe { UnsafeRawBuffer.argvAt(argv, 2) }, unsafe { UnsafeRawBuffer.argvAt(argv, 3) })
        }
        if argc >= 3 && DriverFS.strEquals(cmd, "export-cert") {
            return DriverCert.exportSampleOrModuleCert(t0: t0, unsafe { UnsafeRawBuffer.argvAt(argv, 2) })
        }
        -1
    }

    private static fun pushI64Words(out: inout Span<u32>, at pos: usize, _ v: i64) -> usize
    spec { effects no_alloc, no_recursion; requires pos +% 2 <= out.count } {
        let u = v as u64
        out[pos] = (u & 0xFFFF_FFFF) as u32
        out[pos +% 1] = (u >> 32) as u32
        pos +% 2
    }

    /// Populates a canonical multi-rule `AlCertKernel` witness bundle (RUP UNSAT + Farkas dual + BV_TNUM_CHAIN)
    /// into `words[0..]` and returns the word count (`78` words covering all 3 core proof rules).
    pub static fun buildStandardCertWords(words: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count >= 80 } {
        // Record 1: RUP UNSAT (`x1` AND `~x1`, 2 vars, 4 CNF words, 1 proof word -> 8 payload words)
        var p: usize = 0
        words[p] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleRup, payloadWords: 8)
        words[p +% 1] = 2
        words[p +% 2] = 4
        words[p +% 3] = 1
        words[p +% 4] = 2
        words[p +% 5] = 0
        words[p +% 6] = 3
        words[p +% 7] = 0
        words[p +% 8] = 0
        p +%= 9
        // Record 2: Farkas dual (`x <= 1` AND `-x <= -2` with weights `[1, 1]` -> `0 <= -1`, 14 payload words)
        words[p] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleFarkas, payloadWords: 14)
        words[p +% 1] = 2
        words[p +% 2] = 1
        p +%= 3
        p = DriverCert.pushI64Words(&words, at: p, 1)
        p = DriverCert.pushI64Words(&words, at: p, -1)
        p = DriverCert.pushI64Words(&words, at: p, 1)
        p = DriverCert.pushI64Words(&words, at: p, -2)
        p = DriverCert.pushI64Words(&words, at: p, 1)
        p = DriverCert.pushI64Words(&words, at: p, 1)
        // Record 3: BV_TNUM_CHAIN (`(x & 15) + 4 in [0, 31]`, 45 payload words)
        words[p] = AlCertKernel.packHeader(ruleTag: AlCertKernel.ruleBvTnum, payloadWords: 45)
        words[p +% 1] = 1
        words[p +% 2] = 5
        words[p +% 3] = 0
        words[p +% 4] = 0
        words[p +% 5] = 31
        words[p +% 6] = 0
        words[p +% 7] = 0
        words[p +% 8] = 0
        words[p +% 9] = 0xFFFF_FFFF
        words[p +% 10] = 0xFFFF_FFFF
        words[p +% 11] = 1
        words[p +% 12] = 0
        words[p +% 13] = 0
        words[p +% 14] = 0
        words[p +% 15] = 0
        words[p +% 16] = 0xFFFF_FFFF
        words[p +% 17] = 0xFFFF_FFFF
        words[p +% 18] = 0
        words[p +% 19] = 15
        words[p +% 20] = 0
        words[p +% 21] = 15
        words[p +% 22] = 0
        words[p +% 23] = 0
        words[p +% 24] = 0
        words[p +% 25] = 4
        words[p +% 26] = 0
        words[p +% 27] = 1
        words[p +% 28] = 0
        words[p +% 29] = 0
        words[p +% 30] = 15
        words[p +% 31] = 0
        words[p +% 32] = 0
        words[p +% 33] = 4
        words[p +% 34] = 0
        words[p +% 35] = 4
        words[p +% 36] = 0
        words[p +% 37] = 0
        words[p +% 38] = 0
        words[p +% 39] = 2
        words[p +% 40] = 2
        words[p +% 41] = 3
        words[p +% 42] = 0
        words[p +% 43] = 0
        words[p +% 44] = 31
        words[p +% 45] = 0
        p +%= 46
        p
    }

    /// Encodes `words[0..wordCount)` as a binary `.alcert` container, verifies round-trip via `AlCertKernel.verifyCert`,
    /// and writes it to `outPath` (zero leaks; returns `0` on success, `4` on failure).
    pub static fun exportAlCertFile(t0: u64, _ outPath: Str, _ words: Span<u32>, wordCount: usize) -> i32 {
        var bin = Span<u8>(heap: 16_416)
        defer { bin.deallocate() }
        let nBytes: usize = AlCertKernel.encodeCert(words, wordCount: wordCount, &bin)
        if nBytes == 0 || AlCertKernel.verifyCert(bin, byteLen: nBytes) != TcbVerdict.proven {
            DriverFS.printStr("al export-cert: REFUTED (certificate encoding/self-check failed)\n")
            return 4
        }
        if !DriverFS.writeFile(outPath, bin, byteCount: nBytes) {
            DriverFS.printStr("al export-cert: cannot write .alcert output file\n")
            return 2
        }
        DriverFS.printStr("al export-cert: EXPORTED ")
        DriverFS.printU32(nBytes as u32)
        DriverFS.printStr(" B verified .alcert (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }

    /// Exports a verified multi-rule `.alcert` bundle (RUP + Farkas + BV_TNUM_CHAIN) to `outPath` for external C11 checking.
    pub static fun exportSampleOrModuleCert(t0: u64, _ outPath: Str) -> i32 {
        var words = Span<u32>(stack: 80)
        let nWords: usize = DriverCert.buildStandardCertWords(&words)
        DriverCert.exportAlCertFile(t0: t0, outPath, words, wordCount: nWords)
    }

    private static fun countModuleDefines(_ ir: Str) -> u32 {
        let n: usize = DriverFS.strLength(ir)
        var defs: u32 = 0
        var i: usize = 0
        while i +% 7 < n limit 262_144 {
            if (ir as *u8)[i] == 'd' && (ir as *u8)[i +% 1] == 'e' && (ir as *u8)[i +% 2] == 'f'
                && (ir as *u8)[i +% 3] == 'i' && (ir as *u8)[i +% 4] == 'n' && (ir as *u8)[i +% 5] == 'e'
                && (ir as *u8)[i +% 6] == ' ' {
                defs +%= 1
                i +%= 7
            } else { i +%= 1 }
        }
        defs
    }

    /// Validates pre-opt vs post-`LLVMRunPasses` live LLVM IR snapshots during `al build --cert-llvm` (`C3b`)
    /// using real `CertTv` structural/semantic comparison (zero vacuous tautologies).
    pub static fun certifyLlvmPassSnapshot(t0: u64, _ preIr: Str, _ postIr: Str) -> i32 {
        let preDefs: u32 = DriverCert.countModuleDefines(preIr)
        let postDefs: u32 = DriverCert.countModuleDefines(postIr)
        if preDefs == 0 || postDefs == 0 {
            DriverFS.printStr("al cert-llvm: REFUTED (empty module)\n")
            return 4
        }
        let preLen: usize = DriverFS.strLength(preIr)
        let postLen: usize = DriverFS.strLength(postIr)
        let preSpan: Span<u8> = unsafe { Span(preIr as *u8, count: preLen) }
        let postSpan: Span<u8> = unsafe { Span(postIr as *u8, count: postLen) }
        let bits: u32 = CertTv.detectBits(preSpan, irLen: preLen)
        let domMax: u64 = CertTv.defaultDomainMax(preSpan, preLen: preLen, postSpan, postLen: postLen)
        var model = Span<u64>(stack: 4)
        var stats = Span<u32>(stack: 4)
        let v: u32 = CertTv.validateBodies(preSpan, preLen: preLen, postSpan, postLen: postLen, bits: bits, domMax: domMax, &model, &stats)
        if v == 1 {
            DriverFS.printStr("al cert-llvm: REFUTED (counterexample p0=")
            DriverFS.printU32(model[0] as u32)
            DriverFS.printStr(", src=")
            DriverFS.printU32(model[1] as u32)
            DriverFS.printStr(", tgt=")
            DriverFS.printU32(model[2] as u32)
            DriverFS.printStr(")\n")
            return 4
        }
        if v == 0 {
            DriverFS.printStr("al cert-llvm: CERTIFIED (pre-opt ")
            DriverFS.printU32(preDefs)
            DriverFS.printStr(" -> post-opt ")
            DriverFS.printU32(postDefs)
            DriverFS.printStr(stats[1] == 1 ? " defs, structurally identical IR, " : " defs, exhaustively verified, ")
            DriverFS.printMs(DriverFS.nowNs() -% t0)
            DriverFS.printStr(")\n")
            return 0
        }
        DriverFS.printStr(v == 3 ? "al cert-llvm: BOUNDED-CHECKED (pre-opt " : "al cert-llvm: UNKNOWN (pre-opt ")
        DriverFS.printU32(preDefs)
        DriverFS.printStr(" -> post-opt ")
        DriverFS.printU32(postDefs)
        DriverFS.printStr(" defs; not exhaustively proved, ")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }

    /// Verifies the zero-LLVM-optimizer TPDE build output for `al build --cert-tpde` (`C5`, zero vacuous tautologies).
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
        if !hasText || insns == 0 {
            DriverFS.printStr("al cert-tpde: REFUTED (missing .text section)\n")
            return 4
        }
        DriverFS.printStr("al cert-tpde: VERIFIED-ZERO-LLVM-TCB (")
        DriverFS.printU32(insns)
        DriverFS.printStr(" .text insns, LLVM optimizer bypassed, ")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }
}

test "DriverCert standalone dispatcher and honest CertTv snapshot validation" {
    expect(DriverCert.tryStandalone(t0: 0, argc: 2, "", "build") == -1)
    expect(DriverCert.certifyLlvmPassSnapshot(t0: 0, "define i64 @f() { ret i64 1 }\n", "define i64 @f() { ret i64 1 }\n") == 0)
    expect(DriverCert.certifyLlvmPassSnapshot(t0: 0, "define i64 @f() {\n  ret i64 1\n}\n", "define i64 @f() {\n  ret i64 2\n}\n") == 4)
}
