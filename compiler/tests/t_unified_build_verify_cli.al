/// E2E Regression Suite — Unified `al build --emit=llvm|c|obj|bc`, `al verify --cert=ct|llvm|asm`,
/// and `al build --freeze` / `--keep-seams` CLI Plumbing (`t844`).
mod al.compiler.tests.t_unified_build_verify_cli

use compiler.driver.al_build_ext
use compiler.driver.al_cli_aux
use compiler.driver.al_fs
use compiler.driver.al_tools
use compiler.emit.bindgen_emit
use compiler.emit.bindgen_lex

test "DriverBuildExt resolves --emit=llvm|c|obj|bc and fails closed on invalid values" {
    expect(DriverBuildExt.isEmitEqFlag("--emit=llvm") && DriverBuildExt.isEmitEqFlag("--emit=c"))
    expect(DriverBuildExt.isEmitEqFlag("--emit=obj") && DriverBuildExt.isEmitEqFlag("--emit=bc"))
    expect(!DriverBuildExt.isEmitEqFlag("--emit=bogus"))
    expect(DriverBuildExt.isExtValueFlag("--emit") && DriverBuildExt.isExtValueFlag("--cert"))
    expect(DriverBuildExt.isExtFlag("--freeze") && DriverBuildExt.isExtFlag("--keep-seams"))
    expect(DriverBuildExt.parseEmitValue("llvm") == 4)
    expect(DriverBuildExt.parseEmitValue("c") == 5)
    expect(DriverBuildExt.parseEmitValue("obj") == 6)
    expect(DriverBuildExt.parseEmitValue("bc") == 106)
    expect(DriverBuildExt.parseEmitValue("nope") == 99)

    var av = Span<u64>(stack: 6)
    av[0] = "al" as u64
    av[1] = "build" as u64
    av[2] = "--emit=llvm" as u64
    av[3] = "app.al" as u64
    expect(DriverBuildExt.resolveBuildEmitMode(argc: 4, av.ptr, baseMode: 7) == 4)
    av[2] = "--emit=c" as u64
    expect(DriverBuildExt.resolveBuildEmitMode(argc: 4, av.ptr, baseMode: 7) == 5)
    av[2] = "--emit=obj" as u64
    expect(DriverBuildExt.resolveBuildEmitMode(argc: 4, av.ptr, baseMode: 7) == 6)
    av[2] = "--emit=bc" as u64
    expect(DriverBuildExt.resolveBuildEmitMode(argc: 4, av.ptr, baseMode: 7) == 106)
    av[2] = "--emit=bad" as u64
    expect(DriverBuildExt.resolveBuildEmitMode(argc: 4, av.ptr, baseMode: 7) == 99)

    // Two-arg `--emit <val>` form works identically
    av[2] = "--emit" as u64
    av[3] = "bc" as u64
    av[4] = "app.al" as u64
    expect(DriverBuildExt.resolveBuildEmitMode(argc: 5, av.ptr, baseMode: 7) == 106)
    // Non-build mode ignores --emit
    expect(DriverBuildExt.resolveBuildEmitMode(argc: 5, av.ptr, baseMode: 2) == 2)
}

test "DriverBuildExt parses --cert=ct|llvm|asm and mutually-exclusive --freeze/--keep-seams bits" {
    expect(DriverBuildExt.parseCertValue("ct") == 1)
    expect(DriverBuildExt.parseCertValue("llvm") == 2)
    expect(DriverBuildExt.parseCertValue("asm") == 3)
    expect(DriverBuildExt.parseCertValue("bad") == 99)
    expect(DriverFS.strEquals(DriverBuildExt.certVerbForKind(1), "cert-ct"))
    expect(DriverFS.strEquals(DriverBuildExt.certVerbForKind(2), "cert-llvm"))
    expect(DriverFS.strEquals(DriverBuildExt.certVerbForKind(3), "cert-asm"))
    expect(DriverBuildExt.certArgSkip("--cert=ct") == 1 && DriverBuildExt.certArgSkip("--cert") == 2 && DriverBuildExt.certArgSkip("a.o") == 0)

    var av = Span<u64>(stack: 6)
    av[0] = "al" as u64
    av[1] = "verify" as u64
    av[2] = "--cert=ct" as u64
    av[3] = "foo.o" as u64
    expect(DriverBuildExt.parseVerifyCertKind(argc: 4, av.ptr) == 1)
    av[2] = "--cert=llvm" as u64
    expect(DriverBuildExt.parseVerifyCertKind(argc: 4, av.ptr) == 2)
    av[2] = "--cert=asm" as u64
    expect(DriverBuildExt.parseVerifyCertKind(argc: 4, av.ptr) == 3)
    av[2] = "--cert=bad" as u64
    expect(DriverBuildExt.parseVerifyCertKind(argc: 4, av.ptr) == 99)
    av[2] = "app.al" as u64
    expect(DriverBuildExt.parseVerifyCertKind(argc: 3, av.ptr) == 0)

    // --freeze / --keep-seams toggle cleanly in extFlags and pass through DriverCliAux.parseCliArgs
    let extF: u64 = DriverBuildExt.parseExtFlag("--freeze", curExt: 0)
    expect((extF & (DriverBuildExt.flagFreeze() as u64)) != 0 && (extF & (DriverBuildExt.flagKeepSeams() as u64)) == 0)
    let extK: u64 = DriverBuildExt.parseExtFlag("--keep-seams", curExt: extF)
    expect((extK & (DriverBuildExt.flagKeepSeams() as u64)) != 0 && (extK & (DriverBuildExt.flagFreeze() as u64)) == 0)

    var bv = Span<u64>(stack: 8)
    bv[0] = "al" as u64
    bv[1] = "build" as u64
    bv[2] = "--emit=bc" as u64
    bv[3] = "--keep-seams" as u64
    bv[4] = "-o" as u64
    bv[5] = "out.bc" as u64
    bv[6] = "app.al" as u64
    var parsed = Span<u64>(stack: 8)
    DriverCliAux.parseCliArgs(argc: 7, bv.ptr, modeCode: 6, &parsed)
    expect(((parsed[1] as u32) & 0x0800_0000) != 0)
    expect((parsed[7] & (DriverBuildExt.flagKeepSeams() as u64)) != 0)
    expect(DriverFS.strEquals(parsed[4] as Str, "app.al"))
    expect(DriverFS.strEquals(parsed[2] as Str, "out.bc"))
}

