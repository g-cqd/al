/// Real-world standalone `al` script replacing a bash/Python repository audit utility (`BSOTA-40`).
///
/// Demonstrates zero-shell `Command` + N-stage `Pipeline` (zero `as u64` casts, automatic linear RAII!),
/// `JSONEncoder`, and `IO.println` — runs cleanly with `al run --auto examples/scripts/repo_audit.al`.
proven mod examples.scripts.repo_audit

use al.std.encoding.json.codec
use al.std.io.stdio
use al.std.process.command
use al.std.process.pipeline
use al.std.process.process
use al.std.text.substring

pub fun main() -> i32 {
    // 1. Run `git rev-parse --short HEAD` via zero-shell Command (zero `as u64` casts!)
    var git = Command("git")
    git.arg("rev-parse")
    git.arg("--short")
    git.arg("HEAD")
    let revOk: bool = do {
        let gitOut: ProcessOutput = try git.run()
        let rev: Substring = gitOut.stdout().trimmed()
        gitOut.succeeded && rev.count >= 4
    } catch _ { false }

    // 2. Run a 2-stage zero-shell kernel pipeline (`echo | tr a-z A-Z`)
    var pipe = Pipeline()
    var c1 = Command("echo")
    c1.arg("al-audit-ok")
    var c2 = Command("tr")
    c2.arg("a-z")
    c2.arg("A-Z")
    pipe.add(c1)
    pipe.add(c2)
    let pipeOk: bool = do {
        let pipeOut: PipelineOutput = try pipe.run()
        let got: Substring = pipeOut.stdout().trimmed()
        pipeOut.succeeded && got == "AL-AUDIT-OK"
    } catch _ { false }

    // 3. Emit a structured JSON audit summary
    var enc = JSONEncoder(capacity: 128)
    enc.beginObject()
    enc.fieldBool("gitOk", revOk)
    enc.fieldBool("pipeOk", pipeOk)
    enc.fieldI64("stages", 2)
    enc.endObject()
    IO.println("repo_audit: \(enc.asSubstring())")
    revOk && pipeOk ? 0 : 1
}

throws test "repo_audit scripting workflow exercises zero-shell Command, N-stage Pipeline & JSONEncoder" {
    var p = Pipeline()
    var c1 = Command("echo")
    c1.arg("al script ok")
    var c2 = Command("tr")
    c2.arg("a-z")
    c2.arg("A-Z")
    p.add(c1)
    p.add(c2)
    let piped: PipelineOutput = try p.run()
    expect(piped.succeeded && piped.stdout() == "AL SCRIPT OK\n")

    var enc = JSONEncoder(capacity: 128)
    enc.beginObject()
    enc.fieldBool("ok", true)
    enc.fieldI64("stages", 2)
    enc.endObject()
    expect(enc.asSubstring() == #"{"ok":true,"stages":2}"#)
}
