/// Regression Suite for Wave 48 `t827`: `@export("wit")`, `al bindgen --wit|--js`,
/// Native Zero-Dep WebAssembly Component Model Binary Wrapper (`\0asm\x0d\0\x01\0`),
/// and Bidirectional WASI Preview 2 `import wit` Guest Bindings (`BSOTA-22` & `BSOTA-28`).
proven mod compiler.tests.t_wit_component_abi

use compiler.emit.bindgen_emit
use compiler.emit.bindgen_lex
use compiler.emit.wit_component
use compiler.tpde.wasm32

/// Helper building a real Core WebAssembly 1.0 `.wasm` binary via `TpdeWasm32Enc` and wrapping it as a Component.
pub struct WitCompTestHelper {
    pub static fun buildSampleComponent(outComp: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var ir = Span<u64>(stack: 16)
        // Fn 0 `addPair(a, b) -> i64`: `a + b`
        ir[0] = 5 | (5 << 8) | (1 << 16) | (0x8000 << 32) | (0x8001 << 48)
        ir[2] = 31 | (5 << 8) | (1 << 32)
        // Fn 1 `mulTriple(a, b, c) -> i64`: `a * b * c`
        ir[4] = 7 | (5 << 8) | (1 << 16) | (0x8000 << 32) | (0x8001 << 48)
        ir[6] = 7 | (5 << 8) | (2 << 16) | (1 << 32) | (0x8002 << 48)
        ir[8] = 31 | (5 << 8) | (2 << 32)
        var meta = Span<u32>(stack: 12)
        meta[0] = 0
        meta[1] = 2
        meta[2] = 2
        meta[3] = 1
        meta[4] = 0
        meta[5] = 7
        meta[6] = 4
        meta[7] = 3
        meta[8] = 3
        meta[9] = 1
        meta[10] = 7
        meta[11] = 9
        var core = Span<u8>(stack: 1024)
        let coreLen: usize = TpdeWasm32Enc.emitModule(ir, meta, fnCount: 2, b"addPairmulTriple", &core)
        if coreLen == 0 { return 0 }
        WitComponentEmit.wrapCoreWasmAsComponent(core[0..coreLen], &outComp)
    }
}

suite "t_wit_component_abi — WIT IDL, Zero-BigInt JS ESM, WASI P2 & Native Component Model Binary" {
    test "emitWitPackage generates kebab-case WIT with record, enum, resource, list<u8> & result<T, E>" {
        let src: Span<u8> = b"proven mod edge.codec\n\npub enum CodecErr: u8 {\n    case invalidFrame = 1\n    case truncatedInput = 2\n}\n\npub struct FrameMeta {\n    pub let streamId: u32\n    pub let payloadLen: usize\n}\n\npub linear struct DecoderHandle {\n    pub let rawFd: u64\n}\n\n@export(\"wit\")\npub fun decodeFrame(_ inputBytes: Span<u8>, _ meta: FrameMeta) -> u64 throws(CodecErr) { 0 }\n"
        var wit = Span<u8>(stack: 4096)
        var pos = Span<usize>(stack: 1)
        let n: u32 = BindgenEmit.emitWitPackage(src, &wit, &pos)
        expect(n == 1)
        expect(BindgenLex.containsBytes(wit, len: pos[0], b"package al:edge-codec@0.1.0;"))
        expect(BindgenLex.containsBytes(wit, len: pos[0], b"enum codec-err {"))
        expect(BindgenLex.containsBytes(wit, len: pos[0], b"invalid-frame"))
        expect(BindgenLex.containsBytes(wit, len: pos[0], b"truncated-input"))
        expect(BindgenLex.containsBytes(wit, len: pos[0], b"record frame-meta {"))
        expect(BindgenLex.containsBytes(wit, len: pos[0], b"stream-id: u32"))
        expect(BindgenLex.containsBytes(wit, len: pos[0], b"payload-len: u32"))
        expect(BindgenLex.containsBytes(wit, len: pos[0], b"resource decoder-handle {"))
        expect(BindgenLex.containsBytes(wit, len: pos[0], b"decode-frame: func(input-bytes: list<u8>, meta: frame-meta) -> result<u64, codec-err>;"))
        expect(BindgenLex.containsBytes(wit, len: pos[0], b"world edge-codec {"))
    }

    test "emitJsGlue emits zero-BigInt ES module wrapper and emitWasiP2Bindings covers WASI Preview 2" {
        let src: Span<u8> = b"proven mod game.sudoku\n@export(\"al_solve_board\")\npub fun solveBoard(_ cells: Span<u8>) -> usize { 0 }\n@export(\"wit\")\npub fun stepTick(_ n: u32) -> u32 { n }\n"
        var js = Span<u8>(stack: 4096)
        var jPos = Span<usize>(stack: 1)
        let nj: u32 = BindgenEmit.emitJsGlue(src, &js, &jPos)
        expect(nj == 2)
        expect(BindgenLex.containsBytes(js, len: jPos[0], b"export async function instantiateAlWasm"))
        expect(BindgenLex.containsBytes(js, len: jPos[0], b"al_solve_board(...args)"))
        expect(BindgenLex.containsBytes(js, len: jPos[0], b"stepTick(...args)"))
        expect(!BindgenLex.containsBytes(js, len: jPos[0], b"BigInt("))

        var wasi = Span<u8>(stack: 4096)
        var wPos = Span<usize>(stack: 1)
        expect(WitComponentEmit.emitWasiP2Bindings(b"wasi:io/streams@0.2.0", &wasi, &wPos) == 2)
        expect(BindgenLex.containsBytes(wasi, len: wPos[0], b"@export(\"cabi_realloc\")"))
        expect(BindgenLex.containsBytes(wasi, len: wPos[0], b"wasi_io_streams_blocking_write_and_flush"))
        wPos[0] = 0
        expect(WitComponentEmit.emitWasiP2Bindings(b"wasi:clocks/monotonic-clock@0.2.0", &wasi, &wPos) == 2)
        expect(BindgenLex.containsBytes(wasi, len: wPos[0], b"wasi_clocks_monotonic_now"))
        wPos[0] = 0
        expect(WitComponentEmit.emitWasiP2Bindings(b"wasi:random/random@0.2.0", &wasi, &wPos) == 2)
        expect(BindgenLex.containsBytes(wasi, len: wPos[0], b"wasi_random_get_random_u64"))
    }

    test "wrapCoreWasmAsComponent wraps a real TpdeWasm32 Core .wasm into a Component Model binary" {
        var comp = Span<u8>(stack: 2048)
        let cLen: usize = WitCompTestHelper.buildSampleComponent(&comp)
        expect(cLen > 120 && cLen < 1024)
        // Component Model preamble: `\0asm` + version `0x0d 0x00` + layer `0x01 0x00` + Core Module section `0x01`
        expect(comp[0] == 0x00 && comp[1] == 0x61 && comp[2] == 0x73 && comp[3] == 0x6D)
        expect(comp[4] == 0x0D && comp[5] == 0x00 && comp[6] == 0x01 && comp[7] == 0x00)
        expect(comp[8] == 0x01)
        // Kebab-case lifted export names `add-pair` and `mul-triple` appear in Component Export section
        expect(BindgenLex.containsBytes(comp, len: cLen, b"add-pair"))
        expect(BindgenLex.containsBytes(comp, len: cLen, b"mul-triple"))
        // Fail closed on non-WASM input
        expect(WitComponentEmit.wrapCoreWasmAsComponent(b"not-wasm", &comp) == 0)
    }
}
