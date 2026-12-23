/// Pure-`al` Stage-1 Symbol & Type Table (SH2).
///
/// Resolves types (`u8`..`usize`, `bool`, `void`, `Str`, `Span<T>`) and indexes all top-level
/// functions and `struct` static methods into a flat L1-resident `Span<u64>` symbol table
/// (stride-4 words per symbol: `[name_hash, meta, node_and_file, packed_param_types]`).
proven mod compiler.sema.symbols_query

use compiler.sema.symbols_defaults
use compiler.sema.symbols_index
use compiler.sema.symbols_meta
use compiler.sema.symbols_overload
use compiler.sema.symbols_proto
use compiler.sema.symbols_ty

use compiler.abi.wire
use compiler.ast.arena
use compiler.parser.cursor

/// Compact 4-bit type tags (`0..15`) for Stage-1 self-hosting (`bootstrap/` subset).
pub struct SemaQuery {
    pub static fun symbolReturnOwnerHash(_ syms: Span<u64>, _ symbolIndex: u32) -> u64 {
        let stride: usize = SemaMeta.symStride(syms)
        let sbase: usize = (symbolIndex as usize) *% stride
        if sbase +% 3 >= syms.count {
            return 0
        }
        let fl: u32 = SemaMeta.metadataFlags(syms[sbase +% 1])
        if (fl & 0x40) != 0 {
            return syms[sbase +% 3]
        }
        (fl & 0xF0) == 0 ? syms[sbase +% 2] : 0
    }

    pub static fun lookupOverflowDefault(_ syms: Span<u64>, symCount: u32, _ symbolIndex: u32, _ defIndex: usize) -> u64 {
        var fnKey: u64 = SemaQuery.symbolKey(syms, symbolIndex)
        if fnKey == 0 {
            return 0
        }
        var os: u32 = SemaMeta.lookup(syms, symbolCount: symCount, SemaDefaults.defaultFactoryKey(fnKey, defIndex))
        if os == 0xFFFF_FFFF {
            let ts: u32 = SemaMeta.lookup(syms, symbolCount: symCount, SemaOverload.overloadAliasTargetKey(fnKey))
            if ts != 0xFFFF_FFFF {
                fnKey = SemaQuery.symbolPackedWord(syms, ts)
                os = SemaMeta.lookup(syms, symbolCount: symCount, SemaDefaults.defaultFactoryKey(fnKey, defIndex))
            }
        }
        (os != 0xFFFF_FFFF && SemaMeta.symbolFlags(syms, os) == 0x81) ? SemaQuery.symbolPackedWord(syms, os) : 0
    }

    /// Returns the packed 32-bit default value for default-slot `defIndex` (`0..11`).
    pub static fun symbolDefaultValueWithCount(_ syms: Span<u64>, symCount: u32, _ symbolIndex: u32, _ defIndex: usize) -> u32 {
        if defIndex >= 6 {
            return (SemaQuery.lookupOverflowDefault(syms, symCount: symCount, symbolIndex, defIndex) & 0xFFFF_FFFF) as u32
        }
        SemaDefaults.symbolDefaultValue(syms, symbolIndex, defIndex)
    }

    /// Returns the 16-bit parameter label hash for default-slot `defIndex` (`0..11`).
    pub static fun symbolDefaultLabelHash(_ syms: Span<u64>, _ symbolIndex: u32, _ defIndex: usize) -> u32 {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 || defIndex >= 6 {
            return 0
        }
        let sbase: usize = (symbolIndex as usize) *% stride
        let wordIdx: usize = sbase +% (defIndex < 4 ? 8 : 9)
        if wordIdx >= syms.count {
            return 0
        }
        let shift: u64 = (((defIndex < 4 ? defIndex : (defIndex -% 4)) *% 16) as u64)
        ((syms[wordIdx] >> shift) & 0xFFFF) as u32
    }

