/// `al.std.compiler.tpde_x86_64` — Pure-`al` single-pass x86-64 System V TPDE machine-code
/// encoder (`proven`, `no_alloc`, `no_recursion`), pairing with `tpde_arm64.al` to provide
/// fast single-pass codegen on Linux/macOS x86-64 (`AL-SEC-28` checked `ADD`/`SUB` + `JO +2; UD2`
/// overflow traps, `SAR`/`SHR` width-exact shifts, forward `JMP rel32` patching, `RET`, and
/// System V ABI caller-saved register recycler).
///
/// ```al
/// var code = Span<u8>(stack: 16)
/// var pos: Span<usize> = [0]
/// TpdeX86_64.emitRet(&code, &pos) && pos[0] == 1 && code[0] == 0xC3
/// ```
proven mod al.std.compiler.tpde_x86_64

/// Pure-`al` single-pass x86-64 System V instruction encoder (`proven`, `no_alloc`, `no_recursion`).
pub struct TpdeX86_64: Sendable {
    /// System V AMD64 caller-saved integer register mask (`rax=0, rcx=1, rdx=2, rsi=6, rdi=7, r8..r11=8..11`).
    pub static let sysvCallerSavedMask: u32 = 0x0FC7

    /// Appends one byte to `code` at `pos[0]`, failing closed when out of capacity.
    private static fun putB(_ b: u8, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires pos.count >= 1
    } {
        let p: usize = pos[0]
        if p >= code.count {
            return false
        }
        code[p] = b
        pos[0] = p +% 1
        true
    }

    /// Appends a little-endian `u32` displacement/immediate to `code`.
    private static fun putU32LE(_ val: u32, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires pos.count >= 1
    } {
        TpdeX86_64.putB((val & 0xFF) as u8, &code, &pos)
            && TpdeX86_64.putB(((val >> 8) & 0xFF) as u8, &code, &pos)
            && TpdeX86_64.putB(((val >> 16) & 0xFF) as u8, &code, &pos)
            && TpdeX86_64.putB(((val >> 24) & 0xFF) as u8, &code, &pos)
    }

    /// Encodes a REX prefix (`0x40 | W<<3 | R<<2 | B`) for 64-bit (`is64`) or extended registers (`>= 8`).
    private static fun rexByte(is64: bool, reg: u8, rm: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        let w: u8 = is64 ? 0x08 : 0x00
        let r: u8 = (reg & 8) != 0 ? 0x04 : 0x00
        let b: u8 = (rm & 8) != 0 ? 0x01 : 0x00
        0x40 | w | r | b
    }

    /// Emits `ADD dst, src` (`0x01`) or `SUB dst, src` (`0x29`) with optional `JNO +2; UD2` (`71 02 0F 0B`)
    /// signed overflow trap (`AL-SEC-28`) unless `provenNoOverflow == true`.
    pub static fun emitAddSub(
        isSub: bool,
        is64: bool,
        provenNoOverflow: bool,
        dst: u8,
        src: u8,
        code: inout Span<u8>,
        pos: inout Span<usize>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires pos.count >= 1
    } {
        let rex: u8 = TpdeX86_64.rexByte(is64: is64, reg: src, rm: dst)
        if rex != 0x40 {
            if !TpdeX86_64.putB(rex, &code, &pos) {
                return false
            }
        }
        let op: u8 = isSub ? 0x29 : 0x01
        let modrm: u8 = 0xC0 | ((src & 7) << 3) | (dst & 7)
        if !TpdeX86_64.putB(op, &code, &pos) || !TpdeX86_64.putB(modrm, &code, &pos) {
            return false
        }
        if provenNoOverflow {
            return true
        }
        // `JNO +2` (`0x71, 0x02`) skips over 2-byte `UD2` (`0x0F, 0x0B`) when OF == 0.
        TpdeX86_64.putB(0x71, &code, &pos)
            && TpdeX86_64.putB(0x02, &code, &pos)
            && TpdeX86_64.putB(0x0F, &code, &pos)
            && TpdeX86_64.putB(0x0B, &code, &pos)
    }

    /// Emits width-exact shift right by `cl`: `SAR dst, cl` (`/7`) for signed or `SHR dst, cl` (`/5`) for unsigned.
    pub static fun emitShrByCl(isSigned: bool, is64: bool, dst: u8, code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires pos.count >= 1
    } {
        let rex: u8 = TpdeX86_64.rexByte(is64: is64, reg: 0, rm: dst)
        if rex != 0x40 {
            if !TpdeX86_64.putB(rex, &code, &pos) {
                return false
            }
        }
        let regField: u8 = isSigned ? 7 : 5
        let modrm: u8 = 0xC0 | (regField << 3) | (dst & 7)
        TpdeX86_64.putB(0xD3, &code, &pos) && TpdeX86_64.putB(modrm, &code, &pos)
    }

    /// Emits near `RET` (`0xC3`).
    pub static fun emitRet(code: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires pos.count >= 1
    } {
        TpdeX86_64.putB(0xC3, &code, &pos)
    }

