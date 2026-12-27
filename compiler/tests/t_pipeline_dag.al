/// Verification suite for BSOTA-16 Phase 4 (`t756`): Declarative `[pipeline.*]` / `[step.*]` DAG Engine.
///
/// Proves:
/// 1. Diamond DAG (`lint` + `verify` -> `test` -> `exclusive` `bench`) schedules into exact 3 waves
///    with `lint` & `verify` concurrent in wave 0, `test` in wave 1, and `bench` isolated in wave 2;
/// 2. Circular dependency (`a -> b -> a`) is rejected fail-closed by `graphTarjanScc` + `graphKahnSort`;
/// 3. Unknown dependency is rejected fail-closed (`code = 2`);
/// 4. JSON dry-run output is valid and deterministic, AND live concurrent `executeWaves` runs real shell steps!
mod compiler.tests.t_pipeline_dag

use compiler.driver.al_fs
use compiler.driver.al_pipeline
use compiler.driver.al_pipeline_cache

extern "C" {
    fun unlink(_ path: Str) -> i32
    fun rename(_ oldPath: Str, _ newPath: Str) -> i32
    fun utimes(_ path: Str, _ times: Str) -> i32
}

fun spanContains(_ hay: Span<u8>, hayLen: usize, _ needle: Span<u8>) -> bool {
    if needle.count == 0 || needle.count > hayLen || hayLen > hay.count { return false }
    let lim: usize = hayLen -% needle.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..needle.count {
            if hay[i +% j] != needle[j] {
                ok = false
                break
            }
        }
        if ok { return true }
    }
    false
}

