#!/usr/bin/env bash
# Builds and installs the `al` Zed extension (WASM component + tree-sitter-al WASM grammar + queries + LSP).
set -euo pipefail

EXT_SRC="$(cd "$(dirname "$0")" && pwd)"
ZED_EXT_ROOT="${ZED_EXT_ROOT:-$HOME/Library/Application Support/Zed/extensions}"
ZED_INST="$ZED_EXT_ROOT/installed/al"
ZED_WORK="$ZED_EXT_ROOT/work/al"

LLVM_CLANG="${LLVM_CLANG:-/opt/homebrew/opt/llvm/bin/clang}"
WASM_LD="${WASM_LD:-$(command -v wasm-ld || echo /opt/homebrew/opt/lld/bin/wasm-ld)}"
TS_CLI="${TS_CLI:-$(command -v tree-sitter || echo /opt/homebrew/bin/tree-sitter)}"
WASM_TOOLS="${WASM_TOOLS:-$(command -v wasm-tools || echo /opt/homebrew/bin/wasm-tools)}"

echo "=== 1. Generate tree-sitter-al parser (ABI 14) ==="
(
    cd "$EXT_SRC/grammars/tree-sitter-al"
    "$TS_CLI" generate --abi 14
)

echo "=== 2. Compile grammars/al.wasm (dylink.0 wasm32 dynamic grammar for Zed) ==="
TMP_INC="$(mktemp -d /tmp/al-ts-wasm.XXXXXX)"
trap 'rm -rf "$TMP_INC"' EXIT
cat > "$TMP_INC/stdlib.h" <<'H'
#pragma once
#include <stddef.h>
void *malloc(size_t);
void *calloc(size_t, size_t);
void *realloc(void *, size_t);
void free(void *);
void abort(void);
H
cat > "$TMP_INC/string.h" <<'H'
#pragma once
#include <stddef.h>
void *memcpy(void *, const void *, size_t);
void *memset(void *, int, size_t);
int memcmp(const void *, const void *, size_t);
H
cat > "$TMP_INC/stdio.h" <<'H'
#pragma once
H

"$LLVM_CLANG" \
    --target=wasm32-unknown-unknown \
    -O2 -fPIC -fvisibility=hidden -fno-builtin \
    -isystem "$TMP_INC" \
    -I "$EXT_SRC/grammars/tree-sitter-al/src" \
    -c "$EXT_SRC/grammars/tree-sitter-al/src/parser.c" \
    -o "$TMP_INC/al_parser.o"

"$WASM_LD" \
    --experimental-pic -shared --no-entry --import-memory --import-undefined \
    --export=tree_sitter_al \
    "$TMP_INC/al_parser.o" \
    -o "$EXT_SRC/grammars/al.wasm"

"$WASM_TOOLS" validate "$EXT_SRC/grammars/al.wasm"

echo "=== 3. Compile Rust Zed extension component (extension.wasm, wasm32-wasip2) ==="
(
    cd "$EXT_SRC"
    cargo build --release --target wasm32-wasip2
    cp target/wasm32-wasip2/release/zed_al.wasm "$EXT_SRC/extension.wasm"
)
"$WASM_TOOLS" validate "$EXT_SRC/extension.wasm"

echo "=== 4. Install into Zed ($ZED_INST) ==="
mkdir -p "$ZED_INST/grammars" "$ZED_INST/languages/al" "$ZED_WORK"
cp "$EXT_SRC/extension.toml" "$ZED_INST/extension.toml"
cp "$EXT_SRC/extension.wasm" "$ZED_INST/extension.wasm"
cp "$EXT_SRC/grammars/al.wasm" "$ZED_INST/grammars/al.wasm"
cp "$EXT_SRC/languages/al/"* "$ZED_INST/languages/al/"

echo "=== 5. Register in Zed extensions/index.json ==="
python3 - "$ZED_EXT_ROOT/index.json" <<'PY'
import json, os, sys

idx_path = sys.argv[1]
if os.path.exists(idx_path):
    idx = json.load(open(idx_path, "r", encoding="utf-8"))
else:
    idx = {"extensions": {}, "themes": {}, "icon_themes": {}, "languages": {}}

idx.setdefault("extensions", {})["al"] = {
    "manifest": {
        "id": "al",
        "name": "al",
        "version": "0.5.0",
        "schema_version": 1,
        "description": "First-class al language support for Zed: syntax highlighting, outline, runnables, and native pure-al LSP (`al lsp`).",
        "repository": "https://github.com/g-cqd/al",
        "authors": ["Aemi Studio <https://github.com/g-cqd>"],
        "lib": {"kind": "Rust", "version": "0.7.0"},
        "themes": [],
        "icon_themes": [],
        "languages": ["languages/al"],
        "grammars": {
            "al": {
                "repository": "https://github.com/g-cqd/al",
                "rev": "84ae84388b3a",
                "path": "editors/zed-al/grammars/tree-sitter-al",
            }
        },
        "language_servers": {
            "al-lsp": {
                "language": None,
                "languages": ["al"],
                "language_ids": {"al": "al"},
                "code_action_kinds": None,
            }
        },
        "context_servers": {},
        "slash_commands": {},
        "snippets": None,
        "capabilities": [],
        "debug_adapters": {},
    },
    "dev": True,
}

# Bitmask: highlights(1) | brackets(2) | outline(4) | indents(8) | textobjects(512) | runnables(128) = 655
idx.setdefault("languages", {})["al"] = {
    "extension": "al",
    "path": "languages/al",
    "matcher": {
        "path_suffixes": ["al"],
        "first_line_pattern": None,
        "modeline_aliases": [],
    },
    "hidden": False,
    "grammar": "al",
    "query_files": 655,
}

tmp_path = idx_path + ".tmp"
with open(tmp_path, "w", encoding="utf-8") as f:
    json.dump(idx, f, indent=2)
os.replace(tmp_path, idx_path)
print("Registered `al` extension & language in:", idx_path)
PY

echo "=== Installed al Zed extension! ==="
ls -lh "$ZED_INST" "$ZED_INST/grammars" "$ZED_INST/languages/al"