test "BSOTA-35 zero-retrocompat purge retires legacy flat CLI verbs & 6 short target aliases + fixes ATT-04 Swift linear struct" {
    // Retired flat top-level CLI verbs must return 0 (unknown mode)
    expect(DriverCliAux.parseMode("emit-llvm") == 0 && DriverCliAux.parseMode("emit-c") == 0)
    expect(DriverCliAux.parseMode("build-obj") == 0 && DriverCliAux.parseMode("jit") == 0)
    expect(DriverCliAux.parseMode("sarif") == 0 && DriverCliAux.parseMode("style") == 0)
    expect(DriverCliAux.parseMode("deadcode") == 0 && DriverCliAux.parseMode("clones") == 0 && DriverCliAux.parseMode("leaks") == 0)
    expect(DriverCliAux.parseMode("search") == 0 && DriverCliAux.parseMode("expand") == 0)
    // Canonical modes remain active
    expect(DriverCliAux.parseMode("build") == 7 && DriverCliAux.parseMode("verify") == 3 && DriverCliAux.parseMode("test") == 8)
    expect(DriverCliTools.parseInspectPipelineMode("deadcode") == 19 && DriverCliTools.parseInspectPipelineMode("expand") == 16)

    // 6 cryptic short target aliases are retired; canonical target names encode cleanly
    expect(DriverCliAux.parseTargetFlag("x64", curFlags: 2) == 2 && DriverCliAux.parseTargetFlag("x64-avx512", curFlags: 2) == 2)
    expect(DriverCliAux.parseTargetFlag("aarch64", curFlags: 2) == 2 && DriverCliAux.parseTargetFlag("air64", curFlags: 2) == 2)
    expect(DriverCliAux.parseTargetFlag("wasm", curFlags: 2) == 2 && DriverCliAux.parseTargetFlag("wasm-component", curFlags: 2) == 2)
    expect(DriverCliAux.parseTargetFlag("x86_64", curFlags: 2) == 34 && DriverCliAux.parseTargetFlag("wasm32", curFlags: 2) == 66)
    expect(DriverCliAux.parseTargetFlag("metal-air", curFlags: 2) == 98 && (DriverCliAux.parseTargetFlag("arm64", curFlags: 2) & 0xC000_0000) == 0xC000_0000)

    // ATT-04: Swift 6 linear struct wrapper emits top-level AlC_<Name> alias, wraps return values, and consumes params
    let linSrc: Span<u8> = b"proven mod lease_mod\npub linear struct Lease: Releasable {\n    pub let handle: u64\n    pub consuming fun release() {}\n}\n@export(\"C\")\npub fun makeLease(_ id: u64) -> Lease { Lease(handle: id) }\n@export(\"C\")\npub fun dropLease(_ l: Lease) -> u64 { l.handle }\n"
    var sw = Span<u8>(stack: 8192)
    var swPos = Span<usize>(stack: 1)
    expect(BindgenEmit.emitSwiftBridge(linSrc, &sw, &swPos) == 2)
    expect(BindgenLex.containsBytes(sw, len: swPos[0], b"public typealias AlC_Lease = Lease"))
    expect(BindgenLex.containsBytes(sw, len: swPos[0], b"public var raw: AlC_Lease"))
    expect(BindgenLex.containsBytes(sw, len: swPos[0], b"return Lease(raw: _alRes)"))
    expect(BindgenLex.containsBytes(sw, len: swPos[0], b"_ l: consuming Lease"))
    expect(BindgenLex.containsBytes(sw, len: swPos[0], b"dropLease(l.intoRaw())"))
}