    /// Returns the total flattened `i64` word width of a struct symbol (`1..32`), or `0` if unavailable.
    pub static fun symbolDefaultLabelHashWithCount(_ syms: Span<u64>, symCount: u32, _ symbolIndex: u32, _ defIndex: usize) -> u32 {
        if defIndex >= 6 {
            return ((SemaQuery.lookupOverflowDefault(syms, symCount: symCount, symbolIndex, defIndex) >> 32) & 0xFFFF) as u32
        }
        SemaQuery.symbolDefaultLabelHash(syms, symbolIndex, defIndex)
    }

    /// Returns `true` iff default-slot `defIndex` (`0..11`) holds an exact scalar default value.
    pub static fun symbolDefaultIsValidWithCount(_ syms: Span<u64>, symCount: u32, _ symbolIndex: u32, _ defIndex: usize) -> bool {
        if defIndex >= 6 {
            return ((SemaQuery.lookupOverflowDefault(syms, symCount: symCount, symbolIndex, defIndex) >> 48) & 1) != 0
        }
        SemaDefaults.symbolDefaultIsValid(syms, symbolIndex, defIndex)
    }

    /// Returns the packed 32-bit default value for default-slot `defIndex` (`0..5`, matching trailing default params).
    pub static fun symbolNonTrailingDefaultMask(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 {
            return 0
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count ? (((syms[wordIdx] >> 48) & 0xFFFF) as u32) : 0
    }

    /// Returns the 16-bit parameter label hash for default-slot `defIndex` (`0..5`), or `0` if unlabeled.
    pub static fun symbolFieldWordWidth(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let w: u32 = SemaIndex.symbolStructWordWidth(syms, symbolIndex)
        w > 0 ? w : 1
    }

    /// Returns the number of default-initialized stored fields in struct symbol `symbolIndex`.
    pub static fun symbolStructDefaultFieldCount(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 {
            return 0
        }
        let idx: usize = ((symbolIndex as usize) *% stride) +% 9
        idx < syms.count ? (((syms[idx] >> 48) & 0xFF) as u32) : 0
    }

    /// Returns the flattened starting word offset for field index `fidx` (`0..7`) of a struct symbol.
    pub static fun symbolStructFieldOffset(_ syms: Span<u64>, _ symbolIndex: u32, _ fidx: usize) -> u32 {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 || fidx >= 8 {
            return fidx as u32
        }
        let idx: usize = ((symbolIndex as usize) *% stride) +% 6
        idx < syms.count ? (((syms[idx] >> ((fidx *% 8) as u64)) & 0xFF) as u32) : (fidx as u32)
    }

    /// Returns the flattened word width for field index `fidx` (`0..7`) of a struct symbol (`1` default).
    pub static fun symbolStructFieldWidth(_ syms: Span<u64>, _ symbolIndex: u32, _ fidx: usize) -> u32 {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 || fidx >= 8 {
            return 1
        }
        let idx: usize = ((symbolIndex as usize) *% stride) +% 7
        if idx >= syms.count {
            return 1
        }
        let w = ((syms[idx] >> ((fidx *% 8) as u64)) & 0xFF) as u32
        w > 0 ? w : 1
    }

    /// Returns `true` iff symbol `symbolIndex` is a compile-time `static let` / module-level `let` constant.
    pub static fun symbolConsumesReceiver(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 || symbolIndex == 0xFFFF_FFFF {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> Wire.symOwnedReceiverBit()) & 1) != 0
    }

