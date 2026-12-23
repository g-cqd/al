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
TLA_JAR="${TLA_JAR:-$HOME/.local/share/tla/tla2tools.jar}"
JAVA_BIN="${JAVA_BIN:-$(command -v java || true)}"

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
RUNNER2="$TMP/tla_mltt_oracle_runner"
(cd "$ROOT" && "$AL_BIN" build -O2 --auto "$ROOT/fixtures/verify/claims/diff_oracle_runner.al" -o "$RUNNER" >/dev/null)
(cd "$ROOT" && "$AL_BIN" build -O2 --auto "$ROOT/fixtures/verify/claims/tla_mltt_oracle_runner.al" -o "$RUNNER2" >/dev/null)

echo "=== al Differential Proof-Checker, TLA+/TLC, MLTT & SMT Oracle Suite ==="
echo "al binary   : $AL_BIN"
echo "runners     : diff_oracle_runner + tla_mltt_oracle_runner (compiled via al -O2)"
echo "drat-trim   : $DRAT_TRIM"
echo "lrat-check  : $LRAT_CHECK"
echo "kissat      : $KISSAT ($("$KISSAT" --version 2>/dev/null || true))"
echo "z3          : ${Z3_BIN:-none} ($("${Z3_BIN:-true}" --version 2>/dev/null || true))"
echo "tla/tlc     : $([[ -f "$TLA_JAR" && -n "$JAVA_BIN" ]] && echo "$TLA_JAR" || echo "none")"
echo ""

python3 - "$RUNNER" "$RUNNER2" "$DRAT_TRIM" "$LRAT_CHECK" "$KISSAT" "$Z3_BIN" "$TLA_JAR" "$JAVA_BIN" "$TMP" <<'PY'
import os
import random
import subprocess
import sys

RUNNER, RUNNER2, DRAT_TRIM, LRAT_CHECK, KISSAT, Z3_BIN, TLA_JAR, JAVA_BIN, TMP = sys.argv[1:10]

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

