/// Formally verified structured diagnostic code, message, and fix-it catalog (`proven mod`).
///
/// Maps compiler error kinds (`0..15`) and lint rule masks (`1..128`) to stable `E`/`W` codes,
/// concise diagnostic summaries, and actionable `help:` fix-it messages.
proven mod compiler.lint.diag_codes

/// Pure catalog of structured `E`/`W` diagnostic codes, messages, and fix-it hints.
pub struct DiagCodes {
    /// Returns the stable `E0xxx` code for compiler error `kind`.
    pub static fun errorCode(_ kind: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch kind {
            case 1 { b"E0001" }
            case 2 { b"E0002" }
            case 3 { b"E0003" }
            case 4 { b"E0101" }
            case 5 { b"E0102" }
            case 6 { b"E0103" }
            case 7 { b"E0104" }
            case 8 { b"E0105" }
            case 9 { b"E0106" }
            case 10 { b"E0201" }
            case 11 { b"E0202" }
            case 12 { b"E0203" }
            case 13 { b"E0204" }
            case 14 { b"E0205" }
            case 15 { b"E0206" }
            default { b"E0100" }
        }
    }

    /// Returns the concise message for compiler error `kind`.
    pub static fun errorMessage(_ kind: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch kind {
            case 1 { b"invalid lexical token" }
            case 2 { b"parse error: unexpected token" }
            case 3 { b"parse error: retired parameter modifier" }
            case 4 { b"invalid compile-time constant expression" }
            case 5 { b"ownership, linear-type, or immutability violation" }
            case 6 { b"non-escaping local value escapes function boundary" }
            case 7 { b"non-Sendable value crosses concurrency boundary" }
            case 8 { b"invalid type ownership, Sendable, or protocol conformance" }
            case 9 { b"ownership or Sendable violation in test block" }
            case 10 { b"spec contract or static safety obligation failed" }
            case 11 { b"type invariant obligation failed" }
            case 12 { b"protocol axiom verification failed" }
            case 13 { b"cross-module capability or proven-module trust boundary violation" }
            case 14 { b"verification failed (spec contract, effect, or capability check)" }
            case 15 { b"parse error: unexpected end of file" }
            default { b"semantic check failed (type, call, effect, or constant-time check)" }
        }
    }

    /// Returns the actionable `help:` fix-it hint for compiler error `kind`.
    pub static fun errorHelp(_ kind: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch kind {
            case 1 { b"remove or quote unrecognized character(s)" }
            case 2 { b"check syntax around this token for missing delimiters or keywords" }
            case 3 { b"replace `mut T` with `inout T` or `move T` with `consuming T`" }
            case 4 { b"use only pure compile-time integer/boolean operations in const expressions" }
            case 5 { b"ensure linear values are consumed once on every path and bindings are mutable (`var`)" }
            case 6 { b"keep `local` values within the enclosing lexical scope; do not return or store them" }
            case 7 { b"pass immutable `Sendable` values across `async let`, `TaskGroup`, and `actor` boundaries" }
            case 8 { b"mark linear-containing structs `linear`, avoid `local` payloads, and honor `Sendable`/CT-6 rules" }
            case 9 { b"consume linear values and avoid capturing non-Sendable bindings in async test blocks" }
            case 10 { b"strengthen `requires` preconditions, guard arithmetic/bounds, or tighten the function body" }
            case 11 { b"re-establish every `invariant` clause before returning or mutating fields" }
            case 12 { b"verify that conformance methods satisfy all declared protocol `axiom` laws" }
            case 13 { b"declare required `effects io.*` or import only `proven mod` dependencies" }
            case 14 { b"run `al verify --auto` on the failing function to inspect counterexample witnesses" }
            case 15 { b"check for an unclosed `{`, `(`, or string literal earlier in the file" }
            default { b"check symbol names, parameter labels, types, and `constant_time` restrictions" }
        }
    }

    /// Returns the stable `W0xxx` warning code for lint bitmask `mask`.
    pub static fun lintCode(_ mask: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        if (mask & 1) != 0 { return b"W0001" }
        if (mask & 2) != 0 { return b"W0002" }
        if (mask & 4) != 0 { return b"W0004" }
        if (mask & 8) != 0 { return b"W0008" }
        if (mask & 16) != 0 { return b"W0016" }
        if (mask & 32) != 0 { return b"W0032" }
        if (mask & 64) != 0 { return b"W0064" }
        if (mask & 128) != 0 { return b"W0128" }
        b"W0000"
    }

    /// Returns an actionable `help:` fix-it hint for lint bitmask `mask`.
    pub static fun lintHelp(_ mask: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        if (mask & 1) != 0 { return b"split this module into focused files <= 500 lines each" }
        if (mask & 64) != 0 { return b"omit the redundant `as T` cast or infer the type directly" }
        if (mask & 128) != 0 { return b"conform via `: Protocol` instead of `@derive(...)`; reserve `@derive` for Codable/Observable" }
        b"run `al format -i <file>` or inspect `docs/STYLE_GUIDE.md`"
    }
}

test "DiagCodes maps error kinds and lint masks to stable E/W codes and hints" {
    let c3: Span<u8> = DiagCodes.errorCode(3)
    let m3: Span<u8> = DiagCodes.errorMessage(3)
    let h3: Span<u8> = DiagCodes.errorHelp(3)
    let w64: Span<u8> = DiagCodes.lintCode(64)
    let wh64: Span<u8> = DiagCodes.lintHelp(64)
    expect(c3.count == 5 && c3[0] == 69 && m3.count > 10 && h3.count > 10)
    expect(w64.count == 5 && w64[0] == 87 && wh64.count > 10)
}
