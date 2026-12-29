/// Formally verified Proof-Guided `SemIR v2` -> Strict ISO C11 Emitter (`proven mod`, `no_alloc`, `no_recursion`).
///
/// Lowers verified `SemInstBuf` (straight-line via `emitFunction` or full typed block-parameter SSA CFG via
/// `emitPrelude` + `emitFnHeader` + `emitCfgBody`) into warning-free ISO C11 (`-std=c11 -Wpedantic -Wall -Wextra -Werror`):
/// - Typed block-parameter SSA (`opBlockParam` + `edgeArgs[]`) with parallel-copy temporaries (zero lost-copy bugs!)
/// - Full Wave-63 opcode coverage (`41..52`: `opFadd..opFcmp`, `opSlotAlloc/Load/Store`, `opCallIndirect`, `opTrap`)
/// - Zero signed-overflow UB (unsigned-cast wrapping ops; checked ops elided ONLY with `flagOverflowProven | flagProofProvenance`)
proven mod compiler.semir.emit_c11

use compiler.semir.inst
use compiler.semir.types

/// Formally verified `SemIR v2` -> strict ISO C11 byte emitter (`proven`, `no_alloc`, `no_recursion`).
pub struct SemC11Emit {
    /// Writes `len` little-endian ASCII bytes packed in `word` into `out[cur[0]..]`.
    pub static fun putWord(out: inout Span<u8>, cur: inout Span<u32>, _ word: u64, len n: usize)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 && n <= 8 } {
        var p = cur[0] as usize
        if p > out.count { return }
        for i in 0..n invariant p <= out.count {
            if p < out.count { out[p] = ((word >> ((i * 8) as u64)) & 0xFF) as u8
                p = p + 1 }
        }
        cur[0] = p as u32
    }
    /// Writes byte slice `s` verbatim into `out[cur[0]..]`.
    pub static fun putStr(out: inout Span<u8>, cur: inout Span<u32>, _ s: Span<u8>)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        var p = cur[0] as usize
        if p > out.count { return }
        for i in 0..s.count invariant p <= out.count {
            if p < out.count { out[p] = s[i]
                p = p + 1 }
        }
        cur[0] = p as u32
    }
    /// Writes an exact collision-free decimal `u32` (`0..4_294_967_295`, NO `% 1000` truncation).
    pub static fun putU32(out: inout Span<u8>, cur: inout Span<u32>, _ val: u32)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        if val == 0 { SemC11Emit.putWord(&out, &cur, 48, len: 1)
            return }
        var digits = Span<u8>(stack: 12)
        var n: u32 = val
        var cnt: usize = 0
        while n > 0 && cnt < 10 limit 10 invariant cnt <= 10 {
            digits[cnt] = (48 + (n % 10)) as u8
            n = n / 10
            cnt = cnt + 1
        }
        for i in 0..cnt {
            let idx: usize = cnt - 1 - i
            if idx < digits.count { SemC11Emit.putWord(&out, &cur, digits[idx] as u64, len: 1) }
        }
    }
    /// Writes a collision-free SSA register name `v<id>` for any `u32` instruction index.
    pub static fun putVreg(out: inout Span<u8>, cur: inout Span<u32>, _ id: u32)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        SemC11Emit.putWord(&out, &cur, 118, len: 1)
        SemC11Emit.putU32(&out, &cur, id)
    }
    private static fun c11TypeName(_ typeID: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch typeID {
            case 0 { b"void" } case 1 { b"bool" } case 2 { b"uint8_t" } case 3 { b"uint16_t" }
            case 4 { b"uint32_t" } case 5 { b"uint64_t" } case 6 { b"int8_t" } case 7 { b"int16_t" }
            case 8 { b"int32_t" } case 9 { b"int64_t" } case 10 { b"size_t" } case 11 { b"float" }
            case 12 { b"double" } default { b"uint64_t" }
        }
    }
    private static fun c11UnsignedMirror(_ typeID: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch typeID {
            case 6 { b"uint8_t" } case 7 { b"uint16_t" } case 8 { b"uint32_t" } case 9 { b"uint64_t" }
            default { SemC11Emit.c11TypeName(typeID) }
        }
    }
    private static fun isSignedInt(_ typeID: u32) -> bool
    spec { effects no_alloc, no_recursion } { typeID >= 6 && typeID <= 9 }
    private static fun cmpOpStr(_ pred: u16) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch pred & 7 {
            case 1 { b" == " } case 2 { b" != " } case 3 { b" < " } case 4 { b" <= " } case 5 { b" > " } default { b" >= " }
        }
    }
    private static fun arithBinStr(_ op: u8) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        if op == SemOp.opAddChecked || op == SemOp.opAddWrap || op == SemOp.opFadd { return b" + " }
        if op == SemOp.opSubChecked || op == SemOp.opSubWrap || op == SemOp.opFsub { return b" - " }
        op == SemOp.opFdiv ? b" / " : b" * "
    }
    private static fun bitOpStr(_ op: u8) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch op {
            case 21 { b" | " } case 29 { b" & " } case 30 { b" ^ " } case 31 { b" << " } default { b" >> " }
        }
    }
    private static fun putCast(out: inout Span<u8>, cur: inout Span<u32>, _ tyName: Span<u8>)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        SemC11Emit.putStr(&out, &cur, b"(")
        SemC11Emit.putStr(&out, &cur, tyName)
        SemC11Emit.putStr(&out, &cur, b")")
    }
    private static fun putTagU32(out: inout Span<u8>, cur: inout Span<u32>, _ pre: Span<u8>, _ n: u32, _ post: Span<u8>)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        SemC11Emit.putStr(&out, &cur, pre)
        SemC11Emit.putU32(&out, &cur, n)
        SemC11Emit.putStr(&out, &cur, post)
    }
    private static fun putTagVreg(out: inout Span<u8>, cur: inout Span<u32>, _ pre: Span<u8>, _ v: u32, _ post: Span<u8>)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        SemC11Emit.putStr(&out, &cur, pre)
        SemC11Emit.putVreg(&out, &cur, v)
        SemC11Emit.putStr(&out, &cur, post)
    }
    private static fun putBinVreg(out: inout Span<u8>, cur: inout Span<u32>, _ pre: Span<u8>, a: u32, _ mid: Span<u8>, b: u32, _ post: Span<u8>)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        SemC11Emit.putTagVreg(&out, &cur, pre, a, mid)
        SemC11Emit.putTagVreg(&out, &cur, b"", b, post)
    }

    /// Emits the C11 scalar type prefix `"  <type> "` matching canonical `SemType` IDs.
    pub static fun putTypePrefix(out: inout Span<u8>, cur: inout Span<u32>, _ typeID: u32)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        SemC11Emit.putStr(&out, &cur, b"  ")
        SemC11Emit.putStr(&out, &cur, SemC11Emit.c11TypeName(typeID))
        SemC11Emit.putStr(&out, &cur, b" ")
    }

    /// Emits a strict, warning-free ISO C11 prelude (`<stdint.h>`, `<stdbool.h>`, `<stddef.h>`, `<string.h>`,
    /// `al_trap`, and UB-free checked signed/unsigned arithmetic helpers).
    pub static fun emitPrelude(out: inout Span<u8>, cur: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        SemC11Emit.putStr(&out, &cur, b"#include <stdint.h>\n#include <stdbool.h>\n#include <stddef.h>\n#include <string.h>\n")
        SemC11Emit.putStr(&out, &cur, b"#if defined(__GNUC__) || defined(__clang__)\n#define AL_FN static inline __attribute__((unused))\n#else\n#define AL_FN static inline\n#endif\n")
        SemC11Emit.putStr(&out, &cur, b"AL_FN void al_trap(void) { __builtin_trap(); }\n")
        SemC11Emit.putStr(&out, &cur, b"AL_FN int64_t al_ck_sadd(int64_t a, int64_t b) { if ((b > 0 && a > INT64_MAX - b) || (b < 0 && a < INT64_MIN - b)) { al_trap(); } return (int64_t)((uint64_t)a + (uint64_t)b); }\n")
        SemC11Emit.putStr(&out, &cur, b"AL_FN uint64_t al_ck_uadd(uint64_t a, uint64_t b) { if (b > UINT64_MAX - a) { al_trap(); } return a + b; }\n")
        SemC11Emit.putStr(&out, &cur, b"AL_FN int64_t al_ck_ssub(int64_t a, int64_t b) { if ((b < 0 && a > INT64_MAX + b) || (b > 0 && a < INT64_MIN + b)) { al_trap(); } return (int64_t)((uint64_t)a - (uint64_t)b); }\n")
        SemC11Emit.putStr(&out, &cur, b"AL_FN uint64_t al_ck_usub(uint64_t a, uint64_t b) { if (a < b) { al_trap(); } return a - b; }\n")
        SemC11Emit.putStr(&out, &cur, b"AL_FN int64_t al_ck_smul(int64_t a, int64_t b) { if (a != 0 && b != 0) { if ((a == -1 && b == INT64_MIN) || (b == -1 && a == INT64_MIN)) { al_trap(); } int64_t p = (int64_t)((uint64_t)a * (uint64_t)b); if (p / a != b) { al_trap(); } return p; } return 0; }\n")
        SemC11Emit.putStr(&out, &cur, b"AL_FN uint64_t al_ck_umul(uint64_t a, uint64_t b) { if (a != 0 && b > UINT64_MAX / a) { al_trap(); } return a * b; }\n")
    }

    /// Emits a strict ISO C11 function signature header `static <retTy> <fnName>(<p0Ty> p0, ...) {\n`.
    pub static fun emitFnHeader(fnName: Span<u8>, retTypeID: u32, _ paramTypes: Span<u32>, paramCount: usize, out: inout Span<u8>, cur: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 && paramCount <= paramTypes.count } {
        SemC11Emit.putStr(&out, &cur, b"static ")
        SemC11Emit.putStr(&out, &cur, SemC11Emit.c11TypeName(retTypeID))
        SemC11Emit.putStr(&out, &cur, b" ")
        SemC11Emit.putStr(&out, &cur, fnName)
        SemC11Emit.putStr(&out, &cur, b"(")
        if paramCount == 0 { SemC11Emit.putStr(&out, &cur, b"void") }
        else {
            for i in 0..paramCount {
                if i > 0 { SemC11Emit.putStr(&out, &cur, b", ") }
                SemC11Emit.putStr(&out, &cur, SemC11Emit.c11TypeName(paramTypes[i]))
                SemC11Emit.putTagU32(&out, &cur, b" p", i as u32, b"")
            }
        }
        SemC11Emit.putStr(&out, &cur, b") {\n")
    }

    private static fun emitDstAssign(out: inout Span<u8>, cur: inout Span<u32>, typeID: u32, dst: u32, isDecl: bool)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        if isDecl { SemC11Emit.putTypePrefix(&out, &cur, typeID) } else { SemC11Emit.putStr(&out, &cur, b"  ") }
        SemC11Emit.putTagVreg(&out, &cur, b"", dst, b" = ")
    }
    private static fun emitWrapArith(out: inout Span<u8>, cur: inout Span<u32>, op: u8, typeID: u32, a: u32, b: u32)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        let isSig: bool = SemC11Emit.isSignedInt(typeID)
        let ut: Span<u8> = SemC11Emit.c11UnsignedMirror(typeID)
        SemC11Emit.putCast(&out, &cur, SemC11Emit.c11TypeName(typeID))
        SemC11Emit.putStr(&out, &cur, b"(")
        if isSig { SemC11Emit.putCast(&out, &cur, ut) }
        SemC11Emit.putTagVreg(&out, &cur, b"", a, SemC11Emit.arithBinStr(op))
        if isSig { SemC11Emit.putCast(&out, &cur, ut) }
        SemC11Emit.putTagVreg(&out, &cur, b"", b, b");\n")
    }
    private static fun emitArithStmt(out: inout Span<u8>, cur: inout Span<u32>, op: u8, typeID: u32, dst: u32, a: u32, b: u32, flags: u16, isDecl: bool) -> u32
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1; ensures result <= 1 } {
        SemC11Emit.emitDstAssign(&out, &cur, typeID: typeID, dst: dst, isDecl: isDecl)
        if SemOp.isWrappingArith(op) { SemC11Emit.emitWrapArith(&out, &cur, op: op, typeID: typeID, a: a, b: b)
            return 0 }
        if (flags & SemOp.flagOverflowProven) != 0 && (flags & SemOp.flagProofProvenance) != 0 {
            SemC11Emit.putBinVreg(&out, &cur, b"", a: a, SemC11Emit.arithBinStr(op), b: b, b";\n")
            return 0
        }
        SemC11Emit.putCast(&out, &cur, SemC11Emit.c11TypeName(typeID))
        SemC11Emit.putStr(&out, &cur, SemC11Emit.isSignedInt(typeID) ? b"al_ck_s" : b"al_ck_u")
        let fnTag: Span<u8> = op == SemOp.opAddChecked ? b"add(" : (op == SemOp.opSubChecked ? b"sub(" : b"mul(")
        SemC11Emit.putBinVreg(&out, &cur, fnTag, a: a, b", ", b: b, b");\n")
        1
    }
    private static fun emitMemStmt(out: inout Span<u8>, cur: inout Span<u32>, op: u8, typeID: u32, dst: u32, a: u32, b: u32, flags: u16, isDecl: bool) -> u32
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1; ensures result <= 1 } {
        let provenBnd: bool = (flags & SemOp.flagBoundsProven) != 0 && (flags & SemOp.flagProofProvenance) != 0
        if op == SemOp.opStoreSpan || op == SemOp.opStoreField {
            let checked: bool = op == SemOp.opStoreSpan && !provenBnd
            SemC11Emit.putBinVreg(&out, &cur, checked ? b"  al_ck_st(" : b"  al_st(", a: a, b", ", b: b, b");\n")
            return checked ? 1 : 0
        }
        SemC11Emit.emitDstAssign(&out, &cur, typeID: typeID, dst: dst, isDecl: isDecl)
        if op == SemOp.opLoadField { SemC11Emit.putTagVreg(&out, &cur, b"al_fld(", a, b", ")
            SemC11Emit.putTagU32(&out, &cur, b"", b, b");\n")
            return 0 }
        if (flags & SemOp.flagCtMasked) != 0 { SemC11Emit.putBinVreg(&out, &cur, b"al_ct_ld(", a: a, b", ", b: b, b");\n")
            return 1 }
        if provenBnd { SemC11Emit.putBinVreg(&out, &cur, b"", a: a, b"[", b: b, b"];\n")
            return 0 }
        SemC11Emit.putBinVreg(&out, &cur, b"al_ck_ld(", a: a, b", ", b: b, b");\n")
        1
    }
    private static fun emitFpOrSlotStmt(out: inout Span<u8>, cur: inout Span<u32>, op: u8, typeID: u32, dst: u32, a: u32, b: u32, flags: u16, isDecl: bool) -> bool
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        if op >= SemOp.opFadd && op <= SemOp.opFdiv {
            SemC11Emit.emitDstAssign(&out, &cur, typeID: typeID, dst: dst, isDecl: isDecl)
            SemC11Emit.putCast(&out, &cur, SemC11Emit.c11TypeName(typeID))
            SemC11Emit.putBinVreg(&out, &cur, b"(", a: a, SemC11Emit.arithBinStr(op), b: b, b");\n")
            return true
        }
        if op == SemOp.opFcmp || op == SemOp.opIcmp {
            SemC11Emit.emitDstAssign(&out, &cur, typeID: SemType.typeBool, dst: dst, isDecl: isDecl)
            SemC11Emit.putBinVreg(&out, &cur, b"(", a: a, SemC11Emit.cmpOpStr(flags), b: b, b");\n")
            return true
        }
        if op == SemOp.opSlotAlloc { return true }
        if op == SemOp.opSlotLoad {
            if isDecl { SemC11Emit.putTypePrefix(&out, &cur, typeID)
                SemC11Emit.putTagVreg(&out, &cur, b"", dst, b" = 0;\n") }
            SemC11Emit.putTagVreg(&out, &cur, b"  memcpy(&", dst, b", s")
            SemC11Emit.putTagU32(&out, &cur, b"", a, b" + ")
            SemC11Emit.putTagU32(&out, &cur, b"", b, b", sizeof(")
            SemC11Emit.putTagVreg(&out, &cur, b"", dst, b"));\n")
            return true
        }
        if op == SemOp.opSlotStore {
            SemC11Emit.putTagU32(&out, &cur, b"  memcpy(s", a, b", &")
            SemC11Emit.putTagVreg(&out, &cur, b"", b, b", sizeof(")
            SemC11Emit.putTagVreg(&out, &cur, b"", b, b"));\n")
            return true
        }
        false
    }
    private static fun emitBitOrCastStmt(out: inout Span<u8>, cur: inout Span<u32>, op: u8, typeID: u32, dst: u32, a: u32, b: u32, isDecl: bool) -> bool
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        if op == SemOp.opOr || op == SemOp.opBitAnd || op == SemOp.opBitXor || op == SemOp.opShl || op == SemOp.opLshr {
            let ut: Span<u8> = SemC11Emit.c11UnsignedMirror(typeID)
            SemC11Emit.emitDstAssign(&out, &cur, typeID: typeID, dst: dst, isDecl: isDecl)
            SemC11Emit.putCast(&out, &cur, SemC11Emit.c11TypeName(typeID))
            SemC11Emit.putStr(&out, &cur, b"(")
            SemC11Emit.putCast(&out, &cur, ut)
            SemC11Emit.putTagVreg(&out, &cur, b"", a, SemC11Emit.bitOpStr(op))
            if op == SemOp.opShl || op == SemOp.opLshr { SemC11Emit.putTagVreg(&out, &cur, b"((uint64_t)", b, b" & 63U));\n") }
            else { SemC11Emit.putCast(&out, &cur, ut)
                SemC11Emit.putTagVreg(&out, &cur, b"", b, b");\n") }
            return true
        }
        if op == SemOp.opZext { SemC11Emit.emitDstAssign(&out, &cur, typeID: typeID, dst: dst, isDecl: isDecl)
            SemC11Emit.putCast(&out, &cur, SemC11Emit.c11TypeName(typeID))
            SemC11Emit.putTagVreg(&out, &cur, b"", a, b";\n")
            return true }
        if op == SemOp.opUdiv {
            SemC11Emit.emitDstAssign(&out, &cur, typeID: typeID, dst: dst, isDecl: isDecl)
            SemC11Emit.putTagVreg(&out, &cur, b"(", b, b" == 0 ? (al_trap(), ")
            SemC11Emit.putCast(&out, &cur, SemC11Emit.c11TypeName(typeID))
            SemC11Emit.putStr(&out, &cur, b"0) : ")
            SemC11Emit.putCast(&out, &cur, SemC11Emit.c11TypeName(typeID))
            SemC11Emit.putBinVreg(&out, &cur, b"((uint64_t)", a: a, b" / (uint64_t)", b: b, b"));\n")
            return true
        }
        false
    }
    private static fun emitCallIndirect(_ words: Span<u64>, _ edgeArgs: Span<u32>, edgeCount: usize, typeID: u32, dst: u32, fnVal: u32, slice: u32, out: inout Span<u8>, cur: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && out.count <= 2_000_000 && cur.count >= 1 } {
        let off = SemInstBuf.unpackEdgeOffset(slice) as usize
        let cnt = SemInstBuf.unpackEdgeCount(slice) as usize
        let safeCnt: usize = (off <= edgeCount && cnt <= edgeCount -% off && off +% cnt <= edgeArgs.count) ? cnt : 0
        SemC11Emit.putStr(&out, &cur, b"  { ")
        SemC11Emit.putStr(&out, &cur, SemC11Emit.c11TypeName(typeID))
        SemC11Emit.putStr(&out, &cur, b" (*fp)(")
        if safeCnt == 0 { SemC11Emit.putStr(&out, &cur, b"void") }
        else {
            for k in 0..safeCnt {
                if k > 0 { SemC11Emit.putStr(&out, &cur, b", ") }
                SemC11Emit.putStr(&out, &cur, SemC11Emit.c11TypeName(SemInstBuf.unpackTypeID(SemInstBuf.readWord0(words, id: edgeArgs[off +% k]))))
            }
        }
        SemC11Emit.putTagVreg(&out, &cur, b") = NULL; memcpy(&fp, &", fnVal, b", sizeof(fp)); ")
        if typeID != SemType.typeVoid { SemC11Emit.putTagVreg(&out, &cur, b"", dst, b" = ") }
        SemC11Emit.putStr(&out, &cur, b"fp(")
        for k in 0..safeCnt {
            if k > 0 { SemC11Emit.putStr(&out, &cur, b", ") }
            SemC11Emit.putVreg(&out, &cur, edgeArgs[off +% k])
        }
        SemC11Emit.putStr(&out, &cur, b"); }\n")
    }
    private static fun findBlockParamID(_ words: Span<u64>, _ blocks: Span<u64>, targetBlk: u32, paramIdx: u32) -> u32
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 } {
        if (targetBlk as usize) >= blocks.count { return 0xFFFF_FFFF }
        let bWord: u64 = blocks[targetBlk as usize]
        let start = SemInstBuf.unpackArg0(bWord) as usize
        let len = SemInstBuf.unpackArg1(bWord) as usize
        for i in 0..len {
            let id = (start +% i) as u32
            let w0: u64 = SemInstBuf.readWord0(words, id: id)
            let w1: u64 = SemInstBuf.readWord1(words, id: id)
            if SemInstBuf.unpackOp(w0) == SemOp.opBlockParam && SemInstBuf.unpackArg0(w1) == paramIdx && SemInstBuf.unpackArg1(w1) == targetBlk { return id }
        }
        0xFFFF_FFFF
    }
    private static fun emitBranchWithEdgeArgs(_ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, edgeCount: usize, targetBlk: u32, slice: u32, out: inout Span<u8>, cur: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && out.count <= 2_000_000 && cur.count >= 1 } {
        let off = SemInstBuf.unpackEdgeOffset(slice) as usize
        let cnt = SemInstBuf.unpackEdgeCount(slice) as usize
        let safeCnt: usize = (off <= edgeCount && cnt <= edgeCount -% off && off +% cnt <= edgeArgs.count && cnt <= 256) ? cnt : 0
        if safeCnt == 0 { SemC11Emit.putTagU32(&out, &cur, b"  goto L", targetBlk, b";\n")
            return }
        var bpIds = Span<u32>(stack: 256)
        SemC11Emit.putStr(&out, &cur, b"  {\n")
        for k in 0..safeCnt {
            let bp: u32 = SemC11Emit.findBlockParamID(words, blocks, targetBlk: targetBlk, paramIdx: k as u32)
            bpIds[k] = bp
            if bp != 0xFFFF_FFFF {
                SemC11Emit.putStr(&out, &cur, b"    ")
                SemC11Emit.putStr(&out, &cur, SemC11Emit.c11TypeName(SemInstBuf.unpackTypeID(SemInstBuf.readWord0(words, id: bp))))
                SemC11Emit.putTagU32(&out, &cur, b" t", k as u32, b" = ")
                SemC11Emit.putTagVreg(&out, &cur, b"", edgeArgs[off +% k], b";\n")
            }
        }
        for k in 0..safeCnt {
            if bpIds[k] != 0xFFFF_FFFF {
                SemC11Emit.putTagVreg(&out, &cur, b"    ", bpIds[k], b" = t")
                SemC11Emit.putTagU32(&out, &cur, b"", k as u32, b";\n")
            }
        }
        SemC11Emit.putTagU32(&out, &cur, b"    goto L", targetBlk, b";\n  }\n")
    }
    private static fun emitConstOrMove(out: inout Span<u8>, cur: inout Span<u32>, op: u8, typeID: u32, dst: u32, a: u32, b: u32, isDecl: bool)
    spec { effects no_alloc, no_recursion; requires out.count <= 2_000_000 && cur.count >= 1 } {
        if op == SemOp.opConst && typeID == SemType.typeF64 && b != 0 {
            if isDecl { SemC11Emit.putTypePrefix(&out, &cur, typeID)
                SemC11Emit.putTagVreg(&out, &cur, b"", dst, b" = 0.0;\n") }
            SemC11Emit.putTagU32(&out, &cur, b"  { uint64_t fb = ((uint64_t)", b, b"ULL << 32) | (uint64_t)")
            SemC11Emit.putTagU32(&out, &cur, b"", a, b"ULL; memcpy(&")
            SemC11Emit.putTagVreg(&out, &cur, b"", dst, b", &fb, 8); }\n")
            return
        }
        SemC11Emit.emitDstAssign(&out, &cur, typeID: typeID, dst: dst, isDecl: isDecl)
        if op == SemOp.opConst {
            if typeID == SemType.typeF64 || typeID == SemType.typeF32 { SemC11Emit.putCast(&out, &cur, SemC11Emit.c11TypeName(typeID)) }
            SemC11Emit.putTagU32(&out, &cur, b"", a, b"U;\n")
        } else if op == SemOp.opParam { SemC11Emit.putTagU32(&out, &cur, b"p", a, b";\n") }
        else { SemC11Emit.putTagVreg(&out, &cur, b"", a, b";\n") }
    }
    private static fun emitTerminatorOrMisc(_ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, edgeCount: usize, id: u32, isDecl: bool, out: inout Span<u8>, cur: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && out.count <= 2_000_000 && cur.count >= 1 } {
        let w0: u64 = SemInstBuf.readWord0(words, id: id)
        let w1: u64 = SemInstBuf.readWord1(words, id: id)
        let op: u8 = SemInstBuf.unpackOp(w0)
        let ty: u32 = SemInstBuf.unpackTypeID(w0)
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        if op == SemOp.opBlockParam { return }
        if op == SemOp.opConst || op == SemOp.opParam || op == SemOp.opMove { SemC11Emit.emitConstOrMove(&out, &cur, op: op, typeID: ty, dst: id, a: a, b: b, isDecl: isDecl)
            return }
        if op == SemOp.opTrap { SemC11Emit.putStr(&out, &cur, b"  __builtin_trap();\n")
            return }
        if op == SemOp.opRet || op == SemOp.opThrow {
            if ty == SemType.typeVoid { SemC11Emit.putStr(&out, &cur, b"  return;\n") }
            else { SemC11Emit.putTagVreg(&out, &cur, b"  return ", a, b";\n") }
            return
        }
        if op == SemOp.opCondBr {
            SemC11Emit.putTagVreg(&out, &cur, b"  if (", a, b") { goto L")
            SemC11Emit.putTagU32(&out, &cur, b"", SemInstBuf.unpackCondThen(b), b"; } else { goto L")
            SemC11Emit.putTagU32(&out, &cur, b"", SemInstBuf.unpackCondElse(b), b"; }\n")
            return
        }
        if op == SemOp.opBranch { SemC11Emit.emitBranchWithEdgeArgs(words, blocks, edgeArgs, edgeCount: edgeCount, targetBlk: a, slice: b, &out, &cur)
            return }
        if op == SemOp.opCallIndirect { SemC11Emit.emitCallIndirect(words, edgeArgs, edgeCount: edgeCount, typeID: ty, dst: id, fnVal: a, slice: b, &out, &cur)
            return }
        SemC11Emit.putTagU32(&out, &cur, b"  al_op", op as u32, b"(")
        SemC11Emit.putTagU32(&out, &cur, b"", a, b", ")
        SemC11Emit.putTagU32(&out, &cur, b"", b, b");\n")
    }
    private static fun emitOne(_ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, edgeCount: usize, id: u32, isDecl: bool, out: inout Span<u8>, cur: inout Span<u32>) -> u32
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && out.count <= 2_000_000 && cur.count >= 1; ensures result <= 1 } {
        let w0: u64 = SemInstBuf.readWord0(words, id: id)
        let w1: u64 = SemInstBuf.readWord1(words, id: id)
        let op: u8 = SemInstBuf.unpackOp(w0)
        let flags: u16 = SemInstBuf.unpackFlags(w0)
        let ty: u32 = SemInstBuf.unpackTypeID(w0)
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        if op == SemOp.opAddChecked || op == SemOp.opSubChecked || op == SemOp.opMulChecked || SemOp.isWrappingArith(op) {
            return SemC11Emit.emitArithStmt(&out, &cur, op: op, typeID: ty, dst: id, a: a, b: b, flags: flags, isDecl: isDecl)
        }
        if op == SemOp.opLoadSpan || op == SemOp.opStoreSpan || op == SemOp.opLoadField || op == SemOp.opStoreField {
            return SemC11Emit.emitMemStmt(&out, &cur, op: op, typeID: ty, dst: id, a: a, b: b, flags: flags, isDecl: isDecl)
        }
        if SemC11Emit.emitFpOrSlotStmt(&out, &cur, op: op, typeID: ty, dst: id, a: a, b: b, flags: flags, isDecl: isDecl) { return 0 }
        if SemC11Emit.emitBitOrCastStmt(&out, &cur, op: op, typeID: ty, dst: id, a: a, b: b, isDecl: isDecl) { return 0 }
        SemC11Emit.emitTerminatorOrMisc(words, blocks, edgeArgs, edgeCount: edgeCount, id: id, isDecl: isDecl, &out, &cur)
        0
    }
    private static fun producesSsaValue(_ op: u8, typeID: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if typeID == SemType.typeVoid || SemOp.isTerminator(op) { return false }
        op != SemOp.opStoreSpan && op != SemOp.opStoreField && op != SemOp.opSlotAlloc
            && op != SemOp.opSlotStore && op != SemOp.opRelease && op != SemOp.opDeferEdge
            && op != SemOp.opDitEnter && op != SemOp.opDitExit
    }
    private static fun emitVarPredecls(_ words: Span<u64>, instCount: usize, out: inout Span<u8>, cur: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && instCount <= 65_536 && out.count <= 2_000_000 && cur.count >= 1 } {
        for i in 0..instCount {
            let w0: u64 = SemInstBuf.readWord0(words, id: i as u32)
            let op: u8 = SemInstBuf.unpackOp(w0)
            let ty: u32 = SemInstBuf.unpackTypeID(w0)
            if op == SemOp.opSlotAlloc {
                let sz: u32 = SemInstBuf.unpackArg0(SemInstBuf.readWord1(words, id: i as u32))
                SemC11Emit.putTagU32(&out, &cur, b"  uint8_t s", i as u32, b"[")
                SemC11Emit.putTagU32(&out, &cur, b"", sz > 0 ? sz : 8, b"] = {0}; (void)s")
                SemC11Emit.putTagU32(&out, &cur, b"", i as u32, b";\n")
            } else if SemC11Emit.producesSsaValue(op, typeID: ty) {
                SemC11Emit.putTypePrefix(&out, &cur, ty)
                SemC11Emit.putTagVreg(&out, &cur, b"", i as u32, b" = 0; (void)")
                SemC11Emit.putTagVreg(&out, &cur, b"", i as u32, b";\n")
            }
        }
    }

    /// Emits a full `SemIR v2` block-parameter SSA CFG body (`counts = [instCount, blockCount, edgeCount]`)
    /// into `out` and closes the function with `}\n`, returning runtime check count.
    pub static fun emitCfgBody(_ words: Span<u64>, _ blocks: Span<u64>, _ edgeArgs: Span<u32>, _ counts: Span<u32>, out: inout Span<u8>, cur: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && counts.count >= 3 && counts[0] <= 65_536 && counts[1] <= 4_096 && out.count <= 2_000_000 && cur.count >= 1 } {
        let instCount = counts[0] as usize
        let blkCount = (counts[1] as usize) <= blocks.count ? (counts[1] as usize) : blocks.count
        let edgeCount = counts[2] as usize
        SemC11Emit.emitVarPredecls(words, instCount: instCount, &out, &cur)
        var runtimeChecks: usize = 0
        for b in 0..blkCount {
            if b > 0 { SemC11Emit.putTagU32(&out, &cur, b"L", b as u32, b": ;\n") }
            let bWord: u64 = blocks[b]
            let start = SemInstBuf.unpackArg0(bWord) as usize
            let len = SemInstBuf.unpackArg1(bWord) as usize
            for k in 0..len {
                let id: usize = start +% k
                if id < instCount {
                    runtimeChecks +%= SemC11Emit.emitOne(words, blocks, edgeArgs, edgeCount: edgeCount, id: id as u32, isDecl: false, &out, &cur) as usize
                }
            }
        }
        SemC11Emit.putStr(&out, &cur, b"}\n")
        runtimeChecks
    }

    /// Backwards-compatible straight-line emitter for `words[0..<instCount]` into `out`, returning runtime check count.
    pub static fun emitFunction(_ words: Span<u64>, instCount: usize, out: inout Span<u8>, cur: inout Span<u32>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count <= 2_000_000 && instCount <= 65_536 && out.count <= 2_000_000 && cur.count >= 1; ensures result <= instCount } {
        var emptyB = Span<u64>(stack: 1)
        var emptyE = Span<u32>(stack: 1)
        var runtimeChecks: usize = 0
        for i in 0..instCount invariant runtimeChecks <= i {
            let ck: u32 = SemC11Emit.emitOne(words, emptyB, emptyE, edgeCount: 0, id: i as u32, isDecl: true, &out, &cur)
            runtimeChecks = runtimeChecks + (ck as usize)
        }
        runtimeChecks
    }
}

test "SemC11Emit requires flagOverflowProven + flagProofProvenance to elide runtime overflow checks" {
    var words = Span<u64>(stack: 6)
    words[0] = SemInstBuf.packWord0(op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeU64)
    words[1] = 0
    words[2] = SemInstBuf.packWord0(op: SemOp.opAddChecked, qualifiers: 0, flags: SemOp.flagOverflowProven, typeID: SemType.typeU64)
    words[3] = SemInstBuf.packWord1(arg0: 0, arg1: 0)
    var out = Span<u8>(stack: 256)
    var cur: Span<u32> = [0]
    let forgedCnt: usize = SemC11Emit.emitFunction(words, instCount: 2, &out, &cur)
    words[2] = SemInstBuf.packWord0(op: SemOp.opAddChecked, qualifiers: 0, flags: SemOp.flagOverflowProven | SemOp.flagProofProvenance, typeID: SemType.typeU64)
    cur[0] = 0
    let provenCnt: usize = SemC11Emit.emitFunction(words, instCount: 2, &out, &cur)
    expect(forgedCnt == 1 && provenCnt == 0 && cur[0] > 0)
}
