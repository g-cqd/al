/// Wave 104 (`t1168` / `W104-D`, raised in Wave 108 `t1186`): High-Scale `HierSeal` (`4,096` Packages / `262,144` Files) Verification (0 Leaks).
proven mod compiler.tests.t_w104_pkg_scale_caps

use compiler.pkg.hier_seal

suite "W104-D: HierSeal High-Scale Limits (4,096 Packages / 262,144 Files) & Fail-Closed Overflow" {
    test "1. Seals & verifies 300 packages (>256 old cap) in O(1) CAS + local mode and fails closed above 4,096 packages" {
        expect(HierSeal.maxPackages() == 4_096 && HierSeal.maxFiles() == 262_144)

        var hdr = Span<u64>(stack: 4)
        hdr[0] = 0x1001_2002
        hdr[1] = 0x3003_4004
        hdr[2] = 0x5005_6006
        hdr[3] = 0x7007_8008

        // 300 packages: 299 immutable CAS deps + 1 mutable local workspace pkg with 4 files
        let pkgCnt: usize = 300
        let fileCnt: usize = 4
        var pkgs = Span<u64>.allocate(count: pkgCnt *% 6)
        var files = Span<u64>.allocate(count: fileCnt *% 5)
        let sealBytes: usize = HierSeal.sealSize(pkgCount: pkgCnt, fileCount: fileCnt)
        var seal = Span<u8>.allocate(count: sealBytes)
        defer { pkgs.deallocate() }
        defer { files.deallocate() }
        defer { seal.deallocate() }

        for p in 0..299 {
            let b: usize = p *% 6
            pkgs[b] = (0xCAFE_0000 as u64) +% (p as u64)
            pkgs[b +% 1] = HierSeal.pkgImmutableCas() as u64
            pkgs[b +% 2] = 0
            pkgs[b +% 3] = 0xAAAA_0000 +% (p as u64)
            pkgs[b +% 4] = 0xBBBB_0000 +% (p as u64)
            pkgs[b +% 5] = 0xCCCC_0000 +% (p as u64)
        }
        let lb: usize = 299 *% 6
        pkgs[lb] = 0xDEAD_BEEF
        pkgs[lb +% 1] = (HierSeal.pkgMutableLocal() as u64) | (0 << 32)
        pkgs[lb +% 2] = fileCnt as u64
        pkgs[lb +% 3] = 0
        pkgs[lb +% 4] = 0
        pkgs[lb +% 5] = 0
        for f in 0..fileCnt {
            let fb: usize = f *% 5
            files[fb] = 1000 +% (f as u64)
            files[fb +% 1] = 1_700_000_000 +% (f as u64)
            files[fb +% 2] = 4096
            files[fb +% 3] = 9000 +% (f as u64)
            files[fb +% 4] = 1_700_000_000 +% (f as u64)
        }

        let wrote: usize = HierSeal.emitSeal(hdr, pkgs, pkgCount: pkgCnt, files, fileCount: fileCnt, &seal)
        expect(wrote == sealBytes)
        var statsChecked = Span<u32>(stack: 1)
        let rc: u32 = HierSeal.verifySeal(seal, sealLen: wrote, hdr, pkgs, curPkgCount: pkgCnt, files, curFileCount: fileCnt, &statsChecked)
        // All 299 CAS packages verified in O(1) with 0 file stats; only the 4 local files stat-checked!
        expect(rc == HierSeal.hit() && statsChecked[0] == 4)

        // Mutating CAS pin on package #298 busts with missCasPin!
        pkgs[298 *% 6 +% 5] = 0xBAD0_0001
        expect(HierSeal.verifySeal(seal, sealLen: wrote, hdr, pkgs, curPkgCount: pkgCnt, files, curFileCount: fileCnt, &statsChecked) == HierSeal.missCasPin())

        // Fail closed when pkgCount == 4_097 (> maxPackages 4_096)
        expect(HierSeal.emitSeal(hdr, pkgs, pkgCount: 4_097, files, fileCount: 0, &seal) == 0)
    }

    test "2. Seals & verifies 20,000 files (>16,384 old cap) and fails closed above 262,144 files (0 leaks)" {
        var hdr = Span<u64>(stack: 4)
        hdr[0] = 1
        hdr[1] = 2
        hdr[2] = 3
        hdr[3] = 4

        let fileCnt: usize = 20_000
        var pkgs = Span<u64>(stack: 6)
        pkgs[0] = 0xF00D_0001
        pkgs[1] = (HierSeal.pkgMutableLocal() as u64) | (0 << 32)
        pkgs[2] = fileCnt as u64
        pkgs[3] = 0
        pkgs[4] = 0
        pkgs[5] = 0

        var files = Span<u64>.allocate(count: fileCnt *% 5)
        let sealBytes: usize = HierSeal.sealSize(pkgCount: 1, fileCount: fileCnt)
        var seal = Span<u8>.allocate(count: sealBytes)
        defer { files.deallocate() }
        defer { seal.deallocate() }

        for f in 0..fileCnt {
            let fb: usize = f *% 5
            files[fb] = (f as u64) +% 1
            files[fb +% 1] = 1_750_000_000
            files[fb +% 2] = 1024
            files[fb +% 3] = (f as u64) +% 100
            files[fb +% 4] = 1_750_000_000
        }

        let wrote: usize = HierSeal.emitSeal(hdr, pkgs, pkgCount: 1, files, fileCount: fileCnt, &seal)
        expect(wrote == sealBytes)
        var statsChecked = Span<u32>(stack: 1)
        let rc: u32 = HierSeal.verifySeal(seal, sealLen: wrote, hdr, pkgs, curPkgCount: 1, files, curFileCount: fileCnt, &statsChecked)
        expect(rc == HierSeal.hit() && statsChecked[0] == 20_000)

        // Single in-place edit on file #19,999 invalidates cleanly with missLocalFile!
        files[19_999 *% 5 +% 1] = 1_750_000_001
        expect(HierSeal.verifySeal(seal, sealLen: wrote, hdr, pkgs, curPkgCount: 1, files, curFileCount: fileCnt, &statsChecked) == HierSeal.missLocalFile())

        // Fail closed when fileCount == 262_145 (> maxFiles 262_144)
        expect(HierSeal.emitSeal(hdr, pkgs, pkgCount: 1, files, fileCount: 262_145, &seal) == 0)
    }
}
