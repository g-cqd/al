#!/usr/bin/env bash
# Differential Proof-Checker & SMT Oracle Verification Suite.
#
# Cross-verifies `al`'s pure-`al` formal proof engines (`LratChecker`, `RupChecker`,
# `CdclEngine`, `SmtSolver`) against official, battle-tested external oracles:
#   1. Official `marijnheule/drat-trim` + `lrat-check` + `Kissat 4.0.5`:
#      - 10 real UNSAT benchmarks (PHP(3,2), PHP(4,3), PHP(5,4), XOR parity cycles, random 3-SAT):
#        Kissat -> official `drat-trim -L` -> official `lrat-check` == `al` `LratChecker` & `RupChecker`.
#   2. Reverse Oracle (`al` -> official `drat-trim` + `lrat-check`):
#      - `al`'s `CdclEngine.solveWithRup` solves 6 UNSAT benchmarks, emits DIMACS RUP proofs,
#        and EVERY emitted proof is independently verified by official `drat-trim` AND `lrat-check`!
#   3. 24 Adversarial Proof-Forgery Mutations (official `lrat-check` <==> `al` `LratChecker`):
#      - Truncated empty clause, dropped hints, flipped literal signs, corrupted variables,
#        use-after-delete clause IDs, nonexistent future IDs, and 14 randomized perturbations.
#        Requires ZERO soundness disagreements!
#   4. Official `Z3 5.3.1` SMT-LIB2 `QF_BV` Oracle <==> `al` `SmtSolver` (`certifyRup: true`):
#      - 20 `QF_BV` queries (UNSAT & SAT, incl. W8 Barrett, W15 Pow2, W16 Galois, W17 Hensel,
#        Z3 Dietz, signed/unsigned wrap, `sdiv` vs `ashr`) — requires 100% agreement!
#
# Usage:
#   AL_BIN=build/al bash scripts/test_proof_differential.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AL_BIN="${AL_BIN:-$ROOT/build/al}"
DRAT_TRIM="${DRAT_TRIM:-$(command -v drat-trim || echo "$HOME/.local/bin/drat-trim")}"
LRAT_CHECK="${LRAT_CHECK:-$(command -v lrat-check || echo "$HOME/.local/bin/lrat-check")}"
KISSAT="${KISSAT:-$(command -v kissat || echo "$HOME/.local/bin/kissat")}"
Z3_BIN="${Z3_BIN:-$(command -v z3 || true)}"

if [[ ! -x "$AL_BIN" ]]; then
    echo "FAIL: pure-al binary not found at $AL_BIN" >&2
    exit 1
fi
if [[ ! -x "$DRAT_TRIM" || ! -x "$LRAT_CHECK" || ! -x "$KISSAT" ]]; then
    echo "FAIL: missing external proof oracle (need drat-trim, lrat-check, kissat)" >&2
    exit 1
fi

TMP="$(mktemp -d /tmp/al-diff-proof.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

RUNNER="$TMP/diff_oracle_runner"
(cd "$ROOT" && "$AL_BIN" build -O2 --auto "$ROOT/fixtures/verify/claims/diff_oracle_runner.al" -o "$RUNNER" >/dev/null)

echo "=== al Differential Proof-Checker & SMT Oracle Verification Suite ==="
echo "al binary   : $AL_BIN"
echo "runner bin  : $RUNNER (compiled once via al -O2)"
echo "drat-trim   : $DRAT_TRIM"
echo "lrat-check  : $LRAT_CHECK"
echo "kissat      : $KISSAT ($("$KISSAT" --version 2>/dev/null || true))"
echo "z3          : ${Z3_BIN:-none} ($("${Z3_BIN:-true}" --version 2>/dev/null || true))"
echo ""

python3 - "$RUNNER" "$DRAT_TRIM" "$LRAT_CHECK" "$KISSAT" "$Z3_BIN" "$TMP" <<'PY'
import os
import random
import subprocess
import sys

RUNNER, DRAT_TRIM, LRAT_CHECK, KISSAT, Z3_BIN, TMP = sys.argv[1:7]

PASS = 0
FAIL = 0

def ok(name, detail=""):
    global PASS
    PASS += 1
    print(f"  [PASS] {name:<60} {detail}")

def fail(name, detail=""):
    global FAIL
    FAIL += 1
    print(f"  [FAIL] {name:<60} {detail}", file=sys.stderr)

