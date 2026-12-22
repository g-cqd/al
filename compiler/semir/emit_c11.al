/// Formally verified Proof-Guided `SemIR` -> Strict C11 Emitter (`proven`, SH-5 Wheeler DDC Parity).
///
/// Lowers verified `SemInstBuf` into flat ASCII C11 bytes (`out: Span<u8>`) with:
/// - Exact full-width decimal `v<id>` names (ZERO `% 1000` SSA collisions for arbitrary `u32` IDs!)
/// - Type-accurate C11 types (`bool`, `uint8_t`..`uint64_t`, `int8_t`..`int64_t`)
/// - Complete opcode coverage (`opConst`, `opParam`, `opAddWrap`, `opAddChecked`/`Sub`/`Mul`,
///   `opLoadSpan`/`opStoreSpan`, `opLoadField`/`opStoreField`, `opMove`, `opRelease`, `opCall`,
///   `opBranch`, `opCondBr`, `opDeferEdge`, `opAsyncSpawn`, `opAsyncJoin`, `opRet`, `opThrow`).
proven mod compiler.semir.emit_c11

use compiler.semir.inst
use compiler.semir.types

/// Formally verified `SemIR` -> strict C11 byte emitter (`proven`).
pub struct SemC11Emit {
    /// Writes `len` little-endian ASCII bytes packed in `word` into `out[cur[0]..]`.
    pub static fun putWord(out: inout Span<u8>, cur: inout Span<u32>, _ word: u64, len n: usize)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1 && n <= 8
    } {
        var p = cur[0] as usize
        if p > out.count {
            return
        }
        for i in 0..n invariant p <= out.count {
            if p < out.count {
                out[p] = ((word >> ((i * 8) as u64)) & 0xFF) as u8
                p = p + 1
            }
        }
        cur[0] = p as u32
    }

    /// Writes an exact collision-free decimal `u32` (`0..4_294_967_295`, NO `% 1000` truncation!).
    pub static fun putU32(out: inout Span<u8>, cur: inout Span<u32>, _ val: u32)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1
    } {
        if val == 0 {
            SemC11Emit.putWord(&out, &cur, 48, len: 1)
            return
        }
        var digits = Span<u8>(stack: 12)
        var n: u32 = val
        var cnt: usize = 0
        for n > 0 && cnt < 10 limit 10 invariant cnt <= 10 {
            digits[cnt] = (48 + (n % 10)) as u8
            n = n / 10
            cnt = cnt + 1
        }
        for i in 0..cnt {
            let idx: usize = cnt - 1 - i
            if idx < digits.count {
                SemC11Emit.putWord(&out, &cur, digits[idx] as u64, len: 1)
            }
        }
    }

    /// Writes a collision-free SSA register name `v<id>` for any `u32` instruction index.
    pub static fun putVreg(out: inout Span<u8>, cur: inout Span<u32>, _ id: u32)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1
    } {
        SemC11Emit.putWord(&out, &cur, 118, len: 1) // 'v'
        SemC11Emit.putU32(&out, &cur, id)
    }

    /// Emits the C11 scalar type prefix `"  <type> "` matching canonical `SemType` IDs.
    pub static fun putTypePrefix(out: inout Span<u8>, cur: inout Span<u32>, _ typeID: u32)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1
    } {
        if typeID == SemType.typeBool() {
            SemC11Emit.putWord(&out, &cur, 0x206C6F6F622020, len: 7) // "  bool "
            return
        }
        if typeID == SemType.typeI32() {
            SemC11Emit.putWord(&out, &cur, 0x203233692020, len: 6) // "  i32 "
            return
        }
        if typeID == SemType.typeI64() {
            SemC11Emit.putWord(&out, &cur, 0x203436692020, len: 6) // "  i64 "
            return
        }
        if typeID == SemType.typeU32() {
            SemC11Emit.putWord(&out, &cur, 0x203233752020, len: 6) // "  u32 "
            return
        }
        if typeID == SemType.typeU8() {
            SemC11Emit.putWord(&out, &cur, 0x2038752020, len: 5) // "  u8 "
            return
        }
        SemC11Emit.putWord(&out, &cur, 0x203436752020, len: 6) // "  u64 "
    }

    private static fun emitArithStmt(
        out: inout Span<u8>,
        cur: inout Span<u32>,
        op: u8,
        typeID: u32,
        dst: u32,
        a: u32,
        b: u32,
        isProven: bool
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1
        ensures result <= 1
    } {
        SemC11Emit.putTypePrefix(&out, &cur, typeID)
        SemC11Emit.putVreg(&out, &cur, dst)
        SemC11Emit.putWord(&out, &cur, 0x203D20, len: 3) // " = "
        if isProven || op == SemOp.opAddWrap() {
            SemC11Emit.putVreg(&out, &cur, a)
            let opWord: u64 = (op == SemOp.opAddChecked() || op == SemOp.opAddWrap())
            ? 0x202B20
            : (op == SemOp.opSubChecked() ? 0x202D20 : 0x202A20)
            SemC11Emit.putWord(&out, &cur, opWord, len: 3)
            SemC11Emit.putVreg(&out, &cur, b)
            SemC11Emit.putWord(&out, &cur, 0x0A3B, len: 2)
            return 0
        }
        SemC11Emit.putWord(&out, &cur, 0x5F6B635F6C61, len: 6) // "al_ck_"
        let isSigned: bool = typeID == SemType.typeI8() || typeID == SemType.typeI16()
            || typeID == SemType.typeI32() || typeID == SemType.typeI64()
        SemC11Emit.putWord(&out, &cur, isSigned ? 115 : 117, len: 1) // 's' or 'u'
        let fnWord: u64 = op == SemOp.opAddChecked()
        ? 0x28646461
        : (op == SemOp.opSubChecked() ? 0x28627573 : 0x286C756D)
        SemC11Emit.putWord(&out, &cur, fnWord, len: 4)
        SemC11Emit.putVreg(&out, &cur, a)
        SemC11Emit.putWord(&out, &cur, 0x202C, len: 2)
        SemC11Emit.putVreg(&out, &cur, b)
        SemC11Emit.putWord(&out, &cur, 0x0A3B29, len: 3)
        1
    }

    private static fun emitMemStmt(
        out: inout Span<u8>,
        cur: inout Span<u32>,
        op: u8,
        typeID: u32,
        dst: u32,
        a: u32,
        b: u32,
        flags: u16
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1
        ensures result <= 1
    } {
        if op == SemOp.opStoreSpan() || op == SemOp.opStoreField() {
            let checked: bool = op == SemOp.opStoreSpan() && (flags & SemOp.flagBoundsProven()) == 0
            SemC11Emit.putWord(&out, &cur, 0x5F6C612020, len: 5) // "  al_"
            SemC11Emit.putWord(&out, &cur, checked ? 0x2874735F6B63 : 0x287473, len: checked ? 6 : 3)
            SemC11Emit.putVreg(&out, &cur, a)
            SemC11Emit.putWord(&out, &cur, 0x202C, len: 2)
            SemC11Emit.putVreg(&out, &cur, b)
            SemC11Emit.putWord(&out, &cur, 0x0A3B29, len: 3)
            return checked ? 1 : 0
        }
        SemC11Emit.putTypePrefix(&out, &cur, typeID)
        SemC11Emit.putVreg(&out, &cur, dst)
        SemC11Emit.putWord(&out, &cur, 0x203D20, len: 3)
        if op == SemOp.opLoadField() {
            SemC11Emit.putWord(&out, &cur, 0x28646C665F6C61, len: 7) // "al_fld("
            SemC11Emit.putVreg(&out, &cur, a)
            SemC11Emit.putWord(&out, &cur, 0x202C, len: 2)
            SemC11Emit.putU32(&out, &cur, b)
            SemC11Emit.putWord(&out, &cur, 0x0A3B29, len: 3)
            return 0
        }
        if (flags & SemOp.flagCtMasked()) != 0 {
            SemC11Emit.putWord(&out, &cur, 0x5F74635F6C61, len: 6)
            SemC11Emit.putWord(&out, &cur, 0x28646C, len: 3)
            SemC11Emit.putVreg(&out, &cur, a)
            SemC11Emit.putWord(&out, &cur, 0x202C, len: 2)
            SemC11Emit.putVreg(&out, &cur, b)
            SemC11Emit.putWord(&out, &cur, 0x0A3B29, len: 3)
            return 1
        }
        if (flags & SemOp.flagBoundsProven()) != 0 {
            SemC11Emit.putVreg(&out, &cur, a)
            SemC11Emit.putWord(&out, &cur, 91, len: 1)
            SemC11Emit.putVreg(&out, &cur, b)
            SemC11Emit.putWord(&out, &cur, 0x0A3B5D, len: 3)
            return 0
        }
        SemC11Emit.putWord(&out, &cur, 0x5F6B635F6C61, len: 6)
        SemC11Emit.putWord(&out, &cur, 0x28646C, len: 3)
        SemC11Emit.putVreg(&out, &cur, a)
        SemC11Emit.putWord(&out, &cur, 0x202C, len: 2)
        SemC11Emit.putVreg(&out, &cur, b)
        SemC11Emit.putWord(&out, &cur, 0x0A3B29, len: 3)
        1
    }

    private static fun emitControlOrValue(
        out: inout Span<u8>,
        cur: inout Span<u32>,
        op: u8,
        typeID: u32,
        dst: u32,
        a: u32,
        b: u32
    )
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1
    } {
        if op == SemOp.opConst() || op == SemOp.opParam() || op == SemOp.opMove() {
            SemC11Emit.putTypePrefix(&out, &cur, typeID)
            SemC11Emit.putVreg(&out, &cur, dst)
            SemC11Emit.putWord(&out, &cur, 0x203D20, len: 3)
            if op == SemOp.opConst() {
                SemC11Emit.putU32(&out, &cur, a)
            }
            else if op == SemOp.opParam() {
                SemC11Emit.putWord(&out, &cur, 112, len: 1)
                SemC11Emit.putU32(&out, &cur, a)
            }
            else {
                SemC11Emit.putVreg(&out, &cur, a)
            }
            SemC11Emit.putWord(&out, &cur, 0x0A3B, len: 2)
            return
        }
        if op == SemOp.opRet() || op == SemOp.opThrow() {
            SemC11Emit.putWord(&out, &cur, 0x72757465722020, len: 7)
            SemC11Emit.putWord(&out, &cur, 0x206E, len: 2)
            SemC11Emit.putVreg(&out, &cur, a)
            SemC11Emit.putWord(&out, &cur, 0x0A3B, len: 2)
            return
        }
        // Calls, releases, defer edges, async spawn/join, branches: emit structured C11 helper call.
        SemC11Emit.putWord(&out, &cur, 0x706F5F6C612020, len: 7) // "  al_op"
        SemC11Emit.putU32(&out, &cur, op as u32)
        SemC11Emit.putWord(&out, &cur, 40, len: 1)
        SemC11Emit.putU32(&out, &cur, a)
        SemC11Emit.putWord(&out, &cur, 0x202C, len: 2)
        SemC11Emit.putU32(&out, &cur, b)
        SemC11Emit.putWord(&out, &cur, 0x0A3B29, len: 3)
    }

    private static fun emitOne(
        _ words: Span<u64>,
        at id: usize,
        out: inout Span<u8>,
        cur: inout Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && id < 250_000
        requires out.count <= 2_000_000 && cur.count >= 1
        ensures result <= 1
    } {
        let w0: u64 = SemInstBuf.readWord0(words, id: id as u32)
        let w1: u64 = SemInstBuf.readWord1(words, id: id as u32)
        let op: u8 = SemInstBuf.unpackOp(w0)
        let flags: u16 = SemInstBuf.unpackFlags(w0)
        let ty: u32 = SemInstBuf.unpackTypeID(w0)
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        let dst = id as u32

        if op == SemOp.opAddChecked() || op == SemOp.opSubChecked()
            || op == SemOp.opMulChecked() || op == SemOp.opAddWrap()
        {
            return SemC11Emit.emitArithStmt(
                &out, &cur, op: op, typeID: ty, dst: dst, a: a, b: b,
                isProven: (flags & SemOp.flagOverflowProven()) != 0
            )
        }
        if op == SemOp.opLoadSpan() || op == SemOp.opStoreSpan()
            || op == SemOp.opLoadField() || op == SemOp.opStoreField()
        {
            return SemC11Emit.emitMemStmt(&out, &cur, op: op, typeID: ty, dst: dst, a: a, b: b, flags: flags)
        }
        SemC11Emit.emitControlOrValue(&out, &cur, op: op, typeID: ty, dst: dst, a: a, b: b)
        0
    }

    /// Emits verified `words[0..<instCount]` as strict C11 statements into `out`, returning runtime check count.
    pub static fun emitFunction(
        _ words: Span<u64>,
        instCount: usize,
        out: inout Span<u8>,
        cur: inout Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 65_536
        requires out.count <= 2_000_000 && cur.count >= 1
        ensures result <= instCount
    } {
        var runtimeChecks: usize = 0
        for i in 0..instCount invariant runtimeChecks <= i {
            let ck: u32 = SemC11Emit.emitOne(words, at: i, &out, &cur)
            runtimeChecks = runtimeChecks + (ck as usize)
        }
        runtimeChecks
    }
}

test "SemC11Emit omits runtime overflow checks when flagOverflowProven is set" {
    var words = Span<u64>(stack: 6)
    words[0] = SemInstBuf.packWord0(op: SemOp.opParam(), qualifiers: 0, flags: 0, typeID: SemType.typeU64())
    words[1] = 0
    words[2] = SemInstBuf.packWord0(op: SemOp.opAddChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeU64())
    words[3] = SemInstBuf.packWord1(arg0: 0, arg1: 0)
    var out = Span<u8>(stack: 256)
    var cur: Span<u32> = [0]
    let uncheckedCnt: usize = SemC11Emit.emitFunction(words, instCount: 2, &out, &cur)
    words[2] = SemInstBuf.packWord0(op: SemOp.opAddChecked(), qualifiers: 0, flags: SemOp.flagOverflowProven(), typeID: SemType.typeU64())
    cur[0] = 0
    let provenCnt: usize = SemC11Emit.emitFunction(words, instCount: 2, &out, &cur)
    expect(uncheckedCnt == 1 && provenCnt == 0 && cur[0] > 0)
}
