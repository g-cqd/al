internal import Esperluette

struct PlaygroundWasmStore: SiteStore {
    static var provider: some DataProvider<String> {
        FileProvider<String>.text("playground/al_playground.wasm.b64")
    }

    static var defaultValue: String { "" }
}

@Page("/playground")
struct PlaygroundPage: Page {
    @Store(PlaygroundWasmStore.self) private var wasmBase64

    var metadata: PageMetadata {
        PageMetadata(
            title: "Playground · al",
            description:
                "Interactive in-browser al compiler, SAT/RUP verifier, linter, formatter, and arbitrary-code evaluator compiled directly to WebAssembly (wasm32)."
        )
    }

    var body: some View {
        let b64 = String(wasmBase64.filter { !$0.isWhitespace })
        let interactiveHTML = Self.playgroundHTML(wasmBase64: b64)
        DocsLayout(section: .reference, showSidebar: true) {
            nav(classes: .class(DocsTheme.docsCrumbs)) {
                ol(classes: .class(ThemeClasses.plainList)) {
                    li { SiteLink(to: ReferenceIndexPage.self) { "Reference" } }
                    li { span("Playground") }
                }
            }
            .ariaLabel("Breadcrumb")

            div(classes: .class(DocsTheme.docsPageHead)) {
                span("Interactive · Real Compiler in WASM32", classes: .class(DocsTheme.docsEyebrow))
                h1("al Compiler Playground")
                p(
                    "Write, verify, lint, format, and execute arbitrary al code directly in your browser using al's real self-hosted compiler modules compiled to WebAssembly."
                )
                .class(DocsTheme.docsLede)
            }

            rawHTML(
                interactiveHTML,
                markdownFallback:
                    "Interactive al Compiler-in-WASM playground. Run `bash docs-site/playground/build_wasm.sh` to build and test locally."
            )
        }
    }

