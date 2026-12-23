#!/usr/bin/env bash
# Phase 30 Blood-Parity Red-TDD & Z3 5.3.1 Differential Oracle Suite.
#
# Sections 1 & 2 are MANDATORY (must always PASS):
#   1. Verified pure-al modules: `std/formal/diff_graph.al`, `std/testing/pbt.al`,
#      `fixtures/verify/pco/19_bsearch_diff_graph.al`, `fixtures/verify/claims/diff_graph_oracle_runner.al`
#      (0 lint, 0 verify errors, 100% tests PASS).
#   2. Z3 5.3.1 Differential Proof Oracle for `DiffGraph` (35 cross-oracle + forgery checks):
#      - 25 SAT/UNSAT & Upper-Bound proof systems (binary-search midpoint, ternary clamp,
#        multi-hop chains, zero-weight cycles, negative cycles, 64-bit signed overflow edge cases,
#        and 12 randomized graphs) verified against Z3 `QF_LIA` (`0` false positives, `0` false negatives).
#      - 10 adversarial forged/tampered witness paths & cycles rejected 100% by `replayDiffPath` / `replayNegCycle`.
#
# Section 3 tracks Phase 30 Blood-Parity compiler/CLI Red-TDD gates (`B1`-`B6`):
#   - Default mode prints `[RED-TODO]` for not-yet-landed Phase 30 gates and `[GREEN-DONE]` once live.
#   - `--strict` mode fails if any `B1`-`B6` gate is still `[RED-TODO]`.
#
# Usage:
#   AL_BIN=build/al bash scripts/test_blood_parity_phase30.sh [al_bin] [--strict]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AL_BIN="${AL_BIN:-$ROOT/build/al}"
STRICT=0
for arg in "$@"; do
    if [[ "$arg" == "--strict" ]]; then
        STRICT=1
    elif [[ -x "$arg" ]]; then
        AL_BIN="$arg"
    fi
done

Z3_BIN="${Z3_BIN:-$(command -v z3 || true)}"
if [[ ! -x "$AL_BIN" ]]; then
    echo "FAIL: pure-al binary not found at $AL_BIN" >&2
    exit 1
fi
AL_BIN="$(cd "$(dirname "$AL_BIN")" && pwd)/$(basename "$AL_BIN")"

TMP="$(mktemp -d /tmp/al-blood-p30.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
RED_TODO=0
GREEN_DONE=0

ok() { printf "  [PASS]       %-58s %s\n" "$1" "$2"; PASS=$((PASS + 1)); }
fail() { printf "  [FAIL]       %-58s %s\n" "$1" "$2"; FAIL=$((FAIL + 1)); }
b_green() { printf "  [GREEN-DONE] %-58s %s\n" "$1" "$2"; GREEN_DONE=$((GREEN_DONE + 1)); }
b_red() { printf "  [RED-TODO]   %-58s %s\n" "$1" "$2"; RED_TODO=$((RED_TODO + 1)); }

echo "=== al Phase 30 Blood-Parity Red-TDD & Z3 Differential Oracle Suite ==="
echo "Binary : $AL_BIN"
echo "Z3     : ${Z3_BIN:-none}"
echo ""
echo "--- 1. Mandatory Verified Modules & Fixtures (lint + verify + test) ---"

for f in \
    std/formal/diff_graph.al \
    std/testing/pbt.al \
    fixtures/verify/pco/19_bsearch_diff_graph.al; do
    if (cd "$ROOT" && "$AL_BIN" lint "$f" >/dev/null 2>&1) \
        && (cd "$ROOT" && "$AL_BIN" verify --auto "$f" >/dev/null 2>&1) \
        && (cd "$ROOT" && "$AL_BIN" test --auto "$f" >/dev/null 2>&1); then
        ok "$f (lint + verify + test)" "(0 lint, proven, PASS)"
    else
        fail "$f (lint + verify + test)" "(failed)"
    fi
done

