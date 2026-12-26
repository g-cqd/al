/// Typed LLVM-IR Emission Rejection Codes & First-Error Token Tracker (`proven mod`, `no_alloc`, `no_recursion`).
///
/// Replaces the 52 opaque `bst[31] +%= 1` catch-all rejection sites across `compiler/emit/` with exact,
/// actionable error codes + offending token indices recorded ONLY on the first error (zero hot-path overhead
/// on clean builds):
/// - `bst[241]`: `firstErrCode` (`0` = none, `1..16` = typed emit error code)
/// - `bst[242]`: `firstErrTok` (`0xFFFF_FFFF` = unknown token, else 0-based token index in current file)
/// - `bcur[32]`: `firstErrCode` flushed from `bst[241]`
/// - `bcur[33]`: `firstErrTok` flushed from `bst[242]`
/// - `bcur[34]`: `firstErrFileIdxPlus1` (`idx + 1` of the first file that rejected an unsupported construct)
proven mod compiler.emit.llvm_emit_err

use compiler.parser.cursor

/// Typed emit-rejection catalog (`E0301..E0316`) and zero-overhead `bst[241..242]` recorder.
pub struct LlvmEmitErr {
    /// `1`: unbound identifier in expression.
    pub static fun unboundIdent() -> u32 { 1 }
    /// `2`: wrong argument count / missing required argument in call.
    pub static fun arityMismatch() -> u32 { 2 }
    /// `3`: non-constant `Span<T>(stack: N)` / `OutputSpan(stack: N)` size expression.
    pub static fun nonConstStackSpan() -> u32 { 3 }
    /// `4`: struct / object aggregate exceeds 64-word (512-byte) value limit.
    pub static fun structOver64Words() -> u32 { 4 }
    /// `5`: ambiguous leading-dot enum shorthand (`.caseName` matches multiple enums).
    pub static fun ambiguousDotEnum() -> u32 { 5 }
    /// `6`: unknown member on `Span<T>` or primitive scalar.
    pub static fun unknownSpanMember() -> u32 { 6 }
    /// `7`: `inout` / mutable pointer argument requires an addressable place (`var` local or `inout` param).
    pub static fun nonPlaceInout() -> u32 { 7 }
    /// `8`: tuple literal exceeds maximum 8 elements.
    pub static fun tupleOver8() -> u32 { 8 }
    /// `9`: `??` nil-coalescing operator requires an Optional (`T?`) left-hand operand.
    pub static fun nonOptionalCoalesce() -> u32 { 9 }
    /// `10`: `Target.os`/`Target.arch`/`Target.environment` used as a runtime value instead of compile-time comparison.
    pub static fun runtimeTargetFact() -> u32 { 10 }
    /// `11`: unary dereference `*x` applied to a non-pointer value.
    pub static fun derefNonPointer() -> u32 { 11 }
    /// `12`: invalid compile-time constant declaration.
    pub static fun invalidConstDecl() -> u32 { 12 }
    /// `13`: unsupported `UnsafeRawBuffer` generic element type or `Atomic<T>` non-ident receiver.
    pub static fun unsupportedRawOrAtomic() -> u32 { 13 }
    /// `14`: `defer` / RAII / `async let` scope depth exceeds 16 entries in one function.
    pub static fun scopeLimit16() -> u32 { 14 }
    /// `15`: calling a computed property accessor directly as a function.
    pub static fun callComputedAccessor() -> u32 { 15 }
    /// `16`: unsupported expression or syntax construct in LLVM-IR lowering.
    pub static fun unsupportedExpr() -> u32 { 16 }
    /// `17`: non-boolean operand passed to short-circuit `&&` or `||`.
    pub static fun nonBoolLogicOp() -> u32 { 17 }
    /// `18`: assignment to a read-only computed property (no `set` accessor) or non-place receiver.
    pub static fun readOnlyPropertyAssign() -> u32 { 18 }
    /// `19`: binary operator applied to a struct without a matching `operator fun` or POD equality.
    pub static fun missingStructOp() -> u32 { 19 }
    /// `20`: per-function call argument pool capacity exceeded during IR lowering.
    pub static fun callPoolOverflow() -> u32 { 20 }
    /// `21`: function exceeds 16-parameter native binary IR record limit (including expanded `@export` C-ABI params).
    pub static fun tooManyParams() -> u32 { 21 }

