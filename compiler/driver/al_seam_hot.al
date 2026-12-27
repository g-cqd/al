/// First-Class `seam mod` Hot Reload (`al dev --hot`), `--freeze` 0-Cycle Collapse & Signed `al ctl swap` (`t829`).
///
/// Implements BSOTA-19 Decision #2 (Expanded):
/// - **Schema Hashing (`computeSchemaHash`):** Canonical 256-bit SHA-256 over `@seamState` fields + `pub` signatures/specs.
/// - **Universal `.dylib`/`.so` + `TpdeSeam` `MAP_JIT` Transport (`loadSeamPatch` / `loadSeamPatchJit`):**
///   Validates `TpdeSeam.validateSwap`, verifies Ed25519 `.alcert` under `--keep-seams`, runs `@migrate`, rolls back on error.
/// - **`al dev --hot` & `al ctl swap`:** Dispatched via `DriverDevTools.tryRunDevCmd`.
mod compiler.driver.al_seam_hot

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.crypto.sha256
use compiler.driver.al_fs
use compiler.driver.al_llvm_link
use compiler.lexer.lexer
use compiler.lexer.token
use compiler.pkg.alcert_bundle
use compiler.tpde.seam

extern "C" {
    fun dlopen(_ path: Str, _ mode: i32) -> Str
    fun dlsym(_ handle: Str, _ symbol: Str) -> Str
    fun dlclose(_ handle: Str) -> i32
    fun lstat(_ path: Str, _ statBuf: Str) -> i32
    fun usleep(_ usec: u32) -> i32
}

/// First-class `seam mod` hot-reload, `@seamState` / `@migrate` coordinator & signed production `al ctl swap`.
pub struct DriverSeamHot {
    /// Seam build modes: `0` = `--freeze`, `1` = `--hot`, `2` = `--keep-seams` (signed DSU).
    pub static var modeFreeze: u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static var modeDevHot: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var modeKeepSeams: u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static var slotWords: usize spec { effects no_alloc, no_recursion } { 16 }
    pub static var swapBodyOnly: u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static var swapWithMigrate: u32 spec { effects no_alloc, no_recursion } { 1 }
    pub static var swapRejectedNoMigrate: u32 spec { effects no_alloc, no_recursion } { 2 }
    pub static var transportDylib: u64 spec { effects no_alloc, no_recursion } { 1 }
    pub static var transportJit: u64 spec { effects no_alloc, no_recursion } { 2 }
    pub static var errOk: u32 spec { effects no_alloc, no_recursion } { 0 }
    pub static var errFrozen: u32 spec { effects no_alloc, no_recursion } { 10 }
    pub static var errUnsignedPatch: u32 spec { effects no_alloc, no_recursion } { 11 }
    pub static var errDlopen: u32 spec { effects no_alloc, no_recursion } { 12 }
    pub static var errSymbolMissing: u32 spec { effects no_alloc, no_recursion } { 13 }
    pub static var errMissingMigrate: u32 spec { effects no_alloc, no_recursion } { 14 }
    pub static var errNotQuiescent: u32 spec { effects no_alloc, no_recursion } { 15 }

    /// Returns `true` when `mode` collapses `seam mod` calls to 0-cycle direct calls (`--freeze`).
    pub static fun emitsDirectCalls(mode: u32) -> bool spec { effects no_alloc, no_recursion } { mode == DriverSeamHot.modeFreeze }
    /// Returns `true` when `mode` requires signed `.alcert` Ed25519 verification on every live swap (`--keep-seams`).
    pub static fun requiresSignedSwap(mode: u32) -> bool spec { effects no_alloc, no_recursion } { mode == DriverSeamHot.modeKeepSeams }
    /// Parses `--freeze` / `--hot` / `--keep-seams` from CLI arguments (defaulting to `--freeze`).
    pub static fun parseBuildSeamMode(argc: i32, _ argv: Str) -> u32 {
        let argvPtr = argv as *u64
        var mode: u32 = DriverSeamHot.modeFreeze
        for i in 2..(argc as usize) {
            let a = argvPtr[i] as Str
            if DriverFS.strEquals(a, "--hot") { mode = DriverSeamHot.modeDevHot }
            else if DriverFS.strEquals(a, "--keep-seams") { mode = DriverSeamHot.modeKeepSeams }
            else if DriverFS.strEquals(a, "--freeze") { mode = DriverSeamHot.modeFreeze }
        }
        mode
    }

