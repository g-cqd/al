/// E2E Regression Suite — Unified `al build --emit=llvm|c|obj|bc`, `al verify --cert=ct|llvm|asm`,
/// and `al build --freeze` / `--keep-seams` CLI Plumbing (`t844`).
mod al.compiler.tests.t_unified_build_verify_cli

use compiler.driver.al_build_ext
use compiler.driver.al_cli_aux
use compiler.driver.al_fs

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
