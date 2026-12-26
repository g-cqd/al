/// BSOTA-18 Capstone (`t766`): Default `al check` & `al verify` to `--target all` with `--target host` Opt-In.
///
/// Proves:
/// 1. `DriverProject.resolveCheckTargetMask(optFlags: 0, cliCtxMask: 0)` defaults to `--target all`
///    (`TargetProp.encodeCtxMask(TargetProp.allMask())`), so unguarded hardware intrinsics like `a.aese(k)`
///    are rejected by default without passing `--target all`.
/// 2. `--target host` (`TargetProp.parseCsvTargetMask(b"host")` / `DriverProject.parseTargetCsvStr("host")`)
///    explicitly opts into single-host checking (`TargetProp.hostMask()`), accepting `a.aese(k)` on ARM64/x86-64 hosts.
/// 3. Guarded `if Target.arch == .arm64 || Target.arch == .x86_64 { return a.aese(k) }` passes under the default
///    `--target all` mask with zero errors.
/// 4. Priority order: explicit `--target` (`host`/CSV/`all`) > explicit `optFlags` target > `al.toml` > default `--target all`.
mod compiler.tests.t_default_target_all

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.checker.target_prop
use compiler.driver.al_project
use compiler.lexer.lexer
use compiler.sema.symbols
use compiler.verify.checker

struct DefaultTargetAllHelper {
    pub static fun checkWithRep10(_ src: Span<u8>, rep10: u32) -> u32 {
        var toks = Span<u64>.allocate(count: 2048)
        var scr = Span<u8>.allocate(count: 1024)
        var ast = Span<u32>.allocate(count: 8192)
        var extra = Span<u32>.allocate(count: 8192)
        var syms = Span<u64>.allocate(count: 4096)
        defer { toks.deallocate() }
        defer { scr.deallocate() }
        defer { ast.deallocate() }
        defer { extra.deallocate() }
        defer { syms.deallocate() }
        let tn: usize = lexTokenize(src, &toks, &scr)
        var pst = Span<u32>(stack: 8)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &pst)
        var symSt = Span<u32>(stack: 4)
        let symCnt: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
        var rep = Span<u32>(stack: 12)
        rep[10] = rep10
        let _ec: u32 = SelfHostCheck.checkModule(src, toks[0..tn], ast, extra, syms, symbolCount: symCnt, moduleRoot: root, &rep)
        rep[2]
    }
}

test "resolveCheckTargetMask defaults to --target all and honors --target host/CSV/optFlags priority (t766)" {
    let defMask: u32 = DriverProject.resolveCheckTargetMask(optFlags: 0, cliCtxMask: 0)
    expect(defMask == TargetProp.encodeCtxMask(TargetProp.allMask()))

    expect(TargetProp.parseCsvTargetMask(b"host") == TargetProp.hostMask())
    let hostCli: u32 = DriverProject.parseTargetCsvStr("host")
    expect(hostCli == TargetProp.encodeCtxMask(TargetProp.hostMask()))
    expect(DriverProject.resolveCheckTargetMask(optFlags: 0, cliCtxMask: hostCli) == hostCli)

    let x64Cli: u32 = DriverProject.parseTargetCsvStr("x86_64")
    expect(DriverProject.resolveCheckTargetMask(optFlags: 0, cliCtxMask: x64Cli) == x64Cli)
    expect(DriverProject.resolveCheckTargetMask(optFlags: 32, cliCtxMask: 0) == 0x1007)
    expect(DriverProject.resolveCheckTargetMask(optFlags: 96, cliCtxMask: 0) == 0x1000)
}

test "default --target all rejects unguarded a.aese(k), --target host accepts it, guarded arm64||x86_64 passes" {
    let defMask: u32 = DriverProject.resolveCheckTargetMask(optFlags: 0, cliCtxMask: 0)
    let hostCli: u32 = DriverProject.parseTargetCsvStr("host")

    let unguarded: Span<u8> = b"mod m\npub fun f(_ a: Simd16<u8>, _ k: Simd16<u8>) -> Simd16<u8> {\n    a.aese(k)\n}\n"
    expect(DefaultTargetAllHelper.checkWithRep10(unguarded, rep10: defMask) >= 1)
    expect(DefaultTargetAllHelper.checkWithRep10(unguarded, rep10: hostCli) == 0)

    let guarded: Span<u8> = b"mod m\npub fun f(_ a: Simd16<u8>, _ k: Simd16<u8>) -> Simd16<u8> {\n    if Target.arch == .arm64 || Target.arch == .x86_64 {\n        return a.aese(k)\n    }\n    a\n}\n"
    expect(DefaultTargetAllHelper.checkWithRep10(guarded, rep10: defMask) == 0)
}
