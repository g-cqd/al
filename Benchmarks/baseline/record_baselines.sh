#!/usr/bin/env bash
# Records runtime baselines and emitted-LLVM-IR fingerprints for one al commit (task t34).
#
# The Family 1 syntax migration must be IR-identical: re-run this script after the migration and
# compare `ir_hashes.tsv` (any difference is a tool bug) and `runtime.tsv` (deltas beyond noise are
# a regression). Nothing under std/ or bootstrap/ is modified.
#
# Usage:
#   AL_BIN=/path/to/release/al Benchmarks/baseline/record_baselines.sh [out_dir]
# Env:
#   AL_BIN    release `al` built from the commit being measured (default: build .build-release)
#   RUNS      repetitions of each harness binary (default 5; each harness already reports a median of 7)
#   PURE_RUNS repetitions of `al_pure_2 bench` (default 12; it is noisy, report min and median)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"
SHA="$(git rev-parse HEAD)"
OUT="${1:-$ROOT/Benchmarks/baseline/results/$SHA}"
RUNS="${RUNS:-5}"
PURE_RUNS="${PURE_RUNS:-12}"
mkdir -p "$OUT"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-baseline.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

if [[ -z "${AL_BIN:-}" ]]; then
    swift build -c release --scratch-path .build-release --product al >/dev/null
    AL_BIN="$ROOT/.build-release/release/al"
fi
CLANG="clang"
for c in /opt/homebrew/opt/llvm@23/bin/clang /opt/homebrew/opt/llvm/bin/clang; do
    if [[ -x "$c" ]]; then CLANG="$c"; break; fi
done

{
    echo "commit=$SHA"
    echo "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    echo "al_bin=$AL_BIN"
    echo "clang=$("$CLANG" --version | head -n 1)"
    echo "cpu=$(sysctl -n machdep.cpu.brand_string 2>/dev/null || uname -m)"
    echo "uptime_start=$(uptime)"
} > "$OUT/env.txt"

# ---------------------------------------------------------------------------------------------
# 1. IR fingerprints: SHA-256 of the LLVM IR `al build` emits for every std module and bench source.
# ---------------------------------------------------------------------------------------------
echo "=== IR fingerprints ==="
: > "$OUT/ir_hashes.tsv"
while IFS= read -r src; do
    if "$AL_BIN" build "$src" --target llvm -o "$TMP/ir.ll" >/dev/null 2>"$TMP/ir.err"; then
        printf '%s\t%s\n' "$src" "$(shasum -a 256 "$TMP/ir.ll" | awk '{print $1}')" >> "$OUT/ir_hashes.tsv"
    else
        printf '%s\tBUILD_FAILED\n' "$src" >> "$OUT/ir_hashes.tsv"
    fi
done < <(
    { find std -name '*.al' | sort
      printf '%s\n' Benchmarks/kernels.al Benchmarks/taquin/taquin_board.al Benchmarks/taquin/taquin_solver.al \
          bootstrap/lexer/lexer.al bootstrap/driver/al_pure_cli.al; }
)
echo "$(wc -l < "$OUT/ir_hashes.tsv") sources fingerprinted ($(grep -c BUILD_FAILED "$OUT/ir_hashes.tsv" || true) build failures)"

# ---------------------------------------------------------------------------------------------
# 2. Runtime benchmarks.
# ---------------------------------------------------------------------------------------------
: > "$OUT/raw.tsv"
record() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$OUT/raw.tsv"; }

echo "=== Build std kernel + self-hosted lexer harness ==="
"$AL_BIN" build Benchmarks/kernels.al --target llvm -o "$TMP/kernels.ll" >/dev/null
"$AL_BIN" build bootstrap/lexer/lexer.al --target llvm -o "$TMP/lex.ll" >/dev/null
clang -O3 -mcpu=native -Wno-override-module Benchmarks/bench_al_and_c.c "$TMP/kernels.ll" "$TMP/lex.ll" -o "$TMP/bench_kernels"
cat bootstrap/lexer/token.al bootstrap/lexer/scanners.al bootstrap/lexer/lexer.al > "$TMP/corpus.al"