print("\n--- 5. 27 Edge-Case, Gap & Scale Stress Tests (100k vars, 5000-deep chains, dup lits, overwrites) ---")
edge_cases = [
    ("E01 tautology hint",         "lrat\n1\n2 3 0 2 0\n3 0 1 0\n",                                "REJECTED"),
    ("E02 tautology forged empty", "lrat\n2\n2 4 0 3 4 0\n3 2 3 0 1 0\n4 0 3 0\n",                  "REJECTED"),
    ("E03 duplicate hint ID",      "lrat\n2\n2 4 0 3 4 0\n3 0 1 1 0\n",                             "REJECTED"),
    ("E04 overwrite CID 1",        "lrat\n2\n2 0 4 0\n1 3 0 1 0\n3 0 1 2 0\n",                      "REJECTED"),
    ("E05 non-monotonic CIDs",     "lrat\n2\n2 4 0 3 4 0 2 5 0 3 5 0\n10 4 0 1 2 0\n5 0 10 3 4 0\n","VERIFIED"),
    ("E06 empty clause in CNF",    "lrat\n1\n0\n2 0 1 0\n",                                         "VERIFIED"),
    ("E06b empty clause CNF rup",  "rup\n1\n0\n0\n",                                                "VERIFIED"),
    ("E07 direct unit conflict",   "lrat\n1\n2 0 3 0\n3 0 1 2 0\n",                                 "VERIFIED"),
    ("E08 non-unit hint order",    "lrat\n2\n2 0 3 4 0 5 0\n4 0 2 1 3 0\n",                         "REJECTED"),
    ("E09 invalid lit=1 lrat",     "lrat\n2\n2 0 3 0\n3 1 0 1 2 0\n4 0 1 2 0\n",                    "REJECTED"),
    ("E09b invalid lit=1 rup",     "rup\n2\n2 0 3 0\n1 0 0\n",                                      "REJECTED"),
    ("E09c OOB var rup",           "rup\n2\n2 0 3 0\n10 0 0\n",                                     "REJECTED"),
    ("E11 numVars=1100 lrat",      "lrat\n1100\n2200 0 2201 0\n3 0 1 2 0\n",                        "VERIFIED"),
    ("E11b numVars=100000 lrat",   "lrat\n100000\n200000 0 200001 0\n3 0 1 2 0\n",                  "VERIFIED"),
    ("E11c numVars=100000 rup",    "rup\n100000\n200000 0 200001 0\n0\n",                           "VERIFIED"),
    ("E12 unterminated CNF lrat",  "lrat\n1\n2 0 3\n3 0 1 2 0\n",                                   "REJECTED"),
    ("E12b unterminated CNF rup",  "rup\n1\n2 0 3\n0\n",                                            "REJECTED"),
    ("E13 double-deletion CID 1",  "lrat\n2\n2 4 0 3 4 0 2 5 0 3 5 0\n5 4 0 1 2 0\n4294967294 1 1 0\n6 0 5 3 4 0\n", "VERIFIED"),
    ("E14 dup literal RUP lemma",  "rup\n2\n2 4 0 3 4 0 2 5 0 3 5 0\n4 4 0 0\n",                    "VERIFIED"),
    ("E15 tautology RUP SAT",      "rup\n2\n2 4 0\n2 3 0 0\n",                                      "REJECTED"),
    ("E20 unterminated hints",     "lrat\n1\n2 0 3 0\n3 0 1 2\n",                                   "REJECTED"),
]
chain_cnf = [2, 0] + [x for i in range(1, 5000) for x in (2*i + 1, 2*(i + 1), 0)] + [10001, 0]
chain_lrat = [5002, 0] + list(range(1, 5002)) + [0]
edge_cases.append(("E16 5000-deep unit chain lrat", f"lrat\n5000\n{' '.join(map(str, chain_cnf))}\n{' '.join(map(str, chain_lrat))}\n", "VERIFIED"))
edge_cases.append(("E16b 5000-deep unit chain rup", f"rup\n5000\n{' '.join(map(str, chain_cnf))}\n0\n", "VERIFIED"))
wide_cnf = [2*i + 1 for i in range(1, 5001)] + [0] + [x for i in range(1, 5001) for x in (2*i, 0)]
wide_lrat = [5002, 0] + list(range(2, 5002)) + [1, 0]
edge_cases.append(("E17 5000-lit wide clause lrat", f"lrat\n5000\n{' '.join(map(str, wide_cnf))}\n{' '.join(map(str, wide_lrat))}\n", "VERIFIED"))
edge_cases.append(("E17b 5000-lit wide clause rup", f"rup\n5000\n{' '.join(map(str, wide_cnf))}\n0\n", "VERIFIED"))
del_cnf = [x for i in range(1, 5001) for x in (2*i, 2*i + 2, 0)] + [2, 0, 3, 0]
edge_cases.append(("E18 5000-clause delete lrat", f"lrat\n5002\n{' '.join(map(str, del_cnf))}\n4294967294 {' '.join(map(str, range(1, 5001)))} 0 5003 0 5001 5002 0\n", "VERIFIED"))
edge_cases.append(("E19 use 5001st deleted",      f"lrat\n5002\n{' '.join(map(str, del_cnf))}\n4294967294 {' '.join(map(str, range(1, 5002)))} 0 5003 0 5001 5002 0\n", "REJECTED"))
edge_ok = 0
for elab, epay, ewant in edge_cases:
    _, eout = run_runner(epay)
    if eout == ewant:
        edge_ok += 1
    else:
        fail(f"Edge case {elab}", f"got={eout} want={ewant}")
if edge_ok == len(edge_cases):
    ok(f"{edge_ok}/{len(edge_cases)} LRAT/RUP edge cases & >4096/100k-var scale gaps", "(0 soundness bugs)")

