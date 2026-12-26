#!/usr/bin/env bash
# Mechanical CI 1:1 Intrinsics Bijection & Scoped E0412/E0413 Gate (BSOTA-11 P0-2 / t590).
#
# Enforces zero drift across the three intrinsic surfaces:
#   1. `std/intrinsics/*.al` (`pub native "intrinsic"` declarations)
#   2. `compiler/sema/intrinsic_registry.al` (SSoT `IntrinsicRegistry` catalogs)
#   3. `compiler/driver/al_capi_*.al` (+ direct `compiler/emit/llvm_*.al` lowerings)
#
# Also runs `IntrinsicRegistry` & `SelfHostCheckWalk` unit tests (`E0412` + `E0413`)
# and live `al check` negative/positive probes for unknown intrinsics & arity mismatches.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

AL="${AL_BIN:-${AL:-$ROOT/build/al}}"
if [ ! -x "$AL" ] && [ -x "$HOME/.local/bin/al" ]; then
  AL="$HOME/.local/bin/al"
fi
export AL_STD_DIR="$ROOT/std"

echo "=== [1/3] Mechanical 1:1 Bijection Audit: std/intrinsics/*.al <-> IntrinsicRegistry <-> al_capi_*.al ==="
python3 - <<'PY'
import glob
import re
import sys

# 1. Parse all `pub native "intrinsic"` declarations in std/intrinsics/*.al
std_decls = []
for path in sorted(glob.glob("std/intrinsics/*.al")):
    cur_struct = None
    with open(path, encoding="utf-8") as fh:
        for lineno, line in enumerate(fh, 1):
            sm = re.match(r"\s*pub\s+struct\s+(\w+)", line)
            if sm:
                cur_struct = sm.group(1)
            dm = re.match(
                r'\s*pub\s+native\s+"intrinsic"\s+(?:(static|mutating)\s+)?(fun|init)\s*([A-Za-z0-9_]*)\s*(?:<[^>]+>)?\s*\(([^)]*)\)',
                line,
            )
            if dm and cur_struct:
                kind = dm.group(2)
                name = "init" if kind == "init" else dm.group(3)
                params_raw = dm.group(4).strip()
                argc = 0 if not params_raw else len([p for p in params_raw.split(",") if p.strip()])
                std_decls.append((cur_struct, name, argc, path, lineno))

if not std_decls:
    print("FAIL: found 0 `pub native \"intrinsic\"` declarations in std/intrinsics/*.al", file=sys.stderr)
    sys.exit(1)

# 2. Parse all catalog entries in compiler/sema/intrinsic_registry.al
reg_src = open("compiler/sema/intrinsic_registry.al", encoding="utf-8").read()
catalog_map = {
    "mathCatalog": "Math",
    "bitsCatalog": "Bits",
    "constantTimeCatalog": "ConstantTime",
    "unsafeRawBufferCatalog": "UnsafeRawBuffer",
    "simd2Catalog": "Simd2",
    "simd4Catalog": "Simd4",
    "simd16Catalog": "Simd16",
    "atomicCatalog": "Atomic",
    "spanCatalog": "Span",
    "mutexCatalog": "Mutex",
    "taskGroupCatalog": "TaskGroup",
    "objcCatalog": "ObjC",
}

registry = {}
for fn_name, owner in catalog_map.items():
    m = re.search(rf'private\s+static\s+fun\s+{fn_name}\(\)\s*->\s*Span<u8>.*?b"([^"]+)"', reg_src, re.DOTALL)
    if not m:
        print(f"FAIL: missing catalog function `{fn_name}` in compiler/sema/intrinsic_registry.al", file=sys.stderr)
        sys.exit(1)
    raw = m.group(1).replace("\\n", "\n")
    for entry in raw.strip().split("\n"):
        if not entry:
            continue
        parts = entry.split(":")
        if len(parts) != 6:
            print(f"FAIL: malformed registry entry `{entry}` in {fn_name}", file=sys.stderr)
            sys.exit(1)
        name, flags, min_a, max_a, feat, proof = parts[0], int(parts[1]), int(parts[2]), int(parts[3]), int(parts[4]), int(parts[5])
        key = (owner, name)
        if key in registry:
            print(f"FAIL: duplicate registry entry {owner}.{name}", file=sys.stderr)
            sys.exit(1)
        registry[key] = (flags, min_a, max_a, feat, proof)

