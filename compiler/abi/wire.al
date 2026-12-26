/// The values the `al` compiler's stages agree on: bit layouts of node and parameter `aux` words, bits of the symbol
/// table's word 9, and the tag of a hashed callee. Every producer and consumer names them here, so a layout change is one
/// edit and a diff, never a search for raw literals.
proven mod compiler.abi.wire

/// Layout constants shared across `ast`, `sema`, `emit` and `verify` (C11-seed-safe `pub static var` getters).
pub struct Wire {
    /// Low two bits of a parameter's `aux`: how the callee receives it.
    pub static var paramModeMask: u32 { 3 }
    /// `inout` parameter (exclusive, writable).
    pub static var paramModeInout: u32 { 1 }
    /// A borrowed receiver (`self`), or a by-value parameter encoded like one.
    pub static var paramModeBorrow: u32 { 2 }
    /// An exclusive receiver (`mutating fun`).
    pub static var paramModeMutatingSelf: u32 { 3 }
    /// Bit 15 of a parameter's `aux`: the callee owns it (`consuming` / `move`) and may write its own copy (SE-0377).
    pub static var paramOwnedFlag: u32 { 0x8000 }

    /// Function `aux`: a computed-property getter (`var p: T { ... }`, `static var p: T { ... }`).
    pub static var funGetterFlag: u32 { 0x4000 }
    /// Function `aux`: a computed-property setter (`set { ... }`).
    pub static var funSetterFlag: u32 { 0x2000 }
    /// Function `aux`: either accessor.
    pub static var funAccessorMask: u32 { 0x6000 }
    /// Function `aux`: shift for `target(scalar|neon|avx2|avx512|other)` code (bits 12..14 on free functions `ownerToken == 0xFFFF_FFFF`).
    pub static var funTargetShift: u32 { 12 }
    /// Function `aux`: `effects no_recursion` flag (bit 15 = `0x8000`, disjoint from bits 0..14).
    pub static var funNoRecursionFlag: u32 { 0x8000 }
    /// Function `aux`: `static let` / module-level compile-time constant flag (bit 11 = `0x800`).
    pub static var funConstFlag: u32 { 0x800 }
    /// Function `aux`: `effects div` flag (bit 16 = `0x10000`, disjoint from `funConstFlag` bit 11 and bits 0..15).
    pub static var funDivFlag: u32 { 0x10000 }

    /// Struct `aux`: the struct was declared `linear`.
    pub static var structLinearFlag: u32 { 16 }
    /// Struct `aux`: the struct is `local` (non-escaping; bit 10 = `1024`).
    pub static var structLocalFlag: u32 { 1024 }
    /// Struct `aux`: the struct carries generic type parameters (`struct Foo<T>`).
    pub static var structGenericFlag: u32 { 2048 }
    /// Struct `aux`: the declaration is an isolated `actor` (bit 12 = `4096`).
    pub static var structActorFlag: u32 { 4096 }

    /// `intLiteral` `aux`: a closure literal or an `if` / `switch` / `do` expression the self-hosted compiler parses but cannot lower.
    pub static var unsupportedExpressionAux: u32 { 3 }