echo "=== Build Taquin harness ==="
TAQUIN=1
if "$AL_BIN" build Benchmarks/taquin/taquin_board.al --target llvm -o "$TMP/taquin_board.ll" >/dev/null 2>"$TMP/taquin.err" \
    && "$AL_BIN" build Benchmarks/taquin/taquin_solver.al --target llvm -o "$TMP/taquin_solver.ll" >/dev/null 2>>"$TMP/taquin.err"; then
    for f in bench_al taquin_board taquin_solver; do
        src="$TMP/$f.ll"; [[ "$f" == bench_al ]] && src=Benchmarks/taquin/bench_al.c
        "$CLANG" -O3 -mcpu=native -flto -Wno-override-module -c "$src" -o "$TMP/$f.bc"
    done
    "$CLANG" -O3 -mcpu=native -flto "$TMP/bench_al.bc" "$TMP/taquin_board.bc" "$TMP/taquin_solver.bc" -o "$TMP/bench_taquin"
else
    TAQUIN=0
    echo "taquin: al build failed (see taquin_build_errors.txt); taquin rows skipped"
    grep -E "verify failed|error" "$TMP/taquin.err" > "$OUT/taquin_build_errors.txt" || true
fi

echo "=== Build self-hosted al_pure (stage 0 -> 1 -> 2) ==="
"$AL_BIN" build bootstrap/driver/al_pure_cli.al --target llvm -o "$TMP/al_pure_0.ll" >/dev/null
clang -O2 -Wno-override-module "$TMP/al_pure_0.ll" -o "$TMP/al_pure_0"
"$TMP/al_pure_0" build --auto -O3 --cache "$TMP/obj_cache" -o "$TMP/al_pure_1" bootstrap/driver/al_pure_cli.al >/dev/null
"$TMP/al_pure_1" build --auto -O3 --cache "$TMP/obj_cache" -o "$TMP/al_pure_2" bootstrap/driver/al_pure_cli.al >/dev/null

echo "=== Run (RUNS=$RUNS, PURE_RUNS=$PURE_RUNS) ==="
for _ in $(seq 1 "$RUNS"); do
    # kernels: GB/s -> ns/byte, Mops -> ns/op, MB/s -> ns/byte
    while IFS='=' read -r k v; do
        case "$k" in
            al_*_gbs) record "kernels.${k%_gbs}" ns_per_byte "$(python3 -c "print(1.0/$v)")" ;;
            al_*_mops) record "kernels.${k%_mops}" ns_per_op "$(python3 -c "print(1000.0/$v)")" ;;
            al_*_mbs) record "kernels.${k%_mbs}" ns_per_byte "$(python3 -c "print(1000.0/$v)")" ;;
        esac
    done < <("$TMP/bench_kernels" "$TMP/corpus.al")
    # taquin: medians of 7 in ms -> ns
    [[ "$TAQUIN" == 1 ]] && "$TMP/bench_taquin" | tr ' ' '\n' | while IFS='=' read -r k v; do
        case "$k" in
            *_MS) record "taquin.${k%_MS}" ns "$(python3 -c "print($v*1e6)")" ;;
            *_CHK|*_MOVES|*_NODES) record "taquin.$k" checksum "$v" ;;
        esac
    done
done
for _ in $(seq 1 "$PURE_RUNS"); do
    line="$("$TMP/al_pure_2" bench --auto bootstrap/driver/al_pure_cli.al)"
    ms="$(printf '%s' "$line" | sed -E 's/.*\| ([0-9.]+) ?ms.*/\1/')"
    record al_pure_bench ns_per_pass "$(python3 -c "print($ms*1e6)")"
done
echo "uptime_end=$(uptime)" >> "$OUT/env.txt"

# ---------------------------------------------------------------------------------------------
# 3. Summary table (min / median / max over runs; checksums must be constant).
# ---------------------------------------------------------------------------------------------
python3 - "$OUT/raw.tsv" "$SHA" > "$OUT/runtime.tsv" <<'PY'
import collections, statistics, sys
raw, sha = sys.argv[1], sys.argv[2]
rows = collections.OrderedDict()
for line in open(raw):
    name, unit, val = line.rstrip("\n").split("\t")
    rows.setdefault((name, unit), []).append(val)
print("benchmark\tunit\tmin\tmedian\tmax\truns\tcommit")
for (name, unit), vals in rows.items():
    if unit == "checksum":
        ok = "constant" if len(set(vals)) == 1 else "VARIES"
        print(f"{name}\tchecksum\t{vals[0]}\t{ok}\t\t{len(vals)}\t{sha[:7]}")
        continue
    xs = sorted(float(v) for v in vals)
    print(f"{name}\t{unit}\t{xs[0]:.4g}\t{statistics.median(xs):.4g}\t{xs[-1]:.4g}\t{len(xs)}\t{sha[:7]}")
PY
column -t -s $'\t' "$OUT/runtime.tsv"
echo "results: $OUT"
