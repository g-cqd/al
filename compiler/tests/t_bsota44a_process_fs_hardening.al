/// Wave 59 (`t903`, `BSOTA-44A`) Adversarial Hardening & Zero-Leak Regression Suite:
/// - `F-03` (P0): `Dir.{mkdir, removeFile, removeDir, rename}` reject intermediate symlink escapes (`sym/victim.txt`)!
/// - `F-06` (P0): `MappedWeightFile.writeRawFile` refuses symlink clobber (`O_NOFOLLOW`) + `MappedWeightFile: Releasable`!
/// - `F-08` (P1): `StagedFile.writeAtomic(dir: "/tmp", ...)` succeeds cleanly on symlinked macOS `/tmp`!
/// - `F-09` (P1): `Command.env("PATH", ...)` & `Pipeline` override `EnvPolicy.minimal` default `PATH`!
/// - `F-10` (P1): `GlobMatcher` handles multi-brace `{a,b}_{c,d}` & `{src,std}/**/*.{al,md}` without ReDoS!
/// - `F-11` (P1): `0 B` heap leak across repeated `Command` & `Pipeline` runs (`--sanitize=all --check-leaks`)!
/// - `F-12` (P1): `FS.walk` works on symlinked `/tmp` root & dynamic `Array` queue/seen with zero leaks!
/// - `F-15` (P2): `File.readText` rejects FIFOs (`O_NONBLOCK` + `S_ISREG`) immediately without hanging!
proven mod compiler.tests.t_bsota44a_process_fs_hardening

use al.std.io.atomic_file
use al.std.io.dir
use al.std.io.file
use al.std.io.mmap
use al.std.process.command
use al.std.process.pipeline
use al.std.process.types
use al.std.text.glob
use al.std.text.string
use al.std.text.substring

@target(posix)
extern "C" {
    fun symlink(_ target: Str, _ linkPath: Str) -> i32
    fun mkfifo(_ path: Str, _ mode: u32) -> i32
}

