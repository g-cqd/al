/// Typed `unsafe { asm(arch:, template:, ...) }` Inline-Assembly Validator & Lowering (`proven mod`, BSOTA-11 P2-1 / `t612`).
///
/// Enforces every safety and portability rule from BSOTA-11 Pillar 3 (`IDX-C1`, `IDX-C8`, `IDX-C10`):
/// - **`W0207` (`207`):** Unconditional Wheeler DDC ban on user `asm(...)` inside `compiler/` modules.
/// - **`E0414` (`414`):** Immediate rejection on `.wasm32` or arch mismatch (`arch != activeArch`).
/// - **`E0415` (`415`):** Placeholder/constraint mismatch, bad dialect, empty template, or `bl`/`blr`/`call` without `clobberAbi: .c`.
/// - **`E0416` (`416`):** Forbidden fixed binding/clobber on reserved registers: ARM64 `x18` (Darwin platform reg), `x29` (`fp`), `sp`, `x30`/`lr` (without `clobberAbi: .c`), and x86_64 `rbp`/`rsp`.
/// - Translates named/positional `{0}`..`{9}` placeholders into LLVM `$0`..`$9` and synthesizes early-clobber (`=&r` default vs `=r` `lateout`) + `clobberAbi: .c` constraint strings (`no_alloc`, `no_recursion`, C11-seed-safe).
proven mod compiler.emit.llvm_asm

use compiler.emit.llvm_emit_err

/// Pure, zero-allocation typed inline-assembly validator, template translator, and constraint synthesizer.
pub struct LlvmAsm {
    /// Target architecture tags (`1 = arm64`, `2 = x86_64`, `3 = wasm32`).
    pub static var archArm64: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var archX64: u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static var archWasm32: u32 spec { effects no_alloc, no_recursion } { 3 }

    /// LLVM inline-asm dialect tags (`0 = ATT`, `1 = Intel`).
    pub static var dialectAtt: u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static var dialectIntel: u32 spec { effects no_alloc, no_recursion } { 1 }

    /// Diagnostic error codes (`W0207`, `E0414`, `E0415`, `E0416`, `E0419`).
    pub static var diagCompilerBan: u32 spec { effects no_alloc, no_recursion } { 207 }
    pub static var diagBadArch: u32 spec { effects no_alloc, no_recursion } { 414 }
    pub static var diagBadTemplate: u32 spec { effects no_alloc, no_recursion } { 415 }
    pub static var diagReservedReg: u32 spec { effects no_alloc, no_recursion } { 416 }
    pub static var diagMissingUnsafe: u32 spec { effects no_alloc, no_recursion } { 419 }

    /// Flags bitmask constants for `validateAsm`.
    pub static var flagInUnsafe: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var flagInCompilerMod: u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static var flagClobberAbiC: u32 spec { effects no_alloc, no_recursion } { 4 }

    private static fun isWordChar(_ b: u8) -> bool spec { effects no_alloc, no_recursion } {
        (b >= 97 && b <= 122) || (b >= 65 && b <= 90) || (b >= 48 && b <= 57) || b == 95
    }

    private static fun matchAt(_ buf: Span<u8>, at off: usize, _ lit: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if off +% lit.count > buf.count { return false }
        for i in 0..lit.count {
            if buf[off +% i] != lit[i] { return false }
        }
        true
    }

    private static fun containsWord(_ buf: Span<u8>, _ word: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if word.count == 0 || word.count > buf.count { return false }
        let lim: usize = buf.count -% word.count +% 1
        for i in 0..lim {
            if LlvmAsm.matchAt(buf, at: i, word) {
                let prevOk: bool = i == 0 || !LlvmAsm.isWordChar(buf[i -% 1])
                let end: usize = i +% word.count
                let nextOk: bool = end >= buf.count || !LlvmAsm.isWordChar(buf[end])
                if prevOk && nextOk { return true }
            }
        }
        false
    }

    private static fun containsSub(_ buf: Span<u8>, _ sub: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if sub.count == 0 || sub.count > buf.count { return false }
        let lim: usize = buf.count -% sub.count +% 1
        for i in 0..lim {
            if LlvmAsm.matchAt(buf, at: i, sub) { return true }
        }
        false
    }