    /// Records the first emit rejection `(code, tok)` in `bst[241..242]` and increments `bst[31]`.
    @inline(always)
    pub static fun record(bst: inout Span<u32>, code: u32, tok: u32)
    spec { effects no_alloc, no_recursion } {
        if bst.count >= 243 && bst[241] == 0 {
            bst[241] = code
            bst[242] = tok
        }
        if bst.count >= 32 {
            bst[31] +%= 1
        }
    }

    /// Clears emit-error slots in `bst` at function initialization (`bst[241] = 0`, `bst[242] = 0xFFFF_FFFF`).
    @inline(always)
    pub static fun reset(bst: inout Span<u32>)
    spec { effects no_alloc, no_recursion } {
        if bst.count >= 243 {
            bst[241] = 0
            bst[242] = 0xFFFF_FFFF
        }
    }

    /// Flushes `bst[241..242]` into `cur[32..34]` when `bst[31] > 0` and `cur[32] == 0`.
    @inline(always)
    pub static fun flushToCur(_ bst: Span<u32>, cur: inout Span<u32>)
    spec { effects no_alloc, no_recursion } {
        if cur.count >= 35 && bst.count >= 243 && bst[31] != 0 && cur[32] == 0 {
            cur[32] = bst[241] != 0 ? bst[241] : LlvmEmitErr.unsupportedExpr()
            cur[33] = bst[242]
            cur[34] = cur[11] +% 1
        }
    }

    /// Computes 1-based line number of `tokIdx` in `src` (cold compile-time helper for test assertions).
    pub static fun tokenLineNumber(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32) -> u32 {
        if (tokIdx as usize) >= tokens.count {
            return 0
        }
        let off: usize = tokenOffset(tokens[tokIdx as usize])
        let lim: usize = off <= src.count ? off : src.count
        var line: u32 = 1
        for i in 0..lim {
            if src[i] == 10 {
                line +%= 1
            }
        }
        line
    }

    /// Returns the stable `E03xx` diagnostic code string for emit error `code`.
    pub static fun errorCode(_ code: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch code {
            case 1 { b"E0301" }
            case 2 { b"E0302" }
            case 3 { b"E0303" }
            case 4 { b"E0304" }
            case 5 { b"E0305" }
            case 6 { b"E0306" }
            case 7 { b"E0307" }
            case 8 { b"E0308" }
            case 9 { b"E0309" }
            case 10 { b"E0310" }
            case 11 { b"E0311" }
            case 12 { b"E0312" }
            case 13 { b"E0313" }
            case 14 { b"E0314" }
            case 15 { b"E0315" }
            case 17 { b"E0317" }
            case 18 { b"E0318" }
            case 19 { b"E0319" }
            case 20 { b"E0320" }
            case 21 { b"E0321" }
            default { b"E0316" }
        }
    }

    /// Returns the human-readable diagnostic message for emit error `code`.
    pub static fun errorMessage(_ code: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch code {
            case 1 { b"unbound identifier in expression" }
            case 2 { b"wrong argument count or missing required parameter in call" }
            case 3 { b"stack-allocated Span/OutputSpan size must be a compile-time integer literal" }
            case 4 { b"struct or aggregate value exceeds 64-word (512-byte) stack/register limit" }
            case 5 { b"ambiguous leading-dot enum case matches multiple enums" }
            case 6 { b"unknown member on Span or scalar value" }
            case 7 { b"inout or mutable pointer argument requires an addressable var place" }
            case 8 { b"tuple literal exceeds maximum of 8 elements" }
            case 9 { b"nil-coalescing operator `??` requires an Optional left-hand operand" }
            case 10 { b"compile-time Target fact cannot be used as a runtime value" }
            case 11 { b"cannot dereference non-pointer value with unary `*`" }
            case 12 { b"invalid compile-time constant declaration" }
            case 13 { b"unsupported UnsafeRawBuffer element type or non-identifier Atomic receiver" }
            case 14 { b"function exceeds 16-entry defer / RAII / async-let scope limit" }
            case 15 { b"computed property cannot be invoked with call syntax `(...)`" }
            case 17 { b"logical `&&` / `||` requires `bool` operands" }
            case 18 { b"cannot assign to read-only computed property or non-addressable receiver" }
            case 19 { b"no matching struct operator or POD equality for binary expression" }
            case 20 { b"function exceeded per-function call argument pool capacity" }
            case 21 { b"function exceeds 16-parameter native binary IR limit (including expanded @export Span params)" }
            default { b"unsupported construct rejected during LLVM-IR lowering" }
        }
    }