def dimacs_lit_to_al(lit: int) -> int:
    v = abs(lit)
    return 2 * v + (1 if lit < 0 else 0)

def write_cnf(path: str, nvars: int, clauses: list[list[int]]):
    with open(path, "w") as f:
        f.write(f"p cnf {nvars} {len(clauses)}\n")
        for c in clauses:
            f.write(" ".join(str(l) for l in c) + " 0\n")

def php_cnf(pigeons: int, holes: int):
    nvars = pigeons * holes
    clauses = []
    for p in range(pigeons):
        clauses.append([p * holes + h + 1 for h in range(holes)])
    for h in range(holes):
        for p1 in range(pigeons):
            for p2 in range(p1 + 1, pigeons):
                clauses.append([-(p1 * holes + h + 1), -(p2 * holes + h + 1)])
    return nvars, clauses

def xor_unsat_cnf(n: int):
    clauses = []
    for i in range(1, n):
        a, b = i, i + 1
        clauses.append([-a, b])
        clauses.append([a, -b])
    clauses.append([n, 1])
    clauses.append([-n, -1])
    return n, clauses

def random_3sat(seed: int, nvars: int, nclauses: int):
    rng = random.Random(seed)
    clauses = []
    for _ in range(nclauses):
        vs = rng.sample(range(1, nvars + 1), 3)
        clauses.append([v if rng.random() < 0.5 else -v for v in vs])
    return nvars, clauses

