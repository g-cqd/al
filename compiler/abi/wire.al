/// The values the pure-`al` compiler's stages agree on: bit layouts of node and parameter `aux` words, bits of the symbol
/// table's word 9, and the tag of a hashed callee. Every producer and consumer names them here, so a layout change is one
/// edit and a diff, never a search for raw literals.
proven mod compiler.abi.wire

/// Layout constants shared across `ast`, `sema`, `emit` and `verify`. They are zero-argument `static fun`s, the form the
/// C11 emitter lowers (a `static let` would be a function value there).
pub struct Wire {
    /// Low two bits of a parameter's `aux`: how the callee receives it.
    pub static fun paramModeMask() -> u32 { 3 }
    /// `inout` parameter (exclusive, writable).
    pub static fun paramModeInout() -> u32 { 1 }
    /// A borrowed receiver (`self`), or a by-value parameter encoded like one.
    pub static fun paramModeBorrow() -> u32 { 2 }
    /// An exclusive receiver (`mutating fun`).
    pub static fun paramModeMutatingSelf() -> u32 { 3 }
    /// Bit 15 of a parameter's `aux`: the callee owns it (`consuming` / `move`) and may write its own copy (SE-0377).
    pub static fun paramOwnedFlag() -> u32 { 0x8000 }

    /// Function `aux`: a computed-property getter (`var p: T { ... }`, `static var p: T { ... }`).
    pub static fun funGetterFlag() -> u32 { 0x4000 }
    /// Function `aux`: a computed-property setter (`set { ... }`).
    pub static fun funSetterFlag() -> u32 { 0x2000 }
    /// Function `aux`: either accessor.
    pub static fun funAccessorMask() -> u32 { 0x6000 }
    /// Function `aux`: shift for `target(scalar|neon|avx2|avx512|other)` code (bits 12..14 on free functions `ownerToken == 0xFFFF_FFFF`).
    pub static fun funTargetShift() -> u32 { 12 }
    /// Function `aux`: `effects no_recursion` flag (bit 15 = `0x8000`, disjoint from bits 0..14).
    pub static fun funNoRecursionFlag() -> u32 { 0x8000 }
    /// Function `aux`: `static let` / module-level compile-time constant flag (bit 11 = `0x800`).
    pub static fun funConstFlag() -> u32 { 0x800 }
    /// Function `aux`: `effects div` flag (bit 16 = `0x10000`, disjoint from `funConstFlag` bit 11 and bits 0..15).
    pub static fun funDivFlag() -> u32 { 0x10000 }

    /// Struct `aux`: the struct was declared `linear`.
    pub static fun structLinearFlag() -> u32 { 16 }
    /// Struct `aux`: the struct is `local` (non-escaping; bit 10 = `1024`).
    pub static fun structLocalFlag() -> u32 { 1024 }
    /// Struct `aux`: the struct carries generic type parameters (`struct Foo<T>`).
    pub static fun structGenericFlag() -> u32 { 2048 }
    /// Struct `aux`: the declaration is an isolated `actor` (bit 12 = `4096`).
    pub static fun structActorFlag() -> u32 { 4096 }

    /// `intLiteral` `aux`: a closure literal or an `if` / `switch` / `do` expression the self-hosted compiler parses but cannot lower.
    pub static fun unsupportedExpressionAux() -> u32 { 3 }

