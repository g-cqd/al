/// Regression Suite — `t773` High-Arity CLI Positional Arguments (`4,096`-File Capacity, Zero 126-File Truncation).
///
/// Proves:
/// 1. `DriverDiscover.prepareCleanArgv` preserves all `200` and `1,200` positional file arguments cleanly
///    (fixing the 128-slot `cleanArgv` truncation bug that silently capped `al lint`/`al check` at `126` files);
/// 2. `--sandbox=...` flags are stripped even past `argc > 1000`;
/// 3. Passing `>= cleanArgv.count` arguments fails closed (`sbCfg[2] == 2`) instead of silently dropping files;
/// 4. `DriverCliAux.parseCliArgs` scans past `126` and `1,024` args cleanly.
mod compiler.tests.t_cli_many_args

use compiler.driver.al_cli_aux
use compiler.driver.al_discover
use compiler.driver.al_fs

test "prepareCleanArgv preserves 200 and 1200 positional args without truncation and strips --sandbox" {
    var in200 = Span<u64>.allocate(count: 205)
    var out200 = Span<u64>.allocate(count: 4160)
    defer { in200.deallocate() }
    defer { out200.deallocate() }
    in200[0] = "al" as u64
    in200[1] = "lint" as u64
    for i in 0..200 { in200[2 +% i] = "std/core/result.al" as u64 }
    var sb = Span<u32>(stack: 4)
    let c200: i32 = DriverDiscover.prepareCleanArgv(argc: 202, in200.ptr, &out200, &sb)
    expect(sb[2] == 0 && c200 == 202)
    expect(DriverFS.strEquals(out200[201] as Str, "std/core/result.al"))

    // 1,200 positional files + 1 `--sandbox=off` flag -> 1,202 clean args (verifies > 1000 wide path!)
    var in1200 = Span<u64>.allocate(count: 1210)
    defer { in1200.deallocate() }
    in1200[0] = "al" as u64
    in1200[1] = "lint" as u64
    in1200[2] = "--sandbox=off" as u64
    for i in 0..1200 { in1200[3 +% i] = "std/core/result.al" as u64 }
    let c1200: i32 = DriverDiscover.prepareCleanArgv(argc: 1203, in1200.ptr, &out200, &sb)
    expect(sb[2] == 0 && sb[0] == 0 && c1200 == 1202)
    expect(DriverFS.strEquals(out200[1201] as Str, "std/core/result.al"))

    // Overflow (> capacity) fails closed with sb[2] == 2 instead of silently truncating!
    var tinyOut = Span<u64>(stack: 16)
    let cOver: i32 = DriverDiscover.prepareCleanArgv(argc: 20, in200.ptr, &tinyOut, &sb)
    expect(cOver == 0 && sb[2] == 2)
}

test "parseCliArgs handles > 1200 positional args cleanly and extracts trailing flags" {
    var argv = Span<u64>.allocate(count: 1210)
    defer { argv.deallocate() }
    argv[0] = "al" as u64
    argv[1] = "check" as u64
    for i in 0..1200 { argv[2 +% i] = "std/core/result.al" as u64 }
    argv[1202] = "-O3" as u64
    var parsed = Span<u64>(stack: 8)
    DriverCliAux.parseCliArgs(argc: 1203, argv.ptr, modeCode: 2, &parsed)
    expect((parsed[1] & 7) == 3)
    expect(DriverFS.strEquals(parsed[4] as Str, "std/core/result.al"))
}