    /// Returns an actionable `help:` fix-it hint for emit error `code`.
    pub static fun errorHelp(_ code: u32) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch code {
            case 1 { b"check spelling, `use` imports, or whether a helper/variable is in scope" }
            case 2 { b"match the callee's parameter count and labels (or supply missing required arguments)" }
            case 3 { b"use an integer literal for `Span<T>(stack: N)` or use `Span<T>(heap: n)` for dynamic sizes" }
            case 4 { b"split large value structs into smaller sub-structs or pass by heap/Span buffer" }
            case 5 { b"qualify the enum explicitly as `EnumName.caseName`" }
            case 6 { b"valid Span members are `.count`, `.ptr`, `.rawPtr`, `.utf8`; check the receiver's type" }
            case 7 { b"bind the value to a mutable `var` local before passing `&x`" }
            case 8 { b"define a named `struct` instead of a tuple with more than 8 fields" }
            case 9 { b"ensure the left-hand side of `??` has an Optional type `T?`" }
            case 10 { b"compare `Target.os == .macos` / `Target.arch == .arm64` directly in `if` or `switch`" }
            case 11 { b"ensure the operand has a raw pointer type `*T`" }
            case 12 { b"use pure compile-time integer/boolean expressions for `let`/`static let` constants" }
            case 13 { b"pass a concrete scalar/struct type to UnsafeRawBuffer and an identifier to Atomic methods" }
            case 14 { b"extract a helper function to keep active `defer`/RAII/`async let` entries <= 16" }
            case 15 { b"access the computed property as `x.prop` without `()`" }
            case 17 { b"convert numeric/optional values explicitly to `bool` (e.g. `x != 0`)" }
            case 18 { b"add a `set` accessor on the computed property and assign through a mutable `var` local" }
            case 19 { b"implement `operator fun` (or `@derive(Equatable)`) on the struct type" }
            case 20 { b"split this function into smaller helpers with fewer call sites" }
            case 21 { b"group scalars into a struct/Span, or use `al emit-llvm` text IR (supports up to 24 parameters)" }
            default { b"simplify this expression or inspect nearby types, casts, and Span constructors" }
        }
    }
}

suite "compiler.emit.llvm_emit_err — Typed Emit Error Recording & Catalog" {
    test "records first error code & token without overwriting and maps E0301..E0320 cleanly" {
        var bst = Span<u32>(stack: 256)
        LlvmEmitErr.reset(&bst)
        expect(bst[241] == 0 && bst[242] == 0xFFFF_FFFF)
        LlvmEmitErr.record(&bst, code: LlvmEmitErr.unboundIdent(), tok: 42)
        LlvmEmitErr.record(&bst, code: LlvmEmitErr.arityMismatch(), tok: 99)
        expect(bst[31] == 2 && bst[241] == 1 && bst[242] == 42)
        var cur = Span<u32>(stack: 40)
        cur[11] = 5
        LlvmEmitErr.flushToCur(bst, &cur)
        expect(cur[32] == 1 && cur[33] == 42 && cur[34] == 6)
        expect(LlvmEmitErr.errorCode(1)[4] == '1' && LlvmEmitErr.errorCode(16)[4] == '6' && LlvmEmitErr.errorCode(20)[4] == '0' && LlvmEmitErr.errorCode(21)[4] == '1')
    }
}
