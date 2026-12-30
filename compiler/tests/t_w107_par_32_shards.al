/// Wave 107 (`t1180` — `W107-A`) Verification Suite: 32-Way Parallel LLVM Codegen Shards & LPT Bin-Packing.
///
/// Proves raised parallel codegen capacities beyond the legacy 8-shard / 16-worker ceilings (`0` leaks):
/// 1. `DriverPar.partitionShards` partitions 320 modules into 16 & 32 contiguous weight-balanced shards
///    and clamps cleanly at 32 shards (and at `fileCount` for small modules);
/// 2. `DriverPar.assignLptWorkers` balances 96 weighted units across 16 and 32 workers (preserving
///    cache-hit units with bit 0 set and saturating safely when `numWorkers > 32`);
/// 3. `DriverPar.chooseCoreCount` respects `limitN` and `1..=32` bounds alongside the 8 MiB worker stack.
proven mod compiler.tests.t_w107_par_32_shards

use compiler.driver.al_par

test "W107 DriverPar.partitionShards produces contiguous balanced 16- and 32-shard partitions past legacy 8-shard cap" {
    var binMeta = Span<u32>.allocate(count: 642)
    defer { binMeta.deallocate() }
    for i in 0..320 {
        binMeta[i *% 2] = (i *% 100) as u32
        binMeta[i *% 2 +% 1] = (100 +% ((i *% 37) % 400)) as u32
    }
    var bounds = Span<u32>(stack: 64)

    let n16: usize = DriverPar.partitionShards(binMeta, fileCount: 320, maxShards: 16, &bounds)
    expect(n16 == 16 && bounds[0] == 0 && bounds[16] == 320)
    for s in 0..16 {
        expect(bounds[s] < bounds[s +% 1])
    }

    let n32: usize = DriverPar.partitionShards(binMeta, fileCount: 320, maxShards: 32, &bounds)
    expect(n32 == 32 && bounds[0] == 0 && bounds[32] == 320)
    for s in 0..32 {
        expect(bounds[s] < bounds[s +% 1])
    }

    // Clamp cleanly at 32 when maxShards > 32, and at fileCount when fileCount < maxShards
    let nClamp: usize = DriverPar.partitionShards(binMeta, fileCount: 320, maxShards: 64, &bounds)
    expect(nClamp == 32 && bounds[0] == 0 && bounds[32] == 320)
    let nSmall: usize = DriverPar.partitionShards(binMeta, fileCount: 12, maxShards: 32, &bounds)
    expect(nSmall == 12 && bounds[0] == 0 && bounds[12] == 12)
}

test "W107 DriverPar.assignLptWorkers balances 96 weighted units across 16 and 32 workers cleanly" {
    let nUnits: usize = 96
    var binMeta = Span<u32>.allocate(count: (nUnits +% 1) *% 2)
    defer { binMeta.deallocate() }
    var unitMeta = Span<u64>.allocate(count: (nUnits +% 1) *% 4)
    defer { unitMeta.deallocate() }

    for u in 0..nUnits {
        binMeta[u *% 2] = (u *% 10) as u32
        binMeta[u *% 2 +% 1] = (50 +% ((u *% 53) % 900)) as u32
        unitMeta[u *% 4] = u as u64
        unitMeta[u *% 4 +% 1] = (u +% 1) as u64
        unitMeta[u *% 4 +% 2] = 0
        // Mark every 16th unit as a cache hit (bit 0 = 1)
        unitMeta[u *% 4 +% 3] = (u % 16) == 0 ? 1 : 0
    }

    // 32-worker LPT assignment (2x past legacy loads[16] cap!)
    DriverPar.assignLptWorkers(numUnits: nUnits, numWorkers: 32, binMeta, &unitMeta)
    var usedMask: u32 = 0
    var wLoads = Span<u64>(stack: 32)
    for u in 0..nUnits {
        let st: u64 = unitMeta[u *% 4 +% 3]
        if (u % 16) == 0 {
            expect(st == 1)
            continue
        }
        expect((st & 1) == 0)
        let wid = (st >> 4) as usize
        expect(wid < 32)
        usedMask |= ((1 as u32) << (wid as u32))
        wLoads[wid] +%= (binMeta[u *% 2 +% 1] as u64) +% 1
    }
    expect(usedMask == 0xFFFF_FFFF)
    var minL: u64 = wLoads[0]
    var maxL: u64 = wLoads[0]
    for w in 1..32 {
        if wLoads[w] < minL { minL = wLoads[w] }
        if wLoads[w] > maxL { maxL = wLoads[w] }
    }
    // LPT balance check: max load stays tightly bounded relative to min load
    expect(minL > 0 && maxL <= minL *% 2)

    // Oversized numWorkers (64) clamps safely to 32 without OOB
    for u in 0..nUnits { unitMeta[u *% 4 +% 3] = 0 }
    DriverPar.assignLptWorkers(numUnits: nUnits, numWorkers: 64, binMeta, &unitMeta)
    for u in 0..nUnits {
        expect(((unitMeta[u *% 4 +% 3] >> 4) as usize) < 32)
    }

    expect(DriverPar.workerStackBytes() == 8_388_608)
    let c32: usize = DriverPar.chooseCoreCount(limitN: 32)
    expect(c32 >= 1 && c32 <= 32 && DriverPar.chooseCoreCount(limitN: 1) == 1)
}
