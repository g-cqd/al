#!/usr/bin/env bash
# `al` local mirror of CI (ZERO Swift, ZERO C compiler source!).
#
#   scripts/gate.sh            run every step
#   scripts/gate.sh --list     print the step names
#   scripts/gate.sh lint tests run only the named steps (in gate order)
set -euo pipefail

cd "$(dirname "$0")/.."
TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-gate.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
AL="${GATE_AL:-$PWD/build/al}"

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
step_bootstrap() { bash seed/bootstrap.sh "$AL"; }
step_ddc() { bash seed/verify_ddc.sh; }
step_lint() {
  if [ ! -x "$AL" ]; then bash seed/bootstrap.sh "$AL"; fi
  "$AL" lint --auto compiler/driver/al_cli.al
  local all_files=()
  while IFS= read -r f; do
    all_files+=("$f")
  done < <(find compiler std examples Benchmarks -name '*.al' | sort)
  "$AL" lint "${all_files[@]}"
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
step_selfhost() { bash compiler/selfhost_verify.sh; }
step_tests() {
  if [ ! -x "$AL" ]; then bash seed/bootstrap.sh "$AL"; fi
  bash al_tests/run_all.sh "$AL"
}
step_conformance() {
  if [ ! -x "$AL" ]; then bash seed/bootstrap.sh "$AL"; fi
  AL_BIN="$AL" bash conformance/run-all.sh
}
step_cache() {
  if [ ! -x "$AL" ]; then bash seed/bootstrap.sh "$AL"; fi
  AL_BIN="$AL" bash scripts/test_inc_cache_soundness.sh --strict-workers
}
step_examples() {
  if [ ! -x "$AL" ]; then bash seed/bootstrap.sh "$AL"; fi
  AL_BIN="$AL" bash scripts/test_examples_build.sh
}
step_devtools() {
  if [ ! -x "$AL" ]; then bash seed/bootstrap.sh "$AL"; fi
  if ! (AL_BIN="$AL" bash scripts/test_devtools_e2e.sh); then return 1; fi
  "$AL" lint docs/snippets/*.al
  "$AL" doc --sync-check docs-site/content/
  "$AL" doc --sync-check README.md
  "$AL" doc --verify docs-site/content/
  "$AL" doc --verify README.md
  "$AL" doc --verify docs/STYLE_GUIDE.md
}
step_soundness() {
  if [ ! -x "$AL" ]; then bash seed/bootstrap.sh "$AL"; fi
  AL_BIN="$AL" bash scripts/test_verify_soundness.sh
  "$AL" test --auto compiler/tests/ast_completeness_test.al
  AL_BIN="$AL" bash scripts/test_cert_ct_adversarial.sh
  AL_BIN="$AL" bash scripts/test_cert_corrupt_fuzz.sh
  AL_BIN="$AL" bash scripts/test_verifier_soundness_fuzz.sh
}
step_scale() {
  if [ ! -x "$AL" ]; then bash seed/bootstrap.sh "$AL"; fi
  AL_BIN="$AL" bash scripts/test_huge_deps.sh
  AL_BIN="$AL" bash scripts/test_compiler_speed_gate.sh
}
step_pco() {
  if [ ! -x "$AL" ]; then bash seed/bootstrap.sh "$AL"; fi
  AL_BIN="$AL" bash scripts/test_pco.sh "$AL" --strict
  AL_BIN="$AL" bash scripts/test_theory_opts.sh "$AL" --strict
  AL_BIN="$AL" bash scripts/test_certified_tv.sh "$AL" --strict
  AL_BIN="$AL" bash scripts/test_diffgraph_cli.sh "$AL" --strict
  AL_BIN="$AL" bash scripts/test_octagon_simd_tools.sh "$AL" --strict
  AL_BIN="$AL" bash scripts/test_formal_diff.sh
  if command -v wasm-ld >/dev/null 2>&1 && command -v node >/dev/null 2>&1; then
    AL_BIN="$AL" bash scripts/test_x64_wasm_opt.sh
  fi
  if command -v drat-trim >/dev/null 2>&1 || [ -x "$HOME/.local/bin/drat-trim" ]; then
    AL_BIN="$AL" bash scripts/test_proof_differential.sh
  fi
}

step_sanitizers() {
  if [ ! -x "$AL" ]; then bash seed/bootstrap.sh "$AL"; fi
  AL_BIN="$AL" bash scripts/test_sanitizers.sh
  AL_BIN="$AL" bash scripts/test_concurrency_san.sh
}

STEPS=(workflows bootstrap ddc lint selfhost tests conformance cache examples devtools soundness sanitizers scale pco)

if [[ "${1:-}" == "--list" ]]; then
  printf '%s\n' "${STEPS[@]//_/-}"
  exit 0
fi

wanted=("$@")
selected() {
  [[ ${#wanted[@]} -eq 0 ]] && return 0
  local name
  for name in "${wanted[@]}"; do [[ "${name//-/_}" == "$1" ]] && return 0; done
  return 1
}

for name in "${wanted[@]}"; do
  known=0
  for step in "${STEPS[@]}"; do [[ "${name//-/_}" == "$step" ]] && known=1; done
  [[ $known -eq 1 ]] || { echo "gate: unknown step '$name' (see --list)" >&2; exit 2; }
done

summary=()
for step in "${STEPS[@]}"; do
  selected "$step" || continue
  echo "=== gate: ${step//_/-}"
  started=$SECONDS
  if "step_$step"; then
    summary+=("ok    ${step//_/-} ($((SECONDS - started))s)")
  else
    echo "gate: FAILED at step '${step//_/-}'" >&2
    printf '%s\n' "${summary[@]}" >&2
    exit 1
  fi
done

echo "=== gate: all green"
printf '%s\n' "${summary[@]}"
