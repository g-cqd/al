---
id: J-061
date: 2026-12-23
title: "Phase 49 — Multi-Repo Toolchain DX: Out-of-Tree AL_STD_DIR / ~/.local/share/al/std Resolution & Human-Readable al lint Rule Names"
kind: milestone
phase: P15
status: shipped
commits: 1ed40e44
studies: S-01, S-06, S-08, S-10, S-21
summary: "Added AL_STD_DIR and $HOME/.local/share/al/std fallback to --auto stdlib resolution for seamless out-of-tree projects and upgraded al lint to print human-readable [rule_name] diagnostics alongside mask=N!"
---

## Summary of Phase 49

Driven by real-world external repository feedback (`AemiWire` external WireGuard/BLAKE2s/XChaCha20 modules), shipped two high-leverage toolchain DX upgrades:

1. **Out-of-Tree `--auto` Stdlib Resolution (`compiler/driver/al_pure_fs.al`):**
   - Added `PureFS.tryStdlibRoot` resolving `std/...` imports outside the `al` repository working directory via:
     1. `$AL_STD_DIR` (`<AL_STD_DIR>/<rest>.al`, `<AL_STD_DIR>/<rest>/mod.al`, or `<AL_STD_DIR>/std/<rest>.al`), and
     2. `$HOME/.local/share/al/std` (installed right alongside `~/.local/bin/al`).
   - External repositories can now invoke `al test --auto` / `al verify --auto` / `al build --auto` directly from their own CWD with zero workarounds!

2. **Human-Readable `al lint` Rule Diagnostics (`compiler/driver/al_pure_lint_dir.al`, `compiler/driver/al_pure_cli.al`):**
   - Added `PureLintDir.formatLintMask` so `al lint` prints `al-pure-lint: violation mask=64 [redundant_type_cast] in <path>` (listing every violated rule name in `[...]` alongside `mask=N`).
   - Locked E2E in DevTools E2E **`#47`**.
