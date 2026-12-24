---
id: J-060
date: 2026-12-23
title: "Phase 48 — Swift-Idiomatic CaseIterable (allCases + for-in) & RawRepresentable (var rawValue + fail-closed init?(rawValue:)), Beyond-SOTA OptionSet & SetAlgebra (BitSet256 + Set<T>)"
kind: milestone
phase: P15
status: shipped
commits: 6d199542
studies: S-01, S-06, S-08, S-10, S-21
summary: "Redesigned CaseIterable (allCases + for-in) and RawRepresentable (var rawValue + init?(rawValue:)) to Swift ergonomics, and shipped Beyond-SOTA OptionSet/SetAlgebra with hardware popcount/BLSR & CT-6 predicates!"
---

## Summary of Phase 48

1. **Swift-Idiomatic `CaseIterable` & `RawRepresentable` (Zero Legacy `caseCount`/`caseAt`/`fromRawValue`!):**
   - **Failable Initializers (`compiler/ast/parse_mod_members.al`):** Added `init?(...)` syntax support returning `Self?` (`Optional`).
   - **Enum Computed Properties & Optional Unwrapping (`compiler/emit/{llvm_expr_p1,llvm_computed,llvm_expr_p2,llvm_collections,llvm_ast_helpers,llvm_ast_stmt}.al`, `compiler/sema/symbols_traits.al`):**
     - `enum E: CaseIterable` now synthesizes a zero-allocation `EAllCases` `BidirectionalCollection` (`var count`, `var isEmpty`, `var startIndex`, `var endIndex`, `subscript(self, _:)`, `first()`, `last()`) and `static var allCases: EAllCases`, enabling native `E.allCases.count`, `E.allCases[i]`, `E.allCases.first()`, and **`for c in E.allCases { ... }`**!
     - `enum E: RawRepresentable` now synthesizes `var rawValue: u32` (honoring explicit `case ok = 200`, `case notFound = 404`) and **fail-closed `init?(rawValue: u32)`** returning `nil` on any invalid raw value (eliminating unsafe silent fallback to case 0!).
     - Updated `std/core/protocols.al` (`RawRepresentable`, `CaseIterable`) and migrated every caller across `std/`, `compiler/tests/`, and `docs/snippets/` — locked at **0 legacy `caseCount()`/`caseAt()`/`fromRawValue()` hits** in DevTools E2E **`#46`**.

2. **Beyond-SOTA `SetAlgebra` & `OptionSet` (`compiler/emit/optionset_synth.al`, `std/core/protocols.al`, `std/collections/{bitset,set}.al`):**
   - Added first-class `pub protocol SetAlgebra: Equatable` and refined `pub protocol OptionSet: SetAlgebra, RawRepresentable`.
   - **`OptionSetSynth` (28 auto-synthesized properties & methods on any `struct F: OptionSet`):**
     - **O(1) Hardware Properties:** `isEmpty`, `count` (`Bits.popcount64`), `isSingleton`, `lowestBit` (`BLSI`), `lowestBitIndex` (`Bits.trailingZeros64`).
     - **Complete Boolean Lattice:** `contains`, `containsAny`, `union`, `intersection`, `subtracting`, `symmetricDifference`, `isSubset(of:)`, `isStrictSubset(of:)`, `isSuperset(of:)`, `isStrictSuperset(of:)`, `isDisjointWith(_:)`, `removingLowestBit()`.
     - **Mutating In-Place Algebra (works on `pub let rawValue: u64`!):** `insert`, `remove`, `formUnion`, `formIntersection`, `formSymmetricDifference`, `subtract`, `popLowestBit()` (O(popcount) BLSR loop!).
     - **Security & CT-6 Wire Hardening (Beyond Swift):** `masked(to:)`, `hasUnknownBits(allowed:)`, `ctContains(_:)`, `ctIsSubset(of:)` (100% branchless CT-6!).
   - Upgraded `OptionSetBits`, `FilePermissions`, `BitSet256` (4-word branchless `SetAlgebra` + `popFirst()` + CT-6 `ctContains`), and `Set<T>` (`Simd16<u8>` SwissTable `O(min(|A|, |B|))` full `SetAlgebra`).
   - Locked E2E in `compiler/tests/sh58_phase48_swift_protocols_and_sota_set_algebra.al` and DevTools E2E **`#46`**.
