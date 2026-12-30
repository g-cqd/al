#!/usr/bin/env bash
# `al` local mirror of CI (ZERO Swift, ZERO C compiler source! BSOTA-8 Deduplicated DAG).
#
#   scripts/gate.sh              run all 15 steps (bounded-parallel waves + quiet serial `scale`)
#   scripts/gate.sh --serial     run all 15 steps strictly serially
#   scripts/gate.sh --quick      fast pre-commit subset (workflows bootstrap lint tests examples)
#   scripts/gate.sh --list       print all step names
#   scripts/gate.sh lint tests   run only the named steps (dash or underscore accepted)
#   scripts/gate.sh --only tests run one named step
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-gate.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
AL="${GATE_AL:-${AL:-$ROOT/build/al}}"
export AL
export AL_BIN="$AL"
export AL_STD_DIR="$ROOT/std"
BOOT_HASH_FILE="$TMP/stage2.sha256"

STEPS=(
  workflows
  bootstrap
  ddc
  stage0_san
  lint
  selfhost
  tests
  conformance
  cache
  examples
  devtools
  soundness
  sanitizers
  pco
  scale
)
QUICK_STEPS=(workflows bootstrap lint tests examples)

SERIAL=0
WANTED=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --list)
      printf '%s\n' "${STEPS[@]//_/-}"
      exit 0
      ;;
    --serial)
      SERIAL=1
      shift
      ;;
    --quick)
      WANTED=("${QUICK_STEPS[@]}")
      shift
      ;;
    --only)
      if [ -z "${2:-}" ]; then
        echo "gate: --only requires a step name (see --list)" >&2
        exit 2
      fi
      WANTED+=("$2")
      shift 2
      ;;
    -*)
      echo "gate: unknown flag '$1' (see --list)" >&2
      exit 2
      ;;
    *)
      WANTED+=("$1")
      shift
      ;;
  esac
done

selected() {
  [ "${#WANTED[@]}" -eq 0 ] && return 0
  local name
  for name in ${WANTED[@]+"${WANTED[@]}"}; do
    [ "${name//-/_}" = "$1" ] && return 0
  done
  return 1
}

for name in ${WANTED[@]+"${WANTED[@]}"}; do
  known=0
  for step in "${STEPS[@]}"; do
    [ "${name//-/_}" = "$step" ] && known=1
  done
  if [ "$known" -ne 1 ]; then
    echo "gate: unknown step '$name' (see --list)" >&2
    exit 2
  fi
done

ensure_al() {
  if [ ! -x "$AL" ]; then
    AL_BOOTSTRAP_HASH_OUT="$BOOT_HASH_FILE" bash seed/bootstrap.sh "$AL"
  fi
}

step_workflows() {
  local file
  for file in .github/workflows/*.yml .github/dependabot.yml; do
    ruby -ryaml -e 'YAML.load_file(ARGV[0])' "$file" || { echo "gate: invalid YAML: $file" >&2; return 1; }
  done
  ruby -E UTF-8 -ryaml -e '
    Dir.glob("docs-site/content/**/*.md").sort.each do |f|
      txt = File.read(f, encoding: "UTF-8")
      if txt =~ /\A---\n(.*?)\n---/m
        YAML.safe_load($1, permitted_classes: [Date, Time])
      end
    end
  ' || { echo "gate: invalid YAML frontmatter in docs-site" >&2; return 1; }
}

step_bootstrap() {
  AL_BOOTSTRAP_HASH_OUT="$BOOT_HASH_FILE" bash seed/bootstrap.sh "$AL"
}

step_ddc() {
  if [ -s "$BOOT_HASH_FILE" ]; then
    local ref_h cc_bin
    ref_h="$(cat "$BOOT_HASH_FILE")"
    cc_bin="${CC:-cc}"
    bash seed/verify_ddc.sh --ref-hash "$ref_h" --already-verified-cc "$cc_bin"
  else
    bash seed/verify_ddc.sh
  fi
}

step_stage0_san() {
  bash scripts/test_stage0_sanitizers.sh
}

step_lint() {
  ensure_al
  "$AL" lint --auto compiler/driver/al_cli.al
  "$AL" lint compiler std examples Benchmarks
  local over
  over="$(find compiler std examples al_tests Benchmarks -name '*.al' -exec wc -l {} + 2>/dev/null | awk '$1 > 500 && $2 != "total" {print $1, $2}' || true)"
  if [ -n "$over" ]; then
    echo "gate: .al files exceeding 500-line ceiling:" >&2
    echo "$over" >&2
    return 1
  fi
  local fl_ign
  fl_ign="$(grep -rnE 'style:(disable|ignore).*file_length' compiler std examples al_tests Benchmarks 2>/dev/null || true)"
  if [ -n "$fl_ign" ]; then
    echo "gate: forbidden file_length ignore directive(s) found:" >&2
    echo "$fl_ign" >&2
    return 1
  fi
}

