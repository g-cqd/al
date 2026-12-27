/// Verification suite for BSOTA-29 (`t819`): Compiler-Exact `--affected` Module-Graph Pruning
/// & Automatic Target/OS Suite Classification.
///
/// Proves:
/// 1. Reverse-closure pruning (`leaf.al` changed -> selects `leaf.al`, `mid.al`, `app.al` and skips `unrelated.al`);
/// 2. Conservative root invalidation (`compiler/` or `al.toml` change -> selects ALL suites);
/// 3. Automatic Darwin / Linux / OS-sensitive / portable classification matches ground truth on real `std/` files:
///    - `std/ml/metal_ml.al` -> `darwin` (`1`)
///    - `std/sandbox/landlock.al` -> `linux` (`2`)
///    - `std/io/file.al` -> `os-sensitive` (`3`)
///    - `std/math/simd.al` -> `portable` (`0`)
/// 4. Pipeline `--affected` step pruning skips steps with disjoint `inputs` and keeps overlapping/root-invalidated steps.
mod compiler.tests.t_affected_and_classify

use compiler.driver.al_affected
use compiler.driver.al_discover
use compiler.driver.al_fs
use compiler.driver.al_pipeline
use compiler.driver.al_pipeline_cache

extern "C" fun unlink(_ path: Str) -> i32

suite "Compiler-Exact --affected Module-Graph Pruning & Target/OS Classification (BSOTA-29 t819)" {
    test "reverse-closure pruning selects leaf -> mid -> app and skips unrelated.al" {
        DriverPipelineCache.ensureCacheDir("/tmp/al_t819_graph")
        expect(DriverFS.writeFile("/tmp/al_t819_graph/leaf.al", b"mod t819.leaf\npub fun x() -> u32 { 1 }\n", byteCount: 39))
        expect(DriverFS.writeFile("/tmp/al_t819_graph/mid.al", b"mod t819.mid\nuse t819.leaf\npub fun y() -> u32 { x() }\n", byteCount: 54))
        expect(DriverFS.writeFile("/tmp/al_t819_graph/app.al", b"mod t819.app\nuse t819.mid\ntest \"app\" { expect(y() == 1) }\n", byteCount: 58))
        expect(DriverFS.writeFile("/tmp/al_t819_graph/unrelated.al", b"mod t819.unrelated\ntest \"u\" { expect(true) }\n", byteCount: 45))

        var pathPool = Span<u8>(stack: 1024)
        var pathOffs = Span<u32>(stack: 8)
        var meta = Span<u32>(stack: 3)
        DriverDiscover.collectAlFiles("/tmp/al_t819_graph", &pathPool, &pathOffs, &meta)
        let nFiles = meta[0] as usize
        expect(nFiles == 4)
        DriverDiscover.sortPaths(pathPool, &pathOffs, count: nFiles)
        // Sorted order: 0=app.al, 1=leaf.al, 2=mid.al, 3=unrelated.al
        var marks = Span<u8>(stack: 8)
        let chLeaf: Span<u8> = b"/tmp/al_t819_graph/leaf.al\n"
        let affCount: usize = DriverAffected.computeAffectedSuites(pathPool, pathOffs, nFiles: nFiles, chLeaf, changedLen: chLeaf.count, &marks)
        expect(affCount == 3)
        expect(marks[0] == 1 && marks[1] == 1 && marks[2] == 1 && marks[3] == 0)

        // Conservative root invalidation: touching compiler/ or al.toml selects ALL 4 suites!
        let chCompiler: Span<u8> = b"compiler/driver/al_cli.al\n"
        let affComp: usize = DriverAffected.computeAffectedSuites(pathPool, pathOffs, nFiles: nFiles, chCompiler, changedLen: chCompiler.count, &marks)
        expect(affComp == 4 && marks[3] == 1)

        let chManifest: Span<u8> = b"al.toml\n"
        let affToml: usize = DriverAffected.computeAffectedSuites(pathPool, pathOffs, nFiles: nFiles, chManifest, changedLen: chManifest.count, &marks)
        expect(affToml == 4 && marks[3] == 1)

        let _r0: i32 = unlink("/tmp/al_t819_graph/leaf.al")
        let _r1: i32 = unlink("/tmp/al_t819_graph/mid.al")
        let _r2: i32 = unlink("/tmp/al_t819_graph/app.al")
        let _r3: i32 = unlink("/tmp/al_t819_graph/unrelated.al")
    }

    test "automatic target/OS suite classification matches ground truth on real std/ files" {
        var scratch = Span<u8>.allocate(count: 1_048_576)
        defer { scratch.deallocate() }
        let cMetal: u32 = DriverAffected.classifyFilePath("std/ml/metal_ml.al", &scratch)
        let cLandlock: u32 = DriverAffected.classifyFilePath("std/sandbox/landlock.al", &scratch)
        let cFile: u32 = DriverAffected.classifyFilePath("std/io/file.al", &scratch)
        let cSimd: u32 = DriverAffected.classifyFilePath("std/math/simd.al", &scratch)
        expect(cMetal == 1 && DriverFS.strEquals(DriverAffected.className(cMetal), "darwin"))
        expect(cLandlock == 2 && DriverFS.strEquals(DriverAffected.className(cLandlock), "linux"))
        expect(cFile == 3 && DriverFS.strEquals(DriverAffected.className(cFile), "os-sensitive"))
        expect(cSimd == 0 && DriverFS.strEquals(DriverAffected.className(cSimd), "portable"))
    }

    test "pipeline --affected step pruning skips disjoint inputs and retains overlapping or root-invalidated steps" {
        let toml: Span<u8> = b"[step.docs]\ncmd = \"true\"\ninputs = [\"docs-site\", \"README.md\"]\n[step.crypto]\ncmd = \"true\"\ninputs = [\"std/crypto\"]\n[pipeline.ci]\nsteps = [\"docs\", \"crypto\"]\n"
        var meta = Span<u32>(stack: 512)
        var rawDeps = Span<u32>(stack: 768)
        var pipeSteps = Span<u32>(stack: 128)
        var counts = Span<u32>(stack: 8)
        expect(DriverPipeline.planPipeline(toml, "ci", &meta, &rawDeps, &pipeSteps, &counts) == 0)

        let chCrypto: Span<u8> = b"std/crypto/sha256.al\n"
        expect(!DriverAffected.stepInputsAffected(toml, stepOff: meta[0] as usize, chCrypto, changedLen: chCrypto.count))
        expect(DriverAffected.stepInputsAffected(toml, stepOff: meta[8] as usize, chCrypto, changedLen: chCrypto.count))

        let chRoot: Span<u8> = b"compiler/driver/al_cli.al\n"
        expect(DriverAffected.stepInputsAffected(toml, stepOff: meta[0] as usize, chRoot, changedLen: chRoot.count))
        expect(DriverAffected.stepInputsAffected(toml, stepOff: meta[8] as usize, chRoot, changedLen: chRoot.count))
    }
}