    /// Symbol table word 9, bit 42: the symbol is a computed-property getter.
    pub static fun symGetterBit() -> u64 { 42 }
    /// Symbol table word 9, bit 43: the symbol is a computed-property setter.
    pub static fun symSetterBit() -> u64 { 43 }
    /// Symbol table word 9, bit 44: the method's receiver is owned (`consuming fun`).
    pub static fun symOwnedReceiverBit() -> u64 { 44 }
    /// Symbol table word 9, bit 45: the struct is `linear`.
    pub static fun symLinearTypeBit() -> u64 { 45 }
    /// Symbol table word 9, bit 46: `consuming fun release()` belongs to a `linear` struct (auto-RAII target).
    pub static fun symLinearReleaseBit() -> u64 { 46 }
    /// Symbol table word 9, bit 47: function has an opaque `some Proto` parameter (index stored in bits 48..51).
    pub static fun symOpaqueParamBit() -> u64 { 47 }
    /// Symbol table word 9, bit 52: the method's receiver is exclusive (`mutating fun`).
    pub static fun symMutatingSelfBit() -> u64 { 52 }
    /// Symbol table word 9, bit 53: `operator fun ==` was auto-synthesized by `ValueDeriveSynth` (eligible for branchless POD fast path).
    pub static fun symSynthEqBit() -> u64 { 53 }
    /// Symbol table word 9, bit 54: `fun hash(into:)` was auto-synthesized by `ValueDeriveSynth` (eligible for inline register POD hashing).
    pub static fun symSynthHashBit() -> u64 { 54 }
    /// Symbol table word 9, bit 59 (struct entries only): the struct entry is an isolated `actor` (used by `extend Actor` isolation checks).
    pub static fun symActorTypeBit() -> u64 { 59 }
    /// Symbol table word 9, bit 60 (struct entries only): the struct (directly or via a nested struct field) contains a `secret` / `Secret<T>` field (CT-6).
    pub static fun symHasSecretBit() -> u64 { 60 }
    /// Symbol table word 9, bit 56: the struct is `local` (non-escaping; disjoint from bits 48..55 `defFields`).
    pub static fun symLocalTypeBit() -> u64 { 56 }
    /// Symbol table word 9, bit 57: function uses zero-global register `throws(E)` ABI (`{ i64, i64, i1 }`).
    pub static fun symRegThrowsBit() -> u64 { 57 }
    /// Symbol table word 9, bits 58..60: compact register struct return word count (`1..4` -> `%al_obj1..4`, `0` -> `%al_obj`).
    pub static fun symCompactRetShift() -> u64 { 58 }
    /// Symbol table word 9, bit 61: struct is eligible for opportunistic branchless POD `Equatable` & inline `Hashable` (non-linear, non-secret, 1..8 integer/bool/enum words).
    pub static fun symPodEqHashBit() -> u64 { 61 }
    /// Symbol table word 9, bit 62: struct is inferred or explicitly `Sendable` (no raw `*T` pointers, no borrowed `Span<T>`, non-linear unless explicit).
    pub static fun symSendableBit() -> u64 { 62 }
    /// Symbol table word 9, bit 63: struct is inferred or explicitly `Identifiable` (has stored `id` field or explicit `: Identifiable`).
    pub static fun symIdentifiableBit() -> u64 { 63 }

    /// A hashed callee is an owner-token word whose high half is this tag and whose low half is the low 16 bits of its key.
    pub static fun calleeTag() -> u32 { 0xFFFE_0000 }
    /// Selects the tag half of an owner-token word.
    pub static fun calleeTagMask() -> u32 { 0xFFFF_0000 }
    /// Selects the key half of a hashed callee's owner-token word.
    pub static fun calleeKeyMask() -> u32 { 0xFFFF }
}

test "Wire ABI bit layouts are disjoint and cover full 32-bit callee words" {
    expect((Wire.paramModeMask() & Wire.paramOwnedFlag()) == 0)
    expect((Wire.funGetterFlag() & Wire.funSetterFlag()) == 0)
    expect((Wire.funGetterFlag() | Wire.funSetterFlag()) == Wire.funAccessorMask())
    expect((Wire.funDivFlag() & Wire.funAccessorMask()) == 0)
    expect((Wire.funDivFlag() & Wire.funConstFlag()) == 0)
    expect((Wire.funDivFlag() & Wire.funNoRecursionFlag()) == 0)
    expect((Wire.structLinearFlag() & Wire.structGenericFlag()) == 0)
    expect((Wire.calleeTagMask() | Wire.calleeKeyMask()) == 0xFFFF_FFFF)
    expect((Wire.calleeTag() & Wire.calleeTagMask()) == Wire.calleeTag())
    expect(Wire.symGetterBit() < Wire.symSetterBit() && Wire.symSetterBit() < Wire.symOpaqueParamBit())
    expect(Wire.symLocalTypeBit() == 56)
    expect(Wire.symActorTypeBit() == 59 && Wire.symHasSecretBit() == 60)
    expect(Wire.symPodEqHashBit() == 61 && Wire.symSendableBit() == 62 && Wire.symIdentifiableBit() == 63)
}