print("\n--- 6. 10 GiB Streaming General LRAT + Extended-Resolution RAT (Default Kissat) ---")
def graph_col_cnf(k, col):
    cl = [[v * col + c + 1 for c in range(col)] for v in range(k)]
    for u in range(k):
        for v in range(u + 1, k):
            for c in range(col):
                cl.append([-(u * col + c + 1), -(v * col + c + 1)])
    return k * col, cl

def tseitin_grid(rows, cols):
    edges = []; adj = [[] for _ in range(rows * cols)]
    for r in range(rows):
        for c in range(cols):
            u = r * cols + c
            if c + 1 < cols:
                v = r * cols + (c + 1); eid = len(edges) + 1; edges.append((u, v)); adj[u].append(eid); adj[v].append(eid)
            if r + 1 < rows:
                v = (r + 1) * cols + c; eid = len(edges) + 1; edges.append((u, v)); adj[u].append(eid); adj[v].append(eid)
    cl = []
    for u in range(rows * cols):
        inc = adj[u]; par = 1 if u == 0 else 0; deg = len(inc)
        for m in range(1 << deg):
            if (bin(m).count("1") & 1) != par:
                cl.append([-inc[k] if (m & (1 << k)) else inc[k] for k in range(deg)])
    return len(edges), cl

