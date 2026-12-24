# `al` Agent & Contributor Index

All human and automated contributors working in this repository follow two canonical documents:

1. **[`CONTRIBUTING.md`](CONTRIBUTING.md)** — Engineering contract, problem framing, vertical-slice planning, simplification, testing/verification, performance/energy measurement, security/CT-6 hardening, and release/DDC gates.
2. **[`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md)** — Syntax, formatting, `<= 500`-line modularity, naming, factual-only technical writing standard, and `al format` / `al lint` rules.

## Non-Negotiable Summary

- **Priority order:** `safety & security & correctness > reliability > maintainability > performance & energy > velocity`.
- **Self-hosted source:** All code in `compiler/`, `std/`, `examples/`, and `al_tests/` is written in `al`; `seed/al_seed.c.gz` is the reproducible C11 bootstrap seed.
- **Hard quality bar:** `<= 500` lines per `.al` file (`0` `file_length` suppressions), `0` `al lint` violations, `0` legacy syntax or unused wrappers, `proven mod` wherever side-effect-free.
- **Factual-only writing:** Describe only what is implemented and verified in the current codebase. Do not include subjective/promotional terms, roadmap/phase tags, or process diaries in code, comments, or documentation.
- **Evidence before completion:** Every bug fix or soundness fix requires a regression or negative fixture; every performance or energy claim requires a measured before/after `al-bench` run.
- **Verification before push:** Run `bash scripts/gate.sh`; when `compiler/` changes, regenerate `seed/al_seed.c.gz` + `seed/al_seed.sha256` and confirm 3-compiler Wheeler DDC fixed-point parity.
- **macOS installation:** Unlink before copying (`rm -f ~/.local/bin/al && cp build/al ~/.local/bin/al`) so AMFI code-signature caches stay valid.
