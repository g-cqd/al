/// Regression test suite for Wave 51 CLI build extensions (`t841`):
/// - `--fast --target wasm32` zero-LLVM compilation & `preloadModeFor` suppression
/// - `--target wasm32-component` internal export stripping + Component Model wrapping
/// - `--embed-manifest` 352-byte `ALSM` `SafetyManifest` encode/verify/sidecar/trailer (native & `.wasm` custom section)
/// - `--timings` & `--deep` CLI flag parsing
mod compiler.tests.t_build_wasm_comp_manifest_timings

use compiler.driver.al_build_ext
use compiler.driver.al_cli_aux
use compiler.driver.al_fs
use compiler.emit.wit_component
use compiler.pkg.alcert_bundle
use compiler.tpde.driver

test "Wave 51 CLI flags: --embed-manifest, --timings, --deep, and --target wasm32-component" {
    expect(DriverBuildExt.isExtFlag("--embed-manifest"))
    expect(DriverBuildExt.isExtFlag("--timings"))
    expect(DriverBuildExt.isExtFlag("--deep"))
    expect(DriverCliAux.isFlag("--embed-manifest") && DriverCliAux.isFlag("--timings") && DriverCliAux.isFlag("--deep"))
    expect(DriverBuildExt.isWasmComponentTarget("wasm32-component"))
    expect(DriverBuildExt.isAnyWasmTarget("wasm32") && DriverBuildExt.isAnyWasmTarget("wasm32-component"))
    expect(DriverCliAux.parseTargetFlag("wasm32-component", curFlags: 2) == 66)
    expect(DriverBuildExt.applyTargetExtFlag("wasm32-component", curExt: 0) == 1)
    expect(DriverBuildExt.applyTargetExtFlag("wasm32", curExt: 0) == 0)
    expect(DriverBuildExt.preloadModeFor(modeCode: 7, optFlags: 262_144 | 64) == 0)
    expect(DriverBuildExt.preloadModeFor(modeCode: 6, optFlags: 262_144 | 64) == 0)
    expect(DriverBuildExt.preloadModeFor(modeCode: 7, optFlags: 64) == 7)
}

test "Wave 51: TPDE wasm32 -> Component Model wrapping + 352 B ALSM SafetyManifest embedding" {
    let src: Span<u8> = b"proven mod w51_test\npub fun addPair(_ a: i64, _ b: i64) -> i64 { a +% b }\npub fun fib(_ n: i64) -> i64 { if n <= 1 { n } else { fib(n -% 1) +% fib(n -% 2) } }\n"
    var core = Span<u8>(stack: 4096)
    let cLen: usize = DriverTpde.compileModuleToWasm(src, &core)
    expect(cLen > 60 && core[0] == 0x00 && core[1] == 0x61 && core[2] == 0x73 && core[3] == 0x6D && core[4] == 0x01)

    let tmpWasm: Str = "/tmp/al_t841_embed_test.wasm"
    let tmpCert: Str = "/tmp/al_t841_embed_test.wasm.alcert"
    expect(DriverFS.writeFile(tmpWasm, core, byteCount: cLen))

    var fileMeta = Span<u32>.allocate(count: 32_800)
    defer { fileMeta.deallocate() }
    fileMeta[32_794] = 0x1000
    fileMeta[32_795] = DriverBuildExt.flagEmbedManifest()
    fileMeta[32_796] = 3
    let mRc: i32 = DriverBuildExt.maybeEmbedSafetyManifest(tmpWasm, optFlags: 262_144 | 64, fileMeta)
    expect(mRc == 0)

    var certBuf = Span<u8>(stack: 512)
    let certLen: usize = DriverFS.readFileInto(tmpCert, &certBuf, at: 0)
    expect(certLen == 352)
    var zeroPk = Span<u8>(stack: 32)
    let reqPolicy: u32 = AlCertBundle.flagZeroUnsafe | AlCertBundle.flagTpdeCert
    expect(AlCertBundle.verifyEmbeddedManifest(certBuf[0..352], requiredPolicyFlags: reqPolicy, requireSigned: false, zeroPk) == AlCertBundle.ok())

    // Verify the custom section trailer appended to the .wasm ends with the exact 352 B ALSM manifest!
    var wasmWithTrailer = Span<u8>(stack: 8192)
    let wLen: usize = DriverFS.readFileInto(tmpWasm, &wasmWithTrailer, at: 0)
    expect(wLen == cLen +% 360)
    expect(wasmWithTrailer[cLen] == 0x00 && wasmWithTrailer[cLen +% 1] == 0xE5 && wasmWithTrailer[cLen +% 2] == 0x02)
    expect(wasmWithTrailer[cLen +% 4] == 0x41 && wasmWithTrailer[cLen +% 5] == 0x4C && wasmWithTrailer[cLen +% 6] == 0x53 && wasmWithTrailer[cLen +% 7] == 0x4D)
    expect(AlCertBundle.verifyEmbeddedManifest(wasmWithTrailer[(wLen -% 352)..wLen], requiredPolicyFlags: reqPolicy, requireSigned: false, zeroPk) == AlCertBundle.ok())

    // Verify component wrapping on the core .wasm!
    var comp = Span<u8>(stack: 8192)
    let compLen: usize = WitComponentEmit.wrapCoreWasmAsComponent(core[0..cLen], &comp)
    expect(compLen > cLen && comp[0] == 0x00 && comp[4] == 0x0D && comp[6] == 0x01)
}