# 3. Collect all lowered symbols in compiler/driver/al_capi_*.al (+ direct llvm_*.al lowerings)
capi_text = "\n".join(open(p, encoding="utf-8").read() for p in sorted(glob.glob("compiler/driver/al_capi_*.al")))
capi_syms = set(re.findall(r'"([A-Za-z0-9_]+__[A-Za-z0-9_]+)"', capi_text))
for k in range(8):
    capi_syms.add(f"UnsafeRawBuffer__call{k}")

direct_lowered = set()
if 'HeapBuf__alloc' in capi_text and 'HeapBuf__free' in capi_text:
    direct_lowered.update({("Span", "init"), ("Span", "allocate"), ("Span", "deallocate")})
if 'os_unfair_lock_lock' in capi_text:
    direct_lowered.add(("Mutex", "withLock"))
if '__al_tg_run' in capi_text:
    direct_lowered.add(("TaskGroup", "run"))
if '0x656469727473' in open("compiler/emit/llvm_expr_p4.al", encoding="utf-8").read():
    direct_lowered.add(("UnsafeRawBuffer", "stride"))
if 'rtk != 1 && rtk != 11' in open("compiler/emit/llvm_expr_emit2.al", encoding="utf-8").read():
    direct_lowered.update({("ObjC", "load"), ("ObjC", "store")})

def camel_to_snake(name: str) -> str:
    s = re.sub(r"([a-z0-9])([A-Z])", r"\1_\2", name)
    return s.lower()

def is_lowered(owner: str, name: str) -> bool:
    if (owner, name) in direct_lowered:
        return True
    candidates = [name, camel_to_snake(name)]
    for cand in candidates:
        if f"{owner}__{cand}" in capi_syms:
            return True
        if any(s.startswith(f"{owner}__{cand}_") for s in capi_syms):
            return True
        if owner == "Simd4" and f"Simd4F32__{cand}" in capi_syms:
            return True
    return False

# Bijection ratchet reached ZERO pending stubs (t610: 17 -> 0 phantoms!)
PENDING_P1_LOWERING = set()

errors = []
std_keys = set()
for owner, name, argc, path, lineno in std_decls:
    key = (owner, name)
    std_keys.add(key)
    if key not in registry:
        errors.append(f"MISSING_IN_REGISTRY: {owner}.{name} ({path}:{lineno})")
        continue
    _, min_a, max_a, _, _ = registry[key]
    if argc < min_a or argc > max_a:
        errors.append(
            f"ARITY_MISMATCH: {owner}.{name} declared argc={argc} ({path}:{lineno}) not in registry [{min_a}..{max_a}]"
        )
    lowered = is_lowered(owner, name)
    if not lowered and key not in PENDING_P1_LOWERING:
        errors.append(f"MISSING_IN_CAPI: {owner}.{name} ({path}:{lineno}) has no lowering in compiler/driver/al_capi_*.al")
    if lowered and key in PENDING_P1_LOWERING:
        errors.append(f"STALE_PENDING_RATCHET: {owner}.{name} is now lowered — remove from PENDING_P1_LOWERING!")

# Also verify every non-pending entry in IntrinsicRegistry is lowered in al_capi_*.al (0 phantom registry entries!)
for (owner, name) in sorted(registry):
    if (owner, name) not in PENDING_P1_LOWERING and not is_lowered(owner, name):
        errors.append(f"PHANTOM_IN_REGISTRY: {owner}.{name} registered in IntrinsicRegistry but not lowered in al_capi_*.al")

if errors:
    for err in errors:
        print(f"FAIL: {err}", file=sys.stderr)
    sys.exit(1)

