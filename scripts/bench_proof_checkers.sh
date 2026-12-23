#!/usr/bin/env bash
# Heavy-Proof Benchmark Suite: pure-al 10 GiB Streaming LRAT/RAT vs official C lrat-check & drat-trim.
#
# Measures median wall-clock time, speedup, and MB/s across:
#   - Default Kissat 4.0.5 FULL-inprocessing + Extended-Resolution RAT proofs (PHP(7,6), PHP(8,7),
#     PHP(9,8) 1.70 MB, Clique K8, Tseitin 6x5/7x6, 100v random 3-SAT),
#   - Large pure-RUP LRAT proof (PHP(9,8) 5.35 MB, 38,647 steps, 1.51M words),
#   - Heavy 101.7 MB synthetic streaming compaction proof (2.2M derive+delete cycles -> 10 GiB projection).
#
# Usage:
#   AL_BIN=build/al bash scripts/bench_proof_checkers.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AL_BIN="${AL_BIN:-$ROOT/build/al}"
DRAT_TRIM="${DRAT_TRIM:-$(command -v drat-trim || echo "$HOME/.local/bin/drat-trim")}"
LRAT_CHECK="${LRAT_CHECK:-$(command -v lrat-check || echo "$HOME/.local/bin/lrat-check")}"
KISSAT="${KISSAT:-$(command -v kissat || echo "$HOME/.local/bin/kissat")}"

if [[ ! -x "$AL_BIN" || ! -x "$DRAT_TRIM" || ! -x "$LRAT_CHECK" || ! -x "$KISSAT" ]]; then
    echo "FAIL: requires build/al, drat-trim, lrat-check, and kissat" >&2
    exit 1
fi

TMP="$(mktemp -d /tmp/al-bench-proofs.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

RUNNER="$TMP/tla_mltt_oracle_runner"
(cd "$ROOT" && "$AL_BIN" build -O3 --auto "$ROOT/fixtures/verify/claims/tla_mltt_oracle_runner.al" -o "$RUNNER" >/dev/null)

echo "=== al Heavy-Proof Benchmark Suite (-O3 LratStreamChecker vs official C lrat-check) ==="
python3 - "$RUNNER" "$KISSAT" "$DRAT_TRIM" "$LRAT_CHECK" "$TMP" <<'PY'
import os, random, subprocess, sys, time
RUNNER, KISSAT, DRAT_TRIM, LRAT_CHECK, TMP = sys.argv[1:6]

def write_cnf(path, nvars, clauses):
    with open(path, "w") as f:
        f.write(f"p cnf {nvars} {len(clauses)}\n")
        for c in clauses:
            f.write(" ".join(map(str, c)) + " 0\n")

def php_cnf(p, h):
    cl = [[i * h + j + 1 for j in range(h)] for i in range(p)]
    for j in range(h):
        for i1 in range(p):
            for i2 in range(i1 + 1, p):
                cl.append([-(i1 * h + j + 1), -(i2 * h + j + 1)])
    return p * h, cl

def graph_col(k, col):
    cl = [[v * col + c + 1 for c in range(col)] for v in range(k)]
    for u in range(k):
        for v in range(u + 1, k):
            for c in range(col):
                cl.append([-(u * col + c + 1), -(v * col + c + 1)])
    return k * col, cl

def tseitin(rows, cols):
    edges = []; adj = [[] for _ in range(rows * cols)]
    for r in range(rows):
        for c in range(cols):
            u = r * cols + c
            if c + 1 < cols:
                v = r * cols + (c + 1); e = len(edges) + 1; edges.append((u, v)); adj[u].append(e); adj[v].append(e)
            if r + 1 < rows:
                v = (r + 1) * cols + c; e = len(edges) + 1; edges.append((u, v)); adj[u].append(e); adj[v].append(e)
    cl = []
    for u in range(rows * cols):
        inc = adj[u]; par = 1 if u == 0 else 0; d = len(inc)
        for m in range(1 << d):
            if (bin(m).count("1") & 1) != par:
                cl.append([-inc[k] if (m & (1 << k)) else inc[k] for k in range(d)])
    return len(edges), cl