    /// Returns `true` iff `template` contains a call instruction (`bl`, `blr`, `call`).
    pub static fun templateHasCall(_ tpl: Span<u8>, archKind: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if archKind == 1 { return LlvmAsm.containsWord(tpl, b"bl") || LlvmAsm.containsWord(tpl, b"blr") }
        archKind == 2 && LlvmAsm.containsWord(tpl, b"call")
    }

    /// Returns `true` iff `constraints` binds or clobbers a forbidden reserved register (`E0416`).
    pub static fun hasForbiddenReservedReg(_ cstr: Span<u8>, archKind: u32, clobberAbiC: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        if archKind == 1 {
            if LlvmAsm.containsSub(cstr, b"{x18}") || LlvmAsm.containsSub(cstr, b"{x29}") || LlvmAsm.containsSub(cstr, b"{fp}") || LlvmAsm.containsSub(cstr, b"{sp}") {
                return true
            }
            if !clobberAbiC && (LlvmAsm.containsSub(cstr, b"{x30}") || LlvmAsm.containsSub(cstr, b"{lr}")) { return true }
            return false
        }
        archKind == 2 && (LlvmAsm.containsSub(cstr, b"{rbp}") || LlvmAsm.containsSub(cstr, b"{rsp}"))
    }

    /// Counts non-clobber operand slots in LLVM constraint string `cstr` (comma-separated items not starting with `~`).
    pub static fun countConstraintOperands(_ cstr: Span<u8>) -> u32
    spec { effects no_alloc, no_recursion } {
        if cstr.count == 0 { return 0 }
        var cnt: u32 = 0
        var atStart = true
        for i in 0..cstr.count {
            let b: u8 = cstr[i]
            if b == 44 {
                atStart = true
            } else if atStart {
                if b != 126 { cnt +%= 1 }
                atStart = false
            }
        }
        cnt
    }

    private static fun isAsciiDigit(_ b: u8) -> bool spec { effects no_alloc, no_recursion } {
        b >= 48 && b <= 57
    }

    private static fun digitVal(_ b: u8) -> u32 spec { effects no_alloc, no_recursion } {
        let d: u8 = b -% 48
        d as u32
    }

    private static fun parseBracePlaceholder(_ tpl: Span<u8>, at i: usize, advOut: inout Span<usize>) -> u32
    spec { effects no_alloc, no_recursion; requires advOut.count >= 1 } {
        if i +% 2 < tpl.count && LlvmAsm.isAsciiDigit(tpl[i +% 1]) && tpl[i +% 2] == 125 {
            advOut[0] = 3
            return LlvmAsm.digitVal(tpl[i +% 1]) +% 1
        }
        if i +% 3 < tpl.count && LlvmAsm.isAsciiDigit(tpl[i +% 1]) && LlvmAsm.isAsciiDigit(tpl[i +% 2]) && tpl[i +% 3] == 125 {
            let v: u32 = LlvmAsm.digitVal(tpl[i +% 1]) *% 10 +% LlvmAsm.digitVal(tpl[i +% 2])
            if v <= 31 {
                advOut[0] = 4
                return v +% 1
            }
        }
        0xFFFF
    }

    /// Returns the highest placeholder index + 1 referenced in `tpl` (`{0}`..`{31}` or `$0`..`$31`), or `0xFFFF` on malformed `{`.
    pub static fun maxPlaceholderCount(_ tpl: Span<u8>) -> u32
    spec { effects no_alloc, no_recursion } {
        var maxIdx: u32 = 0
        var i: usize = 0
        var adv = Span<usize>(stack: 1)
        while i < tpl.count limit 4096 {
            let b: u8 = tpl[i]
            if b == 123 {
                let idx: u32 = LlvmAsm.parseBracePlaceholder(tpl, at: i, &adv)
                if idx == 0xFFFF { return 0xFFFF }
                maxIdx = idx > maxIdx ? idx : maxIdx
                i +%= adv[0]
                continue
            }
            if b == 36 && i +% 1 < tpl.count && LlvmAsm.isAsciiDigit(tpl[i +% 1]) {
                var v: u32 = LlvmAsm.digitVal(tpl[i +% 1])
                var step: usize = 2
                if i +% 2 < tpl.count && LlvmAsm.isAsciiDigit(tpl[i +% 2]) {
                    v = v *% 10 +% LlvmAsm.digitVal(tpl[i +% 2])
                    step = 3
                }
                maxIdx = (v +% 1) > maxIdx ? (v +% 1) : maxIdx
                i +%= step
                continue
            }
            i +%= 1
        }
        maxIdx
    }

