/// Pure-`al` Stage-1 Symbol & Type Table (SH2).
///
/// Resolves types (`u8`..`usize`, `bool`, `void`, `Str`, `Span<T>`) and indexes all top-level
/// functions and `struct` static methods into a flat L1-resident `Span<u64>` symbol table
/// (stride-4 words per symbol: `[name_hash, meta, node_and_file, packed_param_types]`).
proven mod compiler.sema.symbols

use compiler.sema.symbols_defaults
use compiler.sema.symbols_index
use compiler.sema.symbols_meta
use compiler.sema.symbols_overload
use compiler.sema.symbols_query
use compiler.sema.symbols_ty

use compiler.abi.wire
use compiler.ast.arena
use compiler.parser.cursor

/// Compact 4-bit type tags (`0..15`) for Stage-1 self-hosting (`bootstrap/` subset).
pub struct SemaTable {
    pub static fun resolvePrimitiveToken(_ src: Span<u8>, _ tok: u64) -> u32 { SemaMeta.resolvePrimitiveToken(src, tok) }
    pub static fun resolveType(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ typeNode: u32) -> u32 { SemaMeta.resolveType(src, tokens, ast, typeNode) }
    pub static fun resolveTypeWithSyms(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ typeNode: u32) -> u32 { SemaMeta.resolveTypeWithSyms(src, tokens, ast, syms, symbolCount: symbolCount, typeNode) }
    pub static fun ownerPrefixHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32) -> u64 { SemaMeta.ownerPrefixHash(src, tokens, ownerToken: ownerToken) }
    pub static fun qualHashFromPrefix(_ prefixHash: u64, _ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u64 { SemaMeta.qualHashFromPrefix(prefixHash, src, tokens, nameToken: nameToken) }
    pub static fun dotHash(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u64 { SemaMeta.dotHash(src, tokens, nameToken: nameToken) }
    pub static fun qualHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, nameToken: u32) -> u64 { SemaMeta.qualHash(src, tokens, ownerToken: ownerToken, nameToken: nameToken) }
    pub static fun paramLabelHash16(_ src: Span<u8>, _ tokens: Span<u64>, lblTok: u32) -> u32 { SemaMeta.paramLabelHash16(src, tokens, lblTok: lblTok) }
    pub static fun isEnumOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, ownerToken: u32) -> bool { SemaMeta.isEnumOwner(src, tokens, syms, symCount: symCount, ownerToken: ownerToken) }
    pub static fun defaultFactoryKey(_ fnKey: u64, _ defSlot: usize) -> u64 { SemaDefaults.defaultFactoryKey(fnKey, defSlot) }
    pub static fun opMethodHashFromPrefix(ownerPrefix: u64, opCode: u32) -> u64 { SemaDefaults.opMethodHashFromPrefix(ownerPrefix: ownerPrefix, opCode: opCode) }
    pub static fun opMethodHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, opCode: u32) -> u64 { SemaDefaults.opMethodHash(src, tokens, ownerToken: ownerToken, opCode: opCode) }
    pub static fun paramLabelsHash16(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, pOffset: usize, pCount: usize) -> u32 { SemaDefaults.paramLabelsHash16(src, tokens, ast, extra, pOffset: pOffset, pCount: pCount) }
    pub static fun callArgLabelsHash16(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, argOffset: usize, argc: usize) -> u32 { SemaDefaults.callArgLabelsHash16(src, tokens, ast, extra, argOffset: argOffset, argc: argc) }
    pub static fun overloadQualHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerPrefix: u64, nameToken: u32, pCount: u32, allLblHash: u32) -> u64 { SemaOverload.overloadQualHash(src, tokens, ownerPrefix: ownerPrefix, nameToken: nameToken, pCount: pCount, allLblHash: allLblHash) }
    pub static fun methodOverloadTagForDecl(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, symCount: u32, ownerToken: u32, functionNode: u32, pOffset: usize, pCount: usize) -> u32 { SemaOverload.methodOverloadTagForDecl(src, tokens, ast, extra, syms, symCount: symCount, ownerToken: ownerToken, functionNode: functionNode, pOffset: pOffset, pCount: pCount) }
    pub static fun initSynthToken(_ src: Span<u8>, _ tokens: Span<u64>, pCount: u32, firstLabelTok: u32) -> u32 { SemaOverload.initSynthToken(src, tokens, pCount: pCount, firstLabelTok: firstLabelTok) }
    pub static fun initMethodHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, pCount: u32, firstLabelTok: u32) -> u64 { SemaOverload.initMethodHash(src, tokens, ownerToken: ownerToken, pCount: pCount, firstLabelTok: firstLabelTok) }
    pub static fun overloadAliasTargetKey(_ aliasKey: u64) -> u64 { SemaOverload.overloadAliasTargetKey(aliasKey) }
    pub static fun paramEnumPrefixKey(_ fnKey: u64, _ argIdx: usize) -> u64 { SemaOverload.paramEnumPrefixKey(fnKey, argIdx) }
    pub static fun refreshStructLayouts(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, symCount: u32, markCycles: bool, syms: inout Span<u64>) { SemaIndex.refreshStructLayouts(src, tokens, ast, extra, moduleRoot: moduleRoot, symCount: symCount, markCycles: markCycles, syms: &syms) }
    pub static fun preRegisterModuleTypes(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, fileIdentifier: u32, syms: inout Span<u64>, symbolState: inout Span<u32>) { SemaIndex.preRegisterModuleTypes(src, tokens, ast, extra, moduleRoot: moduleRoot, fileIdentifier: fileIdentifier, syms: &syms, symbolState: &symbolState) }
    pub static fun indexModule(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, moduleRoot: u32, fileIdentifier: u32, syms: inout Span<u64>, symbolState: inout Span<u32>) -> u32 { SemaIndex.indexModule(src, tokens, ast, extra, moduleRoot: moduleRoot, fileIdentifier: fileIdentifier, syms: &syms, symbolState: &symbolState) }
    pub static fun lookup(_ syms: Span<u64>, symbolCount: u32, _ hash: u64) -> u32 { SemaMeta.lookup(syms, symbolCount: symbolCount, hash) }
    pub static fun symbolReturnType(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 { SemaDefaults.symbolReturnType(syms, symbolIndex) }
    pub static fun symbolFlags(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 { SemaMeta.symbolFlags(syms, symbolIndex) }
    pub static fun symbolFileIdentifier(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 { SemaIndex.symbolFileIdentifier(syms, symbolIndex) }
    pub static fun symbolParameterCount(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 { SemaDefaults.symbolParameterCount(syms, symbolIndex) }
    pub static fun symbolDefaultParameterCount(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 { SemaIndex.symbolDefaultParameterCount(syms, symbolIndex) }
    pub static fun symbolKey(_ syms: Span<u64>, _ symbolIndex: u32) -> u64 { SemaQuery.symbolKey(syms, symbolIndex) }
    pub static fun symbolPackedWord(_ syms: Span<u64>, _ symbolIndex: u32) -> u64 { SemaQuery.symbolPackedWord(syms, symbolIndex) }
    pub static fun symbolNode(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 { SemaQuery.symbolNode(syms, symbolIndex) }
    pub static fun symbolNameToken(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 { SemaQuery.symbolNameToken(syms, symbolIndex) }
    pub static fun symbolReturnOwnerHash(_ syms: Span<u64>, _ symbolIndex: u32) -> u64 { SemaQuery.symbolReturnOwnerHash(syms, symbolIndex) }
    pub static fun symbolDefaultValueWithCount(_ syms: Span<u64>, symCount: u32, _ symbolIndex: u32, _ defIndex: usize) -> u32 { SemaQuery.symbolDefaultValueWithCount(syms, symCount: symCount, symbolIndex, defIndex) }
    pub static fun symbolDefaultLabelHashWithCount(_ syms: Span<u64>, symCount: u32, _ symbolIndex: u32, _ defIndex: usize) -> u32 { SemaQuery.symbolDefaultLabelHashWithCount(syms, symCount: symCount, symbolIndex, defIndex) }
    pub static fun symbolDefaultIsValidWithCount(_ syms: Span<u64>, symCount: u32, _ symbolIndex: u32, _ defIndex: usize) -> bool { SemaQuery.symbolDefaultIsValidWithCount(syms, symCount: symCount, symbolIndex, defIndex) }
    pub static fun symbolNonTrailingDefaultMask(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 { SemaQuery.symbolNonTrailingDefaultMask(syms, symbolIndex) }
    pub static fun symbolFieldWordWidth(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 { SemaQuery.symbolFieldWordWidth(syms, symbolIndex) }
    pub static fun symbolStructDefaultFieldCount(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 { SemaQuery.symbolStructDefaultFieldCount(syms, symbolIndex) }
    pub static fun symbolStructFieldOffset(_ syms: Span<u64>, _ symbolIndex: u32, _ fidx: usize) -> u32 { SemaQuery.symbolStructFieldOffset(syms, symbolIndex, fidx) }
    pub static fun symbolStructFieldWidth(_ syms: Span<u64>, _ symbolIndex: u32, _ fidx: usize) -> u32 { SemaQuery.symbolStructFieldWidth(syms, symbolIndex, fidx) }
    pub static fun symbolIsConstant(_ syms: Span<u64>, _ symbolIndex: u32) -> bool { SemaDefaults.symbolIsConstant(syms, symbolIndex) }
    pub static fun symbolConsumesReceiver(_ syms: Span<u64>, _ symbolIndex: u32) -> bool { SemaQuery.symbolConsumesReceiver(syms, symbolIndex) }
    pub static fun symbolMutatesReceiver(_ syms: Span<u64>, _ symbolIndex: u32) -> bool { SemaQuery.symbolMutatesReceiver(syms, symbolIndex) }
    pub static fun symbolIsLinearType(_ syms: Span<u64>, _ symbolIndex: u32) -> bool { SemaQuery.symbolIsLinearType(syms, symbolIndex) }
    pub static fun symbolIsLocalType(_ syms: Span<u64>, _ symbolIndex: u32) -> bool { SemaQuery.symbolIsLocalType(syms, symbolIndex) }
    pub static fun symbolUsesRegThrows(_ syms: Span<u64>, _ symbolIndex: u32) -> bool { SemaQuery.symbolUsesRegThrows(syms, symbolIndex) }
    pub static fun symbolIsSynthEq(_ syms: Span<u64>, _ symbolIndex: u32) -> bool { SemaQuery.symbolIsSynthEq(syms, symbolIndex) }
    pub static fun symbolIsSynthHash(_ syms: Span<u64>, _ symbolIndex: u32) -> bool { SemaQuery.symbolIsSynthHash(syms, symbolIndex) }
    pub static fun isSpanSemaTy(_ st: u32) -> bool { SemaMeta.isSpanSemaTy(st) }
    pub static fun structHasW9BitByPrefix(_ syms: Span<u64>, symCount: u32, ownerPrefHash: u64, bit: u64) -> bool { SemaQuery.structHasW9BitByPrefix(syms, symCount: symCount, ownerPrefHash: ownerPrefHash, bit: bit) }
    pub static fun isNonSendableStructByPrefix(_ syms: Span<u64>, symCount: u32, ownerPrefHash: u64) -> bool { SemaQuery.isNonSendableStructByPrefix(syms, symCount: symCount, ownerPrefHash: ownerPrefHash) }
    pub static fun podWordCountByPrefix(_ syms: Span<u64>, symCount: u32, ownerPrefHash: u64) -> u32 { SemaQuery.podWordCountByPrefix(syms, symCount: symCount, ownerPrefHash: ownerPrefHash) }
    pub static fun compactObjTyByPrefix(_ syms: Span<u64>, symCount: u32, ownerPrefHash: u64) -> u32 { SemaQuery.compactObjTyByPrefix(syms, symCount: symCount, ownerPrefHash: ownerPrefHash) }
    pub static fun symbolCompactReturnTyId(_ syms: Span<u64>, symCount: u32, _ symbolIndex: u32) -> u32 { SemaQuery.symbolCompactReturnTyId(syms, symCount: symCount, symbolIndex) }
    pub static fun inferOpaqueReturnToken(_ ast: Span<u32>, _ extra: Span<u32>, bodyNode: u32) -> u32 { SemaProto.inferOpaqueReturnToken(ast, extra, bodyNode: bodyNode) }
    pub static fun symbolStructWordWidth(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 { SemaIndex.symbolStructWordWidth(syms, symbolIndex) }
    pub static fun symbolIsComputedGetter(_ syms: Span<u64>, _ symbolIndex: u32) -> bool { SemaQuery.symbolIsComputedGetter(syms, symbolIndex) }
    pub static fun symbolIsComputedAccessor(_ syms: Span<u64>, _ symbolIndex: u32) -> bool { SemaQuery.symbolIsComputedAccessor(syms, symbolIndex) }
    pub static fun symbolIsAmbiguousDot(_ syms: Span<u64>, _ symbolIndex: u32) -> bool { SemaQuery.symbolIsAmbiguousDot(syms, symbolIndex) }
    pub static fun symbolStructHasCycle(_ syms: Span<u64>, _ symbolIndex: u32) -> bool { SemaQuery.symbolStructHasCycle(syms, symbolIndex) }
    pub static fun symbolConstHasError(_ syms: Span<u64>, _ symbolIndex: u32) -> bool { SemaQuery.symbolConstHasError(syms, symbolIndex) }
    pub static fun symbolOwnerToken(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 { SemaQuery.symbolOwnerToken(syms, symbolIndex) }
    pub static fun symbolConstReturnOwnerToken(_ syms: Span<u64>, _ symbolIndex: u32) -> u32 { SemaQuery.symbolConstReturnOwnerToken(syms, symbolIndex) }
    pub static fun symbolParameterType(_ syms: Span<u64>, _ symbolIndex: u32, _ pIndex: usize) -> u32 { SemaQuery.symbolParameterType(syms, symbolIndex, pIndex) }
}

test "SemaTable resolves primitive tokens and builds distinct overload/default keys" {
    let src: Span<u8> = "u64 i16 bool Point"
    let tU64: u64 = ((25 as u64) << 56) | ((3 as u64) << 32) | 0
    let tI16: u64 = ((25 as u64) << 56) | ((3 as u64) << 32) | 4
    let tBool: u64 = ((25 as u64) << 56) | ((4 as u64) << 32) | 8
    expect(SemaTable.resolvePrimitiveToken(src, tU64) == SemaTy.typeU64())
    expect(SemaTable.resolvePrimitiveToken(src, tI16) == SemaTy.typeI16())
    expect(SemaTable.resolvePrimitiveToken(src, tBool) == SemaTy.typeBool())
    let k0: u64 = SemaTable.defaultFactoryKey(0x1234, 0)
    let k1: u64 = SemaTable.defaultFactoryKey(0x1234, 1)
    expect(k0 != k1 && SemaTable.overloadAliasTargetKey(k0) != k0)
}