    /// Emits a 5-byte `JMP rel32` placeholder (`0xE9 00 00 00 00`) and stores the offset of the `rel32` field in `patchPos[0]`.
    pub static fun emitJmpPlaceholder(code: inout Span<u8>, pos: inout Span<usize>, patchPos: inout Span<usize>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires pos.count >= 1 && patchPos.count >= 1
    } {
        if !TpdeX86_64.putB(0xE9, &code, &pos) {
            return false
        }
        patchPos[0] = pos[0]
        TpdeX86_64.putU32LE(0, &code, &pos)
    }

    /// Patches a previously emitted `JMP rel32` displacement at `dispOffset` to target `targetOffset`.
    pub static fun patchJmp(dispOffset: usize, targetOffset: usize, code: inout Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if dispOffset +% 4 > code.count {
            return false
        }
        let nextIP = (dispOffset +% 4) as i64
        let rel = ((targetOffset as i64) -% nextIP) as u32
        code[dispOffset] = (rel & 0xFF) as u8
        code[dispOffset +% 1] = ((rel >> 8) & 0xFF) as u8
        code[dispOffset +% 2] = ((rel >> 16) & 0xFF) as u8
        code[dispOffset +% 3] = ((rel >> 24) & 0xFF) as u8
        true
    }

    /// Allocates the lowest available System V caller-saved register from `freeMask[0]` (`0xFF` if exhausted).
    pub static fun allocReg(freeMask: inout Span<u32>) -> u8
    spec {
        effects no_alloc, no_recursion
        requires freeMask.count >= 1
    } {
        let m: u32 = freeMask[0] & TpdeX86_64.sysvCallerSavedMask
        if m == 0 {
            return 0xFF
        }
        for r in 0..16 {
            let bit: u32 = (1 as u32) << (r as u32)
            if (m & bit) != 0 {
                freeMask[0] = freeMask[0] & (~bit)
                return r as u8
            }
        }
        0xFF
    }

    /// Returns register `reg` back to `freeMask[0]` if it is a System V caller-saved register.
    pub static fun freeReg(_ reg: u8, freeMask: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires freeMask.count >= 1
    } {
        if reg < 16 {
            let bit: u32 = (1 as u32) << (reg as u32)
            if (TpdeX86_64.sysvCallerSavedMask & bit) != 0 {
                freeMask[0] = freeMask[0] | bit
            }
        }
    }
}

suite "al.std.compiler.tpde_x86_64 — Single-Pass x86-64 System V TPDE Encoder" {
    test "encodes checked ADD+JNO+UD2, SAR vs SHR, JMP rel32 patching, RET & SysV reg allocator" {
        var code = Span<u8>(stack: 64)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        var patch = Span<usize>(stack: 1)

        // Checked 64-bit `ADD rax, rdi` (`48 01 F8`) + `JNO +2; UD2` (`71 02 0F 0B`) -> 7 bytes
        expect(TpdeX86_64.emitAddSub(isSub: false, is64: true, provenNoOverflow: false, dst: 0, src: 7, &code, &pos))
        expect(pos[0] == 7 && code[0] == 0x48 && code[1] == 0x01 && code[2] == 0xF8)
        expect(code[3] == 0x71 && code[4] == 0x02 && code[5] == 0x0F && code[6] == 0x0B)

        // Signed 64-bit `SAR rax, cl` (`48 D3 F8`) vs unsigned `SHR rax, cl` (`48 D3 E8`)
        expect(TpdeX86_64.emitShrByCl(isSigned: true, is64: true, dst: 0, &code, &pos))
        expect(code[7] == 0x48 && code[8] == 0xD3 && code[9] == 0xF8)
        expect(TpdeX86_64.emitShrByCl(isSigned: false, is64: true, dst: 0, &code, &pos))
        expect(code[10] == 0x48 && code[11] == 0xD3 && code[12] == 0xE8)

        // Forward JMP rel32 placeholder patched to RET (+0 displacement immediately after JMP)
        expect(TpdeX86_64.emitJmpPlaceholder(&code, &pos, &patch))
        let retOff: usize = pos[0]
        expect(TpdeX86_64.emitRet(&code, &pos))
        expect(TpdeX86_64.patchJmp(dispOffset: patch[0], targetOffset: retOff, &code))
        expect(code[retOff] == 0xC3)

        // SysV register recycler skips rbx(3), rsp(4), rbp(5)
        var freeMask = Span<u32>(stack: 1)
        freeMask[0] = TpdeX86_64.sysvCallerSavedMask
        let r0: u8 = TpdeX86_64.allocReg(&freeMask)
        let r1: u8 = TpdeX86_64.allocReg(&freeMask)
        let r2: u8 = TpdeX86_64.allocReg(&freeMask)
        let r3: u8 = TpdeX86_64.allocReg(&freeMask)
        expect(r0 == 0 && r1 == 1 && r2 == 2 && r3 == 6)
        TpdeX86_64.freeReg(r1, &freeMask)
        expect(TpdeX86_64.allocReg(&freeMask) == 1)
    }
}