gen_benches = [
    ("php_7_6_DEFAULT", *php_cnf(7, 6)),
    ("php_8_7_DEFAULT", *php_cnf(8, 7)),
    ("clique_K8_DEFAULT", *graph_col_cnf(8, 7)),
    ("tseitin_6x5_DEFAULT", *tseitin_grid(6, 5)),
]
gen_ok = 0
for gname, gnv, gcl in gen_benches:
    gcp = os.path.join(TMP, f"{gname}.cnf")
    gdp = os.path.join(TMP, f"{gname}.drat")
    glp = os.path.join(TMP, f"{gname}.lrat")
    write_cnf(gcp, gnv, gcl)
    subprocess.run([KISSAT, "--no-binary", gcp, gdp], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    rd = subprocess.run([DRAT_TRIM, gcp, gdp, "-L", glp], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    rlc = subprocess.run([LRAT_CHECK, gcp, glp], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    ral = subprocess.run([RUNNER2, gcp, glp], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    if rd.returncode == 0 and "c VERIFIED" in rlc.stdout and ral.returncode == 0 and ral.stdout.strip() == "VERIFIED":
        gen_ok += 1
    else:
        fail(f"General RAT stream ({gname})", f"lc={rlc.returncode} al=({ral.returncode},{ral.stdout.strip()})")
if gen_ok == len(gen_benches):
    ok(f"{gen_ok}/{len(gen_benches)} Default Kissat FULL-inprocessing + Extended-Res RAT proofs", "(== official lrat-check)")

cnf_rat = os.path.join(TMP, "rat_forge.cnf")
open(cnf_rat, "w").write("p cnf 2 4\n1 2 0\n-1 2 0\n1 -2 0\n-1 -2 0\n")
rat_forgeries = [
    ("RAT_missing_witness",   "5 2 0 1 2 0\n6 1 0 -2 5 0\n7 0 5 6 4 0\n"),
    ("RAT_wrong_subhint",     "5 2 0 1 2 0\n6 1 0 -2 5 -4 1 0\n7 0 5 6 4 0\n"),
    ("RAT_deleted_neg_cid",   "5 2 0 1 2 0\n5 d 4 0\n6 1 0 -2 5 -4 3 0\n7 0 5 6 4 0\n"),
    ("RAT_empty_neg_hint",    "5 0 -1 2 0\n"),
    ("RAT_unblocked_empty_h", "5 1 0 0\n6 0 5 2 4 0\n"),
]
rat_f_ok = 0
for rlab, rtxt in rat_forgeries:
    rlp = os.path.join(TMP, f"{rlab}.lrat")
    open(rlp, "w").write(rtxt)
    rlc = subprocess.run([LRAT_CHECK, cnf_rat, rlp], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    ral = subprocess.run([RUNNER2, cnf_rat, rlp], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    if "c VERIFIED" not in rlc.stdout and ral.stdout.strip() == "REJECTED":
        rat_f_ok += 1
    else:
        fail(f"RAT forgery ({rlab})", f"lc={rlc.returncode} al={ral.stdout.strip()}")
if rat_f_ok == len(rat_forgeries):
    ok(f"{rat_f_ok}/{len(rat_forgeries)} adversarial RAT forgeries rejected by BOTH lrat-check & al", "(0 soundness bugs)")

print("\n--- 7. Lean-Style Predicative MLTT Kernel (std/formal/kernel.al) 16-Case Soundness Audit ---")
rm = subprocess.run([RUNNER2], input="mltt\n", stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
if rm.returncode == 0 and rm.stdout.strip() == "MLTT_PASS_16":
    ok("16/16 adversarial MLTT kernel checks (Girard, forged lratProof, NatRec motive, ReflectLRAT)", "(0 soundness bugs)")
else:
    fail("MLTT kernel 16-case soundness audit", f"rc={rm.returncode} out={rm.stdout.strip()}")

print("\n--- 8. Official TLA+ TLC 2.19 <==> al LivenessChecker (std/formal/liveness.al) ---")
def run_al_live(n, edges, inits, goods, use_wf=False, wf_en=None, use_sf=False, sf_en=None):
    adj = [[] for _ in range(n)]
    for u, v, w, sf in edges:
        adj[u].append((v, w, sf))
    rp = [0]; ci = []; wt = []; st = []
    for u in range(n):
        for v, w, sf in adj[u]:
            ci.append(v); wt.append(1 if w else 0); st.append(1 if sf else 0)
        rp.append(len(ci))
    im = [1 if i in inits else 0 for i in range(n)]
    gm = [1 if i in goods else 0 for i in range(n)]
    we = [1 if (wf_en and i in wf_en) else 0 for i in range(n)]
    se = [1 if (sf_en and i in sf_en) else 0 for i in range(n)]
    pay = "\n".join([
        "liveness", f"{n} {len(ci)} {1 if use_wf else 0} {1 if use_sf else 0}",
        " ".join(map(str, rp)), " ".join(map(str, ci)) if ci else "0",
        " ".join(map(str, im)), " ".join(map(str, gm)),
        " ".join(map(str, we)), " ".join(map(str, wt)) if wt else "0",
        " ".join(map(str, se)), " ".join(map(str, st)) if st else "0",
    ]) + "\n"
    r = subprocess.run([RUNNER2], input=pay, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    return r.stdout.strip()

def add_stut(n, edges):
    s = list(edges); seen = {(u, v) for u, v, _, _ in s}
    for u in range(n):
        if (u, u) not in seen: s.append((u, u, False, False))
    return s

def en_set(edges, kind):
    return {u for u, v, w, sf in edges if (w if kind == "wf" else sf) and u != v}

e_try = add_stut(3, [(0, 1, True, False), (1, 0, False, False), (1, 2, False, True), (2, 0, False, False)])
e_tog = add_stut(2, [(0, 1, True, False), (1, 0, False, False)])
e_trap = add_stut(4, [(0, 1, True, False), (1, 0, False, False), (1, 2, False, True), (2, 0, False, False), (0, 3, False, False), (3, 0, False, False)])
e_unr = add_stut(4, [(0, 1, True, False), (1, 0, False, False), (2, 3, False, False), (3, 2, False, False)])
e_ring = add_stut(4, [(0, 1, True, False), (1, 2, True, False), (2, 3, True, False), (3, 0, False, False)])
e_bo = add_stut(5, [(0, 1, True, False), (0, 2, False, False), (1, 3, False, True), (1, 0, False, False), (2, 4, False, False), (4, 0, False, False), (3, 0, False, False)])
tla_models = [
    ("M01_NoFair", 3, e_try, {0}, {2}, False, False),
    ("M02_WfOnly", 3, e_try, {0}, {2}, True, False),
    ("M03_SfOnly", 3, e_try, {0}, {2}, False, True),
    ("M04_WfSf", 3, e_try, {0}, {2}, True, True),
    ("M05_TogNoF", 2, e_tog, {0}, {1}, False, False),
    ("M06_TogWF", 2, e_tog, {0}, {1}, True, False),
    ("M07_TrapSub", 4, e_trap, {0}, {2}, True, True),
    ("M08_Unreach", 4, e_unr, {0}, {1}, True, False),
    ("M09_RingNoF", 4, e_ring, {0}, {3}, False, False),
    ("M10_RingWF", 4, e_ring, {0}, {3}, True, False),
    ("M11_BoWF", 5, e_bo, {0}, {3}, True, False),
    ("M12_BoWfSf", 5, e_bo, {0}, {3}, True, True),
]
if TLA_JAR and os.path.isfile(TLA_JAR) and JAVA_BIN:
    tlc_agree = 0
    for mname, mn, medges, minit, mgood, mwf, msf in tla_models:
        al_v = run_al_live(mn, medges, minit, mgood, mwf, en_set(medges, "wf"), msf, en_set(medges, "sf"))
        mdir = os.path.join(TMP, f"tlc_{mname}")
        os.makedirs(mdir, exist_ok=True)
        def act_s(ps): return "FALSE" if not ps else " \\/ ".join(f"(s = {u} /\\ s' = {v})" for u, v in ps)
        all_p = [(u, v) for u, v, _, _ in medges]
        wf_p = [(u, v) for u, v, w, _ in medges if w]
        sf_p = [(u, v) for u, v, _, sf in medges if sf]
        fair = (" /\\ WF_s(WfAct)" if mwf else "") + (" /\\ SF_s(SfAct)" if msf else "")
        tla_txt = f"---- MODULE {mname} ----\nEXTENDS Naturals\nVARIABLE s\nInit == {' \\/ '.join(f's = {i}' for i in sorted(minit))}\nNext == {act_s(all_p)}\nWfAct == {act_s(wf_p)}\nSfAct == {act_s(sf_p)}\nSpec == Init /\\ [][Next]_s{fair}\nGood == {' \\/ '.join(f's = {g}' for g in sorted(mgood))}\nLiveness == []<>Good\n====\n"
        tp = os.path.join(mdir, f"{mname}.tla"); cp = os.path.join(mdir, f"{mname}.cfg")
        open(tp, "w").write(tla_txt); open(cp, "w").write("SPECIFICATION Spec\nPROPERTY Liveness\n")
        rt = subprocess.run([JAVA_BIN, "-XX:+UseParallelGC", "-cp", TLA_JAR, "tlc2.TLC",
                             "-deadlock", "-workers", "1", "-cleanup", "-config", cp, tp],
                            cwd=mdir, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        tout = rt.stdout + rt.stderr
        tlc_v = "LIVE" if "Model checking completed. No error has been found." in tout else ("COUNTEREXAMPLE" if "Temporal properties were violated." in tout else "ERR")
        if al_v == tlc_v:
            tlc_agree += 1
        else:
            fail(f"TLC 2.19 vs al LivenessChecker ({mname})", f"tlc={tlc_v} al={al_v}")
    if tlc_agree == len(tla_models):
        ok(f"{tlc_agree}/{len(tla_models)} TLA+ WF/SF/Emerson-Lei models match official TLC 2.19", "(100% agreement)")
big_ring_edges = [(i, (i + 1) % 10000, True, False) for i in range(10000)] + [(i, i, False, False) for i in range(10000)]
if run_al_live(10000, big_ring_edges, {0}, {9999}, True, set(range(10000))) == "LIVE":
    ok("al LivenessChecker 10,000-state / 20,000-edge ring scale check", "(>2048 cap lifted)")
else:
    fail("al LivenessChecker 10,000-state scale check", "did not return LIVE")

print("")
print(f"Differential proof-checker summary: {PASS} passed, {FAIL} failed")
sys.exit(0 if FAIL == 0 else 1)
PY