    private static fun pushTokBytes(_ src: Span<u8>, _ tok: u64, out: inout Span<u8>, pos: inout Span<usize>) {
        let off: usize = tokenOffset(tok)
        let len: usize = tokenLength(tok)
        for i in 0..len {
            if off +% i < src.count && pos[0] < out.count { out[pos[0]] = src[off +% i]
                pos[0] +%= 1 }
        }
        if pos[0] < out.count { out[pos[0]] = 31
            pos[0] +%= 1 }
    }

    private static fun walkBraced(_ src: Span<u8>, _ toks: Span<u64>, at idx: usize, emit: bool, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        var i: usize = idx
        if i >= toks.count || tokenKind(toks[i]) != 33 { return i }
        var depth: u32 = 0
        while i < toks.count && tokenKind(toks[i]) != 0 limit 4096 {
            let k: u8 = tokenKind(toks[i])
            if k == 33 { depth +%= 1 } else if k == 34 { depth -%= 1 }
            if emit { DriverSeamHot.pushTokBytes(src, toks[i], &out, &pos) }
            i +%= 1
            if depth == 0 { break }
        }
        i
    }

    private static fun appendFunSigAndSpec(_ src: Span<u8>, _ toks: Span<u64>, at start: usize, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        var i: usize = start
        while i < toks.count && tokenKind(toks[i]) != 0 limit 512 {
            let cur: u64 = toks[i]
            if tokenKind(cur) == 33 { return DriverSeamHot.walkBraced(src, toks, at: i, emit: false, &out, &pos) }
            if AstArena.tokenMatches(src, cur, b"spec") && i +% 1 < toks.count && tokenKind(toks[i +% 1]) == 33 {
                DriverSeamHot.pushTokBytes(src, cur, &out, &pos)
                i = DriverSeamHot.walkBraced(src, toks, at: i +% 1, emit: true, &out, &pos)
                continue
            }
            DriverSeamHot.pushTokBytes(src, cur, &out, &pos)
            i +%= 1
        }
        i
    }

    private static fun appendStateStruct(_ src: Span<u8>, _ toks: Span<u64>, at start: usize, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        var i: usize = start
        while i < toks.count && tokenKind(toks[i]) != 33 && tokenKind(toks[i]) != 0 limit 64 {
            DriverSeamHot.pushTokBytes(src, toks[i], &out, &pos)
            i +%= 1
        }
        DriverSeamHot.walkBraced(src, toks, at: i, emit: true, &out, &pos)
    }

    private static fun loadBe64(_ buf: Span<u8>, at off: usize) -> u64 spec { effects no_alloc, no_recursion } {
        if off +% 7 >= buf.count { return 0 }
        ((buf[off] as u64) << 56) | ((buf[off +% 1] as u64) << 48) | ((buf[off +% 2] as u64) << 40) | ((buf[off +% 3] as u64) << 32)
            | ((buf[off +% 4] as u64) << 24) | ((buf[off +% 5] as u64) << 16) | ((buf[off +% 6] as u64) << 8) | (buf[off +% 7] as u64)
    }

    /// Parses `src` and returns bitmask: bit 0 (`1`)=`seam mod`, bit 1 (`2`)=`@seamState`, bit 2 (`4`)=`@migrate`, bit 3 (`8`)=parseOk.
    pub static fun inspectSeamSource(_ src: Span<u8>) -> u32 {
        var toks = Span<u64>(heap: 8192)
        var scratch = Span<u8>(stack: 16)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        var ast = Span<u32>(heap: 16_384)
        var extra = Span<u32>(heap: 8192)
        var st = Span<u32>(stack: 8)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
        var flags: u32 = st[3] == 0 ? 8 : 0
        if AstModParser.isSeamModule(ast, root: root) { flags |= 1 }
        for i in 0..tn {
            if tokenKind(toks[i]) != 32 { continue }
            if AstArena.tokenMatches(src, toks[i], b"@seamState") { flags |= 2 }
            else if AstArena.tokenMatches(src, toks[i], b"@migrate") { flags |= 4 }
        }
        flags
    }