    private static func playgroundHTML(wasmBase64: String) -> String {
        """
        <div id="al-pg-root" class="al-pg-root">
          <div class="al-pg-bar">
            <select id="al-pg-preset" class="al-pg-ctl" aria-label="Starter example">
              <option value="contracts">Verified Contract + Tests + IO.println</option>
              <option value="collatz">Recursive Factorial + Collatz (while)</option>
              <option value="liar">Broken Spec (Caught by SAT/RUP Verifier)</option>
              <option value="lint">Lint Rule Demo (W0032 snake_case)</option>
            </select>
            <button id="al-pg-run" type="button" class="al-pg-btn al-pg-primary">Run (Tests &amp; main)</button>
            <button id="al-pg-verify" type="button" class="al-pg-btn">Check &amp; Verify</button>
            <button id="al-pg-lint" type="button" class="al-pg-btn">Lint</button>
            <button id="al-pg-format" type="button" class="al-pg-btn">Format</button>
            <span id="al-pg-status" class="al-pg-status">Loading compiler WASM32…</span>
          </div>
          <textarea id="al-pg-editor" class="al-pg-editor" rows="16" spellcheck="false" aria-label="al source editor"></textarea>
          <div class="al-pg-head">
            <strong id="al-pg-out-title">Output</strong>
            <span id="al-pg-badge" class="al-pg-status">Ready</span>
          </div>
          <pre id="al-pg-out" class="al-pg-out">Instantiating real al compiler in WebAssembly…</pre>
        </div>
        <script>
        (function(){
          const WASM_B64 = "\(wasmBase64)";
          const PRESETS = {
            contracts: "proven mod app.score\\n\\n/// Keeps value within 0...max, verified by al's SAT/RUP prover in WASM.\\npub fun clampScore(_ value: i64, max: i64) -> i64\\nspec {\\n    requires max >= 0\\n    ensures result >= 0 && result <= max\\n} {\\n    if value < 0 {\\n        0\\n    } else if value > max {\\n        max\\n    } else {\\n        value\\n    }\\n}\\n\\npub fun main() -> i32 {\\n    let s: i64 = clampScore(142, max: 100)\\n    IO.println(\\"clamped score = \\\\(s)\\")\\n    0\\n}\\n\\ntest \\"clampScore enforces bounds\\" {\\n    expect(clampScore(-5, max: 100) == 0)\\n    expect(clampScore(42, max: 100) == 42)\\n    expect(clampScore(150, max: 100) == 100)\\n}\\n",
            collatz: "proven mod app.collatz\\n\\npub struct MathBox {\\n    pub static fun collatzSteps(_ start: i64) -> i64 {\\n        var n: i64 = start\\n        var steps: i64 = 0\\n        while n > 1 limit 256 {\\n            if n % 2 == 0 {\\n                n = n / 2\\n            } else {\\n                n = n *% 3 +% 1\\n            }\\n            steps +%= 1\\n        }\\n        steps\\n    }\\n}\\n\\npub fun fact(_ n: i64) -> i64 {\\n    if n <= 1 { 1 } else { n *% fact(n -% 1) }\\n}\\n\\npub fun main() -> i32 {\\n    let f: i64 = fact(7)\\n    let c: i64 = MathBox.collatzSteps(27)\\n    IO.println(\\"fact(7)=\\\\(f) collatz(27)=\\\\(c)\\")\\n    0\\n}\\n\\ntest \\"factorial & Collatz execute dynamically\\" {\\n    expect(fact(7) == 5040)\\n    expect(MathBox.collatzSteps(27) == 111)\\n}\\n",
            liar: "proven mod app.liar\\n\\n/// Intentionally violates its ensures postcondition — click Check & Verify!\\npub fun badClamp(_ value: i64, max: i64) -> i64\\nspec {\\n    requires max >= 0\\n    ensures result >= 0 && result <= max\\n} {\\n    value\\n}\\n",
            lint: "proven mod app.style_demo\\n\\npub fun bad_snake_name(_ x: i64) -> i64 {\\nx +% 1\\n}\\n\\ntest \\"runs but triggers W0032 lint\\" {\\n    expect(bad_snake_name(41) == 42)\\n}\\n"
          };
          const ed = document.getElementById("al-pg-editor");
          const st = document.getElementById("al-pg-status");
          const ot = document.getElementById("al-pg-out-title");
          const bg = document.getElementById("al-pg-badge");
          const op = document.getElementById("al-pg-out");
          ed.value = PRESETS.contracts;
          let cli = null;
          function decodeB64(s) {
            const bin = atob(s), u8 = new Uint8Array(bin.length);
            for (let i = 0; i < bin.length; i++) u8[i] = bin.charCodeAt(i);
            return u8;
          }
          function runAction(kind) {
            if (!cli) return;
            const t0 = performance.now();
            if (kind === "format") {
              ed.value = cli.format(ed.value);
              ot.textContent = "Format (Real AlFormatter)";
              bg.textContent = "Formatted in " + (performance.now() - t0).toFixed(1) + " ms";
              op.textContent = "Formatted cleanly with al's real self-hosted formatter.";
              return;
            }
            const r = kind === "run" ? cli.run(ed.value) : (kind === "verify" ? cli.verify(ed.value) : cli.lint(ed.value));
            ot.textContent = kind === "run" ? "Run Output (Tests & main)" : (kind === "verify" ? "Check & Verify Output" : "Lint Output");
            bg.textContent = (r.fails === 0 ? "PASS" : r.fails + " issue(s)") + " · " + (performance.now() - t0).toFixed(1) + " ms";
            op.textContent = r.text;
          }
          document.getElementById("al-pg-preset").addEventListener("change", function(e) {
            ed.value = PRESETS[e.target.value] || PRESETS.contracts; runAction("run");
          });
          document.getElementById("al-pg-run").addEventListener("click", function() { runAction("run"); });
          document.getElementById("al-pg-verify").addEventListener("click", function() { runAction("verify"); });
          document.getElementById("al-pg-lint").addEventListener("click", function() { runAction("lint"); });
          document.getElementById("al-pg-format").addEventListener("click", function() { runAction("format"); });
          (async () => {
            try {
              const bytes = decodeB64(WASM_B64);
              const mod = await WebAssembly.compile(bytes);
              let memRef = null, witness = "";
              const enc = new TextEncoder(), dec = new TextDecoder();
              const instance = await WebAssembly.instantiate(mod, {
                env: {
                  write(_fd, ptr, len) {
                    if (memRef) { const n = Number(len); witness += dec.decode(new Uint8Array(memRef.buffer, ptr, n)); return BigInt(n); }
                    return 0n;
                  }
                }
              });
              const { memory, __heap_base, pg_check_verify, pg_lint_source, pg_format_source, pg_run_source } = instance.exports;
              memRef = memory;
              const base = typeof __heap_base === "number" ? __heap_base : __heap_base.value;
              const srcOff = (base + 15) & ~15, outOff = srcOff + 32768, workOff = (outOff + 32768 + 15) & ~15;
              const outLenOff = (workOff + 40960 * 8 + 15) & ~15, workLenOff = outLenOff + 16;
              function putSrc(txt) {
                const mem = new Uint8Array(memory.buffer), s = enc.encode(txt);
                mem.set(s, srcOff); return { mem, len: BigInt(s.length) };
              }
              cli = {
                run(txt) { witness = ""; const { mem, len } = putSrc(txt); const p = pg_run_source(srcOff, len, outOff, 32768n, outLenOff, workOff, 40960n, workLenOff) >>> 0; const b = dec.decode(mem.subarray(outOff, outOff + (p & 0xFFFF))); return { fails: p >>> 16, text: witness.trim() ? witness.trim() + "\\n" + b : b }; },
                verify(txt) { witness = ""; const { mem, len } = putSrc(txt); const p = pg_check_verify(srcOff, len, outOff, 32768n, outLenOff, workOff, 40960n, workLenOff) >>> 0; const b = dec.decode(mem.subarray(outOff, outOff + (p & 0xFFFF))); return { fails: p >>> 16, text: witness.trim() ? witness.trim() + "\\n" + b : b }; },
                lint(txt) { const { mem, len } = putSrc(txt); const p = pg_lint_source(srcOff, len, outOff, 32768n, outLenOff) >>> 0; return { fails: p >>> 16, text: dec.decode(mem.subarray(outOff, outOff + (p & 0xFFFF))) }; },
                format(txt) { const { mem, len } = putSrc(txt); const n = pg_format_source(srcOff, len, outOff, 32768n, outLenOff) >>> 0; return dec.decode(mem.subarray(outOff, outOff + n)); }
              };
              st.textContent = "Real al Compiler WASM ready (" + (bytes.byteLength / 1024).toFixed(0) + " KiB)";
              runAction("run");
            } catch (err) {
              st.textContent = "WASM init failed"; op.textContent = String(err);
            }
          })();
        })();
        </script>
        """
    }
}
