#!/usr/bin/env bash
# Pure-`al` Conformance Gate (ZERO Swift!): verifies & tests every RFC/wire/protocol stdlib module
# using the self-hosted `build/al` compiler (`al verify --auto` + `al test --auto`).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AL="${AL:-$ROOT/build/al}"
if [ ! -x "$AL" ]; then
    echo "conformance/run-all.sh: missing compiler at $AL (run bash scripts/bootstrap_seed.sh first)" >&2
    exit 2
fi

FILES=(
    std/core/bytes.al
    std/core/endian.al
    std/core/tape.al
    std/text/ascii.al
    std/encoding/json/json.al
    std/encoding/json/writer.al
    std/encoding/json/query.al
    std/encoding/json/codec.al
    std/encoding/protobuf/wire.al
    std/encoding/protobuf/index.al
    std/encoding/protobuf/fields.al
    std/encoding/protobuf/codec.al
    std/http/headers.al
    std/http/validation.al
    std/http/h1/parser.al
    std/http/h1/chunked.al
    std/http/h1/serializer.al
    std/http/h2/hpack.al
    std/http/h2/hpack_codec.al
    std/http/server/deadline_wheel.al
    std/http/server/conn_slab.al
)

FAILED=0
PASSED=0
echo "=== Pure-al Conformance Gate ($AL) ==="
for f in "${FILES[@]}"; do
    out=""
    if out="$(cd "$ROOT" && "$AL" verify --auto "$f" 2>&1)" \
        && out="$(cd "$ROOT" && "$AL" test --auto "$f" 2>&1)"; then
        printf "  [PASS] %s\n" "$f"
        PASSED=$((PASSED + 1))
    else
        printf "  [FAIL] %s\n" "$f" >&2
        printf '%s\n' "$out" | head -n 6 | sed 's/^/         /' >&2
        FAILED=$((FAILED + 1))
    fi
done

echo "Conformance summary: $PASSED passed, $FAILED failed (total ${#FILES[@]}, ZERO Swift)"
[ "$FAILED" -eq 0 ]