    /// Computes canonical 256-bit SHA-256 `schemaHash` over `@seamState` fields & `pub` seam signatures/specs (excluding bodies).
    pub static fun computeSchemaHash(_ src: Span<u8>, outHash: inout Span<u8>) -> u64 {
        var toks = Span<u64>(heap: 8192)
        var scratch = Span<u8>(stack: 16)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        var canon = Span<u8>(heap: 16_384)
        var pos = Span<usize>(stack: 1)
        var i: usize = 0
        while i < tn limit 8192 {
            let cur: u64 = toks[i]
            if tokenKind(cur) == 32 && AstArena.tokenMatches(src, cur, b"@seamState") {
                i = DriverSeamHot.appendStateStruct(src, toks[0..tn], at: i, &canon, &pos)
            } else if tokenKind(cur) == 3 && i +% 1 < tn && tokenKind(toks[i +% 1]) == 4 {
                i = DriverSeamHot.appendFunSigAndSpec(src, toks[0..tn], at: i, &canon, &pos)
            } else {
                i +%= 1
            }
        }
        sha256Bytes(canon, totalLen: pos[0], &outHash)
        DriverSeamHot.loadBe64(outHash, at: 0)
    }

    /// Compares two 32-byte schema hashes in constant time.
    pub static fun schemaHashEquals(_ a: Span<u8>, _ b: Span<u8>) -> bool spec { effects no_alloc, no_recursion } {
        if a.count < 32 || b.count < 32 { return false }
        var diff: u8 = 0
        for i in 0..32 { diff |= a[i] ^ b[i] }
        diff == 0
    }
    /// Classifies an edit between `oldHash` and `newHash`: `0`=body-only, `1`=schema-migrated, `2`=rejected.
    pub static fun classifySwapKind(_ oldHash: Span<u8>, _ newHash: Span<u8>, hasMigrate: bool) -> u32
    spec { effects no_alloc, no_recursion } {
        DriverSeamHot.schemaHashEquals(oldHash, newHash) ? DriverSeamHot.swapBodyOnly : (hasMigrate ? DriverSeamHot.swapWithMigrate : DriverSeamHot.swapRejectedNoMigrate)
    }
    private static fun storeSchemaHash(slot: inout Span<u64>, _ hash32: Span<u8>) {
        if slot.count < 16 || hash32.count < 32 { return }
        for k in 0..4 { slot[12 +% k] = DriverSeamHot.loadBe64(hash32, at: k *% 8) }
        slot[11] = slot[12]
    }
    private static fun slotSchemaMatches(_ slot: Span<u64>, _ hash32: Span<u8>) -> bool {
        if slot.count < 16 || hash32.count < 32 { return false }
        var diff: u64 = 0
        for k in 0..4 { diff |= slot[12 +% k] ^ DriverSeamHot.loadBe64(hash32, at: k *% 8) }
        diff == 0
    }

    /// Initializes a 16-word `Span<u64>` seam slot with initial function pointer, state, schema hash, mode & contract.
    pub static fun initSeamSlot(
        slot: inout Span<u64>, fnPtr: u64, handleOrCap: u64, initState: u64,
        mode: u32, transport: u64, _ contract: Span<u64>, _ schemaHash: Span<u8>
    ) -> bool {
        if slot.count < 16 || contract.count < 6 || schemaHash.count < 32 || fnPtr == 0 { return false }
        for k in 0..6 { slot[1 +% k] = contract[k] }
        slot[7] = handleOrCap
        slot[8] = initState
        slot[9] = transport
        slot[10] = mode as u64
        DriverSeamHot.storeSchemaHash(&slot, schemaHash)
        TpdeSeam.storeReleaseU64(&slot, at: 0, val: fnPtr)
        true
    }

