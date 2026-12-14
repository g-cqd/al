/// Formally verified Proof-Guided `SemIR` -> Strict C11 Emitter (`proven`, SH-5 Wheeler DDC Parity).
///
/// Lowers verified `SemInstBuf` into flat ASCII C11 bytes (`out: Span<u8>`) with proof-guided check elision:
/// - `flagOverflowProven == 1` -> direct `v2 = v0 + v1;`
/// - `flagOverflowProven == 0` -> checked `al_ck_add(v0, v1)` helper (never silently wraps or invokes UB!)
/// - `flagBoundsProven == 1` -> direct `v2 = s[i];`
/// - `flagBoundsProven == 0` -> `al_ck_load(s, i)` bounds-trapping helper (or `al_ct_load` when `flagCtMasked == 1`)
proven mod bootstrap.semir.emit_c11

use bootstrap.semir.types
use bootstrap.semir.inst

/// Formally verified `SemIR` -> strict C11 byte emitter (`proven`).
pub struct SemC11Emit {
    /// Writes `len` little-endian ASCII bytes packed in `word` into `out[cur[0]..]`.
    pub fun putWord(mut out: Span<u8>, mut cur: Span<u32>, _ word: u64, len n: usize)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1 && n <= 8
    } {
        var p: usize = cur[0] as usize
        if p > out.count { return }
        for i in 0..n invariant p <= out.count {
            if p < out.count {
                out[p] = ((word >> ((i * 8) as u64)) & 0xFF) as u8
                p = p + 1
            }
        }
        cur[0] = p as u32
    }

    /// Writes a compact decimal SSA register name `v<id>` (`id < 1000`).
    pub fun putVreg(mut out: Span<u8>, mut cur: Span<u32>, _ id: u32)
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1
    } {
        SemC11Emit.putWord(mut out, mut cur, 118, len: 1)  // 'v'
        let v: u32 = id % 1000
        if v >= 100 {
            SemC11Emit.putWord(mut out, mut cur, (48 + (v / 100)) as u64, len: 1)
        }
        if v >= 10 {
            SemC11Emit.putWord(mut out, mut cur, (48 + ((v / 10) % 10)) as u64, len: 1)
        }
        SemC11Emit.putWord(mut out, mut cur, (48 + (v % 10)) as u64, len: 1)
    }

    private fun emitArithStmt(
        mut out: Span<u8>,
        mut cur: Span<u32>,
        op: u8,
        dst: u32,
        a: u32,
        b: u32,
        isProven: bool
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1
        ensures  result <= 1
    } {
        SemC11Emit.putWord(mut out, mut cur, 0x203436752020, len: 6)  // "  u64 "
        SemC11Emit.putVreg(mut out, mut cur, dst)
        SemC11Emit.putWord(mut out, mut cur, 0x203D20, len: 3)  // " = "
        if isProven {
            SemC11Emit.putVreg(mut out, mut cur, a)
            let opWord: u64 = op == SemOp.opAddChecked()
                ? 0x202B20
                : (op == SemOp.opSubChecked() ? 0x202D20 : 0x202A20)
            SemC11Emit.putWord(mut out, mut cur, opWord, len: 3)
            SemC11Emit.putVreg(mut out, mut cur, b)
            SemC11Emit.putWord(mut out, mut cur, 0x0A3B, len: 2)  // ";\n"
            return 0
        }
        // Unproven checked math: emit `al_ck_add(` / `al_ck_sub(` / `al_ck_mul(`
        SemC11Emit.putWord(mut out, mut cur, 0x5F6B635F6C61, len: 6)  // "al_ck_"
        let fnWord: u64 = op == SemOp.opAddChecked()
            ? 0x28646461
            : (op == SemOp.opSubChecked() ? 0x28627573 : 0x286C756D)
        SemC11Emit.putWord(mut out, mut cur, fnWord, len: 4)
        SemC11Emit.putVreg(mut out, mut cur, a)
        SemC11Emit.putWord(mut out, mut cur, 0x202C, len: 2)  // ", "
        SemC11Emit.putVreg(mut out, mut cur, b)
        SemC11Emit.putWord(mut out, mut cur, 0x0A3B29, len: 3)  // ");\n"
        1
    }

    private fun emitLoadStmt(
        mut out: Span<u8>,
        mut cur: Span<u32>,
        dst: u32,
        base: u32,
        idx: u32,
        flags: u16
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires out.count <= 2_000_000 && cur.count >= 1
        ensures  result <= 1
    } {
        SemC11Emit.putWord(mut out, mut cur, 0x203436752020, len: 6)  // "  u64 "
        SemC11Emit.putVreg(mut out, mut cur, dst)
        SemC11Emit.putWord(mut out, mut cur, 0x203D20, len: 3)  // " = "
        if (flags & SemOp.flagCtMasked()) != 0 {
            SemC11Emit.putWord(mut out, mut cur, 0x5F74635F6C61, len: 6)  // "al_ct_"
            SemC11Emit.putWord(mut out, mut cur, 0x28646C, len: 3)  // "ld("
            SemC11Emit.putVreg(mut out, mut cur, base)
            SemC11Emit.putWord(mut out, mut cur, 0x202C, len: 2)
            SemC11Emit.putVreg(mut out, mut cur, idx)
            SemC11Emit.putWord(mut out, mut cur, 0x0A3B29, len: 3)
            return 1
        }
        if (flags & SemOp.flagBoundsProven()) != 0 {
            SemC11Emit.putVreg(mut out, mut cur, base)
            SemC11Emit.putWord(mut out, mut cur, 91, len: 1)  // "["
            SemC11Emit.putVreg(mut out, mut cur, idx)
            SemC11Emit.putWord(mut out, mut cur, 0x0A3B5D, len: 3)  // "];\n"
            return 0
        }
        SemC11Emit.putWord(mut out, mut cur, 0x5F6B635F6C61, len: 6)  // "al_ck_"
        SemC11Emit.putWord(mut out, mut cur, 0x28646C, len: 3)  // "ld("
        SemC11Emit.putVreg(mut out, mut cur, base)
        SemC11Emit.putWord(mut out, mut cur, 0x202C, len: 2)
        SemC11Emit.putVreg(mut out, mut cur, idx)
        SemC11Emit.putWord(mut out, mut cur, 0x0A3B29, len: 3)
        1
    }

    private fun emitOne(
        _ words: Span<u64>,
        at id: usize,
        mut out: Span<u8>,
        mut cur: Span<u32>
    ) -> u32
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && id < 250_000
        requires out.count <= 2_000_000 && cur.count >= 1
        ensures  result <= 1
    } {
        let w0: u64 = SemInstBuf.readWord0(words, id: id as u32)
        let w1: u64 = SemInstBuf.readWord1(words, id: id as u32)
        let op: u8 = SemInstBuf.unpackOp(w0)
        let flags: u16 = SemInstBuf.unpackFlags(w0)
        let a: u32 = SemInstBuf.unpackArg0(w1)
        let b: u32 = SemInstBuf.unpackArg1(w1)
        let dst: u32 = id as u32

        if op == SemOp.opAddChecked() || op == SemOp.opSubChecked() || op == SemOp.opMulChecked() {
            return SemC11Emit.emitArithStmt(
                mut out, mut cur, op: op, dst: dst, a: a, b: b,
                isProven: (flags & SemOp.flagOverflowProven()) != 0
            )
        }
        if op == SemOp.opLoadSpan() {
            return SemC11Emit.emitLoadStmt(mut out, mut cur, dst: dst, base: a, idx: b, flags: flags)
        }
        if op == SemOp.opRet() {
            SemC11Emit.putWord(mut out, mut cur, 0x72757465722020, len: 7)  // "  retur"
            SemC11Emit.putWord(mut out, mut cur, 0x206E, len: 2)  // "n "
            SemC11Emit.putVreg(mut out, mut cur, a)
            SemC11Emit.putWord(mut out, mut cur, 0x0A3B, len: 2)  // ";\n"
        }
        0
    }

    /// Emits verified `words[0..<instCount]` as strict C11 statements into `out`, returning runtime check count.
    pub fun emitFunction(
        _ words: Span<u64>,
        instCount: usize,
        mut out: Span<u8>,
        mut cur: Span<u32>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires words.count <= 2_000_000 && instCount <= 65_536
        requires out.count <= 2_000_000 && cur.count >= 1
        ensures  result <= instCount
    } {
        var runtimeChecks: usize = 0
        for i in 0..instCount invariant runtimeChecks <= i {
            let ck: u32 = SemC11Emit.emitOne(words, at: i, mut out, mut cur)
            runtimeChecks = runtimeChecks + (ck as usize)
        }
        runtimeChecks
    }
}
