#!/usr/bin/env bash
# Automated Compiler Speed & Incremental Build Scorecard (vs anthropics/rattle claims).
# Benchmarks against an isolated copy (HEAD snapshot by default if compiler/ is dirty, or --working-tree).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL_BIN="${AL_BIN:-$ROOT/build/al}"
USE_WORKTREE=0
if [[ "${1:-}" == "--working-tree" ]]; then
    USE_WORKTREE=1
fi

TMP="$(mktemp -d /tmp/al-speed-scorecard.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

if [[ ! -x "$AL_BIN" ]]; then
    echo "error: compiler binary not found at $AL_BIN" >&2
    exit 1
fi

mkdir -p "$TMP/repo"
if [[ "$USE_WORKTREE" -eq 1 ]]; then
    cp -R "$ROOT/compiler" "$ROOT/std" "$ROOT/examples" "$TMP/repo/"
    SNAP_LABEL="working-tree"
else
    git -C "$ROOT" archive HEAD compiler std examples | tar -x -C "$TMP/repo"
    SNAP_LABEL="HEAD ($(git -C "$ROOT" rev-parse --short HEAD))"
fi

extract_ms() {
    python3 -c '
import re, sys
s = sys.stdin.read()
m = re.findall(r"([0-9]+\.[0-9]+)\s*ms", s)
print(m[-1] if m else "ERR")
'
}

extract_cached() {
    python3 -c '
import re, sys
s = sys.stdin.read()
m = re.findall(r"cached\s+([0-9]+/[0-9]+)", s)
print(m[-1] if m else "-")
'
}

run_case() {
    local label="$1"
    shift
    local out
    out="$("$@" 2>&1)"
    local ms cached
    ms="$(printf '%s\n' "$out" | extract_ms)"
    cached="$(printf '%s\n' "$out" | extract_cached)"
    printf "  %-48s %9s ms   (cache: %s)\n" "$label" "$ms" "$cached"
}

echo "=== al Compiler Speed & Incremental Build Scorecard ==="
echo "Binary   : $AL_BIN"
echo "Snapshot : $SNAP_LABEL"
echo "Host     : $(uname -m) $(sw_vers -productName 2>/dev/null || uname -s) $(sw_vers -productVersion 2>/dev/null || uname -r) ($(sysctl -n hw.ncpu 2>/dev/null || nproc) cores)"
echo ""

(
    cd "$TMP/repo"

    echo "[1/4] Front-End, Sema & Formal Verification (compiler graph, ~35k LOC)"
    run_case "al lint (compiler graph)" "$AL_BIN" lint --auto compiler/driver/al_pure_cli.al
    run_case "al check (lex+parse+sema+ownership)" "$AL_BIN" check --auto compiler/driver/al_pure_cli.al
    run_case "al verify (274 RUP-certified formal proofs)" "$AL_BIN" verify --auto compiler/driver/al_pure_cli.al

    echo ""
    echo "[2/4] Cold Builds (124 compiler files + 53-file UI app)"
    run_case "Cold -O0 (124 files, self-compile)" "$AL_BIN" build -O0 --auto compiler/driver/al_pure_cli.al -o "$TMP/al_o0"
    run_case "Cold -O2 (124 files, self-compile)" "$AL_BIN" build -O2 --auto compiler/driver/al_pure_cli.al -o "$TMP/al_o2"
    run_case "Cold -O3 (124 files, self-compile)" "$AL_BIN" build -O3 --auto compiler/driver/al_pure_cli.al -o "$TMP/al_o3"
    run_case "Cold -O0 (53 files, examples/ui_mini_counter)" "$AL_BIN" build -O0 --auto examples/ui_mini_counter.al -o "$TMP/ui_mc"

    echo ""
    echo "[3/4] Incremental Builds (--cache on isolated 124-file compiler copy)"
    run_case "Warmup -O0 (--cache)" "$AL_BIN" build -O0 --cache "$TMP/c0" --auto compiler/driver/al_pure_cli.al -o "$TMP/inc0"
    run_case "No-op rebuild -O0 (--cache)" "$AL_BIN" build -O0 --cache "$TMP/c0" --auto compiler/driver/al_pure_cli.al -o "$TMP/inc0"

    printf '\n// incremental benchmark comment\n' >> compiler/lint/linter.al
    run_case "1-line comment edit -O0 (--cache)" "$AL_BIN" build -O0 --cache "$TMP/c0" --auto compiler/driver/al_pure_cli.al -o "$TMP/inc0"

    python3 - <<'PY'
p = "compiler/lint/linter.al"
txt = open(p).read()
needle = "        var lines: usize = 1\n"
assert needle in txt, "needle not found"
with open(p, "w") as f:
    f.write(txt.replace(needle, needle + "        let _incProbe: usize = 1\n", 1))
PY
    run_case "1-line body stmt add -O0 (--cache)" "$AL_BIN" build -O0 --cache "$TMP/c0" --auto compiler/driver/al_pure_cli.al -o "$TMP/inc0"

    python3 - <<'PY'
p = "compiler/lint/linter.al"
txt = open(p).read()
with open(p, "w") as f:
    f.write(txt.replace("let _incProbe: usize = 1", "let _incProbe: usize = 2", 1))
PY
    run_case "1-line body const edit -O0 (--cache)" "$AL_BIN" build -O0 --cache "$TMP/c0" --auto compiler/driver/al_pure_cli.al -o "$TMP/inc0"

    run_case "Warmup -O2 (--cache)" "$AL_BIN" build -O2 --cache "$TMP/c2" --auto compiler/driver/al_pure_cli.al -o "$TMP/inc2"
    run_case "No-op rebuild -O2 (--cache)" "$AL_BIN" build -O2 --cache "$TMP/c2" --auto compiler/driver/al_pure_cli.al -o "$TMP/inc2"

    python3 - <<'PY'
p = "compiler/lint/linter.al"
txt = open(p).read()
with open(p, "w") as f:
    f.write(txt.replace("let _incProbe: usize = 2", "let _incProbe: usize = 3", 1))
PY
    run_case "1-line body const edit -O2 (--cache)" "$AL_BIN" build -O2 --cache "$TMP/c2" --auto compiler/driver/al_pure_cli.al -o "$TMP/inc2"

    python3 - <<'PY'
p = "compiler/lint/linter.al"
txt = open(p).read()
with open(p, "w") as f:
    f.write(txt.replace("let _incProbe: usize = 3\n", "let _incProbe: usize = 3\n        let _incProbe2: usize = 4\n", 1))
PY
    run_case "1-line body stmt add -O2 (--cache)" "$AL_BIN" build -O2 --cache "$TMP/c2" --auto compiler/driver/al_pure_cli.al -o "$TMP/inc2"
)

echo ""
echo "[4/4] Rattle Speed Claims Reference Targets"
echo "  - Rattle incremental debug build claim : <100 ms (--unproved, memory-UNSAFE)"
echo "  - al target (1-line body edit, -O0)    : < 40 ms (100% memory-SAFE!)"
echo "  - al target (1-line body edit, -O2)    : < 75 ms (beats Rattle dev AT -O2!)"
echo "  - al target (no-op incremental)        : < 15 ms"
echo "  - Rattle self-host bootstrap           : 4-6 hours (12 cores, 32 GiB RAM)"
echo "  - al cold -O3 self-compile             : ~1.0 s  (~80 MiB RAM)"
echo "  - al formal verify (274 RUP proofs)    : ~54 ms  (target < 20 ms parallel)"