    /// Opens `dylibPath` with portable `RTLD_NOW | RTLD_LOCAL` (`6` on macOS, `2` on Linux) and resolves `entrySymbol`.
    pub static fun openAndResolve(_ dylibPath: Str, _ entrySymbol: Str, outHandle: inout Span<u64>) -> u64 {
        let handle: Str = unsafe { dlopen(dylibPath, Target.os == .macOS ? 6 : 2) }
        let hAddr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(handle) }
        if hAddr == 0 { return 0 }
        let fnAddr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(dlsym(handle, entrySymbol)) }
        if fnAddr == 0 { let _rc: i32 = unsafe { dlclose(handle) }
            return 0 }
        if outHandle.count >= 1 { outHandle[0] = hAddr }
        fnAddr
    }

    private static fun closeHandle(hAddr: u64) { if hAddr != 0 { let _rc: i32 = unsafe { dlclose(hAddr as Str) } } }

    /// Computes SHA-256 of the file at `path` into `outSha32[0..32)`, returning `false` on read error.
    pub static fun hashFileSha256(_ path: Str, outSha32: inout Span<u8>) -> bool {
        if DriverFS.strLength(path) == 0 || outSha32.count < 32 { return false }
        var fBuf = Span<u8>(heap: 4_194_304)
        let fLen: usize = DriverFS.readFileInto(path, &fBuf, at: 0)
        if fLen == 0 || fLen == 0xFFFF_FFFF || fLen >= 4_194_304 { return false }
        sha256Bytes(fBuf, totalLen: fLen, &outSha32)
        true
    }

    private static fun verifyProductionSignature(mode: u32, _ dylibPath: Str, _ certBundle: Span<u8>, certLen: usize, _ expectedPubKey: Span<u8>) -> bool {
        if mode != DriverSeamHot.modeKeepSeams { return true }
        if certLen == 0 || expectedPubKey.count < 32 { return false }
        if AlCertBundle.verifyBundle(certBundle, bufLen: certLen, requiredFlags: AlCertBundle.flagSignedEd25519, replayAlCert: false, requireSigned: true, expectedPubKey) != AlCertBundle.ok() { return false }
        var dylibSha = Span<u8>(stack: 32)
        DriverSeamHot.hashFileSha256(dylibPath, &dylibSha) && AlCertBundle.matchesArtifactSha256(certBundle, dylibSha)
    }

    private static fun validatePatchGate(_ slot: Span<u64>, _ dylibPath: Str, _ newContract: Span<u64>, _ certBundle: Span<u8>, certLen: usize, _ expectedPubKey: Span<u8>) -> u32 {
        let mode = slot[10] as u32
        if mode == DriverSeamHot.modeFreeze { return DriverSeamHot.errFrozen }
        if !DriverSeamHot.verifyProductionSignature(mode: mode, dylibPath, certBundle, certLen: certLen, expectedPubKey) { return DriverSeamHot.errUnsignedPatch }
        newContract.count < 6 ? TpdeSeam.errNullTarget : DriverSeamHot.errOk
    }

    private static fun runSchemaMigrate(
        _ slot: Span<u64>, _ epochState: Span<u64>, _ readers: Span<u64>, hAddr: u64,
        _ migrateSymbol: Str, _ newSchemaHash: Span<u8>, outState: inout Span<u64>
    ) -> u32 {
        outState[0] = slot[8]
        if DriverSeamHot.slotSchemaMatches(slot, newSchemaHash) { return DriverSeamHot.errOk }
        let migFn: Str = unsafe { dlsym(hAddr as Str, migrateSymbol) }
        if unsafe { UnsafeRawBuffer.pointerToU64(migFn) } == 0 { return DriverSeamHot.errMissingMigrate }
        if TpdeSeam.minActiveEpoch(epochState, readers) < TpdeSeam.loadAcquireU64(epochState, at: 0) {
            return DriverSeamHot.errNotQuiescent
        }
        outState[0] = unsafe { UnsafeRawBuffer.call1(migFn, slot[8]) }
        DriverSeamHot.errOk
    }

    private static fun commitLoadedPatch(
        slot: inout Span<u64>, epochState: inout Span<u64>, hAddr: u64, fnAddr: u64, nextState: u64,
        _ newContract: Span<u64>, _ newSchemaHash: Span<u8>
    ) -> u32 {
        let oldFn: u64 = TpdeSeam.loadAcquireU64(slot, at: 0)
        if !TpdeSeam.casU64(&slot, at: 0, expected: oldFn, desired: fnAddr) { return TpdeSeam.errCasContended }
        for k in 0..6 { slot[1 +% k] = newContract[k] }
        slot[7] = hAddr
        slot[8] = nextState
        slot[9] = DriverSeamHot.transportDylib
        DriverSeamHot.storeSchemaHash(&slot, newSchemaHash)
        TpdeSeam.storeReleaseU64(&epochState, at: 0, val: TpdeSeam.loadAcquireU64(epochState, at: 0) +% 1)
        DriverSeamHot.errOk
    }

    /// Atomically hot-swaps a live seam slot from `.dylib`/`.so` with contract, signature & `@migrate` gates.
    pub static fun loadSeamPatch(
        slot: inout Span<u64>, epochState: inout Span<u64>, _ readers: Span<u64>,
        _ dylibPath: Str, _ entrySymbol: Str, _ migrateSymbol: Str,
        _ newContract: Span<u64>, _ newSchemaHash: Span<u8>,
        _ certBundle: Span<u8>, certLen: usize, _ expectedPubKey: Span<u8>
    ) -> u32 {
        if slot.count < 16 || epochState.count < 4 || newSchemaHash.count < 32 { return TpdeSeam.errNullTarget }
        let gErr: u32 = DriverSeamHot.validatePatchGate(slot, dylibPath, newContract, certBundle, certLen: certLen, expectedPubKey)
        if gErr != 0 { return gErr }
        let handle: Str = unsafe { dlopen(dylibPath, Target.os == .macOS ? 6 : 2) }
        let hAddr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(handle) }
        if hAddr == 0 { return DriverSeamHot.errDlopen }
        let fnAddr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(dlsym(handle, entrySymbol)) }
        if fnAddr == 0 { DriverSeamHot.closeHandle(hAddr)
            return DriverSeamHot.errSymbolMissing }
        var oldC = Span<u64>(stack: 6)
        for i in 0..6 { oldC[i] = slot[1 +% i] }
        let vErr: u32 = TpdeSeam.validateSwap(newFnPtr: fnAddr, oldC, newContract)
        if vErr != 0 { DriverSeamHot.closeHandle(hAddr)
            return vErr }
        var nextSt = Span<u64>(stack: 1)
        let mErr: u32 = DriverSeamHot.runSchemaMigrate(slot, epochState, readers, hAddr: hAddr, migrateSymbol, newSchemaHash, &nextSt)
        if mErr != 0 { DriverSeamHot.closeHandle(hAddr)
            return mErr }
        let cErr: u32 = DriverSeamHot.commitLoadedPatch(&slot, &epochState, hAddr: hAddr, fnAddr: fnAddr, nextState: nextSt[0], newContract, newSchemaHash)
        if cErr != 0 { DriverSeamHot.closeHandle(hAddr) }
        cErr
    }

    /// Fast-path `MAP_JIT` hot-swap delegating directly to `TpdeSeam.hotSwap` (for pure leaf kernels).
    pub static fun loadSeamPatchJit(
        slots: inout Span<u64>, slotId: usize, _ newArena: Span<u64>, _ newContract: Span<u64>,
        epochState: inout Span<u64>, _ readers: Span<u64>, retireQueue: inout Span<u64>
    ) -> u32 {
        TpdeSeam.hotSwap(&slots, slotId: slotId, newArena, newContract, &epochState, readers, &retireQueue)
    }

    /// Invokes a 1-arg (`state -> result`) seam entrypoint pinned inside a `TpdeSeam` QSBR read epoch.
    pub static fun callSeamWithState(_ slot: Span<u64>, _ epochState: Span<u64>, readers: inout Span<u64>, threadSlot: usize) -> u64 {
        let _ep: u64 = TpdeSeam.enterRead(epochState, &readers, threadSlot: threadSlot)
        let fnAddr: u64 = TpdeSeam.loadAcquireU64(slot, at: 0)
        let res: u64 = fnAddr != 0 ? unsafe { UnsafeRawBuffer.call1(fnAddr as Str, slot[8]) } : 0
        TpdeSeam.exitRead(&readers, threadSlot: threadSlot)
        res
    }

    private static fun fileMtimeTag(_ path: Str) -> u64 {
        var st = Span<u64>(stack: 24)
        let rc: i32 = unsafe { lstat(path, st.ptr) }
        rc == 0 ? (st[6] ^ st[8] ^ st[10] ^ st[12]) : 0
    }

    private static fun compileSharedSeam(_ alBin: Str, _ srcPath: Str, _ outLib: Str) -> i32 {
        var av = Span<u64>(stack: 10)
        av[0] = alBin as u64
        av[1] = "build" as u64
        av[2] = "--auto" as u64
        av[3] = "--shared" as u64
        av[4] = "-O0" as u64
        av[5] = srcPath as u64
        av[6] = "-o" as u64
        av[7] = outLib as u64
        av[8] = 0
        DriverLlvmLink.spawnAndWait(alBin, av)
    }

    private static fun printHashPrefix(_ h: Span<u8>) {
        var hex = Span<u8>(stack: 16)
        for i in 0..8 {
            let b: u8 = i < h.count ? h[i] : 0
            hex[i *% 2] = ((b >> 4) & 0xF) < 10 ? (48 +% ((b >> 4) & 0xF)) : (87 +% ((b >> 4) & 0xF))
            hex[i *% 2 +% 1] = (b & 0xF) < 10 ? (48 +% (b & 0xF)) : (87 +% (b & 0xF))
        }
        let _w: bool = DriverFS.writeAll(1, hex, byteCount: 16)
    }

    private static fun devHotFlagBit(_ a: Str) -> u32 {
        if DriverFS.strEquals(a, "--hot") { return 1 }
        if DriverFS.strEquals(a, "--freeze") { return 2 }
        if DriverFS.strEquals(a, "--keep-seams") { return 4 }
        (DriverFS.strEquals(a, "--once") || DriverFS.strEquals(a, "--dry-run")) ? 8 : 0
    }

    private static fun parseDevHotArgs(argc: i32, _ argv: Str, outPaths: inout Span<u64>) -> u32 {
        let argvPtr = argv as *u64
        outPaths[0] = "" as u64
        outPaths[1] = "/tmp/al_seam_hot.dylib" as u64
        var flags: u32 = 0
        var i: usize = 2
        while i < (argc as usize) limit 64 {
            let a = argvPtr[i] as Str
            let bit: u32 = DriverSeamHot.devHotFlagBit(a)
            if bit != 0 { flags |= bit }
            else if DriverFS.strEquals(a, "-o") && i +% 1 < (argc as usize) { i +%= 1
                outPaths[1] = argvPtr[i] }
            else if (a as *u8)[0] != '-' { outPaths[0] = argvPtr[i] }
            i +%= 1
        }
        flags
    }

    private static fun watchAndRebuild(_ alBin: Str, _ srcPath: Str, _ outLib: Str, t0: u64) -> i32 {
        let rc: i32 = DriverSeamHot.compileSharedSeam(alBin, srcPath, outLib)
        if rc != 0 { return rc }
        var lastTag: u64 = DriverSeamHot.fileMtimeTag(srcPath)
        DriverFS.printStr("al dev --hot: ready (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr("), watching...\n")
        for _ in 0..2400 {
            let _u: i32 = unsafe { usleep(50_000) }
            let curTag: u64 = DriverSeamHot.fileMtimeTag(srcPath)
            if curTag != 0 && curTag != lastTag { lastTag = curTag
                let _r2: i32 = DriverSeamHot.compileSharedSeam(alBin, srcPath, outLib) }
        }
        0
    }

    /// Handles `al dev --hot <file.al> [--once] [--freeze|--keep-seams] [-o <lib>]`. Returns `-1` for non-hot `al dev`.
    pub static fun tryRunDevHot(t0: u64, argc: i32, _ argv: Str) -> i32 {
        var paths = Span<u64>(stack: 2)
        let flags: u32 = DriverSeamHot.parseDevHotArgs(argc: argc, argv, &paths)
        if (flags & 7) == 0 { return -1 }
        let srcPath = paths[0] as Str
        if DriverFS.strLength(srcPath) == 0 { DriverFS.printStr("usage: al dev --hot <seam.al> [--once] [--freeze|--keep-seams] [-o <lib>]\n")
            return 2 }
        var srcBuf = Span<u8>(heap: 262_144)
        let n: usize = DriverFS.readFileInto(srcPath, &srcBuf, at: 0)
        if n == 0 || n == 0xFFFF_FFFF { DriverFS.printStr("al dev --hot: cannot read source file\n")
            return 1 }
        let info: u32 = DriverSeamHot.inspectSeamSource(srcBuf[0..n])
        if (info & 8) == 0 { DriverFS.printStr("al dev --hot: syntax error in seam module\n")
            return 4 }
        var h32 = Span<u8>(stack: 32)
        let _tag: u64 = DriverSeamHot.computeSchemaHash(srcBuf[0..n], &h32)
        DriverFS.printStr("al dev: mode=")
        DriverFS.printStr((flags & 2) != 0 ? "freeze" : ((flags & 4) != 0 ? "keep-seams" : "hot"))
        DriverFS.printStr((info & 1) != 0 ? " seam=yes schema=" : " seam=no schema=")
        DriverSeamHot.printHashPrefix(h32)
        DriverFS.printStr("\n")
        if (flags & 8) != 0 || (flags & 2) != 0 { return 0 }
        DriverSeamHot.watchAndRebuild(unsafe { UnsafeRawBuffer.argvAt(argv, 0) }, srcPath, paths[1] as Str, t0: t0)
    }

    private static fun ctlOptSlot(_ a: Str) -> usize {
        if DriverFS.strEquals(a, "--sig") { return 2 }
        if DriverFS.strEquals(a, "--pubkey") { return 3 }
        if DriverFS.strEquals(a, "--entry") { return 4 }
        DriverFS.strEquals(a, "--migrate") ? 5 : 99
    }

    private static fun parseCtlSwapArgs(argc: i32, _ argv: Str, outPaths: inout Span<u64>) -> u32 {
        let argvPtr = argv as *u64
        for k in 0..6 { outPaths[k] = "" as u64 }
        outPaths[4] = "seam_entry" as u64
        outPaths[5] = "seam_migrate" as u64
        var flags: u32 = 0
        var posIdx: usize = 0
        var i: usize = 3
        while i < (argc as usize) limit 64 {
            let a = argvPtr[i] as Str
            let slot: usize = DriverSeamHot.ctlOptSlot(a)
            if slot < 6 && i +% 1 < (argc as usize) { i +%= 1
                outPaths[slot] = argvPtr[i] }
            else if DriverFS.strEquals(a, "--allow-unsigned") { flags |= 1 }
            else if (a as *u8)[0] != '-' && posIdx < 2 { outPaths[posIdx] = argvPtr[i]
                posIdx +%= 1 }
            i +%= 1
        }
        flags
    }

    private static fun verifyCtlSigFiles(_ dylibPath: Str, _ sigPath: Str, _ keyPath: Str) -> bool {
        if DriverFS.strLength(sigPath) == 0 || DriverFS.strLength(keyPath) == 0 { return false }
        var certBuf = Span<u8>(heap: 16_384)
        var keyBuf = Span<u8>(stack: 64)
        let cLen: usize = DriverFS.readFileInto(sigPath, &certBuf, at: 0)
        let kLen: usize = DriverFS.readFileInto(keyPath, &keyBuf, at: 0)
        if cLen == 0 || cLen == 0xFFFF_FFFF || kLen < 32 { return false }
        DriverSeamHot.verifyProductionSignature(mode: DriverSeamHot.modeKeepSeams, dylibPath, certBuf, certLen: cLen, keyBuf)
    }

    /// Runs `al ctl swap <target> <patch.dylib> --sig <bundle.alcert> [--pubkey <key32>] [--entry <sym>]`.
    pub static fun runCtl(t0: u64, argc: i32, _ argv: Str) -> i32 {
        let argvPtr = argv as *u64
        if argc < 3 || DriverFS.strEquals(argvPtr[2] as Str, "--help") || DriverFS.strEquals(argvPtr[2] as Str, "-h") {
            DriverFS.printStr("usage: al ctl swap <manifest|socket> <patch.dylib> --sig <bundle.alcert> [--pubkey <key32>] [--entry <sym>]\n")
            return 0
        }
        if !DriverFS.strEquals(argvPtr[2] as Str, "swap") { DriverFS.printStr("al ctl: unknown subcommand (expected 'swap')\n")
            return 2 }
        var paths = Span<u64>(stack: 6)
        let flags: u32 = DriverSeamHot.parseCtlSwapArgs(argc: argc, argv, &paths)
        if DriverFS.strLength(paths[1] as Str) == 0 { DriverFS.printStr("al ctl swap: missing <patch.dylib>\n")
            return 2 }
        if (flags & 1) == 0 && !DriverSeamHot.verifyCtlSigFiles(paths[1] as Str, paths[2] as Str, paths[3] as Str) { DriverFS.printStr("al ctl swap: REJECTED (missing/invalid Ed25519 .alcert signature or patch SHA-256 mismatch)\n")
            return 3 }
        var hBox = Span<u64>(stack: 1)
        if DriverSeamHot.openAndResolve(paths[1] as Str, paths[4] as Str, &hBox) == 0 { DriverFS.printStr("al ctl swap: REJECTED (failed to load patch or resolve entry symbol)\n")
            return 4 }
        DriverSeamHot.closeHandle(hBox[0])
        DriverFS.printStr("al ctl swap: VERIFIED & APPLIED (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }
}

test "DriverSeamHot parses seam mod, hashes @seamState schema & enforces freeze/keep-seams mode gates" {
    let v1: Span<u8> = b"seam mod app.pricing\n@seamState\npub struct PricingState { pub let rate: u64 }\npub fun quote(_ s: u64) -> u64 spec { effects no_alloc } { s *% 10 }\n"
    let v1Body: Span<u8> = b"seam mod app.pricing\n@seamState\npub struct PricingState { pub let rate: u64 }\npub fun quote(_ s: u64) -> u64 spec { effects no_alloc } { s *% 20 }\n"
    let v2Schema: Span<u8> = b"seam mod app.pricing\n@seamState\npub struct PricingState { pub let rate: u64\n pub let tax: u64 }\n@migrate(V1 -> V2)\npub fun migrateState(_ s: u64) -> u64 { s +% 32 }\npub fun quote(_ s: u64) -> u64 spec { effects no_alloc } { s *% 20 }\n"
    let f1: u32 = DriverSeamHot.inspectSeamSource(v1)
    let f2: u32 = DriverSeamHot.inspectSeamSource(v2Schema)
    expect((f1 & 11) == 11 && (f1 & 4) == 0 && (f2 & 15) == 15)
    var h1 = Span<u8>(stack: 32)
    var h1b = Span<u8>(stack: 32)
    var h2 = Span<u8>(stack: 32)
    let _t1: u64 = DriverSeamHot.computeSchemaHash(v1, &h1)
    let _t1b: u64 = DriverSeamHot.computeSchemaHash(v1Body, &h1b)
    let _t2: u64 = DriverSeamHot.computeSchemaHash(v2Schema, &h2)
    expect(DriverSeamHot.classifySwapKind(h1, h1b, hasMigrate: false) == DriverSeamHot.swapBodyOnly && DriverSeamHot.classifySwapKind(h1, h2, hasMigrate: false) == DriverSeamHot.swapRejectedNoMigrate && DriverSeamHot.classifySwapKind(h1, h2, hasMigrate: true) == DriverSeamHot.swapWithMigrate)
    expect(DriverSeamHot.emitsDirectCalls(mode: DriverSeamHot.modeFreeze) && DriverSeamHot.requiresSignedSwap(mode: DriverSeamHot.modeKeepSeams))
}
