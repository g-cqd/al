---
id: J-057
date: 2026-12-23
title: "Phase 45 — Complete Concurrency Sendable Triangle (Actor Isolation), Zero Legacy : mut / : move Parser Enforcement & std/ Branchless POD Adoption"
kind: milestone
phase: P15
status: shipped
commits: 9bdb1e31
studies: S-01, S-06, S-08, S-10, S-21
summary: "Completed the Sendable concurrency triangle with actor method boundary checking, eradicated all legacy : mut/: move parameter syntax from std/ & parser, and upgraded std/ POD structs to 0-call branchless Equatable/Hashable!"
---

## Summary of Phase 45

1. **Complete Concurrency `Sendable` Triangle — `actor` Isolation Boundaries (`compiler/abi/wire.al`, `compiler/ast/parse_mod.al`, `compiler/sema/symbols_proto.al`, `compiler/verify/{sendable_check,checker}.al`):**
   - Added `Wire.structActorFlag()` (`4096`, bit 12) stamped by `AstModParser` on `actor` declarations and recognized by `SemaProto.stampStructTraitBits` (actors are `Sendable` by default unless explicit `~Sendable`).
   - Added `SendableCheck.checkActorMethod` invoked for every non-`private` method on an `actor`: rejects raw `*T` pointers, borrowed `Span<T>`, non-`Sendable` structs, `~Sendable` opt-outs, and nested non-`Sendable` structs in parameters or return types while allowing pure opportunistic value structs and explicit `: Sendable` overrides.
   - Locked with negative soundness fixtures `157_actor_param_non_sendable.al` & `158_actor_return_optout_sendable.al` (**`183/183` soundness, `0` XFAIL**) and `compiler/tests/sh55_phase45_actor_sendable_and_no_legacy_mut.al`.

2. **Complete Eradication of Retired `: mut T` & `: move T` Parameter Spellings (`compiler/ast/{parse_family1,parse_mod_fn}.al` + `std/`):**
   - Hardened `AstFamily1.typePositionMode` + `AstModFn.parseOneParameter` to **reject** legacy `: mut T` and `: move T` with a parse error (`AstArena.fail`), requiring canonical `: inout T` / `: consuming T` / `: borrowing T`.
   - Migrated all 9 remaining `: mut ` parameter annotations across `std/` (`ops`, `protocols`, `addr`, `leb128`, `decimal`, `clock`, `string`) to `: inout `, and upgraded `std/` POD structs to zero-call branchless protocol-synthesized `Equatable`/`Hashable`.
   - Locked **0 remaining `: mut ` / `: move ` hits repo-wide** in DevTools E2E **`#43`**.
