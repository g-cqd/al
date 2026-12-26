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
                "Interactive zero-import WebAssembly (wasm32) playground for al: live checker, formatter, H_iface/H_body early-cutoff hasher, and verified kernels."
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
                span("Interactive · Zero-Import WASM32", classes: .class(DocsTheme.docsEyebrow))
                h1("al WASM Playground")
                p(
                    "Powered by a standalone ~10 KiB WebAssembly binary compiled directly from al via al build-obj -O3 --target wasm32."
                )
                .class(DocsTheme.docsLede)
            }

            rawHTML(
                interactiveHTML,
                markdownFallback:
                    "Interactive al WebAssembly (`wasm32`) playground. Run `bash docs-site/playground/build_wasm.sh` to build and test locally."
            )
        }
    }

    private static func playgroundHTML(wasmBase64: String) -> String {
        """
        <div id="al-pg-root" style="display:grid;gap:0.9rem;">
          <div style="display:flex;flex-wrap:wrap;gap:0.5rem;align-items:center;">
            <select id="al-pg-preset" style="padding:0.4rem 0.65rem;border-radius:6px;">
              <option value="clamp">Proven Midpoint (no_alloc)</option>
              <option value="contract">RUP Contract &amp; Tests</option>
              <option value="cutoff">Blank-Line / Comment Early-Cutoff</option>
              <option value="broken">Syntax &amp; Delimiter Diagnostics</option>
            </select>
            <button id="al-pg-check" type="button" style="padding:0.42rem 0.8rem;border-radius:6px;font-weight:600;cursor:pointer;">Check &amp; Hash (WASM)</button>
            <button id="al-pg-format" type="button" style="padding:0.42rem 0.8rem;border-radius:6px;cursor:pointer;">Format (WASM)</button>
            <span id="al-pg-status" style="font-size:0.82rem;opacity:0.8;">Loading WASM32…</span>
          </div>
          <textarea id="al-pg-editor" spellcheck="false" style="width:100%;min-height:240px;padding:0.75rem;border-radius:8px;font-family:ui-monospace,SFMono-Regular,Menlo,monospace;font-size:0.88rem;line-height:1.5;box-sizing:border-box;"></textarea>
          <div id="al-pg-metrics" style="display:flex;flex-wrap:wrap;gap:0.45rem;font-size:0.82rem;"></div>
          <pre id="al-pg-diag" style="margin:0;padding:0.75rem;border-radius:8px;overflow:auto;">Waiting for WebAssembly module…</pre>
          <div style="display:flex;flex-wrap:wrap;gap:0.5rem;align-items:center;">
            <strong>Verified WASM32 Kernel:</strong>
            <select id="al-pg-kernel" style="padding:0.35rem 0.6rem;border-radius:6px;">
              <option value="0">midpoint(a, b)</option>
              <option value="1">gcd(a, b)</option>
              <option value="2">fnv1a32(a, b)</option>
              <option value="3">fib(a &lt;= 46)</option>
            </select>
            <input id="al-pg-a" type="number" value="4294967280" style="width:7.5rem;padding:0.35rem;border-radius:6px;" />
            <input id="al-pg-b" type="number" value="4294967294" style="width:7.5rem;padding:0.35rem;border-radius:6px;" />
            <button id="al-pg-eval" type="button" style="padding:0.38rem 0.75rem;border-radius:6px;cursor:pointer;">Run</button>
          </div>
          <pre id="al-pg-eval-out" style="margin:0;padding:0.75rem;border-radius:8px;overflow:auto;">Click Run to invoke pg_demo_eval in WebAssembly.</pre>
        </div>
        <script>
        (function(){
          const WASM_B64 = "\(wasmBase64)";
          const PRESETS = {
            clamp: "proven mod clamp\\n\\n/// Overflow-free midpoint safe on wasm32 & arm64.\\npub fun midpoint(_ a: u32, _ b: u32) -> u32\\nspec { effects no_alloc, no_recursion }\\n{\\n(a & b) +% ((a ^ b) >> 1)\\n}\\n",
            contract: "proven mod contracts\\n\\npub fun clampScore(_ v: i64, max: i64) -> i64\\nspec {\\n    requires max >= 0\\n    ensures result >= 0 && result <= max\\n} {\\n    if v < 0 { 0 } else if v > max { max } else { v }\\n}\\n",
            cutoff: "// Add blank lines or comments — H_iface & H_body stay identical!\\nproven mod early_cutoff\\n\\npub fun addPair(_ a: i32, _ b: i32) -> i32\\nspec { requires a >= 0 }\\n{\\n    a +% b\\n}\\n",
            broken: "pub fun broken(a: i32 -> i32 {\\n    let s = \\"unterminated\\n"
          };
          const ed = document.getElementById("al-pg-editor");
          const st = document.getElementById("al-pg-status");
          const mt = document.getElementById("al-pg-metrics");
          const dg = document.getElementById("al-pg-diag");
          const eo = document.getElementById("al-pg-eval-out");
          ed.value = PRESETS.clamp;
          let cli = null, prev = null;
          function decodeB64(s) {
            const bin = atob(s);
            const u8 = new Uint8Array(bin.length);
            for (let i = 0; i < bin.length; i++) u8[i] = bin.charCodeAt(i);
            return u8;
          }
          function runCheck() {
            if (!cli) return;
            const t0 = performance.now();
            const r = cli.check(ed.value);
            const dt = (performance.now() - t0).toFixed(2);
            let cut = "cold";
            if (prev) {
              if (prev.hIface === r.hIface && prev.hBody === r.hBody) cut = "FULL CUTOFF (0 re-parse / 0 downstream)";
              else if (prev.hIface === r.hIface) cut = "IFACE CUTOFF (0 downstream)";
              else cut = "iface changed";
            }
            prev = { hIface: r.hIface, hBody: r.hBody };
            mt.textContent = (r.ok ? "OK" : r.errors + " error(s)") + " | tokens: " + r.tokens + " | funs: " + r.funs + " | specs: " + r.specs + " | H_iface: " + r.hIface + " | H_body: " + r.hBody + " | " + cut + " | " + dt + " ms";
            dg.textContent = r.diagnostics.length ? r.diagnostics.join("\\n") : "0 errors — verified in WASM32.";
          }
          function runEval() {
            if (!cli) return;
            const id = Number(document.getElementById("al-pg-kernel").value) >>> 0;
            const a = Number(document.getElementById("al-pg-a").value) >>> 0;
            const b = Number(document.getElementById("al-pg-b").value) >>> 0;
            const res = cli.evalKernel(id, a, b);
            eo.textContent = "pg_demo_eval(" + id + ", " + a + ", " + b + ") = " + res + " (0x" + res.toString(16) + ")";
          }
          document.getElementById("al-pg-preset").addEventListener("change", function(e) {
            ed.value = PRESETS[e.target.value] || PRESETS.clamp; prev = null; runCheck();
          });
          document.getElementById("al-pg-check").addEventListener("click", runCheck);
          document.getElementById("al-pg-format").addEventListener("click", function() { if (cli) { ed.value = cli.format(ed.value); runCheck(); } });
          document.getElementById("al-pg-eval").addEventListener("click", runEval);
          (async () => {
            try {
              const bytes = decodeB64(WASM_B64);
              const { instance } = await WebAssembly.instantiate(bytes);
              const { memory, __heap_base, pg_check_source, pg_format_source, pg_demo_eval } = instance.exports;
              const base = typeof __heap_base === "number" ? __heap_base : __heap_base.value;
              const srcOff = (base + 15) & ~15, outOff = srcOff + 16384, outLenOff = outOff + 16384;
              const enc = new TextEncoder(), dec = new TextDecoder();
              cli = {
                check(txt) {
                  const mem = new Uint8Array(memory.buffer), src = enc.encode(txt);
                  mem.set(src, srcOff);
                  const n = pg_check_source(srcOff, BigInt(src.length), outOff, 16384n, outLenOff);
                  return JSON.parse(dec.decode(mem.subarray(outOff, outOff + n)));
                },
                format(txt) {
                  const mem = new Uint8Array(memory.buffer), src = enc.encode(txt);
                  mem.set(src, srcOff);
                  const n = pg_format_source(srcOff, BigInt(src.length), outOff, 16384n, outLenOff);
                  return dec.decode(mem.subarray(outOff, outOff + n));
                },
                evalKernel(id, a, b) { return pg_demo_eval(id, a, b) >>> 0; }
              };
              st.textContent = "WASM32 ready (" + bytes.byteLength + " B · 0 imports)";
              runCheck(); runEval();
            } catch (err) {
              st.textContent = "WASM init failed"; dg.textContent = String(err);
            }
          })();
        })();
        </script>
        """
    }
}
