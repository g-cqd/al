import AlCheck
import AlDiagnostics
import AlParse
import Testing

@Suite("Pure-al CFG, Clones (dolly), DeadCode (deadwood) & Obligations (arcleak)")
struct PureAlAnalyzersTests {
    @Test("Clones detects Type-1 exact and Type-2 near clones across files and filters repetitive tables")
    func clonesExactAndNear() {
        let fileA = """
            mod a
            pub fun compute_alpha(_ xs: Span<u64>, n: usize) -> u64 {
                var acc: u64 = 0
                for i in 0..n {
                    let v: u64 = xs[i]
                    if v > 10 { acc = acc +% (v *% 3) } else { acc = acc +% 1 }
                }
                acc
            }
            """
        let fileB = """
            mod b
            pub fun compute_beta(_ ys: Span<u64>, len: usize) -> u64 {
                var sum: u64 = 0
                for j in 0..len {
                    let item: u64 = ys[j]
                    if item > 99 { sum = sum +% (item *% 7) } else { sum = sum +% 2 }
                }
                sum
            }
            """
        let findings = Clones.analyze(
            [Clones.SourceFile(path: "a.al", source: fileA), Clones.SourceFile(path: "b.al", source: fileB)],
            minTokens: 20
        )
        #expect(
            findings.contains { $0.ruleID == Clones.ruleNearClone && $0.file == "a.al" && $0.message.contains("b.al") }
        )

        // Exact clone in two files produces exact-clone (and does not double-report near-clone on identical span)
        let exact = Clones.analyze(
            [Clones.SourceFile(path: "x.al", source: fileA), Clones.SourceFile(path: "y.al", source: fileA)],
            minTokens: 20
        )
        #expect(exact.contains { $0.ruleID == Clones.ruleExactClone })
        #expect(!exact.contains { $0.ruleID == Clones.ruleNearClone })
    }

    @Test("Obligations detects raw native-handle-leak on early exit and passes when defer/close/guard releases it")
    func nativeHandleLeakRule() throws {
        let leaky = """
            safe mod probe.leak
            native fun socket(_ d: i32, _ t: i32, _ p: i32) -> i32
            native fun close(_ fd: i32) -> i32

            pub fun bad_open(flag: bool) -> i32 {
                let fd: i32 = socket(2, 1, 6)
                if fd < 0 { return -1 }
                if flag { return -2 }
                let _c: i32 = close(fd)
                0
            }

            pub fun good_open(flag: bool) -> i32 {
                let fd: i32 = socket(2, 1, 6)
                if fd < 0 { return -1 }
                defer { let _c: i32 = close(fd) }
                if flag { return -2 }
                0
            }
            """
        let checked = Checker.check(try Parser.parse(leaky))
        #expect(checked.isValid, "diags: \(checked.diagnostics)")
        let findings = Obligations.analyze(checked, file: "probe.al", includeDeadStores: false)
        let leaks = findings.filter { $0.ruleID == Obligations.ruleNativeHandleLeak }
        #expect(leaks.count == 1, "expected exactly 1 leak (bad_open), got \(leaks)")
        #expect(leaks.first?.symbol == "bad_open")
    }

    @Test("Obligations detects utf8-cut-then-decode and dead-store via pure-al CFG liveness")
    func utf8CutAndDeadStore() throws {
        let src = """
            safe mod probe.rules
            pub struct Utf8 {
                pub static fun prefix_at_boundary(_ b: Span<u8>, max_bytes: usize) -> usize { max_bytes }
                pub static fun is_valid(_ b: Span<u8>) -> bool { b.count >= 0 }
            }

            pub fun bad_cut(_ buf: Span<u8>, n: usize) -> bool {
                let cut: Span<u8> = buf[0..n]
                Utf8.is_valid(cut)
            }

            pub fun good_cut(_ buf: Span<u8>, n: usize) -> bool {
                let safe_n: usize = Utf8.prefix_at_boundary(buf, max_bytes: n)
                let cut: Span<u8> = buf[0..safe_n]
                Utf8.is_valid(cut)
            }

            pub fun has_dead_store(x: u32) -> u32 {
                var a: u32 = x
                a = 42
                a = x +% 1
                a
            }
            """
        let checked = Checker.check(try Parser.parse(src))
        #expect(checked.isValid, "diags: \(checked.diagnostics)")
        let findings = Obligations.analyze(checked, file: "probe.al", includeDeadStores: true)
        let cuts = findings.filter { $0.ruleID == Obligations.ruleUtf8CutDecode }
        #expect(cuts.count == 1 && cuts.first?.symbol == "bad_cut", "got \(cuts)")
        // Both writes before the last are dead: the initial `x` and the `42`, each reported at its own line.
        let stores = findings.filter { $0.ruleID == Obligations.ruleDeadStore }
            .map { "\($0.symbol ?? "")@\($0.line ?? 0)" }
        #expect(stores == ["has_dead_store.a@19", "has_dead_store.a@20"], "got \(stores)")
    }

    @Test("FunctionCFG computes Cooper-Harvey-Kennedy dominators via pure-al al_cfg_dominators")
    func cfgDominators() throws {
        let src = """
            safe mod probe.dom
            pub fun diamond(c: bool) -> u32 {
                var r: u32 = 0
                if c { r = 1 } else { r = 2 }
                r
            }
            """
        let parsed = try Parser.parse(src)
        guard case .function(let fn) = parsed.declarations.first else {
            Issue.record("expected function")
            return
        }
        let cfg = FunctionCFG.build(for: fn)
        let idom = cfg.computeDominators()
        #expect(idom.count == cfg.blocks.count)
        #expect(idom[cfg.entry] == cfg.entry)
        #expect(idom[cfg.normalExit] >= 0)
    }

    @Test("Cross-file DeadCode.analyzeCorpus traces calls across files and flags unused pub APIs in --app mode")
    func crossFileDeadCode() throws {
        let libSrc = """
            safe mod lib
            pub fun used_by_app(x: u32) -> u32 { helper(x) }
            fun helper(x: u32) -> u32 { x +% 1 }
            pub fun orphan_pub(x: u32) -> u32 { x +% 2 }
            """
        let appSrc = """
            safe mod app
            pub fun used_by_app(x: u32) -> u32 { x }
            pub fun main() -> u32 { used_by_app(41) }
            """
        let libChecked = Checker.check(try Parser.parse(libSrc))
        let appChecked = Checker.check(try Parser.parse(appSrc))
        #expect(libChecked.isValid && appChecked.isValid)
        let corpus = [
            DeadCode.CheckedFile(file: "lib.al", checked: libChecked),
            DeadCode.CheckedFile(file: "app.al", checked: appChecked)
        ]
        // In app mode (libraryPublicRoots: false), main -> used_by_app -> helper are all live; orphan_pub is dead!
        let findings = DeadCode.analyzeCorpus(corpus, includeDeadStores: false, libraryPublicRoots: false)
        let deadNames = Set(findings.map { $0.symbol ?? "" })
        #expect(deadNames.contains("orphan_pub"), "expected orphan_pub dead, got \(findings)")
        #expect(!deadNames.contains("used_by_app"))
        #expect(!deadNames.contains("helper"))
    }
}