suite "Wave 59 BSOTA-44A: Dir, Mmap, StagedFile, Process/Pipeline, FS.walk, File & Glob Hardening" {
    serialized throws test "F-03 & F-06: Dir rejects intermediate symlink escapes; MappedWeightFile refuses symlink clobber & is Releasable" {
        let base: Str = "/tmp/al-w59-f03"
        let outDir: Str = "/tmp/al-w59-f03-out"
        let victim: Str = "/tmp/al-w59-f03-out/victim.txt"
        let symLink: Str = "/tmp/al-w59-f03/sym"
        let mmapSym: Str = "/tmp/al-w59-f03/mmap_sym.txt"
        try FS.mkdirAll(base)
        try FS.mkdirAll(outDir)
        try File.writeText(path: victim, "untouched")
        let _u1: bool = MappedWeightFile.removeFile(symLink)
        let _u2: bool = MappedWeightFile.removeFile(mmapSym)
        let rcS1: i32 = switch Target.os { case .macOS, .iOS, .linux { symlink(outDir, symLink) } default { -1 } }
        let rcS2: i32 = switch Target.os { case .macOS, .iOS, .linux { symlink(victim, mmapSym) } default { -1 } }
        expect(rcS1 == 0 && rcS2 == 0)

        let d: Dir = try Dir.open(base)
        let rmBlocked: bool = do { try d.removeFile("sym/victim.txt")
            false } catch _ { true }
        let mkBlocked: bool = do { try d.mkdir("sym/escaped_dir")
            false } catch _ { true }
        let rnBlocked: bool = do { try d.rename(from: "sym/victim.txt", to: "stolen.txt")
            false } catch _ { true }
        expect(rmBlocked && mkBlocked && rnBlocked)
        expect(File.exists(path: victim))
        d.release()

        // F-06: MappedWeightFile.writeRawFile MUST refuse symlink clobber (O_NOFOLLOW)
        expect(!MappedWeightFile.writeRawFile(mmapSym, b"CLOBBERED"))
        var still: String = try File.readText(path: victim)
        expect(still.asSubstring() == "untouched")
        still.release()

        // MappedWeightFile: Releasable auto-unmaps cleanly via release()
        let okFile: Str = "/tmp/al-w59-f03/good.bin"
        expect(MappedWeightFile.writeRawFile(okFile, b"weights_ok"))
        let mw: MappedWeightFile = MappedWeightFile.openReadOnlyShared(okFile)
        expect(mw.isMapped && mw.byteCount == 10 && mw.byteAt(offset: 0) == 'w')
        mw.release()

        let _r1: bool = MappedWeightFile.removeFile(okFile)
        let _r2: bool = MappedWeightFile.removeFile(symLink)
        let _r3: bool = MappedWeightFile.removeFile(mmapSym)
        let _r4: bool = MappedWeightFile.removeFile(victim)
        try FS.remove(base)
        try FS.remove(outDir)
    }

    serialized throws test "F-08, F-12 & F-15: StagedFile /tmp works on macOS, FS.walk handles symlink root, File.readText rejects FIFO" {
        let target: Str = "/tmp/al-w59-staged.txt"
        let _rm0: bool = MappedWeightFile.removeFile(target)
        try StagedFile.writeAtomic(dir: "/tmp", target: target, b"atomic_ok_w59")
        var readBack: String = try File.readText(path: target)
        expect(readBack.asSubstring() == "atomic_ok_w59")
        readBack.release()
        let _rm1: bool = MappedWeightFile.removeFile(target)

        // F-15: File.readText on a named FIFO MUST fail closed immediately instead of hanging!
        let fifoPath: Str = "/tmp/al-w59-fifo"
        let _rmF0: bool = MappedWeightFile.removeFile(fifoPath)
        let mkRc: i32 = switch Target.os { case .macOS, .iOS, .linux { mkfifo(fifoPath, 384) } default { -1 } }
        expect(mkRc == 0)
        let fifoRejected: bool = do {
            var _s: String = try File.readText(path: fifoPath)
            _s.release()
            false
        } catch _ { true }
        expect(fifoRejected)
        let _rmF1: bool = MappedWeightFile.removeFile(fifoPath)

        // F-12: FS.walk on a root accessed via symlink (e.g. /tmp/...) succeeds cleanly with zero leaks!
        let wRoot: Str = "/tmp/al-w59-walk"
        try FS.mkdirAll("/tmp/al-w59-walk/a/b")
        try File.writeText(path: "/tmp/al-w59-walk/a/b/item.al", "ok")
        var walked = String(capacity: 64)
        let nWalk: usize = try FS.walk(wRoot, pattern: "**/*.al", &walked)
        expect(nWalk == 1)
        walked.release()
        let _rw1: bool = MappedWeightFile.removeFile("/tmp/al-w59-walk/a/b/item.al")
        try FS.remove("/tmp/al-w59-walk/a/b")
        try FS.remove("/tmp/al-w59-walk/a")
        try FS.remove(wRoot)
    }

    test "F-09 & F-11: Command/Pipeline env PATH override works & repeated runs have ZERO 64 KiB heap leaks" {
        for _ in 0..4 {
            var cmd = Command("printenv")
            cmd.arg("PATH")
            cmd.env("PATH", "/custom/w59/bin:/usr/bin:/bin")
            let out: ProcessOutput = try cmd.run()
            let s: Substring = out.stdout()
            expect(out.succeeded && s.hasPrefix(b"/custom/w59/bin"))
            out.release()
            cmd.release()
        }

        for _ in 0..3 {
            var p = Pipeline()
            var s0 = Command("printenv")
            s0.arg("PATH")
            s0.env("PATH", "/pipe/w59/bin:/usr/bin:/bin")
            p.add(s0)
            s0.release()
            var s1 = Command("tr")
            s1.arg("a-z")
            s1.arg("A-Z")
            p.add(s1)
            s1.release()
            let po: PipelineOutput = try p.run()
            let ps: Substring = po.stdout()
            expect(po.allSucceeded && ps.hasPrefix(b"/PIPE/W59/BIN"))
            po.release()
            p.release()
        }
    }

    test "F-10: GlobMatcher expands multiple brace groups {a,b}_{c,d} without ReDoS" {
        expect(GlobMatcher.matchesSlice("{a,b}_{c,d}", "a_c"))
        expect(GlobMatcher.matchesSlice("{a,b}_{c,d}", "b_d"))
        expect(!GlobMatcher.matchesSlice("{a,b}_{c,d}", "a_e"))
        expect(GlobMatcher.matchesSlice("{src,std}/**/*.{al,md}", "std/data/table.al"))
        expect(GlobMatcher.matchesSlice("{src,std}/**/*.{al,md}", "src/README.md"))
        expect(!GlobMatcher.matchesSlice("{src,std}/**/*.{al,md}", "docs/README.md"))
    }
}
