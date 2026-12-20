#!/usr/bin/env bash
# The local mirror of CI: the same checks, in the same order, failing fast on the first red step.
#
#   scripts/gate.sh            run every step
#   scripts/gate.sh --list     print the step names
#   scripts/gate.sh lint std   run only the named steps (in gate order)
#
# Run it before every push to main. Environment:
#   GATE_SCRATCH  SwiftPM scratch path (default /tmp/al-gate-build; keeps .build out of worktrees)
#   GATE_CONFIG   debug (default) or release
set -euo pipefail

cd "$(dirname "$0")/.."
SCRATCH="${GATE_SCRATCH:-/tmp/al-gate-build}"
CONFIG="${GATE_CONFIG:-debug}"
AL="$SCRATCH/$CONFIG/al"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-gate.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

step_workflows() {
  local file
  for file in .github/workflows/*.yml; do
    ruby -ryaml -e 'YAML.load_file(ARGV[0])' "$file" || { echo "gate: invalid YAML: $file" >&2; return 1; }
  done
  python3 -c 'import json; json.load(open(".ci/action.json"))' || { echo "gate: invalid .ci/action.json" >&2; return 1; }
}
step_journal() { python3 scripts/verify_journal.py; }
step_build() { swift build --scratch-path "$SCRATCH" -c "$CONFIG" --product al; }
step_format() { swift format lint --strict -r Sources Tests Package.swift; }
step_swiftlint() { swiftlint lint --config .swiftlint.yml --strict --quiet; }
step_swift_test() { swift test --scratch-path "$SCRATCH" -c "$CONFIG"; }
step_lint() { "$AL" format --check std/ bootstrap/ examples/ && "$AL" lint bootstrap/ && "$AL" lint std/; }
step_std() { "$AL" test std/; }
step_doc() { "$AL" doc std -o "$TMP/api-index.json" --check; }
step_coverage() { "$AL" coverage std/ --no-proof-cache > /dev/null; }
step_seed() { "$AL" selfhost regen-seed && git diff --exit-code Sources/CAlBootstrap/; }
step_selfhost() {
  "$AL" selfhost build
  "$AL" selfhost check bootstrap/lexer/token.al
  "$AL" selfhost lint bootstrap/lint/linter.al
  AL0="$AL" ./bootstrap/selfhost_verify.sh
}
step_pkg() {
  "$AL" pkg check examples/hello-project --no-proof-cache --format sarif > /dev/null
  "$AL" pkg check examples/log-indexer --no-proof-cache --format sarif > /dev/null
}

STEPS=(workflows journal build format swiftlint swift_test lint std doc coverage seed selfhost pkg)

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