    private static fun isArchValid(archKind: u32, activeArch: u32) -> bool spec { effects no_alloc, no_recursion } {
        (archKind == 1 || archKind == 2) && activeArch != 3 && archKind == activeArch
    }

    /// Validates an `asm(...)` invocation against all BSOTA-11 rules (`0` = valid, else `207`/`414`/`415`/`416`/`419`).
    pub static fun validateAsm(
        archKind: u32, activeArch: u32, dialect: u32,
        _ tpl: Span<u8>, _ cstr: Span<u8>, flags: u32
    ) -> u32 spec { effects no_alloc, no_recursion } {
        if (flags & 2) != 0 { return 207 }
        if (flags & 1) == 0 { return 419 }
        if !LlvmAsm.isArchValid(archKind: archKind, activeArch: activeArch) { return 414 }
        if dialect > 1 || tpl.count == 0 { return 415 }
        let clobberC: bool = (flags & 4) != 0
        if LlvmAsm.templateHasCall(tpl, archKind: archKind) && !clobberC { return 415 }
        let needOps: u32 = LlvmAsm.maxPlaceholderCount(tpl)
        if needOps == 0xFFFF || needOps > LlvmAsm.countConstraintOperands(cstr) { return 415 }
        LlvmAsm.hasForbiddenReservedReg(cstr, archKind: archKind, clobberAbiC: clobberC) ? 416 : 0
    }

    /// Validates `asm(...)` and records any error into `bst` via `LlvmEmitErr.record` fail-closed.
    pub static fun checkAndRecord(
        archKind: u32, activeArch: u32, dialect: u32,
        _ tpl: Span<u8>, _ cstr: Span<u8>, flags: u32, tok: u32, bst: inout Span<u32>
    ) -> u32 {
        let code: u32 = LlvmAsm.validateAsm(archKind: archKind, activeArch: activeArch, dialect: dialect, tpl, cstr, flags: flags)
        if code != 0 { LlvmEmitErr.record(&bst, code: code, tok: tok) }
        code
    }

    /// Translates `{0}`..`{31}` placeholders in `srcTpl` to LLVM `$0`..`$31` syntax in `outTpl`.
    pub static fun translateTemplate(_ srcTpl: Span<u8>, outTpl: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var i: usize = 0
        var p: usize = 0
        var adv = Span<usize>(stack: 1)
        while i < srcTpl.count limit 4096 {
            if p >= outTpl.count { break }
            if srcTpl[i] == 123 && LlvmAsm.parseBracePlaceholder(srcTpl, at: i, &adv) != 0xFFFF {
                outTpl[p] = 36
                p +%= 1
                let digCnt: usize = adv[0] -% 2
                for d in 0..digCnt {
                    if p < outTpl.count {
                        outTpl[p] = srcTpl[i +% 1 +% d]
                        p +%= 1
                    }
                }
                i +%= adv[0]
            } else {
                outTpl[p] = srcTpl[i]
                p +%= 1
                i +%= 1
            }
        }
        p
    }

    private static fun appendBytes(_ lit: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        for i in 0..lit.count {
            if pos[0] >= out.count { break }
            out[pos[0]] = lit[i]
            pos[0] +%= 1
        }
    }

    private static fun appendSep(out: inout Span<u8>, pos: inout Span<usize>)
    spec { effects no_alloc, no_recursion } {
        if pos[0] > 0 && pos[0] < out.count {
            out[pos[0]] = 44
            pos[0] +%= 1
        }
    }