suite "Declarative Pipeline DAG Engine (BSOTA-16 Phase 4)" {
    test "diamond DAG schedules into 3 waves with exclusive bench isolated and deterministic JSON dry-run" {
        let toml: Span<u8> = b"[step.lint]\ncmd = \"true\"\n[step.verify]\ncmd = \"true\"\n[step.test]\ncmd = \"true\"\ndepends = [\"lint\", \"verify\"]\n[step.bench]\ncmd = \"true\"\ndepends = [\"test\"]\nexclusive = true\n[pipeline.ci]\nsteps = [\"bench\"]\n"
        var meta = Span<u32>(stack: 512)
        var rawDeps = Span<u32>(stack: 768)
        var pipeSteps = Span<u32>(stack: 128)
        var counts = Span<u32>(stack: 8)
        let err: u32 = DriverPipeline.planPipeline(toml, "ci", &meta, &rawDeps, &pipeSteps, &counts)
        expect(err == 0 && counts[0] == 4 && counts[4] == 3)
        expect(counts[6] == 4 && counts[7] == 4)
        // lint (0) & verify (1) concurrent in wave 0; test (2) in wave 1; bench (3) isolated exclusive in wave 2
        expect(meta[7] == 0 && meta[15] == 0 && meta[23] == 1 && meta[31] == 2)
        expect((meta[30] & 1) == 1 && (meta[6] & 1) == 0 && (meta[14] & 1) == 0)

        var jsonA = Span<u8>(stack: 2048)
        var jsonB = Span<u8>(stack: 2048)
        let lenA: usize = DriverPipeline.formatPlan(toml, meta, counts, asJson: true, &jsonA)
        let lenB: usize = DriverPipeline.formatPlan(toml, meta, counts, asJson: true, &jsonB)
        expect(lenA > 40 && lenA == lenB)
        var identical = true
        for i in 0..lenA {
            if jsonA[i] != jsonB[i] { identical = false }
        }
        expect(identical)
        expect(spanContains(jsonA, hayLen: lenA, b"\"status\":\"ok\",\"steps\":4"))
        expect(spanContains(jsonA, hayLen: lenA, b"{\"wave\":0,\"exclusive\":false"))
        expect(spanContains(jsonA, hayLen: lenA, b"{\"wave\":2,\"exclusive\":true,\"steps\":[{\"id\":\"bench\""))

        // Live concurrent wave execution succeeds with exit 0!
        let rc: i32 = DriverPipeline.executeWaves(toml, meta, counts)
        expect(rc == 0)
    }

    test "same-level exclusive step is isolated into its own barrier wave apart from parallel peers" {
        let toml: Span<u8> = b"[step.prep]\ncmd = \"true\"\n[step.docs]\ncmd = \"true\"\ndepends = [\"prep\"]\n[step.perf]\ncmd = \"true\"\ndepends = [\"prep\"]\nexclusive = true\n[pipeline.gate]\nsteps = [\"docs\", \"perf\"]\n"
        var meta = Span<u32>(stack: 512)
        var rawDeps = Span<u32>(stack: 768)
        var pipeSteps = Span<u32>(stack: 128)
        var counts = Span<u32>(stack: 8)
        let err: u32 = DriverPipeline.planPipeline(toml, "gate", &meta, &rawDeps, &pipeSteps, &counts)
        expect(err == 0 && counts[4] == 3)
        expect(meta[7] == 0 && meta[15] == 1 && meta[23] == 2)
    }

    test "circular dependency (a -> b -> a) is rejected fail-closed by graphTarjanScc" {
        let toml: Span<u8> = b"[step.a]\ncmd = \"true\"\ndepends = [\"b\"]\n[step.b]\ncmd = \"true\"\ndepends = [\"a\"]\n[pipeline.bad]\nsteps = [\"a\", \"b\"]\n"
        var meta = Span<u32>(stack: 512)
        var rawDeps = Span<u32>(stack: 768)
        var pipeSteps = Span<u32>(stack: 128)
        var counts = Span<u32>(stack: 8)
        let err: u32 = DriverPipeline.planPipeline(toml, "bad", &meta, &rawDeps, &pipeSteps, &counts)
        expect(err == 3 && counts[6] == 1 && counts[7] < 2)
        var j = Span<u8>(stack: 256)
        let jLen: usize = DriverPipeline.formatPlan(toml, meta, counts, asJson: true, &j)
        expect(spanContains(j, hayLen: jLen, b"\"status\":\"error\",\"code\":3,\"reason\":\"cycle_detected\""))
    }

    test "unknown dependency and missing pipeline name are rejected fail-closed" {
        let badDep: Span<u8> = b"[step.a]\ncmd = \"true\"\ndepends = [\"nonexistent\"]\n[pipeline.ci]\nsteps = [\"a\"]\n"
        var meta = Span<u32>(stack: 512)
        var rawDeps = Span<u32>(stack: 768)
        var pipeSteps = Span<u32>(stack: 128)
        var counts = Span<u32>(stack: 8)
        let errDep: u32 = DriverPipeline.planPipeline(badDep, "ci", &meta, &rawDeps, &pipeSteps, &counts)
        expect(errDep == 2)

        let errMiss: u32 = DriverPipeline.planPipeline(badDep, "does_not_exist", &meta, &rawDeps, &pipeSteps, &counts)
        expect(errMiss == 1)

        // Live wave failure propagates non-zero exit code fail-fast
        let failToml: Span<u8> = b"[step.boom]\ncmd = \"exit 7\"\n[pipeline.f]\nsteps = [\"boom\"]\n"
        let errOk: u32 = DriverPipeline.planPipeline(failToml, "f", &meta, &rawDeps, &pipeSteps, &counts)
        expect(errOk == 0)
        expect(DriverPipeline.executeWaves(failToml, meta, counts) == 7)
    }

    test "content-addressed step cache: mtime touch & new inode still hit [CACHED], 1-byte edit busts, --no-cache bypasses" {
        DriverPipelineCache.ensureCacheDir("/tmp/al_t769_work/cache")
        let _rm0: i32 = unlink("/tmp/al_t769_work/marker.txt")
        let _rm1: i32 = unlink("/tmp/al_t769_work/cache/buildstep.seal")
        let _rm2: i32 = unlink("/tmp/al_t769_work/cache/stat-index.bin")
        let _rm3: i32 = unlink("/tmp/al_t769_work/input.al")
        let _rm4: i32 = unlink("/tmp/al_t769_work/input_new.al")
        expect(DriverFS.writeFile("/tmp/al_t769_work/input.al", b"mod m\npub fun f() -> u32 { 1 }\n", byteCount: 31))

        let toml: Span<u8> = b"[step.buildstep]\ncmd = \"printf X >> /tmp/al_t769_work/marker.txt\"\ncache = true\ninputs = [\"/tmp/al_t769_work/input.al\"]\n[pipeline.p]\nsteps = [\"buildstep\"]\n"
        var meta = Span<u32>(stack: 512)
        var rawDeps = Span<u32>(stack: 768)
        var pipeSteps = Span<u32>(stack: 128)
        var counts = Span<u32>(stack: 8)
        expect(DriverPipeline.planPipeline(toml, "p", &meta, &rawDeps, &pipeSteps, &counts) == 0)
        expect((meta[6] & 4) == 4)

        // 1. Cold run: executes step -> marker has 1 byte ('X'), writes .seal + stat-index.bin
        expect(DriverPipeline.executeWavesEx(toml, meta, counts, cacheDir: "/tmp/al_t769_work/cache", useCache: true) == 0)
        var mk = Span<u8>(stack: 32)
        expect(DriverFS.readFileInto("/tmp/al_t769_work/marker.txt", &mk, at: 0) == 1)
        var idxProbe = Span<u8>(stack: 128)
        expect(DriverFS.readFileInto("/tmp/al_t769_work/cache/stat-index.bin", &idxProbe, at: 0) >= 88)

        // 2. Warm run via stat-index.bin fast path: hits [CACHED] -> marker stays 1 byte!
        expect(DriverPipeline.executeWavesEx(toml, meta, counts, cacheDir: "/tmp/al_t769_work/cache", useCache: true) == 0)
        expect(DriverFS.readFileInto("/tmp/al_t769_work/marker.txt", &mk, at: 0) == 1)

        // 3. Touch mtime (simulating clock/git checkout bump with identical bytes) -> STILL hits [CACHED] (0 spurious rebuilds)!
        var tv = Span<u64>(stack: 4)
        tv[0] = 1_700_000_123
        tv[1] = 456
        tv[2] = 1_700_000_123
        tv[3] = 456
        expect(utimes("/tmp/al_t769_work/input.al", tv.ptr) == 0)
        expect(DriverPipeline.executeWavesEx(toml, meta, counts, cacheDir: "/tmp/al_t769_work/cache", useCache: true) == 0)
        expect(DriverFS.readFileInto("/tmp/al_t769_work/marker.txt", &mk, at: 0) == 1)

        // 4. Replace input.al with a brand-new inode holding identical bytes (simulating fresh CI `git clone`) -> STILL hits [CACHED]!
        expect(DriverFS.writeFile("/tmp/al_t769_work/input_new.al", b"mod m\npub fun f() -> u32 { 1 }\n", byteCount: 31))
        expect(rename("/tmp/al_t769_work/input_new.al", "/tmp/al_t769_work/input.al") == 0)
        expect(DriverPipeline.executeWavesEx(toml, meta, counts, cacheDir: "/tmp/al_t769_work/cache", useCache: true) == 0)
        expect(DriverFS.readFileInto("/tmp/al_t769_work/marker.txt", &mk, at: 0) == 1)

        // 5. 1-byte edit to input.al ('1' -> '2', same size!) deterministically busts cache -> marker grows to 2 bytes!
        expect(DriverFS.writeFile("/tmp/al_t769_work/input.al", b"mod m\npub fun f() -> u32 { 2 }\n", byteCount: 31))
        expect(DriverPipeline.executeWavesEx(toml, meta, counts, cacheDir: "/tmp/al_t769_work/cache", useCache: true) == 0)
        expect(DriverFS.readFileInto("/tmp/al_t769_work/marker.txt", &mk, at: 0) == 2)

        // 6. --no-cache (useCache: false) forces re-execution even when inputs unchanged -> marker grows to 3 bytes!
        expect(DriverPipeline.executeWavesEx(toml, meta, counts, cacheDir: "/tmp/al_t769_work/cache", useCache: false) == 0)
        expect(DriverFS.readFileInto("/tmp/al_t769_work/marker.txt", &mk, at: 0) == 3)

        let _c0: i32 = unlink("/tmp/al_t769_work/marker.txt")
        let _c1: i32 = unlink("/tmp/al_t769_work/input.al")
        let _c2: i32 = unlink("/tmp/al_t769_work/cache/buildstep.seal")
        let _c3: i32 = unlink("/tmp/al_t769_work/cache/stat-index.bin")
    }
}
