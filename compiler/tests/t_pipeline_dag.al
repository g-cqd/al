/// Verification suite for BSOTA-16 Phase 4 (`t756`): Declarative `[pipeline.*]` / `[step.*]` DAG Engine.
///
/// Proves:
/// 1. Diamond DAG (`lint` + `verify` -> `test` -> `exclusive` `bench`) schedules into exact 3 waves
///    with `lint` & `verify` concurrent in wave 0, `test` in wave 1, and `bench` isolated in wave 2;
/// 2. Circular dependency (`a -> b -> a`) is rejected fail-closed by `graphTarjanScc` + `graphKahnSort`;
/// 3. Unknown dependency is rejected fail-closed (`code = 2`);
/// 4. JSON dry-run output is valid and deterministic, AND live concurrent `executeWaves` runs real shell steps!
mod compiler.tests.t_pipeline_dag

use compiler.driver.al_pipeline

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
}