step_selfhost() {
  if [ -s "$BOOT_HASH_FILE" ] && [ -x "$AL" ]; then
    local ref_h skip_dup
    ref_h="$(cat "$BOOT_HASH_FILE")"
    skip_dup=0
    selected tests && skip_dup=1
    AL_SELFHOST_PREBUILT_AL="$AL" \
      AL_SELFHOST_REF_HASH="$ref_h" \
      AL_SELFHOST_SKIP_DUP_STDLIB="$skip_dup" \
      bash compiler/selfhost_verify.sh
  else
    bash compiler/selfhost_verify.sh
  fi
}

step_tests() {
  ensure_al
  bash al_tests/run_all.sh "$AL"
}

step_conformance() {
  ensure_al
  bash conformance/run-all.sh
  AL_BIN="$AL" bash scripts/test_protocol_oracles.sh
}

step_cache() {
  ensure_al
  bash scripts/test_inc_cache_soundness.sh --strict-workers
}

step_examples() {
  ensure_al
  bash scripts/test_examples_build.sh
}

step_devtools() {
  ensure_al
  if ! (AL_DEVTOOLS_JOBS="${AL_DEVTOOLS_JOBS:-4}" bash scripts/test_devtools_e2e.sh); then return 1; fi
  AL_BIN="$AL" bash scripts/test_multiarch_codegen.sh
  AL_BIN="$AL" bash scripts/test_waves_e2e.sh
  "$AL" lint docs/snippets/*.al
  "$AL" doc --sync-check docs-site/content/
  "$AL" doc --sync-check README.md
  "$AL" doc --verify docs-site/content/
  "$AL" doc --verify README.md
  "$AL" doc --verify docs/STYLE_GUIDE.md
}

step_soundness() {
  ensure_al
  bash scripts/test_verify_soundness.sh
  "$AL" test --auto compiler/tests/ast_completeness_test.al
  bash scripts/test_cert_ct_adversarial.sh
  bash scripts/test_cert_corrupt_fuzz.sh
  bash scripts/test_verifier_soundness_fuzz.sh
  AL_BIN="$AL" bash scripts/test_sandbox.sh
  AL_BIN="$AL" bash scripts/test_intrinsics_bijection.sh
  AL_BIN="$AL" bash scripts/test_crypto_ct.sh
}

step_scale() {
  ensure_al
  bash scripts/test_huge_deps.sh
  bash scripts/test_compiler_speed_gate.sh
}

step_pco() {
  ensure_al
  bash scripts/test_pco.sh "$AL" --strict
  bash scripts/test_theory_opts.sh "$AL" --strict
  bash scripts/test_certified_tv.sh "$AL" --strict
  bash scripts/test_diffgraph_cli.sh "$AL" --strict
  bash scripts/test_octagon_simd_tools.sh "$AL" --strict
  bash scripts/test_formal_diff.sh
  if command -v wasm-ld >/dev/null 2>&1 && command -v node >/dev/null 2>&1; then
    bash scripts/test_x64_wasm_opt.sh
  fi
  if command -v drat-trim >/dev/null 2>&1 || [ -x "$HOME/.local/bin/drat-trim" ]; then
    bash scripts/test_proof_differential.sh
  fi
}

step_sanitizers() {
  ensure_al
  bash scripts/test_sanitizers.sh
  bash scripts/test_concurrency_san.sh
  AL_BIN="$AL" bash scripts/test_c11_diff.sh
}

T_TOTAL_START=$SECONDS
FAILED=0
SUMMARY=()

run_step() {
  local s="$1"
  local started=$SECONDS
  local rc=0
  echo "=== gate: ${s//_/-}"
  # Run outside any `if`/`||`/`&&` context so Bash does NOT suppress `set -e`
  # inside `step_*` (otherwise a failing first command followed by a passing command
  # would be silently swallowed!).
  set +e
  ( set -euo pipefail; "step_$s" )
  rc=$?
  set -e
  if [ "$rc" -eq 0 ]; then
    SUMMARY+=("ok    ${s//_/-} ($((SECONDS - started))s)")
  else
    SUMMARY+=("FAIL  ${s//_/-} ($((SECONDS - started))s)")
    FAILED=1
  fi
}

run_wave() {
  local wave_name="$1"
  shift
  local active=()
  local s
  for s in "$@"; do
    selected "$s" && active+=("$s")
  done
  [ "${#active[@]}" -eq 0 ] && return 0

  if [ "$SERIAL" = "1" ] || [ "${#active[@]}" -le 1 ]; then
    for s in "${active[@]}"; do
      run_step "$s"
      [ "$FAILED" -eq 0 ] || return 0
    done
    return 0
  fi

  echo "=== gate wave [$wave_name]: ${active[*]//_/-}"
  local wave_start=$SECONDS
  local next_hb=60
  local pids=()
  local starts=()
  local done_flags=()
  for s in "${active[@]}"; do
    local log="$TMP/wave_${s}.log"
    starts+=("$SECONDS")
    done_flags+=(0)
    # Never invoke `run_wave` inside `if`/`||`/`&&`; explicit `set -euo pipefail`
    # guarantees every failing command inside `step_*` aborts the worker immediately.
    ( set -euo pipefail; "step_$s" > "$log" 2>&1 ) &
    pids+=("$!")
  done

  local n="${#active[@]}"
  local finished=0
  local i=0
  while [ "$finished" -lt "$n" ]; do
    local running=()
    i=0
    while [ "$i" -lt "$n" ]; do
      if [ "${done_flags[$i]}" -eq 0 ]; then
        if kill -0 "${pids[$i]}" 2>/dev/null; then
          running+=("${active[$i]//_/-}")
        else
          local rc=0
          wait "${pids[$i]}" || rc=$?
          local dt=$((SECONDS - starts[i]))
          local s="${active[$i]}"
          local log="$TMP/wave_${s}.log"
          done_flags[i]=1
          finished=$((finished + 1))
          if [ "$rc" -eq 0 ]; then
            echo "  ok    ${s//_/-} (${dt}s)"
            SUMMARY+=("ok    ${s//_/-} (${dt}s)")
          else
            echo "  FAIL  ${s//_/-} (${dt}s) — tail of output:" >&2
            tail -40 "$log" >&2
            SUMMARY+=("FAIL  ${s//_/-} (${dt}s)")
            FAILED=1
          fi
        fi
      fi
      i=$((i + 1))
    done
    if [ "$finished" -lt "$n" ]; then
      local elapsed=$((SECONDS - wave_start))
      if [ "$elapsed" -ge "$next_hb" ] && [ "${#running[@]}" -gt 0 ]; then
        echo "  ... wave [$wave_name] running (${elapsed}s): ${running[*]}"
        next_hb=$((elapsed + 60))
      fi
      sleep 1
    fi
  done
  return 0
}

if [ "$SERIAL" = "1" ] || [ "${#WANTED[@]}" -eq 1 ]; then
  for step in "${STEPS[@]}"; do
    selected "$step" || continue
    run_step "$step"
    [ "$FAILED" -eq 0 ] || break
  done
else
  # Never wrap `run_wave` / `run_step` in `if` or `|| true` — Bash suppresses `errexit`
  # recursively inside any condition or `||` list, which would hide failing subcommands!
  # Wave 0: workflows + bootstrap (bootstrap produces $AL and $BOOT_HASH_FILE for downstream waves)
  run_wave "0-bootstrap" workflows bootstrap
  if [ "$FAILED" -eq 0 ]; then
    # Wave 1: independent verification & fast suites (DDC + Stage-0 ASan/UBSan + lint + conformance + cache + examples)
    run_wave "1-verify" ddc stage0_san lint conformance cache examples
    # Wave 2: main test suites + selfhost + devtools
    if [ "$FAILED" -eq 0 ]; then
      run_wave "2-suites" tests selfhost devtools
    fi
    # Wave 3: soundness + sanitizers + PCO
    if [ "$FAILED" -eq 0 ]; then
      run_wave "3-hardening" soundness sanitizers pco
    fi
    # Wave 4: QUIET serial phase for speed & huge-deps gates (zero CPU contention -> SH-C7!)
    if [ "$FAILED" -eq 0 ] && selected scale; then
      run_step scale
    fi
  fi
fi

T_TOTAL=$((SECONDS - T_TOTAL_START))
echo ""
if [ "$FAILED" -ne 0 ]; then
  echo "=== gate: FAILED (${T_TOTAL}s total)" >&2
  printf '%s\n' "${SUMMARY[@]}" >&2
  exit 1
fi
echo "=== gate: all green (${T_TOTAL}s total)"
printf '%s\n' "${SUMMARY[@]}"