    /// Synthesizes an LLVM constraint string (early-clobber `=&r` outputs by default vs `=r` `lateout`,
    /// `r` inputs, `~{memory}`, `~{cc}`, and ARM64/x86_64 C-ABI caller-saved clobber expansion).
    pub static fun buildConstraints(
        outCount: u32, inCount: u32, earlyClobber: bool, clobberMem: bool, clobberCc: bool, clobberAbiC: bool,
        archKind: u32, outBuf: inout Span<u8>
    ) -> usize spec { effects no_alloc, no_recursion } {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        let oLim: u32 = outCount <= 16 ? outCount : 16
        for _ in 0..oLim {
            LlvmAsm.appendSep(&outBuf, &pos)
            LlvmAsm.appendBytes(earlyClobber ? b"=&r" : b"=r", &outBuf, &pos)
        }
        let iLim: u32 = inCount <= 32 ? inCount : 32
        for _ in 0..iLim {
            LlvmAsm.appendSep(&outBuf, &pos)
            LlvmAsm.appendBytes(b"r", &outBuf, &pos)
        }
        if clobberCc {
            LlvmAsm.appendSep(&outBuf, &pos)
            LlvmAsm.appendBytes(b"~{cc}", &outBuf, &pos)
        }
        if clobberMem || clobberAbiC {
            LlvmAsm.appendSep(&outBuf, &pos)
            LlvmAsm.appendBytes(b"~{memory}", &outBuf, &pos)
        }
        if clobberAbiC {
            LlvmAsm.appendSep(&outBuf, &pos)
            LlvmAsm.appendBytes(archKind == 1 ? b"~{x0},~{x1},~{x2},~{x3},~{x30}" : b"~{rax},~{rcx},~{rdx},~{rsi},~{rdi}", &outBuf, &pos)
        }
        pos[0]
    }
}

test "LlvmAsm enforces W0207, E0414, E0415, E0416, translates {0}->$0, and synthesizes early-clobber constraints" {
    let okF: u32 = LlvmAsm.flagInUnsafe
    let arm: u32 = LlvmAsm.archArm64
    let x64: u32 = LlvmAsm.archX64
    let wasm: u32 = LlvmAsm.archWasm32
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"mrs {0}, cntvct_el0", b"=r", flags: okF) == 0)
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"add {0}, {1}, {2}", b"=&r,r,r", flags: okF) == 0)
    // W0207: unconditional ban inside compiler/
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"nop", b"~{memory}", flags: okF | LlvmAsm.flagInCompilerMod) == 207)
    // E0414: WASM32 & arch mismatch
    expect(LlvmAsm.validateAsm(archKind: wasm, activeArch: wasm, dialect: 0, b"nop", b"", flags: okF) == 414)
    expect(LlvmAsm.validateAsm(archKind: x64, activeArch: arm, dialect: 1, b"nop", b"", flags: okF) == 414)
    // E0415: placeholder overflow & call without clobberAbi: .c
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"add {0}, {1}, {2}", b"=r,r", flags: okF) == 415)
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"bl _foo", b"~{memory}", flags: okF) == 415)
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"bl _foo", b"~{memory}", flags: okF | LlvmAsm.flagClobberAbiC) == 0)
    // E0416: reserved registers x18/x29/sp/x30 (ARM64) & rbp/rsp (x86_64)
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"nop", b"~{x18}", flags: okF) == 416)
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"nop", b"~{x29}", flags: okF) == 416)
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"nop", b"~{sp}", flags: okF) == 416)
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"nop", b"~{x30}", flags: okF) == 416)
    expect(LlvmAsm.validateAsm(archKind: x64, activeArch: x64, dialect: 1, b"nop", b"~{rbp}", flags: okF) == 416)
    expect(LlvmAsm.validateAsm(archKind: x64, activeArch: x64, dialect: 1, b"nop", b"~{rsp}", flags: okF) == 416)
    // Translation & constraint synthesis
    var tplOut = Span<u8>(stack: 256)
    let tLen: usize = LlvmAsm.translateTemplate(b"add {0}, {1}, {2}", &tplOut)
    expect(tLen == 14 && tplOut[4] == 36 && tplOut[5] == 48 && tplOut[8] == 36 && tplOut[9] == 49 && tplOut[12] == 36 && tplOut[13] == 50)
    var cOut = Span<u8>(stack: 512)
    let cLen: usize = LlvmAsm.buildConstraints(outCount: 1, inCount: 2, earlyClobber: true, clobberMem: true, clobberCc: true, clobberAbiC: false, archKind: arm, &cOut)
    expect(cLen > 12 && cOut[0] == 61 && cOut[1] == 38 && cOut[2] == 114)
}
