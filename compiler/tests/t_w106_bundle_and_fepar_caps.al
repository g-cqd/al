/// Wave 106 (`t1178` / `W106-D`): High-Capacity `DriverBundle` (`64 KiB` TOML / `16 KiB` Plist / `32` Helpers) & `DriverFePar` (`64`-Worker Reduction) Tests.
mod compiler.tests.t_w106_bundle_and_fepar_caps

use compiler.driver.al_bundle
use compiler.driver.al_fe_par
use compiler.driver.al_fs
use compiler.emit.bindgen_lex
use compiler.emit.synth_core

suite "W106-D: High-Capacity DriverBundle (64 KiB TOML / 16 KiB Plist) & DriverFePar (64 Workers, 0 Leaks)" {
    test "1. DriverBundle parses >24 KiB al.toml with 20 helpers & generates XML-escaped Info.plist cleanly" {
        // Construct >24 KiB al.toml (exceeded old 8 KiB / 16 KiB caps!) with 20 helpers (>8 old cap)
        var toml = Span<u8>.allocate(count: 32_768)
        defer { toml.deallocate() }
        var pos = Span<usize>(stack: 1)
        SynthCore.pushBytes(b"[package]\nname = \"enterprise_app\"\n", &toml, &pos)
        for _ in 0..380 {
            SynthCore.pushBytes(b"# enterprise bundle comment padding line 0123456789abcdef0123456789\n", &toml, &pos)
        }
        SynthCore.pushBytes(b"[bundle.macos]\nbundle_id = \"studio.aemi.enterprise.control\"\ndisplay_name = \"Aemi & Control <2.0>\"\nversion = \"2.5.0\"\nmin_macos = \"15.0\"\nentitlements = \"packaging/enterprise.entitlements\"\nhelpers = [", &toml, &pos)
        for h in 0..20 {
            if h > 0 { SynthCore.pushBytes(b", ", &toml, &pos) }
            SynthCore.pushBytes(b"\"build/helper_", &toml, &pos)
            SynthCore.pushUsize(h, &toml, &pos)
            SynthCore.pushByte('"', &toml, &pos)
        }
        SynthCore.pushBytes(b"]\n", &toml, &pos)
        expect(pos[0] > 24_000)

        var bid = Span<u8>(stack: 1024)
        var disp = Span<u8>(stack: 1024)
        var ver = Span<u8>(stack: 128)
        var minOs = Span<u8>(stack: 128)
        var helpers = Span<u8>.allocate(count: 8192)
        defer { helpers.deallocate() }
        expect(DriverBundle.readMacosKey(toml[0..pos[0]], "bundle_id", &bid) == 30 && DriverFS.strEquals(bid.ptr, "studio.aemi.enterprise.control"))
        expect(DriverBundle.readMacosKey(toml[0..pos[0]], "display_name", &disp) == 20 && DriverFS.strEquals(disp.ptr, "Aemi & Control <2.0>"))
        expect(DriverBundle.readMacosKey(toml[0..pos[0]], "version", &ver) == 5 && DriverBundle.readMacosKey(toml[0..pos[0]], "min_macos", &minOs) == 4)
        expect(DriverBundle.readMacosArray(toml[0..pos[0]], "helpers", &helpers, maxItems: 32) == 20)
        expect(DriverFS.strEquals(((helpers.ptr as *u8) + (19 *% 256)) as Str, "build/helper_19"))

        // Format Info.plist into 16 KiB buffer and verify XML escaping (`&amp;`, `&lt;`, `&gt;`)
        var plist = Span<u8>.allocate(count: 16_384)
        defer { plist.deallocate() }
        let pLen: usize = DriverBundle.formatAppPlist("EnterpriseApp", disp.ptr, bid.ptr, ver.ptr, minOs.ptr, &plist)
        expect(pLen > 300)
        expect(BindgenLex.containsBytes(plist, len: pLen, b"<key>CFBundleDisplayName</key><string>Aemi &amp; Control &lt;2.0&gt;</string>"))
        expect(BindgenLex.containsBytes(plist, len: pLen, b"<key>CFBundleIdentifier</key><string>studio.aemi.enterprise.control</string>"))
        expect(BindgenLex.containsBytes(plist, len: pLen, b"<key>LSMinimumSystemVersion</key><string>15.0</string>"))
    }

    test "2. DriverFePar scales cleanly to 32/64 workers and deterministically reduces 64-worker stats with 0 overflow" {
        expect(DriverFePar.maxWorkers() == 64)
        expect(DriverFePar.chooseWorkersForCores(itemCount: 4, cores: 64) == 1)
        expect(DriverFePar.chooseWorkersForCores(itemCount: 24, cores: 32) == 24)
        expect(DriverFePar.chooseWorkersForCores(itemCount: 128, cores: 32) == 32)
        expect(DriverFePar.chooseWorkersForCores(itemCount: 512, cores: 64) == 64)
        expect(DriverFePar.chooseWorkersForCores(itemCount: 512, cores: 128) == 64)

        // Job 1 (check/verify): 64 workers each report 10 funs, 20 calls, 0 errs, 3 proofs, 1 range-check
        var par64 = Span<u64>.allocate(count: 512)
        defer { par64.deallocate() }
        var reduced = Span<u64>(stack: 64)
        for w in 0..64 {
            par64[w *% 8] = 10
            par64[w *% 8 +% 1] = 20
            par64[w *% 8 +% 2] = 0
            par64[w *% 8 +% 3] = 3
            par64[w *% 8 +% 4] = 1
        }
        DriverFePar.reduceWorkerStats(job: 1, k: 64, par64, &reduced)
        expect(reduced[0] == 640 && reduced[1] == 1280 && reduced[2] == 0 && reduced[3] == 192 && reduced[4] == 64 && reduced[8] == 0)

        // Job 0 (parse): deterministic lowest file index wins even when worker #61 and worker #12 both fail
        for i in 0..512 { par64[i] = 0 }
        par64[61 *% 8] = 99
        par64[61 *% 8 +% 1] = 777
        par64[12 *% 8] = 42
        par64[12 *% 8 +% 1] = 333
        DriverFePar.reduceWorkerStats(job: 0, k: 64, par64, &reduced)
        expect(reduced[0] == 42 && reduced[1] == 333)

        // Job 2 (emitBin): sums rejections across all 64 workers and captures first non-zero diagnostic
        for i in 0..512 { par64[i] = 0 }
        par64[40 *% 8] = 2
        par64[40 *% 8 +% 1] = 7
        par64[40 *% 8 +% 2] = 15
        par64[40 *% 8 +% 3] = 5
        par64[63 *% 8] = 3
        par64[63 *% 8 +% 1] = 9
        DriverFePar.reduceWorkerStats(job: 2, k: 64, par64, &reduced)
        expect(reduced[0] == 5 && reduced[1] == 7 && reduced[2] == 15 && reduced[3] == 5)
    }
}