    /// Returns `true` iff symbol `symbolIndex` has an exclusive `mutating` receiver (`symMutatingSelfBit`).
    pub static fun symbolMutatesReceiver(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 || symbolIndex == 0xFFFF_FFFF {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> Wire.symMutatingSelfBit()) & 1) != 0
    }

    /// Returns the stored hash key at word 0 of symbol `symbolIndex` (for per-param enum prefix lookups).
    pub static fun symbolKey(_ syms: Span<u64>, _ symbolIndex: u32) -> u64 {
        let base: usize = (symbolIndex as usize) *% SemaMeta.symStride(syms)
        base < syms.count ? syms[base] : 0
    }

    /// Returns the stored word 3 value of symbol `symbolIndex` (used for packed param enum owner prefix hash).
    pub static fun symbolPackedWord(_ syms: Span<u64>, _ symbolIndex: u32) -> u64 {
        let base: usize = ((symbolIndex as usize) *% SemaMeta.symStride(syms)) +% 3
        base < syms.count ? syms[base] : 0
    }

    /// Returns the AST declaration node index stored in word 2 low 32 bits for symbol `symbolIndex`.
    pub static fun symbolNode(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = ((symbolIndex as usize) *% SemaMeta.symStride(syms)) +% 2
        base < syms.count ? ((syms[base] & 0xFFFF_FFFF) as u32) : 0
    }

    /// Returns the stored name (or synthesized `init` overload) token for `init` symbol `symbolIndex`.
    pub static fun symbolNameToken(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = ((symbolIndex as usize) *% SemaMeta.symStride(syms)) +% 2
        base < syms.count ? ((syms[base] >> 32) as u32) : 0
    }

    /// Returns `true` iff struct symbol `symbolIndex` was declared `linear` (bit 45).
    pub static fun symbolIsLinearType(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 || symbolIndex == 0xFFFF_FFFF {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> Wire.symLinearTypeBit()) & 1) != 0
    }

    /// Returns `true` iff struct symbol `symbolIndex` was declared `local` (non-escaping, bit 53).
    pub static fun symbolIsLocalType(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 || symbolIndex == 0xFFFF_FFFF {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> Wire.symLocalTypeBit()) & 1) != 0
    }

    /// Returns `true` iff function symbol `symbolIndex` uses the zero-global register `throws(E)` ABI (`%al_throw`).
    pub static fun symbolUsesRegThrows(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 || symbolIndex == 0xFFFF_FFFF {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> Wire.symRegThrowsBit()) & 1) != 0
    }

    /// Returns the compact register struct return type (`%al_reg1..4`, IDs `45..48`) for struct symbol `ownerPrefHash`
    /// (`"Owner."`) by checking its struct symbol's flattened word width (`1..4`) directly (zero extra symbol entries!).
    pub static fun compactObjTyByName(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, nameTok: u32) -> u32 {
        if nameTok == 0xFFFF_FFFF || (nameTok as usize) >= tokens.count || SemaProto.isBuiltinFullObjStruct(src, tokens[nameTok as usize]) {
            return 13
        }
        let ss: u32 = SemaMeta.lookup(syms, symbolCount: symCount, SemaMeta.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: nameTok))
        if ss == 0xFFFF_FFFF || SemaMeta.symbolFlags(syms, ss) != 0x20 {
            return 13
        }
        let w: u32 = SemaIndex.symbolStructWordWidth(syms, ss)
        (w >= 1 && w <= 4) ? (44 +% w) : 13
    }

    /// Returns the compact register struct return type (`%al_reg1..4`, IDs `45..48`) for struct symbol `ownerPrefHash`
    /// (`"Owner."`) by scanning `syms` word 3/5 (`flags == 0x20` struct symbols store word width in word 5).
    pub static fun compactObjTyByPrefix(_ syms: Span<u64>, symCount: u32, ownerPrefHash: u64) -> u32 {
        if ownerPrefHash == 0 || symCount == 0 {
            return 13
        }
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 {
            return 13
        }
        let slots: usize = syms.count / stride
        for i in 0..slots {
            let b: usize = i *% stride
            if syms[b] != 0 && SemaMeta.metadataFlags(syms[b +% 1]) == 0x20 && syms[b +% 8] == ownerPrefHash {
                let w = (syms[b +% 5] & 0xFFFF_FFFF) as u32
                return (w >= 1 && w <= 4) ? (44 +% w) : 13
            }
        }
        13
    }

    /// Returns the compact register struct return type (`%al_obj1..4` -> `45..48`, else `13`) for a function symbol.
    pub static fun symbolCompactReturnTyId(_ syms: Span<u64>, symCount: u32, _ symbolIndex: u32) -> u32 {
        if symbolIndex == 0xFFFF_FFFF || SemaDefaults.symbolReturnType(syms, symbolIndex) != SemaTy.typeUser() {
            return 13
        }
        let pref: u64 = SemaQuery.symbolReturnOwnerHash(syms, symbolIndex)
        SemaQuery.compactObjTyByPrefix(syms, symCount: symCount, ownerPrefHash: pref)
    }

    /// Returns `true` iff symbol `symbolIndex` is an auto-synthesized `operator ==` (eligible for branchless POD IR).
    pub static fun symbolIsSynthEq(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaMeta.symStride(syms)
        if symbolIndex == 0xFFFF_FFFF || stride < 10 {
            return false
        }
        let idx: usize = ((symbolIndex as usize) *% stride) +% 9
        idx < syms.count && ((syms[idx] >> Wire.symSynthEqBit()) & 1) != 0
    }

    /// Returns `true` iff symbol `symbolIndex` is an auto-synthesized `fun hash(into:)` (eligible for inline register POD hashing).
    pub static fun symbolIsSynthHash(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaMeta.symStride(syms)
        if symbolIndex == 0xFFFF_FFFF || stride < 10 {
            return false
        }
        let idx: usize = ((symbolIndex as usize) *% stride) +% 9
        idx < syms.count && ((syms[idx] >> Wire.symSynthHashBit()) & 1) != 0
    }

    /// Returns `true` iff `syms` contains a struct with `ownerPrefHash` that has word-9 bit `bit` set.
    pub static fun structHasW9BitByPrefix(_ syms: Span<u64>, symCount: u32, ownerPrefHash: u64, bit: u64) -> bool {
        if ownerPrefHash == 0 || symCount == 0 {
            return false
        }
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 {
            return false
        }
        let slots: usize = syms.count / stride
        for i in 0..slots {
            let b: usize = i *% stride
            if syms[b] != 0 && SemaMeta.metadataFlags(syms[b +% 1]) == 0x20 && syms[b +% 8] == ownerPrefHash {
                return ((syms[b +% 9] >> bit) & 1) != 0
            }
        }
        false
    }

    /// Returns `true` iff `syms` contains a struct with `ownerPrefHash` that is NOT `Sendable` (`Wire.symSendableBit() == 0`).
    pub static fun isNonSendableStructByPrefix(_ syms: Span<u64>, symCount: u32, ownerPrefHash: u64) -> bool {
        if ownerPrefHash == 0 || symCount == 0 {
            return false
        }
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 {
            return false
        }
        let slots: usize = syms.count / stride
        for i in 0..slots {
            let b: usize = i *% stride
            if syms[b] != 0 && SemaMeta.metadataFlags(syms[b +% 1]) == 0x20 && syms[b +% 8] == ownerPrefHash {
                return ((syms[b +% 9] >> Wire.symSendableBit()) & 1) == 0
            }
        }
        false
    }

    /// Returns the flattened word count (`1..8`) iff the struct with `ownerPrefHash` is opportunistic POD `Equatable`/`Hashable`-eligible (bit 61), else `0`.
    pub static fun podWordCountByPrefix(_ syms: Span<u64>, symCount: u32, ownerPrefHash: u64) -> u32 {
        if ownerPrefHash == 0 || symCount == 0 {
            return 0
        }
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 {
            return 0
        }
        let slots: usize = syms.count / stride
        for i in 0..slots {
            let b: usize = i *% stride
            if syms[b] != 0 && SemaMeta.metadataFlags(syms[b +% 1]) == 0x20 && syms[b +% 8] == ownerPrefHash {
                if ((syms[b +% 9] >> Wire.symPodEqHashBit()) & 1) == 0 {
                    return 0
                }
                let w = (syms[b +% 5] & 0xFFFF_FFFF) as u32
                return (w >= 1 && w <= 8) ? w : 0
            }
        }
        0
    }

    /// Returns `true` iff symbol `symbolIndex` is a computed-property getter (`var name: T { ... }`).
    pub static fun symbolIsComputedGetter(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 || symbolIndex == 0xFFFF_FFFF {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> Wire.symGetterBit()) & 1) != 0
    }

    /// Returns `true` iff symbol `symbolIndex` is a computed-property getter or setter (never callable as a method).
    pub static fun symbolIsComputedAccessor(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 || symbolIndex == 0xFFFF_FFFF {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> Wire.symGetterBit()) & 3) != 0
    }

    /// Returns `true` iff a `.name` dot-alias slot had colliding constant declarations from multiple types.
    pub static fun symbolIsAmbiguousDot(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> 40) & 1) != 0
    }

    /// Returns `true` iff a struct symbol contains a cyclic or >32-word value layout (RT-43).
    pub static fun symbolStructHasCycle(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> 41) & 1) != 0
    }

    /// Returns `true` iff a constant declaration failed static type/clash validation.
    pub static fun symbolConstHasError(_ syms: Span<u64>, _ symbolIndex: u32) -> bool {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 {
            return false
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 9
        wordIdx < syms.count && ((syms[wordIdx] >> 39) & 1) != 0
    }

    /// Returns the `ownerToken` stored in metadata of symbol `symbolIndex`.
    pub static fun symbolOwnerToken(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let base: usize = ((symbolIndex as usize) *% SemaMeta.symStride(syms)) +% 1
        base < syms.count ? SemaMeta.metadataOwnerToken(syms[base]) : 0xFFFF_FFFF
    }

    /// Returns the return struct's `ownerToken` for a same-file struct-typed constant, or `0xFFFF_FFFF`.
    pub static fun symbolConstReturnOwnerToken(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 {
        let stride: usize = SemaMeta.symStride(syms)
        if stride < 10 {
            return 0xFFFF_FFFF
        }
        let wordIdx: usize = ((symbolIndex as usize) *% stride) +% 8
        if wordIdx >= syms.count || syms[wordIdx] == 0 {
            return 0xFFFF_FFFF
        }
        (syms[wordIdx] & 0xFFFF_FFFF) as u32
    }

    /// Returns `true` iff default-slot `defIndex` (`0..5`) holds an exact scalar default value.
    pub static fun symbolParameterType(_ syms: Span<u64>, _ symbolIndex: u32, _ pIndex: usize) -> u32 {
        let stride: usize = SemaMeta.symStride(syms)
        let sbase: usize = (symbolIndex as usize) *% stride
        if pIndex >= 16 || sbase +% 3 >= syms.count {
            return SemaTy.typeU64()
        }
        if stride >= 8 {
            if pIndex < 8 {
                return ((syms[sbase +% 3] >> ((pIndex *% 8) as u64)) & 0xFF) as u32
            }
            return sbase +% 4 < syms.count ? (((syms[sbase +% 4] >> (((pIndex -% 8) *% 8) as u64)) & 0xFF) as u32) : SemaTy.typeU64()
        }
        ((syms[sbase +% 3] >> ((pIndex *% 4) as u64)) & 0xF) as u32
    }
}

/// Exported pure-`al` C-ABI symbol indexing entry point (SH2).
pub fun al_sema_index_module(
    _ src: Span<u8>,
    _ tokens: Span<u64>,
    _ ast: Span<u32>,
    _ extra: Span<u32>,
    moduleRoot: u32,
    fileIdentifier: u32,
    syms: inout Span<u64>,
    symbolState: inout Span<u32>
) -> u32 {
    SemaIndex.indexModule(src, tokens, ast, extra, moduleRoot: moduleRoot, fileIdentifier: fileIdentifier, &syms, &symbolState)
}

test "SemaTable packs metadata & resolves primitive and Span<T> types" {
    let m: u64 = SemaMeta.packMetadata(returnType: 12, parameterCount: 3, flags: 1, fileIdentifier: 2, ownerToken: 9)
    let ok1: bool = SemaMeta.metadataReturnType(m) == 12 && SemaMeta.metadataParameterCount(m) == 3
    let ok2: bool = SemaMeta.metadataFlags(m) == 1 && SemaMeta.metadataFileIdentifier(m) == 2 && SemaMeta.metadataOwnerToken(m) == 9
    expect(ok1)
    expect(ok2)
}
