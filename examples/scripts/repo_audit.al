/// Showcase Script 1 (`examples/scripts/repo_audit.al`) — Python-like scripting with native `-O2` speed & 100% safety.
///
/// Uses `std/process` (zero-shell `Process.run` + `ProcessPipeline.pipe2`), `std/io/{file,path,stdio}`,
/// and `std/encoding/json/codec` (`JSONEncoder` + `JSONCodec`) to run a live repo check and emit a JSON summary.
proven mod examples.scripts.repo_audit

use al.std.encoding.json.codec
use al.std.io.file
use al.std.io.path
use al.std.io.stdio
use al.std.process.pipeline
use al.std.process.process
use al.std.process.types
use al.std.text.string_builder
use al.std.text.substring

pub fun main() throws(ProcessError) -> i32 {
    let revFlag: Str = "rev-parse"
    let shortFlag: Str = "--short"
    let headArg: Str = "HEAD"
    let gitArgs: Span<u64> = [revFlag as u64, shortFlag as u64, headArg as u64]
    let gitOut: ProcessOutput = try Process.run("/usr/bin/git", args: gitArgs)

    let msg: Str = "pure-al scripting"
    let a1: Span<u64> = [msg as u64]
    let lo: Str = "a-z"
    let hi: Str = "A-Z"
    let a2: Span<u64> = [lo as u64, hi as u64]
    let piped: PipelineOutput = try ProcessPipeline.pipe2(exe1: "/bin/echo", args1: a1, exe2: "/usr/bin/tr", args2: a2)

    let samplePath: Span<u8> = "std/process/process.al"
    let globOk: bool = Glob.matches("std/**/*.al", patLen: 11, samplePath, textLen: samplePath.count)

    var enc = JSONEncoder(capacity: 256)
    enc.beginObject()
    enc.fieldBool("gitOk", gitOut.succeeded)
    enc.fieldBool("pipeOk", piped.succeeded)
    enc.fieldBool("globOk", globOk)
    enc.fieldString("banner", "PURE-AL SCRIPTING")
    enc.endObject()
    Console.println("repo_audit: \(enc.asSubstring())")
    gitOut.succeeded && piped.succeeded && globOk ? 0 : 1
}

throws test "repo_audit scripting workflow exercises Process, ProcessPipeline, Path/Glob & JSONEncoder" {
    let msg: Str = "al script ok"
    let a1: Span<u64> = [msg as u64]
    let lo: Str = "a-z"
    let hi: Str = "A-Z"
    let a2: Span<u64> = [lo as u64, hi as u64]
    let piped: PipelineOutput = try ProcessPipeline.pipe2(exe1: "/bin/echo", args1: a1, exe2: "/usr/bin/tr", args2: a2)
    expect(piped.succeeded && piped.stdout() == "AL SCRIPT OK\n")

    let sample: Span<u8> = "examples/scripts/repo_audit.al"
    expect(Glob.matches("examples/**/*.al", patLen: 16, sample, textLen: sample.count))
    expect(Path.extension(sample, len: sample.count).length == 2)

    var enc = JSONEncoder(capacity: 128)
    enc.beginObject()
    enc.fieldBool("ok", true)
    enc.fieldI64("stages", 2)
    enc.endObject()
    expect(enc.asSubstring() == #"{"ok":true,"stages":2}"#)
}