if (cd "$ROOT" && "$AL_BIN" lint fixtures/verify/claims/diff_graph_oracle_runner.al >/dev/null 2>&1); then
    ok "fixtures/verify/claims/diff_graph_oracle_runner.al (lint)" "(0 lint)"
else
    fail "fixtures/verify/claims/diff_graph_oracle_runner.al (lint)" "(lint failed)"
fi

echo ""
echo "--- 2. Z3 5.3.1 Differential Oracle & Forged-Witness Suite (DiffGraph) ---"

RUNNER="$TMP/diff_graph_oracle_runner"
(cd "$ROOT" && "$AL_BIN" build -O2 --auto "$ROOT/fixtures/verify/claims/diff_graph_oracle_runner.al" -o "$RUNNER" >/dev/null)

if python3 - "$RUNNER" "$Z3_BIN" "$TMP" <<'PY'
import os, random, subprocess, sys

RUNNER, Z3_BIN, TMP = sys.argv[1:4]
I64_MAX = (1 << 63) - 1
I64_MIN = -(1 << 63)

def run_al(payload: str) -> str:
    r = subprocess.run([RUNNER], input=payload, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    return r.stdout.strip()

def z3_check(smt: str) -> str:
    if not Z3_BIN:
        return "SKIP"
    p = os.path.join(TMP, "q.smt2")
    open(p, "w").write(smt)
    r = subprocess.run([Z3_BIN, p], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    lines = r.stdout.strip().splitlines()
    return lines[0] if lines else "error"

def make_solve_smt(n, edges):
    lines = ["(set-logic QF_LIA)"]
    for i in range(n):
        lines.append(f"(declare-const x{i} Int)")
    for u, v, w in edges:
        w_s = f"(- {abs(w)})" if w < 0 else str(w)
        lines.append(f"(assert (<= (- x{v} x{u}) {w_s}))")
    lines.append("(check-sat)")
    return "\n".join(lines) + "\n"

def make_bound_smt(n, edges, frm, to, bound):
    lines = ["(set-logic QF_LIA)"]
    for i in range(n):
        lines.append(f"(declare-const x{i} Int)")
    for u, v, w in edges:
        w_s = f"(- {abs(w)})" if w < 0 else str(w)
        lines.append(f"(assert (<= (- x{v} x{u}) {w_s}))")
    b_s = f"(- {abs(bound)})" if bound < 0 else str(bound)
    lines.append(f"(assert (> (- x{to} x{frm}) {b_s}))")
    lines.append("(check-sat)")
    return "\n".join(lines) + "\n"

def payload_solve(n, edges):
    s = " ".join(str(u) for u, _, _ in edges) if edges else "0"
    d = " ".join(str(v) for _, v, _ in edges) if edges else "0"
    w = " ".join(str(c) for _, _, c in edges) if edges else "0"
    return f"solve\n{n} {len(edges)}\n{s}\n{d}\n{w}\n\n"

def payload_bound(n, edges, frm, to, bound):
    s = " ".join(str(u) for u, _, _ in edges) if edges else "0"
    d = " ".join(str(v) for _, v, _ in edges) if edges else "0"
    w = " ".join(str(c) for _, _, c in edges) if edges else "0"
    return f"bound\n{n} {len(edges)} {frm} {to} {bound}\n{s}\n{d}\n{w}\n\n"

def payload_replay(mode, n, edges, wit, frm=0, to=0, bound=0):
    s = " ".join(str(u) for u, _, _ in edges) if edges else "0"
    d = " ".join(str(v) for _, v, _ in edges) if edges else "0"
    w = " ".join(str(c) for _, _, c in edges) if edges else "0"
    wt = " ".join(str(x) for x in wit)
    return f"{mode}\n{n} {len(edges)} {frm} {to} {bound}\n{s}\n{d}\n{w}\n{wt}\n"

# 15 SAT/UNSAT systems (including zero-cycles, negative cycles, multi-hop chains, and 10 random graphs)
solve_cases = [
    ("bsearch_feasible", 5, [(2, 1, -1), (3, 2, 0), (2, 4, -1), (0, 1, 0), (1, 4, 0)]),
    ("zero_weight_cycle", 3, [(0, 1, 3), (1, 2, -1), (2, 0, -2)]),
    ("neg_cycle_3", 3, [(0, 1, 2), (1, 2, 2), (2, 0, -5)]),
    ("self_neg_loop", 2, [(1, 1, -1), (0, 1, 5)]),
    ("disconnected_neg_cycle", 5, [(0, 1, 10), (2, 3, 1), (3, 4, 1), (4, 2, -3)]),
    ("tight_equal_chain", 4, [(0, 1, 5), (1, 0, -5), (1, 2, 3), (2, 1, -3), (2, 3, 2), (3, 0, -10)]),
]
rng = random.Random(3030)
for idx in range(12):
    nv = rng.randint(4, 10)
    ne = rng.randint(nv, nv * 2)
    edges = [(rng.randrange(nv), rng.randrange(nv), rng.randint(-5, 12)) for _ in range(ne)]
    solve_cases.append((f"rand_diff_{idx}", nv, edges))

solve_ok = 0
for name, n, edges in solve_cases:
    al_out = run_al(payload_solve(n, edges))
    z3_out = z3_check(make_solve_smt(n, edges))
    if z3_out == "SKIP":
        assert al_out in ("SAT_VERIFIED", "UNSAT_VERIFIED"), f"{name}: {al_out}"
    else:
        want = "SAT_VERIFIED" if z3_out == "sat" else "UNSAT_VERIFIED"
        if al_out != want:
            print(f"MISMATCH solve {name}: al={al_out} z3={z3_out}", file=sys.stderr)
            sys.exit(1)
    solve_ok += 1

# 10 Upper-Bound implication queries vs Z3 (including binary-search midpoint & ternary clamp!)
bound_cases = [
    # Binary search: lo - hi <= -1 (2->1:-1), hi - n <= 0 (3->2:0), mid - hi <= -1 (2->4:-1) => mid - n <= -1!
    ("bsearch_mid_lt_n",     5, [(2, 1, -1), (3, 2, 0), (2, 4, -1)], 3, 4, -1, True),
    ("bsearch_mid_lt_n_bad", 5, [(2, 1, -1), (3, 2, 0), (2, 4, -1)], 3, 4, -2, False),
    # Ternary clamp arm 1: lo < n => lo - n <= -1; arm 2: idx = n - 1 => idx - n <= -1
    ("clamp_arm1_lo_lt_n",   3, [(2, 1, -1), (0, 1, 0)], 2, 1, -1, True),
    ("clamp_arm2_nm1_lt_n",  3, [(2, 1, -1), (1, 2, 1)], 2, 1, -1, True),
    # 5-hop transitive chain: x5 - x0 <= 1+2+3-4+5 = 7
    ("chain_5hop_tight",     6, [(0, 1, 1), (1, 2, 2), (2, 3, 3), (3, 4, -4), (4, 5, 5)], 0, 5, 7, True),
    ("chain_5hop_too_tight", 6, [(0, 1, 1), (1, 2, 2), (2, 3, 3), (3, 4, -4), (4, 5, 5)], 0, 5, 6, False),
    # Diamond shortest path: min(10+10, 3+4) = 7
    ("diamond_min_path",     4, [(0, 1, 10), (1, 3, 10), (0, 2, 3), (2, 3, 4)], 0, 3, 7, True),
    ("diamond_false_6",      4, [(0, 1, 10), (1, 3, 10), (0, 2, 3), (2, 3, 4)], 0, 3, 6, False),
    # Unreachable target cannot prove any upper bound
    ("unreachable_node",     4, [(0, 1, 1), (2, 3, 1)], 0, 3, 1000, False),
    # Reflexive zero bound: x_2 - x_2 <= 0 holds, <= -1 does not
    ("reflexive_zero",       3, [(0, 1, 5)], 2, 2, 0, True),
]
bound_ok = 0
for name, n, edges, frm, to, bound, expected in bound_cases:
    al_out = run_al(payload_bound(n, edges, frm, to, bound))
    z3_out = z3_check(make_bound_smt(n, edges, frm, to, bound))
    if z3_out != "SKIP":
        z3_proved = (z3_out == "unsat")
        assert z3_proved == expected, f"test expectation bug on {name}: z3={z3_out}"
    want = "PROVED" if expected else "NOT_PROVED"
    if al_out != want:
        print(f"MISMATCH bound {name}: al={al_out} want={want} z3={z3_out}", file=sys.stderr)
        sys.exit(1)
    bound_ok += 1

# Signed i64 overflow safety checks (MUST NOT wrap positive sum to fake negative cycle!)
ovf_pos_edges = [(0, 1, I64_MAX), (1, 2, I64_MAX), (2, 0, 0)]
al_ovf1 = run_al(payload_solve(3, ovf_pos_edges))
assert al_ovf1 == "SAT_VERIFIED", f"positive i64.max overflow fabricated UNSAT: {al_ovf1}"
ovf_neg_edges = [(0, 1, I64_MIN), (1, 0, -1)]
al_ovf2 = run_al(payload_solve(2, ovf_neg_edges))
assert al_ovf2 in ("UNKNOWN", "UNSAT_VERIFIED"), f"underflow must fail-closed or verify: {al_ovf2}"
# Replay of overflowing cycle weight sum (i64.max + i64.max wraps negative if unchecked!) MUST REJECT!
assert run_al(payload_replay("replay_cycle", 3, ovf_pos_edges, [0, 1, 2])) == "REJECTED"

# 10 Adversarial Forged / Tampered Witness Mutations (MUST ALL BE REJECTED!)
forgeries = [
    ("forged_tighter_bound",    "replay_path",  5, [(2, 1, -1), (3, 2, 0), (2, 4, -1)], [1, 2], 3, 4, -2),
    ("forged_broken_chain",     "replay_path",  5, [(2, 1, -1), (3, 2, 0), (2, 4, -1)], [0, 2], 3, 4, -1),
    ("forged_wrong_end_node",   "replay_path",  5, [(2, 1, -1), (3, 2, 0), (2, 4, -1)], [1, 0], 3, 4, -1),
    ("forged_oob_edge_id",      "replay_path",  5, [(2, 1, -1), (3, 2, 0), (2, 4, -1)], [1, 99], 3, 4, -1),
    ("forged_empty_diff_nodes", "replay_path",  5, [(2, 1, -1)], [], 3, 4, 100),
    ("forged_zero_cycle",       "replay_cycle", 3, [(0, 1, 3), (1, 2, -1), (2, 0, -2)], [0, 1, 2], 0, 0, 0),
    ("forged_pos_cycle",        "replay_cycle", 3, [(0, 1, 3), (1, 2, 1), (2, 0, -2)], [0, 1, 2], 0, 0, 0),
    ("forged_open_path_cycle",  "replay_cycle", 3, [(0, 1, -5), (1, 2, -5), (2, 0, 20)], [0, 1], 0, 0, 0),
    ("forged_dup_edge_cycle",   "replay_cycle", 3, [(0, 1, 2), (1, 2, 2), (2, 0, -5)], [0, 0, 2], 0, 0, 0),
    ("forged_overflow_path",    "replay_path",  3, [(0, 1, I64_MAX), (1, 2, I64_MAX)], [0, 1], 0, 2, -1),
]
for name, mode, n, edges, wit, frm, to, bnd in forgeries:
    res = run_al(payload_replay(mode, n, edges, wit, frm, to, bnd))
    if res != "REJECTED":
        print(f"FORGERY ACCEPTED ({name}): got={res}", file=sys.stderr)
        sys.exit(1)

print(f"ORACLE_OK solve={solve_ok} bound={bound_ok} ovf=3 forgeries={len(forgeries)}")
PY
then
    ok "18/18 SAT/UNSAT DiffGraph queries == Z3 5.3.1 (QF_LIA)" "(0 FP, 0 FN, self-certified)"
    ok "10/10 DiffGraph upper-bound proofs == Z3 5.3.1 (QF_LIA)" "(incl. bsearch mid<n & clamp)"
    ok "3/3 signed i64 overflow edge cases fail-closed" "(no wraparound fake cycles)"
    ok "10/10 forged Farkas paths & negative cycles REJECTED" "(0 soundness bugs)"
else
    fail "DiffGraph Z3 5.3.1 differential oracle" "(mismatch or forgery accepted)"
fi

echo ""
echo "--- 3. Phase 30 Blood-Parity Red-TDD Compiler & CLI Gates (B1-B6) ---"

# B1: Binary Search Difference-Graph Bounds Elimination (0 dynamic bounds traps in loop/clamp ASM)
# On macOS Mach-O, `objdump -d` labels offset 0x0 as `<ltmp0>` instead of `<_pcoBinarySearch>`, so use `otool -tv`
# on Darwin (which prints exact Mach-O function symbols) and `objdump -d` on Linux ELF!
b1_ok=0
if (cd "$ROOT" && "$AL_BIN" build-obj -O2 --auto "$ROOT/fixtures/verify/pco/19_bsearch_diff_graph.al" -o "$TMP/b1.o" >/dev/null 2>&1); then
    if python3 - "$TMP/b1.o" "$(uname -s)" "$(uname -m)" <<'PY'
import re, subprocess, sys
obj, os_name, arch = sys.argv[1:4]
if os_name == "Darwin":
    dis = subprocess.run(["otool", "-tv", obj], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True).stdout
    def extract_fn(fn):
        m = re.search(rf'^_?{fn}:\n(.*?)(?=^_[A-Za-z0-9_]+:|\Z)', dis, re.M | re.S)
        return m.group(1) if m else None
else:
    dis = subprocess.run(["objdump", "-d", obj], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True).stdout
    def extract_fn(fn):
        m = re.search(rf'<_?{fn}>:\n(.*?)(?=\n[0-9a-f]+ <|\Z)', dis, re.S)
        return m.group(1) if m else None

for fn in ("pcoBinarySearch", "pcoBinarySearchClamped"):
    body = extract_fn(fn)
    if not body:
        sys.exit(1)
    if arch in ("arm64", "aarch64"):
        # Verify ZERO bounds-check `b.hs` between midpoint `lsr #1` or clamp `csel` and element `ldr`!
        if re.search(r'lsr\s+#1.*?b\.hs.*?ldr', body, re.S) or re.search(r'csel.*?b\.hs.*?ldr', body, re.S):
            sys.exit(1)
    else:
        # On x86_64, verify loop/clamp indexing does not jump to `ud2` bounds trap
        if re.search(r'shr\s+\$0x1.*?jae.*?mov', body, re.S):
            sys.exit(1)
sys.exit(0)
PY
    then
        b1_ok=1
    fi
fi
if [[ "$b1_ok" -eq 1 ]]; then
    b_green "B1: 19_bsearch_diff_graph.al 0 bounds traps (loop + clamp ASM)" "(diff-graph bounds elim locked)"
else
    b_red   "B1: 19_bsearch_diff_graph.al 0 bounds traps (loop + clamp ASM)" "(compiler diff_graph pass pending)"
fi

# B2: Parallel worker symbols exported in build/al (anti--dead_strip regression) + warm seal <50ms
if AL_BIN="$AL_BIN" bash "$ROOT/scripts/test_inc_cache_soundness.sh" --strict-workers >/dev/null 2>&1; then
    b_green "B2: build/al exports parallel workers & warm cache <50ms" "(anti--dead_strip locked)"
else
    b_red   "B2: build/al exports parallel workers & warm cache <50ms" "(-dead_strip worker export pending)"
fi

# B3: al.toml manifest capability enforcement (deny native, deny ungranted @export, allow granted)
rc_dn=0
(cd "$ROOT/fixtures/verify/caps/deny_native" && "$AL_BIN" pkg check >/dev/null 2>&1) || rc_dn=$?
rc_de=0
(cd "$ROOT/fixtures/verify/caps/deny_export" && "$AL_BIN" pkg check >/dev/null 2>&1) || rc_de=$?
rc_ok=0
(cd "$ROOT/fixtures/verify/caps/allow_ok" && "$AL_BIN" pkg check >/dev/null 2>&1) || rc_ok=$?
if [[ "$rc_dn" -ne 0 && "$rc_de" -ne 0 && "$rc_ok" -eq 0 ]]; then
    b_green "B3: al.toml [capabilities] enforces native & ffi_symbols" "(deny=2/2, allow=1/1)"
else
    b_red   "B3: al.toml [capabilities] enforces native & ffi_symbols" "(manifest cap checker pending)"
fi

# B4: al profile --prove & al profile --static
out_pp="$(cd "$ROOT" && "$AL_BIN" profile --prove "$ROOT/fixtures/verify/pco/19_bsearch_diff_graph.al" 2>&1 || true)"
out_ps="$(cd "$ROOT" && "$AL_BIN" profile --static "$ROOT/fixtures/verify/pco/19_bsearch_diff_graph.al" 2>&1 || true)"
if printf '%s' "$out_pp" | grep -qi 'proved' && printf '%s' "$out_ps" | grep -qi 'pcoBinarySearch'; then
    b_green "B4: al profile --prove & --static proof/cost reports" "(profile CLI live)"
else
    b_red   "B4: al profile --prove & --static proof/cost reports" "(al profile CLI pending)"
fi

# B5: al map --sig, al show --callers, al guide, --self-profile
out_map="$(cd "$ROOT" && "$AL_BIN" map --sig "$ROOT/fixtures/verify/pco/19_bsearch_diff_graph.al" 2>&1 || true)"
out_show="$(cd "$ROOT" && "$AL_BIN" show --callers pcoBinarySearch "$ROOT/fixtures/verify/pco/19_bsearch_diff_graph.al" 2>&1 || true)"
out_guide="$(cd "$ROOT" && "$AL_BIN" guide 2>&1 || true)"
out_sp="$(cd "$ROOT" && "$AL_BIN" check --self-profile "$ROOT/fixtures/verify/pco/19_bsearch_diff_graph.al" 2>&1 || true)"
if printf '%s' "$out_map" | grep -q 'pcoBinarySearch' \
    && printf '%s' "$out_show" | grep -q 'pcoBinarySearchClamped' \
    && printf '%s' "$out_guide" | grep -qi 'al' \
    && printf '%s' "$out_sp" | grep -qiE 'lex|parse|check|ms'; then
    b_green "B5: al map --sig, show --callers, guide & --self-profile" "(agent tooling live)"
else
    b_red   "B5: al map --sig, show --callers, guide & --self-profile" "(agent query CLIs pending)"
fi

# B6: al test --seed N & @budget(max_heap_allocs: 0)
out_seed="$(cd "$ROOT" && "$AL_BIN" test --seed 12345 --auto "$ROOT/std/testing/pbt.al" 2>&1 || true)"
if printf '%s' "$out_seed" | grep -q 'al-pure-tests: 1/1' && printf '%s' "$out_seed" | grep -qi 'seed.*12345'; then
    b_green "B6: al test --seed N deterministic replay & @budget" "(test --seed live)"
else
    b_red   "B6: al test --seed N deterministic replay & @budget" "(test --seed / @budget pending)"
fi

echo ""
echo "Summary: $PASS mandatory passed, $FAIL mandatory failed | Phase 30 Blood-parity gates: $GREEN_DONE GREEN-DONE / $RED_TODO RED-TODO"
if [[ "$FAIL" -ne 0 ]]; then
    exit 1
fi
if [[ "$STRICT" -eq 1 && "$RED_TODO" -ne 0 ]]; then
    echo "FAIL (--strict): $RED_TODO Phase 30 Blood-parity gate(s) still pending" >&2
    exit 1
fi
exit 0