items = [
    ("php_7_6_DEFAULT",     True,  *php_cnf(7, 6)),
    ("php_8_7_DEFAULT",     True,  *php_cnf(8, 7)),
    ("php_9_8_DEFAULT",     True,  *php_cnf(9, 8)),
    ("php_9_8_RUP",         False, *php_cnf(9, 8)),
    ("clique_K8_DEFAULT",   True,  *graph_col(8, 7)),
    ("tseitin_6x5_DEFAULT", True,  *tseitin(6, 5)),
    ("tseitin_7x6_DEFAULT", True,  *tseitin(7, 6)),
]
for s in range(1, 40):
    rng = random.Random(s + 9000)
    cl = [[v if rng.random() < 0.5 else -v for v in rng.sample(range(1, 101), 3)] for _ in range(450)]
    cp = os.path.join(TMP, f"r100_{s}.cnf")
    write_cnf(cp, 100, cl)
    if subprocess.run([KISSAT, "-q", cp], stdout=subprocess.PIPE, stderr=subprocess.PIPE).returncode == 20:
        items.append(("rand3sat_100v_DEF", True, 100, cl))
        break

print(f"{'Benchmark':<20} | {'Size':>8} | {'Steps':>7} | {'RAT':>5} | {'lrat-check':>10} | {'al Stream':>10} | {'Speedup':>7} | {'MB/s':>7}")
print("-" * 96)
for name, full, nv, cl in items:
    cp = os.path.join(TMP, f"{name}.cnf")
    dp = os.path.join(TMP, f"{name}.drat")
    lp = os.path.join(TMP, f"{name}.lrat")
    write_cnf(cp, nv, cl)
    kcmd = [KISSAT, "--no-binary", cp, dp] if full else [
        KISSAT, "--no-binary", "--eliminate=false", "--substitute=false",
        "--sweep=false", "--congruence=false", "--factor=false", cp, dp
    ]
    subprocess.run(kcmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    subprocess.run([DRAT_TRIM, cp, dp, "-L", lp], stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    steps = 0; rat = 0
    with open(lp) as f:
        for line in f:
            t = line.split()
            if not t or t[1] == "d": continue
            steps += 1; z = t.index("0", 1)
            if any(h.startswith("-") for h in t[z+1:-1]) or z + 2 == len(t): rat += 1
    sz = os.path.getsize(lp)
    lc_t = []; al_t = []
    for _ in range(3):
        t0 = time.perf_counter()
        r1 = subprocess.run([LRAT_CHECK, cp, lp], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        lc_t.append((time.perf_counter() - t0) * 1000.0)
        assert r1.returncode == 0 and "c VERIFIED" in r1.stdout
        t0 = time.perf_counter()
        r2 = subprocess.run([RUNNER, cp, lp], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        al_t.append((time.perf_counter() - t0) * 1000.0)
        assert r2.returncode == 0 and r2.stdout.strip() == "VERIFIED"
    lc_ms = sorted(lc_t)[1]; al_ms = sorted(al_t)[1]
    sz_s = f"{sz/1024:.0f}KB" if sz < 1024*1024 else f"{sz/(1024*1024):.2f}MB"
    mbs = (sz / (1024 * 1024)) / (al_ms / 1000.0)
    print(f"{name:<20} | {sz_s:>8} | {steps:>7} | {rat:>5} | {lc_ms:>8.1f}ms | {al_ms:>8.1f}ms | {lc_ms/al_ms:>6.2f}x | {mbs:>6.1f}")

big_cnf = os.path.join(TMP, "stress.cnf")
big_lrat = os.path.join(TMP, "stress.lrat")
open(big_cnf, "w").write("p cnf 8 4\n1 2 0\n-1 2 0\n1 -2 0\n-1 -2 0\n")
N = 2_200_000
with open(big_lrat, "w") as f:
    cid = 5; buf = []
    for _ in range(N):
        buf.append(f"{cid} 2 3 4 5 6 7 8 0 1 2 0\n{cid} d {cid} 0\n")
        cid += 1
        if len(buf) >= 10000: f.write("".join(buf)); buf.clear()
    if buf: f.write("".join(buf))
    f.write(f"{cid} 2 0 1 2 0\n{cid+1} 0 {cid} 3 4 0\n")
sz = os.path.getsize(big_lrat)
t0 = time.perf_counter()
ra = subprocess.run([RUNNER, big_cnf, big_lrat], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
al_s = time.perf_counter() - t0
t0 = time.perf_counter()
rc = subprocess.run([LRAT_CHECK, big_cnf, big_lrat], stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
lc_s = time.perf_counter() - t0
assert ra.stdout.strip() == "VERIFIED" and "c VERIFIED" in rc.stdout
mbs_al = (sz / (1024 * 1024)) / al_s
print("-" * 96)
print(f"101.7 MB Streaming Compaction ({N:,} derive+delete): al={al_s:.2f}s ({mbs_al:.1f} MB/s, 10 GiB proj={10240.0/mbs_al:.1f}s) vs lrat-check={lc_s:.2f}s ({lc_s/al_s:.2f}x faster)")
PY
