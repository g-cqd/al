---
id: J-026
date: 2026-12-23
title: Phase 16 — Self-Hosting Sugar, Full 4-Trait Auto-@derive Quad, 100% std/examples/pure-compiler proven mod & RUP Implication Proofs (510/510 PASS)
kind: milestone
phase: P15
status: shipped
commits: 6beba8b, 289b9be, 011c9c2, bcbd9d3, f2c3f3d, cd8dc83, d82881e, 1fe9cef, e500962, d8335ab
studies: S-01, S-06, S-08, S-10, S-21
summary: "Full 4-trait auto @derive(Equatable, Hashable, Codable, Observable), +%=/-%=/*%=/<<=/>>= sugar across 200+ files, 100% std/examples/pure-compiler proven mod, RUP ensures A ==> B & InvariantVerifier upgrades (510/510 PASS)."
---

## Summary of Phase 16 (`t368`–`t375`)

1. **Full 4-Trait Zero-Step Automatic `@derive` Quad (`6beba8b`, `011c9c2`, `t368`, `t372`):**
   - `@derive(Equatable)` (`0x1000` -> `operator fun ==`), `@derive(Hashable)` (`0x2000` -> `fun hash(into hasher: inout Hasher)`), `@derive(Codable)` (`0x4000` -> `encodeJson`/`encodeProto` + `@field(N)`), and `@derive(Observable)` (`0x8000` -> `keyPath`/`get`/`set` with `==` early-cutoff + `@ObservationIgnored` + `proven` `ObservationRegistrar` bridging into `DirtyLayoutCache`).
   - Synthesized by `proven mod` `compiler/emit/{value_derive_synth,codable_synth,observable_synth}.al` and auto-expanded inline by `proven mod` `compiler/driver/al_pure_derive.al` across `al build`/`test`/`run`/`check`/`verify`/`-e` with zero manual `al expand` step.

2. **Syntactic Sugar & Codebase-Wide Dogfooding (`011c9c2`, `bcbd9d3`, `f2c3f3d`, `cd8dc83`, `1fe9cef`, `t369`, `t370`, `t374`):**
   - Added `+%=`, `-%=`, `*%=`, `<<=`, `>>=` end-to-end across lexer, parser, LLVM IR, C11 seed emitter, `SpecVerifier`, and `InvariantVerifier`, plus `AL_BSPAN` C11 `b"..."` byte-string support and `proven` `AstArena.tokenMatches(src, tok, b"word")`.
   - Rewrote **`1,163`** compound assignments (`521` across `103` `compiler/` files + `642` across `std/` & `examples/`) and **`233`** zero-alloc `Span(stack: N)` sites (`80` `std/` files).

3. **`100.0%` `proven mod` Across `std/`, `examples/`, and Pure `compiler/` + Verifier Soundness (`d82881e`, `1fe9cef`, `e500962`, `t373`, `t374`):**
   - Achieved **`337 / 337 = 100.0%`** `std/` implementation modules, **`21 / 21 = 100.0%`** modular `examples/`, and **`100.0%`** of pure (non-FFI) `compiler/` modules (`156 / 205` total compiler) under `proven mod` with **0 verify errors** repo-wide!
   - Fixed `compiler/verify/protocol_axioms.al` default-method filtering, added `==>` binary implication parsing (`prec 2`), added **RUP-certified `ensures A ==> B` implication verification & liar refutation** + sound typed parameter interval seeding (`u8..usize`, `i8..i32`, `bool`) in `SpecVerifier`, and upgraded `InvariantVerifier` to RUP-certify one-armed `if`, `guard ... else`, De Morgan `||`, and `+=`/`+%=`/`-=`/`-%=`.

4. **Test Surface Surge & 3-Compiler Wheeler DDC Verification (`t371`, `t375`):**
   - Grew `al_tests/run_all.sh` to **`510 / 510` PASS** (`+19` new `proven mod` compiler/derive/implication/stress suites + `+24` adversarial RFC/LRAT/boundary tests on `thread-13`'s lane) and DevTools & Soundness E2E to **`14 / 14` PASS**, with 3-Compiler Wheeler DDC + Stage-2 bit-identical fixed point verified across all `148` compiler modules (`301` RUP proofs).