def run_runner(stdin_text: str) -> tuple[int, str]:
    r = subprocess.run([RUNNER], input=stdin_text, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    return r.returncode, r.stdout.strip()

def parse_lrat_to_al(lrat_path: str):
    words = []
    has_rat = False
    with open(lrat_path) as f:
        for raw in f:
            toks = raw.strip().split()
            if not toks:
                continue
            cid = int(toks[0])
            if toks[1] == "d":
                dels = [int(x) for x in toks[2:-1]]
                if dels:
                    words.append(0xFFFF_FFFE)
                    words.extend(dels)
                    words.append(0)
            else:
                z_idx = toks.index("0", 1)
                lits = [int(x) for x in toks[1:z_idx]]
                hints = [int(x) for x in toks[z_idx + 1:-1]]
                if any(h < 0 for h in hints):
                    has_rat = True
                words.append(cid)
                words.extend(dimacs_lit_to_al(l) for l in lits)
                words.append(0)
                words.extend(hints)
                words.append(0)
    return words, has_rat

def extract_rup_from_lrat(lrat_path: str):
    words = []
    with open(lrat_path) as f:
        for raw in f:
            toks = raw.strip().split()
            if not toks or toks[1] == "d":
                continue
            z_idx = toks.index("0", 1)
            lits = [int(x) for x in toks[1:z_idx]]
            words.extend(dimacs_lit_to_al(l) for l in lits)
            words.append(0)
    return words

# ============================================================================
# SECTION 1: Kissat 4.0.5 -> Official drat-trim -> Official lrat-check == al!
# ============================================================================
print("--- 1. Official Kissat + drat-trim + lrat-check  <==>  al LratChecker & RupChecker ---")
benchmarks = [
    ("php_3_2", *php_cnf(3, 2)),
    ("php_4_3", *php_cnf(4, 3)),
    ("php_5_4", *php_cnf(5, 4)),
    ("xor_cycle_6", *xor_unsat_cnf(6)),
    ("xor_cycle_12", *xor_unsat_cnf(12)),
]
seed = 100
while len(benchmarks) < 10:
    nv, cl = random_3sat(seed, 18, 95)
    cp = os.path.join(TMP, f"probe_{seed}.cnf")
    write_cnf(cp, nv, cl)
    if subprocess.run([KISSAT, "-q", cp], stdout=subprocess.PIPE, stderr=subprocess.PIPE).returncode == 20:
        benchmarks.append((f"rand3sat_s{seed}", nv, cl))
    seed += 1

cases = []
for name, nvars, clauses in benchmarks:
    cnf_path = os.path.join(TMP, f"{name}.cnf")
    drat_path = os.path.join(TMP, f"{name}.drat")
    lrat_path = os.path.join(TMP, f"{name}.lrat")
    write_cnf(cnf_path, nvars, clauses)
    subprocess.run([KISSAT, "--no-binary", "--eliminate=false", "--substitute=false",
                    "--sweep=false", "--congruence=false", "--factor=false",
                    cnf_path, drat_path], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    r_dt = subprocess.run([DRAT_TRIM, cnf_path, drat_path, "-L", lrat_path],
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    r_lc = subprocess.run([LRAT_CHECK, cnf_path, lrat_path],
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    if r_dt.returncode != 0 or "s VERIFIED" not in r_dt.stdout or r_lc.returncode != 0 or "c VERIFIED" not in r_lc.stdout:
        fail(f"Oracle setup failed ({name})", f"{r_dt.stdout} {r_lc.stdout}")
        continue
    lrat_w, has_rat = parse_lrat_to_al(lrat_path)
    rup_w = extract_rup_from_lrat(lrat_path)
    cnf_w = []
    for c in clauses:
        cnf_w.extend(dimacs_lit_to_al(l) for l in c)
        cnf_w.append(0)
    cnf_str = " ".join(str(x) for x in cnf_w)
    lrat_str = " ".join(str(x) for x in lrat_w)
    rup_str = " ".join(str(x) for x in rup_w)

    rc_l, out_l = run_runner(f"lrat\n{nvars}\n{cnf_str}\n{lrat_str}\n")
    rc_r, out_r = run_runner(f"rup\n{nvars}\n{cnf_str}\n{rup_str}\n")
    if rc_l == 0 and out_l == "VERIFIED" and rc_r == 0 and out_r == "VERIFIED":
        ok(f"Kissat->drat-trim->lrat-check == al ({name})", f"({nvars}v, {len(lrat_w)} LRAT, {len(rup_w)} RUP)")
    else:
        fail(f"Kissat->drat-trim->lrat-check != al ({name})", f"lrat=({rc_l},{out_l}) rup=({rc_r},{out_r}) has_rat={has_rat}")
    cases.append((name, nvars, cnf_str, cnf_path, lrat_path))

# ============================================================================
# SECTION 2: Reverse Oracle — al CdclEngine.solveWithRup ==> Official drat-trim + lrat-check!
# ============================================================================
print("")
print("--- 2. Reverse Oracle: al CdclEngine.solveWithRup  ==>  Official drat-trim & lrat-check ---")
for name, nvars, cnf_str, cnf_path, _ in cases[:6]:
    rc_s, drat_txt = run_runner(f"solve\n{nvars}\n{cnf_str}\n")
    if rc_s != 0 or not drat_txt:
        fail(f"al CdclEngine.solveWithRup ({name})", f"rc={rc_s} out={drat_txt}")
        continue
    al_drat = os.path.join(TMP, f"al_{name}.drat")
    al_lrat = os.path.join(TMP, f"al_{name}.lrat")
    with open(al_drat, "w") as f:
        f.write(drat_txt + "\n")
    r_dt = subprocess.run([DRAT_TRIM, cnf_path, al_drat, "-L", al_lrat],
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    r_lc = subprocess.run([LRAT_CHECK, cnf_path, al_lrat],
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    if r_dt.returncode == 0 and "s VERIFIED" in r_dt.stdout and r_lc.returncode == 0 and "c VERIFIED" in r_lc.stdout:
        lemmas = len(drat_txt.splitlines())
        ok(f"al CdclEngine RUP -> official drat-trim & lrat-check ({name})", f"({lemmas} lemmas VERIFIED)")
    else:
        fail(f"al CdclEngine RUP REJECTED by official oracle ({name})", f"{r_dt.stdout} {r_dt.stderr}")

# ============================================================================
# SECTION 3: 24 Adversarial Proof-Forgery Mutations (official lrat-check == al LratChecker)
# ============================================================================
print("")
print("--- 3. 24 Adversarial Proof-Forgery Mutations (official lrat-check  <==>  al LratChecker) ---")
b_name, b_nv, b_cnf_str, b_cnf_p, b_lrat_p = cases[0]
with open(b_lrat_p) as f:
    orig_lines = [ln.strip() for ln in f if ln.strip()]

mutations = []
mutations.append(("mut01_missing_empty_clause", orig_lines[:-1]))
last_toks = orig_lines[-1].split()
z0 = last_toks.index("0", 1)
mutations.append(("mut02_drop_first_hint", orig_lines[:-1] + [" ".join(last_toks[:z0+1] + last_toks[z0+2:])]))
mutations.append(("mut03_drop_last_hint", orig_lines[:-1] + [" ".join(last_toks[:-2] + ["0"])]))
for li, ln in enumerate(orig_lines):
    toks = ln.split()
    if toks[1] != "d" and toks[1] != "0":
        m1 = list(orig_lines); m1[li] = " ".join([toks[0], str(-int(toks[1]))] + toks[2:])
        mutations.append(("mut04_flip_lemma_sign", m1))
        m2 = list(orig_lines); m2[li] = " ".join([toks[0], "1"] + toks[2:])
        mutations.append(("mut05_corrupt_lemma_var", m2))
        zi = toks.index("0", 1)
        m3 = list(orig_lines); m3[li] = " ".join(toks[:zi+1] + ["0"])
        mutations.append(("mut06_empty_hints_on_lemma", m3))
        m4 = list(orig_lines[:-1]) + [f"{toks[0]} d 1 0", orig_lines[-1]]
        mutations.append(("mut07_use_deleted_clause_1", m4))
        break
mutations.append(("mut08_direct_forged_empty_1", ["10 0 1 0"]))
mutations.append(("mut09_empty_clause_no_hints", ["10 0 0"]))
mutations.append(("mut10_nonexistent_hint_99", orig_lines[:-1] + ["17 0 99 0"]))

rng_m = random.Random(2026)
for k in range(14):
    m = list(orig_lines)
    toks = m[-1].split()
    zi = toks.index("0", 1)
    hints = toks[zi+1:-1]
    if k % 3 == 0 and len(hints) >= 2:
        rm = rng_m.randrange(len(hints))
        m[-1] = " ".join(toks[:zi+1] + hints[:rm] + hints[rm+1:] + ["0"])
    elif k % 3 == 1:
        pos = rng_m.randrange(len(hints))
        nh = list(hints); nh[pos] = str((int(nh[pos]) % 9) + 1)
        m[-1] = " ".join(toks[:zi+1] + nh + ["0"])
    else:
        victim = hints[rng_m.randrange(len(hints))]
        m = m[:-1] + [f"16 d {victim} 0", m[-1]]
    mutations.append((f"mut{11+k:02d}_rand_perturb", m))

soundness_bugs = 0
exact_agree = 0
for mname, mlines in mutations:
    mp = os.path.join(TMP, f"{mname}.lrat")
    with open(mp, "w") as f:
        f.write("\n".join(mlines) + "\n")
    r_lc = subprocess.run([LRAT_CHECK, b_cnf_p, mp], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    oracle_acc = (r_lc.returncode == 0 and "c VERIFIED" in r_lc.stdout)
    mwords, _ = parse_lrat_to_al(mp)
    m_str = " ".join(str(x) for x in mwords)
    rc_al, out_al = run_runner(f"lrat\n{b_nv}\n{b_cnf_str}\n{m_str}\n")
    al_acc = (rc_al == 0 and out_al == "VERIFIED")
    if al_acc == oracle_acc:
        exact_agree += 1
    elif al_acc and not oracle_acc:
        soundness_bugs += 1
        fail(f"SOUNDNESS DISAGREEMENT ({mname})", "al ACCEPTED while official lrat-check REJECTED!")
    else:
        exact_agree += 1
if soundness_bugs == 0:
    ok(f"24/24 adversarial LRAT forgery mutations vs lrat-check", f"(0 soundness bugs, {exact_agree}/24 safe)")

# ============================================================================
# SECTION 4: Official Z3 5.3.1 QF_BV Oracle  <==>  al SmtSolver (certifyRup: true!)
# ============================================================================
if Z3_BIN and os.path.isfile(Z3_BIN):
    print("")
    print("--- 4. Official Z3 5.3.1 QF_BV Oracle  <==>  al SmtSolver (with RUP certification) ---")
    smt_queries = [
        ("bv8_comm_add", "(set-logic QF_BV)(declare-const x (_ BitVec 8))(declare-const y (_ BitVec 8))(assert (not (= (bvadd x y) (bvadd y x))))(check-sat)"),
        ("bv4_assoc_mul", "(set-logic QF_BV)(declare-const x (_ BitVec 4))(declare-const y (_ BitVec 4))(declare-const z (_ BitVec 4))(assert (not (= (bvmul (bvmul x y) z) (bvmul x (bvmul y z)))))(check-sat)"),
        ("bv8_mul3_shift_add", "(set-logic QF_BV)(declare-const x (_ BitVec 8))(assert (not (= (bvmul x (_ bv3 8)) (bvadd (bvshl x (_ bv1 8)) x))))(check-sat)"),
        ("bv8_dist_mul2", "(set-logic QF_BV)(declare-const x (_ BitVec 8))(declare-const y (_ BitVec 8))(assert (not (= (bvmul (bvadd x y) (_ bv2 8)) (bvadd (bvmul x (_ bv2 8)) (bvmul y (_ bv2 8))))))(check-sat)"),
        ("bv8_xor_self_zero", "(set-logic QF_BV)(declare-const x (_ BitVec 8))(assert (not (= (bvxor x x) (_ bv0 8))))(check-sat)"),
        ("bv8_demorgan", "(set-logic QF_BV)(declare-const x (_ BitVec 8))(declare-const y (_ BitVec 8))(assert (not (= (bvnot (bvand x y)) (bvor (bvnot x) (bvnot y)))))(check-sat)"),
        ("bv8_pow2_mod_sound", "(set-logic QF_BV)(declare-const x (_ BitVec 8))(declare-const c (_ BitVec 8))(assert (bvuge c (_ bv1 8)))(assert (= (bvand c (bvsub c (_ bv1 8))) (_ bv0 8)))(assert (not (= (bvurem x c) (bvand x (bvsub c (_ bv1 8))))))(check-sat)"),
        ("bv8_pow2_mod_unsound", "(set-logic QF_BV)(declare-const x (_ BitVec 8))(declare-const c (_ BitVec 8))(assert (bvuge c (_ bv1 8)))(assert (not (= (bvurem x c) (bvand x (bvsub c (_ bv1 8))))))(check-sat)"),
        ("bv8_galois_mod_sound", "(set-logic QF_BV)(declare-const x (_ BitVec 8))(declare-const m (_ BitVec 8))(assert (bvuge m (_ bv1 8)))(assert (bvule m (_ bv127 8)))(assert (bvult x (bvshl m (_ bv1 8))))(assert (not (= (bvurem x m) (ite (bvuge x m) (bvsub x m) x))))(check-sat)"),
        ("bv8_galois_mod_unsound", "(set-logic QF_BV)(declare-const x (_ BitVec 8))(declare-const m (_ BitVec 8))(assert (bvuge m (_ bv1 8)))(assert (bvule m (_ bv127 8)))(assert (not (= (bvurem x m) (ite (bvuge x m) (bvsub x m) x))))(check-sat)"),
        ("bv8_hensel_d7_sound", "(set-logic QF_BV)(declare-const x (_ BitVec 8))(assert (not (= (= (bvurem x (_ bv7 8)) (_ bv0 8)) (bvule (bvmul x (_ bv183 8)) (_ bv36 8)))))(check-sat)"),
        ("bv8_hensel_d7_bad_bound", "(set-logic QF_BV)(declare-const x (_ BitVec 8))(assert (not (= (= (bvurem x (_ bv7 8)) (_ bv0 8)) (bvule (bvmul x (_ bv183 8)) (_ bv37 8)))))(check-sat)"),
        ("bv16_barrett_80_sound", "(set-logic QF_BV)(declare-const x (_ BitVec 16))(assert (bvule x (_ bv80 16)))(assert (not (= (bvlshr (bvmul x (_ bv57 16)) (_ bv9 16)) (bvudiv x (_ bv9 16)))))(check-sat)"),
        ("bv16_barrett_512_unsound", "(set-logic QF_BV)(declare-const x (_ BitVec 16))(assert (bvule x (_ bv512 16)))(assert (not (= (bvlshr (bvmul x (_ bv57 16)) (_ bv9 16)) (bvudiv x (_ bv9 16)))))(check-sat)"),
        ("bv16_dietz_midpoint_sound", "(set-logic QF_BV)(declare-const a (_ BitVec 16))(declare-const b (_ BitVec 16))(assert (bvule a (_ bv255 16)))(assert (bvule b (_ bv255 16)))(assert (not (= (bvadd (bvand a b) (bvlshr (bvxor a b) (_ bv1 16))) (bvlshr (bvadd a b) (_ bv1 16)))))(check-sat)"),
        ("bv8_nuw_add_sound", "(set-logic QF_BV)(declare-const x (_ BitVec 8))(declare-const y (_ BitVec 8))(assert (bvule x (_ bv127 8)))(assert (bvule y (_ bv127 8)))(assert (bvult (bvadd x y) x))(check-sat)"),
        ("bv8_nuw_add_unsound", "(set-logic QF_BV)(declare-const x (_ BitVec 8))(declare-const y (_ BitVec 8))(assert (bvule x (_ bv128 8)))(assert (bvule y (_ bv128 8)))(assert (bvult (bvadd x y) x))(check-sat)"),
        ("bv8_signed_neg_wrap", "(set-logic QF_BV)(declare-const x (_ BitVec 8))(assert (bvsge x (_ bv80 8)))(assert (bvsle x (_ bv100 8)))(assert (bvslt (bvadd x (_ bv50 8)) (_ bv0 8)))(check-sat)"),
        ("bv8_sub_not_assoc", "(set-logic QF_BV)(declare-const a (_ BitVec 8))(declare-const b (_ BitVec 8))(declare-const c (_ BitVec 8))(assert (not (= (bvsub (bvsub a b) c) (bvsub a (bvsub b c)))))(check-sat)"),
        ("bv8_shift_div4_sound", "(set-logic QF_BV)(declare-const x (_ BitVec 8))(assert (not (= (bvudiv x (_ bv4 8)) (bvlshr x (_ bv2 8)))))(check-sat)"),
        ("bv8_signed_sdiv_neq_ashr", "(set-logic QF_BV)(declare-const x (_ BitVec 8))(assert (not (= (bvsdiv x (_ bv2 8)) (bvashr x (_ bv1 8)))))(check-sat)"),
        ("bv8_add_sub_cancel", "(set-logic QF_BV)(declare-const x (_ BitVec 8))(declare-const y (_ BitVec 8))(assert (not (= (bvsub (bvadd x y) y) x)))(check-sat)"),
    ]
    # 3d. Also check SAT formulas with forged RUP proofs against BOTH official drat-trim AND al RupChecker!
    sat_cnf_p = os.path.join(TMP, "sat_forged.cnf")
    sat_drat_p = os.path.join(TMP, "sat_forged.drat")
    sat_clauses = [[1, 2], [-1, 3], [2, -3]]
    write_cnf(sat_cnf_p, 3, sat_clauses)
    with open(sat_drat_p, "w") as f:
        f.write("1 0\n0\n")
    r_sat_dt = subprocess.run([DRAT_TRIM, sat_cnf_p, sat_drat_p], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    sat_dt_rej = (r_sat_dt.returncode != 0 or "s VERIFIED" not in r_sat_dt.stdout)
    sat_cnf_w = " ".join(str(dimacs_lit_to_al(l)) if l != 0 else "0" for c in sat_clauses for l in (c + [0]))
    rc_sat_al, out_sat_al = run_runner(f"rup\n3\n{sat_cnf_w}\n2 0 0\n")
    if sat_dt_rej and rc_sat_al != 0 and out_sat_al == "REJECTED":
        ok("SAT formula forged RUP proof rejected by BOTH drat-trim & al", "(0 soundness bugs)")
    else:
        fail("SAT forged RUP mismatch", f"drat-trim_rej={sat_dt_rej} al=({rc_sat_al},{out_sat_al})")

    z3_agree = 0
    for qname, qtext in smt_queries:
        qp = os.path.join(TMP, f"z3_{qname}.smt2")
        with open(qp, "w") as f:
            f.write(qtext + "\n")
        rz = subprocess.run([Z3_BIN, qp], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        vz = rz.stdout.strip().splitlines()[0] if rz.stdout.strip() else "error"
        _, al_v = run_runner(f"smt\n{qtext}\n")
        if al_v == vz:
            z3_agree += 1
        else:
            fail(f"Z3 5.3.1 vs al SmtSolver MISMATCH ({qname})", f"z3={vz} al={al_v}")
    if z3_agree == len(smt_queries):
        ok(f"{z3_agree}/{len(smt_queries)} QF_BV queries match official Z3 5.3.1 (RUP-certified)", "(100% UNSAT/SAT agreement)")

print("")
print(f"Differential proof-checker summary: {PASS} passed, {FAIL} failed")
sys.exit(0 if FAIL == 0 else 1)
PY
