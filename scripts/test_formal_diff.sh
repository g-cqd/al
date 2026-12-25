#!/usr/bin/env bash
# Differential Oracle Soundness Fuzzer for `al` `std/formal/` (ADR Pillar 4).
#
# Generates randomized queries across 6 formal engines with exact Python ground-truth oracles
# and runs them through `al test --auto`:
#   1. `QF_BV` (`bvsdiv`/`bvsrem`/`bvudiv`/`bvurem` incl. `/0`) via reusable `SmtWorkspace` 12 MiB slabs
#   2. `SimplexLra` vs Python exact `fractions.Fraction`
#   3. `LlvmIrLift` signed constants & `LlvmTv.verifyNuwAdd8`
#   4. `Arm64Lift` `ADD`/`SUB` `imm12` + `LSL #12`
#   5. `FarkasKernel` + `ModelEvalKernel.verifyRationalLraModel` vs exact `fractions.Fraction`
#   6. `OctagonWitness` + `DiffSpfa` parity-tightened sum bounds & witness replay
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AL_BIN="${AL_BIN:-$HOME/.local/bin/al}"
if [ ! -x "$AL_BIN" ]; then
    AL_BIN="$ROOT/build/al"
fi
SEED="${AL_FORMAL_FUZZ_SEED:-20261225}"
CASES="${AL_FORMAL_FUZZ_CASES:-24}"

TMP="$(mktemp -d /tmp/al-formal-diff.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

python3 - "$SEED" "$CASES" "$TMP/diff_oracle_test.al" << 'PYEOF'
import random, sys
from fractions import Fraction

seed = int(sys.argv[1])
cases = int(sys.argv[2])
out_path = sys.argv[3]
rng = random.Random(seed)

lines = [
    "proven mod al.tests.formal_diff_oracle",
    "",
    "use al.std.formal.arm64_lift",
    "use al.std.formal.checked_math",
    "use al.std.formal.euf",
    "use al.std.formal.farkas",
    "use al.std.formal.llvm_ir_lift",
    "use al.std.formal.llvm_tv",
    "use al.std.formal.model_eval",
    "use al.std.formal.octagon_witness",
    "use al.std.formal.simplex_lra",
    "use al.std.formal.smt_solver",
    "use al.std.formal.smt_workspace",
    "use al.std.formal.tactics",
    "use al.std.formal.verdict",
    "",
    'suite "Differential Oracle Fuzzing — std/formal/ vs Python Exact Reference" {',
]