    /// Symbol table word 9, bit 42: the symbol is a computed-property getter.
    pub static var symGetterBit: u64 { 42 }
    /// Symbol table word 9, bit 43: the symbol is a computed-property setter.
    pub static var symSetterBit: u64 { 43 }
    /// Symbol table word 9, bit 44: the method's receiver is owned (`consuming fun`).
    pub static var symOwnedReceiverBit: u64 { 44 }
    /// Symbol table word 9, bit 45: the struct is `linear`.
    pub static var symLinearTypeBit: u64 { 45 }
    /// Symbol table word 9, bit 46: `consuming fun release()` belongs to a `linear` struct (auto-RAII target).
    pub static var symLinearReleaseBit: u64 { 46 }
    /// Symbol table word 9, bit 47: function has an opaque `some Proto` parameter (index stored in bits 48..51).
    pub static var symOpaqueParamBit: u64 { 47 }
    /// Symbol table word 9, bit 52: the method's receiver is exclusive (`mutating fun`).
    pub static var symMutatingSelfBit: u64 { 52 }
    /// Symbol table word 9, bit 53: `operator fun ==` was auto-synthesized by `ValueDeriveSynth` (eligible for branchless POD fast path).
    pub static var symSynthEqBit: u64 { 53 }
    /// Symbol table word 9, bit 54: `fun hash(into:)` was auto-synthesized by `ValueDeriveSynth` (eligible for inline register POD hashing).
    pub static var symSynthHashBit: u64 { 54 }
    /// Symbol table word 9, bit 59 (struct entries only): the struct entry is an isolated `actor` (used by `extend Actor` isolation checks).
    pub static var symActorTypeBit: u64 { 59 }
    /// Symbol table word 9, bit 60 (struct entries only): the struct (directly or via a nested struct field) contains a `secret` / `Secret<T>` field (CT-6).
    pub static var symHasSecretBit: u64 { 60 }
    /// Symbol table word 9, bit 56: the struct is `local` (non-escaping; disjoint from bits 48..55 `defFields`).
    pub static var symLocalTypeBit: u64 { 56 }
    /// Symbol table word 9, bit 57: function uses zero-global register `throws(E)` ABI (`{ i64, i64, i1 }`).
    pub static var symRegThrowsBit: u64 { 57 }
    /// Symbol table word 9, bits 58..60: compact register struct return word count (`1..4` -> `%al_obj1..4`, `0` -> `%al_obj`).
    pub static var symCompactRetShift: u64 { 58 }
    /// Symbol table word 9, bit 61: struct is eligible for opportunistic branchless POD `Equatable` & inline `Hashable` (non-linear, non-secret, 1..8 integer/bool/enum words).
    pub static var symPodEqHashBit: u64 { 61 }
    /// Symbol table word 9, bit 62: struct is inferred or explicitly `Sendable` (no raw `*T` pointers, no borrowed `Span<T>`, non-linear unless explicit).
    pub static var symSendableBit: u64 { 62 }
    /// Symbol table word 9, bit 63: struct is inferred or explicitly `Identifiable` (has stored `id` field or explicit `: Identifiable`).
    pub static var symIdentifiableBit: u64 { 63 }

    /// A hashed callee is an owner-token word whose high half is this tag and whose low half is the low 16 bits of its key.
    pub static var calleeTag: u32 { 0xFFFE_0000 }
    /// Selects the tag half of an owner-token word.
    pub static var calleeTagMask: u32 { 0xFFFF_0000 }
    /// Selects the key half of a hashed callee's owner-token word.
    pub static var calleeKeyMask: u32 { 0xFFFF }
}

test "Wire ABI bit layouts are disjoint and cover full 32-bit callee words" {
    expect((Wire.paramModeMask & Wire.paramOwnedFlag) == 0)
    expect((Wire.funGetterFlag & Wire.funSetterFlag) == 0)
    expect((Wire.funGetterFlag | Wire.funSetterFlag) == Wire.funAccessorMask)
    expect((Wire.funDivFlag & Wire.funAccessorMask) == 0)
    expect((Wire.funDivFlag & Wire.funConstFlag) == 0)
    expect((Wire.funDivFlag & Wire.funNoRecursionFlag) == 0)
    expect((Wire.structLinearFlag & Wire.structGenericFlag) == 0)
    expect((Wire.calleeTagMask | Wire.calleeKeyMask) == 0xFFFF_FFFF)
    expect((Wire.calleeTag & Wire.calleeTagMask) == Wire.calleeTag)
    expect(Wire.symGetterBit < Wire.symSetterBit && Wire.symSetterBit < Wire.symOpaqueParamBit)
    expect(Wire.symLocalTypeBit == 56)
    expect(Wire.symActorTypeBit == 59 && Wire.symHasSecretBit == 60)
    expect(Wire.symPodEqHashBit == 61 && Wire.symSendableBit == 62 && Wire.symIdentifiableBit == 63)
}