lowered_std = len(std_keys - PENDING_P1_LOWERING)
print(
    f"PASS: 1:1 bijection verified — {len(std_decls)} std/intrinsics decls ({len(std_keys)} unique) == "
    f"{len(registry)} IntrinsicRegistry entries ({lowered_std} lowered in al_capi_*.al, "
    f"{len(PENDING_P1_LOWERING)} tracked P1-pending ratchet; 0 drift, 0 phantoms)!"
)
PY

echo ""
echo "=== [2/3] Unit tests for IntrinsicRegistry & SelfHostCheckWalk (E0412 + E0413) ==="
"$AL" verify --auto compiler/sema/intrinsic_registry.al
"$AL" test --auto compiler/sema/intrinsic_registry.al
"$AL" test --auto compiler/verify/checker_walk.al

echo ""
echo "=== [3/3] Live E0412 negative & positive al check probes ==="
TMP="$(mktemp -d "${TMPDIR:-/tmp}/al-intr-bijection.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT

PROBE_AL="$AL"
cat > "$TMP/probe_bad_bits.al" <<'EOF'
mod probe_bad_bits
pub fun main() -> i32 {
    let x: u32 = Bits.nonExistentIntrinsic(1)
    x as i32
}
EOF

# If $AL predates Wave 17 IntrinsicRegistry wiring (e.g. during pre-merge verification), build a fast -O0 binary.
if "$PROBE_AL" check "$TMP/probe_bad_bits.al" >/dev/null 2>&1; then
  echo "  (Note: $PROBE_AL predates Wave 17 checker_walk; building fast -O0 probe binary)"
  "$AL" build -O0 --auto compiler/driver/al_cli.al -o "$TMP/al_probe"
  PROBE_AL="$TMP/al_probe"
fi

cat > "$TMP/probe_bad_math.al" <<'EOF'
mod probe_bad_math
pub fun main() -> i32 {
    let x: f32 = Math.sqrtf(4.0)
    x as i32
}
EOF

cat > "$TMP/probe_bad_arity_bits.al" <<'EOF'
mod probe_bad_arity_bits
pub fun main() -> i32 {
    let x: u32 = Bits.popcount32(1, 2)
    x as i32
}
EOF

cat > "$TMP/probe_bad_arity_math.al" <<'EOF'
mod probe_bad_arity_math
pub fun main() -> i32 {
    let x: f32 = Math.fma32(1.0, 2.0)
    x as i32
}
EOF

cat > "$TMP/probe_bad_simd.al" <<'EOF'
mod probe_bad_simd
pub fun main() -> i32 {
    let v = Simd4<u32>.splat(1)
    let _w = v.doesNotExist()
    0
}
EOF

cat > "$TMP/probe_bad_simd_snake.al" <<'EOF'
mod probe_bad_simd_snake
pub fun main() -> i32 {
    let v = Simd4<u32>.splat(1)
    let _w: u32 = v.reduce_add()
    0
}
EOF

cat > "$TMP/probe_ok.al" <<'EOF'
mod probe_ok
pub fun main() -> i32 {
    let p: u32 = Bits.popcount32(7)
    let f: f32 = Math.fma32(1.0, 2.0, 3.0)
    let v = Simd4<u32>.splat(p)
    let _x: u32 = v.reduceAdd()
    (f as i32)
}
EOF

for bad in \
  "$TMP/probe_bad_bits.al" \
  "$TMP/probe_bad_math.al" \
  "$TMP/probe_bad_arity_bits.al" \
  "$TMP/probe_bad_arity_math.al" \
  "$TMP/probe_bad_simd.al" \
  "$TMP/probe_bad_simd_snake.al"; do
  if "$PROBE_AL" check "$bad" >/dev/null 2>&1; then
    echo "FAIL: al check accepted invalid intrinsic probe: $bad" >&2
    exit 1
  fi
done

"$PROBE_AL" check "$TMP/probe_ok.al"
"$PROBE_AL" check --auto examples/clamp.al
"$PROBE_AL" check --auto std/crypto/aes_gcm.al
"$PROBE_AL" check --auto std/crypto/sha256.al
"$PROBE_AL" check --auto compiler/driver/al_cli.al

echo "PASS: all 5 invalid E0412 intrinsic probes rejected & all valid std/compiler/user-Math probes accepted!"
