/// Unit & Integration Tests — `t745` (`BSOTA-16` Phase 1: Recursive Discovery, `hasTestBlock`, `slice:m/n` & `hash:m/n` Partitioning).
mod al.compiler.tests.t_discover_list

use compiler.driver.al_cli_aux
use compiler.driver.al_discover

test "hasTestBlock detects top-level & nested test/suite blocks and ignores comments & literals" {
    expect(DriverDiscover.hasTestBlock(b"mod a\ntest \"basic\" { expect(1 == 1) }\n"))
    expect(DriverDiscover.hasTestBlock(b"mod a\n  test  \"indented\" { expect(true) }\n"))
    expect(DriverDiscover.hasTestBlock(b"mod a\nsuite \"group\" {\n    test \"inner\" { expect(true) }\n}\n"))
    expect(!DriverDiscover.hasTestBlock(b"mod a\n// test \"line comment\"\npub fun x() -> u32 { 1 }\n"))
    expect(!DriverDiscover.hasTestBlock(b"mod a\n/* outer\n/* inner */\ntest \"nested block comment\"\n*/\n"))
    expect(!DriverDiscover.hasTestBlock(b"mod a\nlet s: Str = \"hello\\ntest \\\"quoted\\\"\"\nlet c: u8 = '\"'\n"))
    expect(!DriverDiscover.hasTestBlock(b"mod a\npub fun testRunner() -> u32 { 0 }\npub fun suiteInit() -> u32 { 0 }\n"))
}

test "slice:m/n contiguous and hash:m/n FNV-1a partitions are disjoint and 100% exhaustive" {
    var sliceCfg = Span<u32>(stack: 4)
    var hashCfg = Span<u32>(stack: 4)
    var seenSlice = Span<u32>(stack: 10)
    var seenHash = Span<u32>(stack: 10)
    let paths: Span<u8> = b"a.alb.alc.ald.ale.alf.alg.alh.ali.alj.al"
    for m in 1..5 {
        let sStr: Str = m == 1 ? "slice:1/4" : (m == 2 ? "slice:2/4" : (m == 3 ? "slice:3/4" : "slice:4/4"))
        let hStr: Str = m == 1 ? "hash:1/4" : (m == 2 ? "hash:2/4" : (m == 3 ? "hash:3/4" : "hash:4/4"))
        expect(DriverDiscover.parsePartition(sStr, &sliceCfg))
        expect(DriverDiscover.parsePartition(hStr, &hashCfg))
        for idx in 0..10 {
            let pSl: Span<u8> = paths[(idx *% 4)..((idx *% 4) +% 4)]
            if DriverDiscover.matchesPartition(idx: idx, total: 10, pSl, sliceCfg) { seenSlice[idx] +%= 1 }
            if DriverDiscover.matchesPartition(idx: idx, total: 10, pSl, hashCfg) { seenHash[idx] +%= 1 }
        }
    }
    for idx in 0..10 {
        expect(seenSlice[idx] == 1 && seenHash[idx] == 1)
    }
    expect(!DriverDiscover.parsePartition("slice:0/4", &sliceCfg))
    expect(!DriverDiscover.parsePartition("slice:5/4", &sliceCfg))
    expect(!DriverDiscover.parsePartition("hash:1/0", &hashCfg))
    expect(!DriverDiscover.parsePartition("bad:1/2", &hashCfg))
}

test "collectAlFiles recursively discovers sorted .al files and targetMaskForOptFlags encodes rep[10]" {
    var pathPool = Span<u8>.allocate(count: 65_536)
    var pathOffs = Span<u32>.allocate(count: 256)
    defer { pathPool.deallocate() }
    defer { pathOffs.deallocate() }
    var meta = Span<u32>(stack: 2)
    DriverDiscover.collectAlFiles("compiler/pkg", &pathPool, &pathOffs, &meta)
    let n = meta[0] as usize
    expect(n >= 5)
    DriverDiscover.sortPaths(pathPool, &pathOffs, count: n)
    expect(DriverDiscover.isDirectory("compiler/pkg"))
    expect(!DriverDiscover.isDirectory("compiler/driver/al_discover.al"))
    expect(DriverCliAux.targetMaskForOptFlags(DriverCliAux.parseTargetFlag("wasm32", curFlags: 2)) == 0x1000)
    expect(DriverCliAux.targetMaskForOptFlags(DriverCliAux.parseTargetFlag("riscv64", curFlags: 2)) == 0x1000)
    expect(DriverCliAux.targetMaskForOptFlags(DriverCliAux.parseTargetFlag("all", curFlags: 2)) == 0x1000)
    expect(DriverCliAux.targetMaskForOptFlags(DriverCliAux.parseTargetFlag("x86_64", curFlags: 2)) == 0x1007)
    expect(DriverCliAux.targetMaskForOptFlags(2) == 0)
}
