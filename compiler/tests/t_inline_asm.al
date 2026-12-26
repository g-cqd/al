/// Live ARM64 / x86_64 Typed Inline-Assembly & `LLVMGetInlineAsm` End-to-End Test (`t612`, BSOTA-11 P2-1).
proven mod t_inline_asm

use compiler.emit.llvm_asm

native fun __al_asm_nop()
native fun __al_asm_mrs_cntvct() -> u64
native fun __al_asm_add_u64(_ a: u64, _ b: u64) -> u64

test "Live native inline assembly executes nop, mrs cntvct_el0, and add $0,$1,$2 cleanly under --sanitize=all" {
    unsafe {
        __al_asm_nop()
        let t0: u64 = __al_asm_mrs_cntvct()
        __al_asm_nop()
        let t1: u64 = __al_asm_mrs_cntvct()
        expect(t0 > 0 && t1 >= t0)
        let s0: u64 = __al_asm_add_u64(29, 13)
        let s1: u64 = __al_asm_add_u64(0x1000_0000_0000_0001, 0x0000_0000_0000_0029)
        expect(s0 == 42 && s1 == 0x1000_0000_0000_002A)
    }
}

test "LlvmAsm enforces W0207 compiler ban, E0414 WASM32/arch mismatch, E0415 template/call rules, and E0416 reserved regs" {
    let okF: u32 = LlvmAsm.flagInUnsafe()
    let arm: u32 = LlvmAsm.archArm64()
    let x64: u32 = LlvmAsm.archX64()
    let wasm: u32 = LlvmAsm.archWasm32()
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"mrs {0}, cntvct_el0", b"=r,~{memory}", flags: okF) == 0)
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"add {0}, {1}, {2}", b"=&r,r,r", flags: okF) == 0)
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"nop", b"~{memory}", flags: okF | LlvmAsm.flagInCompilerMod()) == LlvmAsm.diagCompilerBan())
    expect(LlvmAsm.validateAsm(archKind: wasm, activeArch: wasm, dialect: 0, b"nop", b"", flags: okF) == LlvmAsm.diagBadArch())
    expect(LlvmAsm.validateAsm(archKind: x64, activeArch: arm, dialect: 1, b"nop", b"", flags: okF) == LlvmAsm.diagBadArch())
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"add {0}, {1}, {2}", b"=r,r", flags: okF) == LlvmAsm.diagBadTemplate())
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"bl _ext", b"~{memory}", flags: okF) == LlvmAsm.diagBadTemplate())
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"bl _ext", b"~{memory}", flags: okF | LlvmAsm.flagClobberAbiC()) == 0)
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"nop", b"~{x18}", flags: okF) == LlvmAsm.diagReservedReg())
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"nop", b"~{x29}", flags: okF) == LlvmAsm.diagReservedReg())
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"nop", b"~{sp}", flags: okF) == LlvmAsm.diagReservedReg())
    expect(LlvmAsm.validateAsm(archKind: x64, activeArch: x64, dialect: 1, b"nop", b"~{rbp}", flags: okF) == LlvmAsm.diagReservedReg())
    expect(LlvmAsm.validateAsm(archKind: arm, activeArch: arm, dialect: 0, b"nop", b"~{memory}", flags: 0) == LlvmAsm.diagMissingUnsafe())
}
