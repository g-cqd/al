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
        let b64 = String(wasmBase64.filter { !$0.isWhitespace })
        return PageMetadata(
            title: "Playground · al",
            description:
                "Interactive in-browser al compiler, SAT/RUP verifier, linter, formatter, TPDE-WASM backend, real-lexer syntax highlighter, and arbitrary-code evaluator compiled directly to WebAssembly (wasm32).",
            scripts: [
                .external(
                    path: "playground.js",
                    content: Self.playgroundScript(wasmBase64: b64)
                )
            ]
        )
    }

    var body: some View {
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
                    "Write, highlight, verify, lint, format, compile to .wasm, and execute arbitrary al code directly in your browser using al's real self-hosted compiler modules compiled to WebAssembly."
                )
                .class(DocsTheme.docsLede)
            }

            div(id: "al-pg-root", classes: .class(DocsTheme.docsPgRoot)) {
                div(classes: .class(DocsTheme.docsPgRow)) {
                    select(
                        id: "al-pg-preset",
                        classes: .class(DocsTheme.docsPgSelect),
                        .ariaLabel("Starter example")
                    ) {
                        option("Verified Contract + Tests + IO.println", value: "contracts")
                        option("Floating-Point Math (Newton sqrt)", value: "float")
                        option("Closures & Higher-Order Functions", value: "closures")
                        option("Structs, Mutating Methods & Stack Span", value: "structs")
                        option("Enums, Switch & while let", value: "enums")
                        option("Recursive Factorial + Collatz (while)", value: "collatz")
                        option("Broken Spec (Caught by SAT/RUP Verifier)", value: "liar")
                        option("Lint Rule Demo (W0032 snake_case)", value: "lint")
                    }
                    button(
                        id: "al-pg-run",
                        classes: .class(DocsTheme.docsPgBtnPrimary),
                        .type("button")
                    ) {
                        "Run (Tests & main)"
                    }
                    button(
                        id: "al-pg-wasm",
                        classes: .class(DocsTheme.docsPgBtn),
                        .type("button")
                    ) {
                        "Compile .wasm (TPDE)"
                    }
                    button(
                        id: "al-pg-verify",
                        classes: .class(DocsTheme.docsPgBtn),
                        .type("button")
                    ) {
                        "Check & Verify"
                    }
                    button(
                        id: "al-pg-lint",
                        classes: .class(DocsTheme.docsPgBtn),
                        .type("button")
                    ) {
                        "Lint"
                    }
                    button(
                        id: "al-pg-format",
                        classes: .class(DocsTheme.docsPgBtn),
                        .type("button")
                    ) {
                        "Format"
                    }
                    span("Loading compiler WASM32…", id: "al-pg-status", classes: .class(DocsTheme.docsPgStatus))
                }

                div(id: "al-pg-stage", classes: .class(.preserved("al-pg-stage"))) {
                    pre(
                        id: "al-pg-hl",
                        classes: .class(.preserved("al-pg-hl")),
                        .ariaHidden(true),
                        .hidden()
                    ) {
                        code("", id: "al-pg-hl-code")
                    }
                    textarea(
                        "",
                        id: "al-pg-editor",
                        classes: ClassList([DocsTheme.docsPgEditor, .preserved("al-pg-input")]),
                        .custom("rows", "16"),
                        .custom("spellcheck", "false"),
                        .custom("autocorrect", "off"),
                        .custom("autocapitalize", "off"),
                        .custom("autocomplete", "off"),
                        .ariaLabel("al source editor")
                    )
                }

                div(classes: ClassList([DocsTheme.docsPgRow, .preserved("al-pg-head")])) {
                    strong("Output", id: "al-pg-out-title")
                    span("Ready", id: "al-pg-badge", classes: .class(DocsTheme.docsPgStatus))
                }

                pre(id: "al-pg-out", classes: .class(DocsTheme.docsPgOutput)) {
                    "Instantiating real al compiler in WebAssembly…"
                }
            }
        }
    }

    private static func playgroundScript(wasmBase64: String) -> String {
        """
        (function(){
          const WASM_B64 = "\(wasmBase64)";
          const PRESETS = {
            contracts: "proven mod app.score\\n\\n/// Keeps value within 0...max, verified by al's SAT/RUP prover in WASM.\\npub fun clampScore(_ value: i64, max: i64) -> i64\\nspec {\\n    requires max >= 0\\n    ensures result >= 0 && result <= max\\n} {\\n    if value < 0 {\\n        0\\n    } else if value > max {\\n        max\\n    } else {\\n        value\\n    }\\n}\\n\\npub fun main() -> i32 {\\n    let s: i64 = clampScore(142, max: 100)\\n    IO.println(\\"clamped score = \\\\(s)\\")\\n    0\\n}\\n\\ntest \\"clampScore enforces bounds\\" {\\n    expect(clampScore(-5, max: 100) == 0)\\n    expect(clampScore(42, max: 100) == 42)\\n    expect(clampScore(150, max: 100) == 100)\\n}\\n",
            float: "proven mod app.float_math\\n\\npub fun newtonSqrt(_ x: f64) -> f64 {\\n    if x <= 0.0 { return 0.0 }\\n    var g: f64 = x > 1.0 ? x * 0.5 : 1.0\\n    for _i in 0..16 {\\n        g = 0.5 * (g + x / g)\\n    }\\n    g\\n}\\n\\npub fun circleArea(_ r: f64) -> f64 {\\n    3.141592653589793 * r * r\\n}\\n\\npub fun main() -> i32 {\\n    let s2: f64 = newtonSqrt(2.0)\\n    let area: f64 = circleArea(2.0)\\n    let nz: f64 = -0.0\\n    IO.println(\\"sqrt(2) = \\\\(s2), area(2) = \\\\(area), negZero = \\\\(nz)\\")\\n    0\\n}\\n\\ntest \\"Newton sqrt, f32/f64/i64 casts, and exact -0.0 execute in WASM\\" {\\n    let s2: f64 = newtonSqrt(2.0)\\n    expect((s2 * s2 - 2.0).abs < 1e-12)\\n    expect((newtonSqrt(9.0) as i64) == 3)\\n    let f: f32 = 3.5 as f32\\n    expect((f as f64) == 3.5)\\n    let nz: f64 = -0.0\\n    expect(nz == 0.0 && nz.bitPattern == 0x8000_0000_0000_0000)\\n}\\n",
            closures: "proven mod app.closures\\n\\npub fun applyTwice(_ x: i64, fn: (i64) -> i64) -> i64 {\\n    fn(fn(x))\\n}\\n\\npub fun mapSum(_ xs: Span<i64>, fn: (i64) -> i64) -> i64 {\\n    var acc: i64 = 0\\n    for i in 0..xs.count {\\n        acc +%= fn(xs[i])\\n    }\\n    acc\\n}\\n\\npub fun main() -> i32 {\\n    let factor: i64 = 3\\n    let bias: i64 = 1\\n    let affine = { [factor, bias] (_ x: i64) -> i64 in x *% factor +% bias }\\n    let t: i64 = applyTwice(2, fn: affine)\\n    let xs: Span<i64> = [1, 2, 3, 4]\\n    let ms: i64 = mapSum(xs, fn: { [factor] (_ x: i64) -> i64 in x *% factor })\\n    IO.println(\\"applyTwice=\\\\(t) mapSum=\\\\(ms)\\")\\n    0\\n}\\n\\ntest \\"capturing closures & higher-order functions execute in WASM\\" {\\n    let factor: i64 = 3\\n    let bias: i64 = 1\\n    let affine = { [factor, bias] (_ x: i64) -> i64 in x *% factor +% bias }\\n    expect(affine(5) == 16 && applyTwice(2, fn: affine) == 22)\\n    let xs: Span<i64> = [1, 2, 3, 4]\\n    expect(mapSum(xs, fn: { [factor] (_ x: i64) -> i64 in x *% factor }) == 30)\\n    expect(applyTwice(3) { x in x +% 1 } == 5)\\n}\\n",
            structs: "proven mod app.geometry\\n\\npub struct Point {\\n    pub var x: i64\\n    pub var y: i64\\n\\n    pub fun distSq() -> i64 {\\n        (self.x *% self.x) +% (self.y *% self.y)\\n    }\\n\\n    pub mutating fun moveBy(dx: i64, dy: i64) {\\n        self.x +%= dx\\n        self.y +%= dy\\n    }\\n}\\n\\npub fun main() -> i32 {\\n    var p = Point(x: 3, y: 4)\\n    p.moveBy(dx: 2, dy: 8)\\n    let d: i64 = p.distSq()\\n    var buf = Span<i64>(stack: 8)\\n    var sum: i64 = 0\\n    for i in 0..buf.count {\\n        buf[i] = ((i as i64) +% 1) *% ((i as i64) +% 1)\\n        sum +%= buf[i]\\n    }\\n    IO.println(\\"distSq=\\\\(d) sumSquares8=\\\\(sum)\\")\\n    0\\n}\\n\\ntest \\"structs, mutating methods, and Spans execute in WASM\\" {\\n    var p = Point(x: 3, y: 4)\\n    p.x = 6\\n    p.moveBy(dx: 0, dy: 4)\\n    expect(p.distSq() == 100)\\n    let xs: Span<i64> = [10, 20, 30]\\n    expect(xs.count == 3 && xs[0] +% xs[1] +% xs[2] == 60)\\n}\\n",
            enums: "proven mod app.status\\n\\npub enum Status: u8 {\\n    case ok = 1\\n    case warn = 2\\n    case err = 3\\n}\\n\\npub fun score(_ s: Status) -> i64 {\\n    switch s {\\n        case .ok { 100 }\\n        case .warn, .err { 10 }\\n        default { 0 }\\n    }\\n}\\n\\npub fun nextStep(_ n: i64) -> i64? {\\n    if n <= 0 { return nil }\\n    n\\n}\\n\\npub fun main() -> i32 {\\n    var cur: i64 = 5\\n    var acc: i64 = 0\\n    while let v = nextStep(cur) limit 32 {\\n        acc +%= v\\n        cur -%= 1\\n    }\\n    let s: i64 = score(Status.ok) +% score(.err)\\n    IO.println(\\"statusScore=\\\\(s) countdown5=\\\\(acc)\\")\\n    0\\n}\\n\\ntest \\"enums, switch, and while let run dynamically\\" {\\n    expect(Status.ok.rawValue == 1 && score(.ok) == 100)\\n    expect((nextStep(0) ?? 42) == 42)\\n}\\n",
            collatz: "proven mod app.collatz\\n\\npub struct MathBox {\\n    pub static fun collatzSteps(_ start: i64) -> i64 {\\n        var n: i64 = start\\n        var steps: i64 = 0\\n        while n > 1 limit 256 {\\n            if n % 2 == 0 {\\n                n = n / 2\\n            } else {\\n                n = n *% 3 +% 1\\n            }\\n            steps +%= 1\\n        }\\n        steps\\n    }\\n}\\n\\npub fun fact(_ n: i64) -> i64 {\\n    if n <= 1 { 1 } else { n *% fact(n -% 1) }\\n}\\n\\npub fun main() -> i32 {\\n    let f: i64 = fact(7)\\n    let c: i64 = MathBox.collatzSteps(27)\\n    IO.println(\\"fact(7)=\\\\(f) collatz(27)=\\\\(c)\\")\\n    0\\n}\\n\\ntest \\"factorial & Collatz execute dynamically\\" {\\n    expect(fact(7) == 5040)\\n    expect(MathBox.collatzSteps(27) == 111)\\n}\\n",
            liar: "proven mod app.liar\\n\\n/// Intentionally violates its ensures postcondition — click Check & Verify!\\npub fun badClamp(_ value: i64, max: i64) -> i64\\nspec {\\n    requires max >= 0\\n    ensures result >= 0 && result <= max\\n} {\\n    value\\n}\\n",
            lint: "proven mod app.style_demo\\n\\npub fun bad_snake_name(_ x: i64) -> i64 {\\nx +% 1\\n}\\n\\ntest \\"runs but triggers W0032 lint\\" {\\n    expect(bad_snake_name(41) == 42)\\n}\\n"
          };
          const TOK_CLS = ["", "tok-kw", "tok-type", "tok-fn", "tok-prop", "tok-string", "tok-num", "tok-attr", "tok-comment"];
          const ed = document.getElementById("al-pg-editor");
          const hlPre = document.getElementById("al-pg-hl");
          const hlCode = document.getElementById("al-pg-hl-code");
          const st = document.getElementById("al-pg-status");
          const ot = document.getElementById("al-pg-out-title");
          const bg = document.getElementById("al-pg-badge");
          const op = document.getElementById("al-pg-out");
          if (!ed || !hlPre || !hlCode || !st || !ot || !bg || !op) return;
          const utf8Dec = new TextDecoder();
          let hlEnabled = false;
          if (typeof CSSStyleSheet === "function" && "adoptedStyleSheets" in document) {
            try {
              const sheet = new CSSStyleSheet();
              sheet.replaceSync([
                ".al-pg-head{justify-content:space-between}",
                ".al-pg-stage{position:relative;height:24rem;min-height:15rem;resize:vertical;overflow:hidden;border-radius:8px;border:1px solid var(--rule);background:var(--surface)}",
                ".al-pg-stage:focus-within{outline:2px solid var(--fg);outline-offset:1px}",
                ".al-pg-hl,.al-pg-stage .al-pg-input{position:absolute;inset:0;width:100%;height:100%;min-height:0;margin:0;padding:0.75rem;border:0;border-radius:0;box-sizing:border-box;overflow:auto;font-family:var(--font-mono);font-size:0.88rem;line-height:1.5;letter-spacing:0;tab-size:4;white-space:pre;overflow-wrap:normal;word-break:normal;scrollbar-gutter:stable}",
                ".al-pg-hl{pointer-events:none;background:transparent;color:var(--fg)}",
                ".al-pg-hl code{font:inherit;background:transparent;border:0;padding:0;color:inherit}",
                ".al-pg-stage .al-pg-input{resize:none;background:transparent;color:transparent;-webkit-text-fill-color:transparent;caret-color:var(--fg);outline:none}",
                ".al-pg-stage .al-pg-input::selection{background:color-mix(in oklab,var(--fg) 22%,transparent)}",
                ".al-pg-hl .tok-kw{color:light-dark(#9b2393,#fc5fa3);font-weight:400}",
                ".al-pg-hl .tok-type{color:light-dark(#0f68a0,#5dd8ff)}",
                ".al-pg-hl .tok-fn{color:light-dark(#2c666d,#72c7b4)}",
                ".al-pg-hl .tok-prop{color:light-dark(#2e5082,#a5bef0)}",
                ".al-pg-hl .tok-string{color:light-dark(#c41a16,#fc6a5d)}",
                ".al-pg-hl .tok-num{color:light-dark(#1c00cf,#d9c878)}",
                ".al-pg-hl .tok-attr{color:light-dark(#7a4018,#fd9c4f)}",
                ".al-pg-hl .tok-comment{color:var(--muted);font-style:italic}"
              ].join("\\n"));
              document.adoptedStyleSheets = document.adoptedStyleSheets.concat([sheet]);
              hlPre.hidden = false;
              hlEnabled = true;
            } catch (_e) {}
          }
          ed.value = PRESETS.contracts;
          let cli = null;
          function syncScroll() {
            if (!hlEnabled) return;
            hlPre.scrollTop = ed.scrollTop;
            hlPre.scrollLeft = ed.scrollLeft;
          }
          function renderHighlight() {
            if (!hlEnabled) return;
            const txt = ed.value;
            if (!cli) {
              hlCode.textContent = txt.endsWith("\\n") ? txt + " " : txt;
              syncScroll();
              return;
            }
            const { bytes, spans } = cli.tokenize(txt);
            const frag = document.createDocumentFragment();
            let cur = 0;
            for (let i = 0; i < spans.length; i += 2) {
              const off = spans[i];
              const w1 = spans[i + 1];
              const len = w1 >>> 8;
              const cls = TOK_CLS[w1 & 0xFF] || "";
              if (off > cur) frag.appendChild(document.createTextNode(utf8Dec.decode(bytes.subarray(cur, off))));
              const text = utf8Dec.decode(bytes.subarray(off, off + len));
              if (cls) {
                const sp = document.createElement("span");
                sp.className = cls;
                sp.textContent = text;
                frag.appendChild(sp);
              } else {
                frag.appendChild(document.createTextNode(text));
              }
              cur = off + len;
            }
            if (cur < bytes.length) frag.appendChild(document.createTextNode(utf8Dec.decode(bytes.subarray(cur))));
            if (txt.endsWith("\\n")) frag.appendChild(document.createTextNode(" "));
            hlCode.replaceChildren(frag);
            syncScroll();
          }
          renderHighlight();
          ed.addEventListener("input", renderHighlight);
          ed.addEventListener("scroll", syncScroll);
          ed.addEventListener("keydown", function(e) {
            if (e.key === "Tab" && !e.shiftKey) {
              e.preventDefault();
              const s = ed.selectionStart, end = ed.selectionEnd;
              ed.value = ed.value.slice(0, s) + "    " + ed.value.slice(end);
              ed.selectionStart = ed.selectionEnd = s + 4;
              renderHighlight();
            }
          });
          function decodeB64(s) {
            const bin = atob(s), u8 = new Uint8Array(bin.length);
            for (let i = 0; i < bin.length; i++) u8[i] = bin.charCodeAt(i);
            return u8;
          }
          async function runAction(kind) {
            if (!cli) return;
            const t0 = performance.now();
            if (kind === "wasm") {
              const wasmBytes = cli.compileWasm(ed.value);
              const dt = (performance.now() - t0).toFixed(1);
              ot.textContent = "Zero-LLVM TPDE-WASM Compile & Native JIT";
              if (wasmBytes.length === 0 || !WebAssembly.validate(wasmBytes)) {
                bg.textContent = "Fallback to AST eval · " + dt + " ms";
                op.textContent = "Module uses features outside TPDE-WASM subset (e.g. IO.println/structs/floats/closures); use Run for full AST execution.";
                return;
              }
              const { instance } = await WebAssembly.instantiate(wasmBytes);
              const fns = Object.keys(instance.exports).filter(function(k) { return typeof instance.exports[k] === "function"; });
              const lines = ["Compiled " + wasmBytes.length + " B valid WebAssembly 1.0 binary in " + dt + " ms (ZERO LLVM)!", "Exports: " + fns.join(", ")];
              if (typeof instance.exports.main === "function") lines.push("main() -> " + instance.exports.main());
              bg.textContent = wasmBytes.length + " B .wasm · " + dt + " ms";
              op.textContent = lines.join("\\n");
              return;
            }
            if (kind === "format") {
              ed.value = cli.format(ed.value);
              renderHighlight();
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
            ed.value = PRESETS[e.target.value] || PRESETS.contracts;
            renderHighlight();
            runAction("run");
          });
          document.getElementById("al-pg-run").addEventListener("click", function() { runAction("run"); });
          document.getElementById("al-pg-wasm").addEventListener("click", function() { runAction("wasm"); });
          document.getElementById("al-pg-verify").addEventListener("click", function() { runAction("verify"); });
          document.getElementById("al-pg-lint").addEventListener("click", function() { runAction("lint"); });
          document.getElementById("al-pg-format").addEventListener("click", function() { runAction("format"); });
          (async () => {
            try {
              const bytes = decodeB64(WASM_B64);
              const mod = await WebAssembly.compile(bytes);
              let memRef = null, bumpPtr = 0, witness = "";
              const enc = new TextEncoder(), dec = new TextDecoder();
              const instance = await WebAssembly.instantiate(mod, {
                env: {
                  write(_fd, ptr, len) {
                    if (memRef) { const n = Number(len); witness += dec.decode(new Uint8Array(memRef.buffer, ptr, n)); return BigInt(n); }
                    return 0n;
                  },
                  calloc(nmemb, size) {
                    if (!memRef) return 0;
                    const need = Number(nmemb) * Number(size);
                    const ptr = (bumpPtr + 15) & ~15;
                    const end = ptr + need;
                    if (end > memRef.buffer.byteLength) memRef.grow(Math.ceil((end - memRef.buffer.byteLength) / 65536));
                    new Uint8Array(memRef.buffer, ptr, need).fill(0);
                    bumpPtr = end;
                    return ptr;
                  },
                  free(_ptr) {}
                }
              });
              const { memory, __heap_base, pg_check_verify, pg_lint_source, pg_format_source, pg_run_source, pg_compile_wasm, pg_tokenize } = instance.exports;
              memRef = memory;
              const base = typeof __heap_base === "number" ? __heap_base : __heap_base.value;
              const srcOff = (base + 15) & ~15, outOff = srcOff + 32768, workOff = (outOff + 32768 + 15) & ~15;
              const outLenOff = (workOff + 40960 * 8 + 15) & ~15, workLenOff = outLenOff + 16;
              bumpPtr = (workLenOff + 64 + 15) & ~15;
              function putSrc(txt) {
                const mem = new Uint8Array(memory.buffer), s = enc.encode(txt);
                if (s.length > 32768) throw new Error("Source exceeds 32 KiB playground buffer");
                mem.set(s, srcOff); return { mem, bytes: s, len: s.length };
              }
              cli = {
                tokenize(txt) { const { bytes, len } = putSrc(txt); const n = pg_tokenize(srcOff, len, outOff, 32768, outLenOff) >>> 0; return { bytes, spans: new Uint32Array(memory.buffer, outOff, n >>> 2).slice() }; },
                run(txt) { witness = ""; const { mem, len } = putSrc(txt); const p = pg_run_source(srcOff, len, outOff, 32768, outLenOff, workOff, 40960, workLenOff) >>> 0; const b = dec.decode(mem.subarray(outOff, outOff + (p & 0xFFFF))); return { fails: p >>> 16, text: witness.trim() ? witness.trim() + "\\n" + b : b }; },
                compileWasm(txt) { const saved = bumpPtr; const { len } = putSrc(txt); const n = pg_compile_wasm(srcOff, len, outOff, 32768, outLenOff, workOff, 40960, workLenOff) >>> 0; const out = new Uint8Array(memory.buffer, outOff, n).slice(); bumpPtr = saved; return out; },
                verify(txt) { witness = ""; const { mem, len } = putSrc(txt); const p = pg_check_verify(srcOff, len, outOff, 32768, outLenOff, workOff, 40960, workLenOff) >>> 0; const b = dec.decode(mem.subarray(outOff, outOff + (p & 0xFFFF))); return { fails: p >>> 16, text: witness.trim() ? witness.trim() + "\\n" + b : b }; },
                lint(txt) { const { mem, len } = putSrc(txt); const p = pg_lint_source(srcOff, len, outOff, 32768, outLenOff) >>> 0; return { fails: p >>> 16, text: dec.decode(mem.subarray(outOff, outOff + (p & 0xFFFF))) }; },
                format(txt) { const { mem, len } = putSrc(txt); const n = pg_format_source(srcOff, len, outOff, 32768, outLenOff) >>> 0; return dec.decode(mem.subarray(outOff, outOff + n)); }
              };
              st.textContent = "Real al Compiler WASM ready (" + (bytes.byteLength / 1024).toFixed(0) + " KiB)";
              renderHighlight();
              runAction("run");
            } catch (err) {
              st.textContent = "WASM init failed"; op.textContent = String(err);
            }
          })();
        })();
        """
    }
}
