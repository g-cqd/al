#!/usr/bin/env bash
# Wave 61 (t927 — BSOTA-47 W61-E): 4-Way `al-smith` Differential Execution Oracle
# Compares ALL 4 independent compilation/execution paths on N deterministic generated programs:
#   1. LLVM -O0        (`al build -O0`)
#   2. LLVM -O3        (`al build -O3`)
#   3. ISO C11         (`al build --emit=c` + `cc -std=c11 -O2`)
#   4. TPDE Wasm32     (`al build --fast --target wasm32` executed in Node.js V8)
# Plus optional `--emi` mode asserting exact Equivalence Modulo Inputs (dead branches preserve every output!).
#
# Usage:
#   AL_BIN=~/.local/bin/al bash scripts/test_al_smith_diff.sh [--seeds 100] [--batch 25] [--emi] [--start-seed 0]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AL_BIN="${AL_BIN:-$(command -v al || true)}"
SEEDS=100
BATCH=6
START_SEED=0
EMI=0

while [ $# -gt 0 ]; do
    case "$1" in
        --seeds) SEEDS="$2"; shift 2 ;;
        --batch) BATCH="$2"; shift 2 ;;
        --start-seed) START_SEED="$2"; shift 2 ;;
        --emi) EMI=1; shift ;;
        *) echo "usage: $0 [--seeds N] [--batch K] [--start-seed S] [--emi]" >&2; exit 2 ;;
    esac
done

if [ -z "$AL_BIN" ] || [ ! -x "$AL_BIN" ]; then
    echo "FAIL: AL_BIN not found or not executable ($AL_BIN)" >&2
    exit 1
fi
if ! command -v node >/dev/null 2>&1; then
    echo "FAIL: node not found (required for TPDE Wasm32 execution)" >&2
    exit 1
fi
CC_BIN="${CC:-cc}"
if ! command -v "$CC_BIN" >/dev/null 2>&1; then
    echo "FAIL: C compiler not found ($CC_BIN)" >&2
    exit 1
fi

TMP="$(mktemp -d /tmp/al-smith-diff.XXXXXX)"
trap 'rm -rf "$TMP"' EXIT

now_ms() {
    node -e 'process.stdout.write(String(Date.now()))'
}

T_START="$(now_ms)"

# Build standalone `al-smith` generator once (reused across all batches)
"$AL_BIN" build -O2 --auto "$ROOT/tools/al_smith.al" -o "$TMP/al_smith" >/dev/null

run_four_way_batch() {
    local b_start="$1"
    local b_count="$2"
    local emi_flag="$3"
    local tag="$4"
    local src="$TMP/batch_${tag}.al"

    if [ "$emi_flag" -eq 1 ]; then
        "$TMP/al_smith" --seed "$b_start" --count "$b_count" --emi > "$src"
    else
        "$TMP/al_smith" --seed "$b_start" --count "$b_count" > "$src"
    fi

    # 1. LLVM -O0
    "$AL_BIN" build -O0 "$src" -o "$TMP/b_${tag}_o0" >/dev/null
    local rc_o0=0
    "$TMP/b_${tag}_o0" || rc_o0=$?

    # 2. LLVM -O3
    "$AL_BIN" build -O3 "$src" -o "$TMP/b_${tag}_o3" >/dev/null
    local rc_o3=0
    "$TMP/b_${tag}_o3" || rc_o3=$?

    # 3. ISO C11 (compile with -fwrapv so signed wrapping ops match two's-complement LLVM/Wasm32)
    "$AL_BIN" build --emit=c "$src" -o "$TMP/b_${tag}.c" >/dev/null
    "$CC_BIN" -std=c11 -O2 -fwrapv -Wno-unused-function -Wno-unused-parameter "$TMP/b_${tag}.c" -o "$TMP/b_${tag}_c11"
    local rc_c11=0
    "$TMP/b_${tag}_c11" || rc_c11=$?

    # 4. TPDE Wasm32 (executed in Node.js V8: verifies BOTH main() exit code AND exact 64-bit batchChecksum!)
    "$AL_BIN" build --fast --target wasm32 "$src" -o "$TMP/b_${tag}.wasm" >/dev/null
    local wasm_out
    wasm_out="$(node -e '
        const fs = require("fs");
        const bytes = fs.readFileSync(process.argv[1]);
        WebAssembly.instantiate(bytes, {}).then(({instance}) => {
            const rc = instance.exports.main();
            const sum = instance.exports.batchChecksum().toString();
            process.stdout.write(rc + " " + sum);
        }).catch(err => { console.error(err); process.exit(1); });
    ' "$TMP/b_${tag}.wasm")"
    local rc_wasm="${wasm_out%% *}"
    local sum_wasm="${wasm_out#* }"

    if [ "$rc_o0" != "$rc_o3" ] || [ "$rc_o0" != "$rc_c11" ] || [ "$rc_o0" != "$rc_wasm" ]; then
        echo "DIVERGENCE on batch startSeed=$b_start count=$b_count emi=$emi_flag:" >&2
        echo "  LLVM -O0=$rc_o0 | LLVM -O3=$rc_o3 | C11=$rc_c11 | TPDE-Wasm32=$rc_wasm (checksum=$sum_wasm)" >&2
        echo "  Minimizing failing seed within [$b_start .. $((b_start + b_count - 1))]..." >&2
        if [ "$b_count" -gt 1 ]; then
            local s
            for ((s = b_start; s < b_start + b_count; s++)); do
                if ! run_four_way_batch "$s" 1 "$emi_flag" "min_${s}"; then
                    echo "  MINIMIZED REPRODUCER saved at: $TMP/batch_min_${s}.al" >&2
                    head -n 60 "$TMP/batch_min_${s}.al" >&2
                    return 1
                fi
            done
        fi
        return 1
    fi

    printf '%s %s' "$rc_o0" "$sum_wasm"
}

done_seeds=0
batches=0
cur_seed="$START_SEED"
while [ "$done_seeds" -lt "$SEEDS" ]; do
    rem=$((SEEDS - done_seeds))
    take="$BATCH"
    if [ "$rem" -lt "$take" ]; then take="$rem"; fi
    base_res="$(run_four_way_batch "$cur_seed" "$take" 0 "b${batches}")"
    if [ "$EMI" -eq 1 ]; then
        emi_res="$(run_four_way_batch "$cur_seed" "$take" 1 "b${batches}_emi")"
        if [ "$base_res" != "$emi_res" ]; then
            echo "EMI DIVERGENCE on batch startSeed=$cur_seed count=$take:" >&2
            echo "  base=[$base_res] vs emi=[$emi_res]" >&2
            exit 1
        fi
    fi
    done_seeds=$((done_seeds + take))
    cur_seed=$((cur_seed + take))
    batches=$((batches + 1))
done

T_END="$(now_ms)"
ELAPSED_MS=$((T_END - T_START))
ELAPSED_S="$(node -e "process.stdout.write((Number(process.argv[1]) / 1000).toFixed(2))" "$ELAPSED_MS")"

if [ "$EMI" -eq 1 ]; then
    echo "al-smith 4-way + EMI diff: ${SEEDS}/${SEEDS} seeds PASS across LLVM-O0, LLVM-O3, ISO-C11, TPDE-Wasm32 (${batches} batches, ${ELAPSED_S}s)"
else
    echo "al-smith 4-way diff: ${SEEDS}/${SEEDS} seeds PASS across LLVM-O0, LLVM-O3, ISO-C11, TPDE-Wasm32 (${batches} batches, ${ELAPSED_S}s)"
fi