# 1. Randomized 8-bit QF_BV via reusable SmtWorkspace slabs (fuzzing both semantics & slab reuse!)
lines.append('    test "QF_BV randomized bvsdiv/bvsrem/bvudiv/bvurem match Python exact semantics over reused SmtWorkspace" {')
lines.append("        var bitPool = Span<u32>(heap: SmtWorkspace.bitPoolCap)")
lines.append("        var cnf = Span<u32>(heap: SmtWorkspace.cnfCap)")
lines.append("        var rupBuf = Span<u32>(heap: SmtWorkspace.rupCap)")
lines.append("        var model = Span<u64>(stack: 8)")
lines.append("        var stats: Span<u32> = [0, 0, 0, 0]")
for i in range(cases):
    a = rng.randint(0, 255)
    b = 0 if i % 4 == 0 else rng.randint(0, 255)
    sa = a - 256 if a >= 128 else a
    sb = b - 256 if b >= 128 else b
    if b == 0:
        sdiv = 1 if sa < 0 else 255
        srem = a
        udiv = 255
        urem = a
    else:
        q = int(abs(sa) // abs(sb)) * (-1 if (sa < 0) ^ (sb < 0) else 1)
        sdiv = q & 0xFF
        srem = (sa - q * sb) & 0xFF
        udiv = (a // b) & 0xFF
        urem = (a % b) & 0xFF
    q_smt = (
        f"(set-logic QF_BV)"
        f"(assert (= (bvsdiv (_ bv{a} 8) (_ bv{b} 8)) (_ bv{sdiv} 8)))"
        f"(assert (= (bvsrem (_ bv{a} 8) (_ bv{b} 8)) (_ bv{srem} 8)))"
        f"(assert (= (bvudiv (_ bv{a} 8) (_ bv{b} 8)) (_ bv{udiv} 8)))"
        f"(assert (= (bvurem (_ bv{a} 8) (_ bv{b} 8)) (_ bv{urem} 8)))"
        f"(check-sat)"
    )
    lines.append(f'        let q{i}: Span<u8> = b"{q_smt}"')
    lines.append(f"        expect(SmtSolver.checkScriptWithSlabs(q{i}, srcLen: q{i}.count, maxConflicts: 2000, certifyRup: true, &bitPool, &cnf, &rupBuf, &model, &stats) == 1)")
lines.append("        bitPool.deallocate()")
lines.append("        cnf.deallocate()")
lines.append("        rupBuf.deallocate()")
lines.append("    }")

# 2. Randomized 1D QF_LRA differential checks vs exact Python Fraction
lines.append('    test "SimplexLra matches exact Python Fraction oracle across randomized boxes & inequalities" {')
lines.append("        var num = Span<i64>(stack: 4)")
lines.append("        var den = Span<i64>(stack: 4)")
for i in range(cases):
    lo = rng.randint(-500, 500)
    hi = lo + rng.randint(-50, 300)
    a1 = rng.choice([-3, -2, -1, 1, 2, 3])
    b1 = rng.randint(-1000, 1000)
    a2 = rng.choice([-3, -2, -1, 1, 2, 3])
    b2 = rng.randint(-1000, 1000)
    cur_lo = Fraction(lo)
    cur_hi = Fraction(hi)
    for a, b in [(a1, b1), (a2, b2)]:
        if a > 0:
            cur_hi = min(cur_hi, Fraction(b, a))
        else:
            cur_lo = max(cur_lo, Fraction(b, a))
    is_sat = cur_lo <= cur_hi
    lines.append(
        f"        let v{i}: ProofVerdict = SimplexLra.checkLraVerdict("
        f"nVars: 1, nRows: 2, [{a1}, {a2}], [{b1}, {b2}], [{lo}], [{hi}], &num, &den)"
    )
    if is_sat:
        lines.append(f"        expect(v{i}.isRefuted)")
    else:
        lines.append(f"        expect(v{i}.isProven)")
lines.append("    }")

# 3. Randomized LlvmIrLift negative/positive constant & nuw differential checks
lines.append('    test "LlvmIrLift randomized signed-constant & nuw refinement matches Python arithmetic" {')
lines.append("        var model = Span<u64>(stack: 8)")
lines.append("        var stats = Span<u32>(stack: 4)")
lines.append('        let empty: Span<u8> = ""')
for i in range(min(cases, 12)):
    k = rng.randint(1, 120)
    src_ir = f"  %0 = add i8 %p0, -{k}\\n  ret i8 %0\\n"
    tgt_ir = f"  %0 = sub i8 %p0, {k}\\n  ret i8 %0\\n"
    lines.append(f'        let s{i}: Span<u8> = "{src_ir}"')
    lines.append(f'        let t{i}: Span<u8> = "{tgt_ir}"')
    lines.append(f"        expect(LlvmIrLift.validateBodies(s{i}, srcLen: s{i}.count, t{i}, tgtLen: t{i}.count, empty, preLen: 0, bits: 8, &model, &stats) == TvVerdict.certified)")
    xm = rng.randint(10, 220)
    ym = rng.randint(10, 220)
    expected = "TvVerdict.certified" if (xm + ym <= 255) else "TvVerdict.refuted"
    lines.append(f"        expect(LlvmTv.verifyNuwAdd8(xMax: {xm}, yMax: {ym}, &model, &stats) == {expected})")
lines.append("    }")

# 4. Randomized Arm64Lift ADD/SUB imm (with and without LSL #12!) differential checks
lines.append('    test "Arm64Lift randomized ADD/SUB imm12 & LSL#12 encodings match exact 16-bit BV specs" {')
lines.append("        var model = Span<u64>(stack: 8)")
lines.append("        var stats = Span<u32>(stack: 4)")
lines.append('        let empty: Span<u8> = ""')
for i in range(min(cases, 12)):
    imm12 = rng.randint(1, 15)
    sh = i & 1
    is_sub = (i >> 1) & 1
    op_bits = 0xD100_0000 if is_sub else 0x9100_0000
    insn = op_bits | (sh << 22) | (imm12 << 10)
    eff = (imm12 << 12) if sh else imm12
    smt_op = "bvsub" if is_sub else "bvadd"
    lines.append(f"        let c{i}: Span<u32> = [0x{insn:08X}, 0xD65F_03C0]")
    lines.append(f'        let sp{i}: Span<u8> = "({smt_op} p0 (_ bv{eff} 16))"')
    lines.append(f"        expect(Arm64Lift.certifyArm64AgainstSpec(c{i}, insnCount: 2, empty, preLen: 0, sp{i}, specLen: sp{i}.count, bits: 16, &model, &stats) == TvVerdict.certified)")
lines.append("    }")

# 5. Randomized FarkasKernel + ModelEvalKernel differential checks vs exact Python Fraction
lines.append('    test "FarkasKernel & ModelEvalKernel match exact Python Fraction dual/primal oracle" {')
for i in range(cases):
    a11 = rng.randint(-5, 5)
    a12 = rng.randint(-5, 5)
    a21 = rng.randint(-5, 5)
    a22 = rng.randint(-5, 5)
    b1 = rng.randint(-20, 20)
    b2 = rng.randint(-20, 20)
    lo1, lo2 = rng.randint(-10, 5), rng.randint(-10, 5)
    hi1, hi2 = lo1 + rng.randint(0, 15), lo2 + rng.randint(0, 15)
    y1, y2 = rng.randint(0, 5), rng.randint(0, 5)
    c1 = y1 * a11 + y2 * a21
    c2 = y1 * a12 + y2 * a22
    rhs = y1 * b1 + y2 * b2
    lhs_min = (c1 * lo1 if c1 >= 0 else c1 * hi1) + (c2 * lo2 if c2 >= 0 else c2 * hi2)
    want_f = "isProven" if rhs < lhs_min else "isRefuted"
    lines.append(
        f"        let f{i}: ProofVerdict = FarkasKernel.verifyInfeasible("
        f"nVars: 2, nRows: 2, [{a11}, {a12}, {a21}, {a22}], [{b1}, {b2}], [{lo1}, {lo2}], [{hi1}, {hi2}], dualY: [{y1}, {y2}])"
    )
    lines.append(f"        expect(f{i}.{want_f})")
    # Primal candidate check at midpoint (lo + hi) / 2
    x1 = Fraction(lo1 + hi1, 2)
    x2 = Fraction(lo2 + hi2, 2)
    sat_m = (a11 * x1 + a12 * x2 <= b1) and (a21 * x1 + a22 * x2 <= b2)
    want_m = "isProven" if sat_m else "isRefuted"
    lines.append(
        f"        let m{i}: ProofVerdict = ModelEvalKernel.verifyRationalLraModel("
        f"nVars: 2, nRows: 2, [{a11}, {a12}, {a21}, {a22}], [{b1}, {b2}], [{lo1}, {lo2}], [{hi1}, {hi2}], [{lo1 + hi1}, {lo2 + hi2}], [2, 2])"
    )
    lines.append(f"        expect(m{i}.{want_m})")
lines.append("    }")

# 6. Randomized OctagonWitness parity-tightened sum bounds & exact witness replay
lines.append('    test "OctagonWitness & DiffSpfa parity-tightened sum bounds match Python floor-div-2 oracle" {')
lines.append("        var pU = Span<u32>(stack: 8)")
lines.append("        var pV = Span<u32>(stack: 8)")
lines.append("        var lens: Span<usize> = [0, 0]")
for i in range(cases):
    w_u = rng.randint(-40, 40)
    w_v = rng.randint(-40, 40)
    tight = (w_u // 2) + (w_v // 2)
    lines.append(
        f"        let ok{i}: ProofVerdict = OctagonWitness.proveSumCertified("
        f"numVars: 2, edgeCount: 2, [1, 3], [0, 2], [{w_u}, {w_v}], u: 0, v: 1, bound: {tight}, &pU, &pV, &lens)"
    )
    lines.append(
        f"        let bad{i}: ProofVerdict = OctagonWitness.replayTightenedSum("
        f"numVars: 2, edgeCount: 2, [1, 3], [0, 2], [{w_u}, {w_v}], u: 0, v: 1, bound: {tight - 1}, pU, lenU: lens[0], pV, lenV: lens[1])"
    )
    lines.append(f"        expect(ok{i}.isProven && lens[0] == 1 && lens[1] == 1 && bad{i}.isRefuted)")
lines.append("    }")

lines.append("}")
with open(out_path, "w") as f:
    f.write("\n".join(lines) + "\n")
PYEOF

echo "=== Running Differential Formal Oracle Suite (seed=$SEED, cases=$CASES, 6 theories) ==="
"$AL_BIN" test --auto "$TMP/diff_oracle_test.al"
echo "PASS: Differential formal oracle suite (6 theories x $CASES randomized cases) matched 100%!"
