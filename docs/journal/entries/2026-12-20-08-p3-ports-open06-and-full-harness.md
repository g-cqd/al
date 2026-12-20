---
id: J-013
date: 2026-12-20
title: P3 Closure — Proven AemiJSON/Protobuf/HTTP Ports, OPEN-06 Complete, Harness Polish & Full 6-Axis Pass
kind: milestone
phase: P3
status: shipped
commits: b4e6079, a549ea3, a800b2c, 08021a7, 40ea4cf, eb75403, 55aae43, 1350020
studies: S-01, S-08, S-10, S-21
summary: "Closed P3 engineering workstreams: AlEmitC/AlParse/t14-t75 polish, OPEN-06 al_pure linear-field gaps, proven AemiJSON/Protobuf/HTTP-16k ports, exportSMTObligations alignment, and full 6-axis al-harness --profile=full pass."
---

## Context & Engineering Fixes
1. **Stage-0 Harness & Family 1 Polish (`b4e6079`):**
   - `Sources/AlEmitC/CEmitter+Stmt.swift`: emitted scoped `{ ... }` blocks for inner `.block` expressions so C11 matches LLVM `-O2` on nested variable shadowing (`P3PolishAndDiagnosticsTests`, output `112`).
   - `Sources/AlParse/Parser.swift`: lowered `maxBlockDepth` from `512` to `256` so adversarial deep-brace inputs fail cleanly without overflowing 512 KiB cooperative/LSP worker thread stacks.
   - Closed `t14` (`'self' is not available` inside `static fun`), `t17` (human-readable property names instead of `__get_`/`__set_`), `t18` (reject non-`static` implementation of `static` protocol requirements), and `t75` (generic function inference on call and struct-field member arguments).
2. **Closed Remaining `OPEN-06` in `al_pure` (`a549ea3`):**
   - `bootstrap/verify/ownership_linear.al` & `checker.al`: added `checkStructLinearFields` rejecting copyable structs that contain linear fields.
   - `bootstrap/verify/ownership.al`: extended `consumeOperand` via `OwnershipEnv.placeRoot` to track partial linear field moves (`consume w.inner` invalidates parent root).
   - Verified in `bootstrap/selfhost_verify.sh` with Wheeler DDC parity (`al_pure_2.o == al_pure_c.o`).
3. **Integrated Proven AemiFamily Stdlib Ports (`a800b2c`, `08021a7`, `40ea4cf`, `eb75403`, `55aae43`):**
   - Merged `std/core/{bytes,endian,tape}.al`, `std/text/{ascii,json,json_query,json_writer}.al`, `std/serialization/protobuf/{wire,index,fields}.al`, full `conformance/` differential harnesses vs `AemiJSON`/`AemiProtobuf`/`AemiHTTP`, `bootstrap/tests/sh28_string_escapes.al` (`\r`/`\t`/`\0` escapes in `al_pure`), and HTTP/1/HPACK fixes (201/204/401/403/405 status lines + per-worker `ConnectionSlab`/`DeadlineWheel` raised from `256` to `16,384`).
4. **Full 6-Axis `al-harness --profile=full` Real Verification Bug Fixed (`1350020`):**
   - Running `al-harness --profile=full` caught a genuine drift in `Verifier.exportSMTObligations`: it was omitting `assumeParameterInvariants`, `structInvariants`, `verifiedFunctions`, and `constUnsignedDivMod` rewrites used by `Verifier.verify`, causing `AlAuditKernel` RUP re-checks to report spurious SAT on `std/collections/ring.al` and `std/text/encoding/leb128.al`, while `Verifier+Invariants.swift` left R1 satisfiability witness receipts unmarked for `rupCertified`.
   - After aligning `exportSMTObligations` and marking R1 satisfiability witness receipts in `1350020`, **every axis `A`..`F` of `al-harness --profile=full` passed**: `0` errors across Axis B (`10/10` RUP on `core_kernels`, `250` RUP + `73.3%` bodyKill + `87.0%` specKill on `std_proven_deep`, `11/11` differential oracle programs), Wheeler DDC verified (`bootstrap_ddc` PASS), TSan/leak `11/11` PASS, `ct_violations=0` (`welch |t| <= 1.62`), and `0` lint/bidi/repro drift.
