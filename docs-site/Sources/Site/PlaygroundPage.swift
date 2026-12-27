internal import Ampersand
internal import Esperluette

struct PlaygroundWasmStore: SiteStore {
    static var provider: some DataProvider<[UInt8]> {
        FileProvider<[UInt8]>.bytes("playground/al_playground.wasm")
    }

    static var defaultValue: [UInt8] { [] }
}

@Page("/playground")
struct PlaygroundPage: StyledPage {
    @Store(PlaygroundWasmStore.self) private var wasmBytes

    private static let pgHead = CSSClass("al-pg-head", preserveName: true)
    private static let pgStage = CSSClass("al-pg-stage", preserveName: true)
    private static let pgHighlightActive = CSSClass("al-pg-hl-on", preserveName: true)
    private static let pgHighlight = CSSClass("al-pg-hl", preserveName: true)
    private static let pgInputOverlay = CSSClass("al-pg-input", preserveName: true)

    private static let tokenPalette: [(token: String, light: String, dark: String)] = [
        ("tok-type", "#0f68a0", "#5dd8ff"),
        ("tok-fn", "#2c666d", "#72c7b4"),
        ("tok-prop", "#2e5082", "#a5bef0"),
        ("tok-string", "#c41a16", "#fc6a5d"),
        ("tok-num", "#1c00cf", "#d9c878"),
        ("tok-attr", "#7a4018", "#fd9c4f")
    ]

    private static let contractsPreset = """
        proven mod app.score

        /// Keeps value within 0...max, verified by al's SAT/RUP prover in WASM.
        pub fun clampScore(_ value: i64, max: i64) -> i64
        spec {
            requires max >= 0
            ensures result >= 0 && result <= max
        } {
            if value < 0 {
                0
            } else if value > max {
                max
            } else {
                value
            }
        }

        pub fun main() -> i32 {
            let s: i64 = clampScore(142, max: 100)
            IO.println("clamped score = \\(s)")
            0
        }

        test "clampScore enforces bounds" {
            expect(clampScore(-5, max: 100) == 0)
            expect(clampScore(42, max: 100) == 42)
            expect(clampScore(150, max: 100) == 100)
        }

        """

    private static let editorTokenRules: [CodeTokenRule] = {
        let kw = [
            "proven", "mod", "use", "pub", "private", "internal", "static", "mutating",
            "consuming", "borrowing", "inout", "linear", "actor", "protocol", "trait",
            "extension", "where", "fun", "type", "struct", "enum", "case", "switch",
            "default", "let", "var", "if", "else", "for", "while", "guard", "break",
            "continue", "return", "defer", "in", "as", "is", "true", "false", "nil",
            "self", "Self", "spec", "requires", "ensures", "invariant", "effects",
            "limit", "result", "test", "suite", "try", "catch", "throw", "throws",
            "async", "await", "unsafe", "extern", "target", "import"
        ].joined(separator: "|")
        let prims = "i8|i16|i32|i64|u8|u16|u32|u64|usize|isize|f32|f64|bool|void|never|Str"
        return [
            CodeTokenRule(tokenClass: CSSClass("tok-comment", preserveName: true), pattern: #"\/\/[^\n]*|\/\*[\s\S]*?\*\/"#),
            CodeTokenRule(tokenClass: CSSClass("tok-string", preserveName: true), pattern: #"b?"(?:\\.|[^"\\])*""#),
            CodeTokenRule(tokenClass: CSSClass("tok-attr", preserveName: true), pattern: #"[@#][A-Za-z_][A-Za-z0-9_]*"#),
            CodeTokenRule(tokenClass: CSSClass("tok-kw", preserveName: true), pattern: #"\b(?:\#(kw))\b"#),
            CodeTokenRule(tokenClass: CSSClass("tok-type", preserveName: true), pattern: #"\b(?:\#(prims)|[A-Z][A-Za-z0-9_]*)\b"#),
            CodeTokenRule(tokenClass: CSSClass("tok-fn", preserveName: true), pattern: #"\b[a-z_][A-Za-z0-9_]*(?=\s*\()"#),
            CodeTokenRule(tokenClass: CSSClass("tok-num", preserveName: true), pattern: #"\b(?:0x[0-9a-fA-F_]+|[0-9][0-9_]*(?:\.[0-9_]+)?(?:[eE][+-]?[0-9_]+)?)\b"#)
        ]
    }()

    private static let codeSignal = Signal<String>("al-pg-code", initial: contractsPreset)

    var metadata: PageMetadata {
        PageMetadata(
            title: "Playground · al",
            description:
                "Interactive in-browser al compiler, SAT/RUP verifier, linter, formatter, TPDE-WASM backend, real-lexer syntax highlighter, and arbitrary-code evaluator streamed as native WebAssembly (wasm32).",
            scripts: [
                .external(
                    path: "playground.js",
                    content: Self.playgroundScript
                )
            ],
            assets: [
                .wasm(
                    path: "al-playground.wasm",
                    bytes: wasmBytes,
                    identifier: "al-wasm",
                    preload: true
                )
            ]
        )
    }

    var styleSheet: StyleSheet? {
        let selBg: CSSColor = .colorMix(in: .oklab, .var(ThemeVars.fg), 22, .transparent)
        let fgVar = "var(\(ThemeVars.fg.name.rawValue))"
        let stageInputSel: CSSSelector = .class(Self.pgStage) >> .class(Self.pgInputOverlay)
        let activeInputSel: CSSSelector = .compound([.class(Self.pgStage), .class(Self.pgHighlightActive)])
            >> .class(Self.pgInputOverlay)
        return StyleSheet {
            Layer(.components) {
                Rule(DocsTheme.docsPgRoot) {
                    display(.grid)
                    gap(0.9.rem)
                }
                Rule(DocsTheme.docsPgRow) {
                    display(.flex)
                    flexWrap(.wrap)
                    gap(0.5.rem)
                    alignItems(.center)
                }
                Rule(Self.pgHead) {
                    justifyContent(.spaceBetween)
                }
                Rule(DocsTheme.docsPgSelect) {
                    padding(0.4.rem, 0.65.rem)
                    borderRadius(6.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface)
                    color(ThemeVars.fg)
                }
                Rule(DocsTheme.docsPgBtn) {
                    padding(0.42.rem, 0.8.rem)
                    borderRadius(6.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface)
                    color(ThemeVars.fg)
                    cursor(.pointer)
                }
                Rule(DocsTheme.docsPgBtnPrimary) {
                    padding(0.42.rem, 0.8.rem)
                    borderRadius(6.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface2)
                    color(ThemeVars.fg)
                    fontWeight(.semibold)
                    cursor(.pointer)
                }
                Rule(DocsTheme.docsPgStatus) {
                    fontSize(0.82.rem)
                    color(ThemeVars.muted)
                }
                Rule(DocsTheme.docsPgEditor) {
                    width(100.pct)
                    minHeight(15.rem)
                    padding(0.75.rem)
                    borderRadius(8.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface)
                    color(ThemeVars.fg)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.88.rem)
                    lineHeight(.unitless(1.5))
                    boxSizing(.borderBox)
                }
                Rule(Self.pgStage) {
                    position(.relative)
                    height(24.rem)
                    minHeight(15.rem)
                    custom("resize", "vertical")
                    overflow(.hidden)
                    borderRadius(8.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface)
                    Qualifier(.pseudoClass("focus-within")) {
                        outline(2.px, .solid, .var(ThemeVars.fg))
                        outlineOffset(1.px)
                    }
                }
                Rule(.class(Self.pgHighlight), stageInputSel) {
                    position(.absolute)
                    inset(.zero)
                    width(100.pct)
                    height(100.pct)
                    minHeight(.zero)
                    margin(.zero)
                    padding(0.75.rem)
                    border(.zero, .none, .transparent)
                    borderRadius(.zero)
                    boxSizing(.borderBox)
                    overflow(.auto)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.88.rem)
                    lineHeight(.unitless(1.5))
                    letterSpacing(.zero)
                    tabSize(4)
                    whiteSpace(.pre)
                    overflowWrap(.normal)
                    custom("word-break", "normal")
                    custom("scrollbar-gutter", "stable")
                }
                Rule(Self.pgHighlight) {
                    pointerEvents(.none)
                    background(.transparent)
                    color(ThemeVars.fg)
                }
                Rule(stageInputSel) {
                    custom("resize", "none")
                    background(.transparent)
                    custom("outline", "none")
                }
                Rule(activeInputSel, preserved: true) {
                    color(.transparent)
                    custom("-webkit-text-fill-color", "transparent")
                    custom("caret-color", fgVar)
                    Qualifier(.pseudoElement("selection")) {
                        background(selBg)
                    }
                }
                Rule(.class(Self.pgHighlight) >> .class(.preserved("tok-kw")), preserved: true) {
                    color(.lightDark(.validatedHex("#9b2393"), .validatedHex("#fc5fa3")))
                    fontWeight(.regular)
                }
                for (token, light, dark) in Self.tokenPalette {
                    Rule(.class(Self.pgHighlight) >> .class(.preserved(token)), preserved: true) {
                        color(.lightDark(.validatedHex(light), .validatedHex(dark)))
                    }
                }
                Rule(.class(Self.pgHighlight) >> .class(.preserved("tok-comment")), preserved: true) {
                    color(ThemeVars.muted)
                    fontStyle(.italic)
                }
                Rule(DocsTheme.docsPgOutput) {
                    margin(.zero)
                    padding(0.75.rem)
                    borderRadius(8.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface)
                    overflow(.auto)
                }
            }
        }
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
                    "Write, highlight, verify, lint, format, compile to .wasm, and execute arbitrary al code directly in your browser using al's real self-hosted compiler modules streamed as WebAssembly."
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
                    span("Streaming compiler WASM32…", id: "al-pg-status", classes: .class(DocsTheme.docsPgStatus))
                }

                LiveCodeEditor(
                    id: "al-pg-stage",
                    code: Self.codeSignal,
                    label: "al source editor",
                    tabWidth: 4,
                    rules: Self.editorTokenRules,
                    containerClasses: [Self.pgStage],
                    textareaClasses: [DocsTheme.docsPgEditor, Self.pgInputOverlay],
                    overlayClasses: [Self.pgHighlight]
                )

                div(classes: ClassList([DocsTheme.docsPgRow, Self.pgHead])) {
                    strong("Output", id: "al-pg-out-title")
                    span("Ready", id: "al-pg-badge", classes: .class(DocsTheme.docsPgStatus))
                }

                pre(id: "al-pg-out", classes: .class(DocsTheme.docsPgOutput)) {
                    "Streaming real al compiler in WebAssembly…"
                }
            }
        }
    }

    private static let playgroundScript = """
        (function(){
          const PRESETS = {
            contracts: "proven mod app.score\\n\\n/// Keeps value within 0...max, verified by al's SAT/RUP prover in WASM.\\npub fun clampScore(_ value: i64, max: i64) -> i64\\nspec {\\n    requires max >= 0\\n    ensures result >= 0 && result <= max\\n} {\\n    if value < 0 {\\n        0\\n    } else if value > max {\\n        max\\n    } else {\\n        value\\n    }\\n}\\n\\npub fun main() -> i32 {\\n    let s: i64 = clampScore(142, max: 100)\\n    IO.println(\\"clamped score = \\\\(s)\\")\\n    0\\n}\\n\\ntest \\"clampScore enforces bounds\\" {\\n    expect(clampScore(-5, max: 100) == 0)\\n    expect(clampScore(42, max: 100) == 42)\\n    expect(clampScore(150, max: 100) == 100)\\n}\\n",
            float: "proven mod app.float_math\\n\\npub fun newtonSqrt(_ x: f64) -> f64 {\\n    if x <= 0.0 { return 0.0 }\\n    var g: f64 = x > 1.0 ? x * 0.5 : 1.0\\n    for _i in 0..16 {\\n        g = 0.5 * (g + x / g)\\n    }\\n    g\\n}\\n\\npub fun circleArea(_ r: f64) -> f64 {\\n    3.141592653589793 * r * r\\n}\\n\\npub fun main() -> i32 {\\n    let s2: f64 = newtonSqrt(2.0)\\n    let area: f64 = circleArea(2.0)\\n    let nz: f64 = -0.0\\n    IO.println(\\"sqrt(2) = \\\\(s2), area(2) = \\\\(area), negZero = \\\\(nz)\\")\\n    0\\n}\\n\\ntest \\"Newton sqrt, f32/f64/i64 casts, and exact -0.0 execute in WASM\\" {\\n    let s2: f64 = newtonSqrt(2.0)\\n    expect((s2 * s2 - 2.0).abs < 1e-12)\\n    expect((newtonSqrt(9.0) as i64) == 3)\\n    let f: f32 = 3.5 as f32\\n    expect((f as f64) == 3.5)\\n    let nz: f64 = -0.0\\n    expect(nz == 0.0 && nz.bitPattern == 0x8000_0000_0000_0000)\\n}\\n",
            closures: "proven mod app.closures\\n\\npub fun applyTwice(_ x: i64, fn: (i64) -> i64) -> i64 {\\n    fn(fn(x))\\n}\\n\\npub fun mapSum(_ xs: Span<i64>, fn: (i64) -> i64) -> i64 {\\n    var acc: i64 = 0\\n    for i in 0..xs.count {\\n        acc +%= fn(xs[i])\\n    }\\n    acc\\n}\\n\\npub fun triple(_ x: i64) -> i64 { x *% 3 }\\npub fun inc(_ x: i64) -> i64 { x +% 1 }\\n\\npub fun main() -> i32 {\\n    let factor: i64 = 3\\n    let bias: i64 = 1\\n    let affine = { [factor, bias] (_ x: i64) -> i64 in x *% factor +% bias }\\n    let a: i64 = affine(5)\\n    let t: i64 = applyTwice(3, fn: inc)\\n    let xs: Span<i64> = [1, 2, 3, 4]\\n    let ms: i64 = mapSum(xs, fn: triple)\\n    IO.println(\\"affine=\\\\(a) applyTwice=\\\\(t) mapSum=\\\\(ms)\\")\\n    0\\n}\\n\\ntest \\"capturing closures & higher-order functions execute natively in WASM JIT\\" {\\n    let factor: i64 = 3\\n    let bias: i64 = 1\\n    let affine = { [factor, bias] (_ x: i64) -> i64 in x *% factor +% bias }\\n    expect(affine(5) == 16 && applyTwice(3, fn: inc) == 5)\\n    let xs: Span<i64> = [1, 2, 3, 4]\\n    expect(mapSum(xs, fn: triple) == 30)\\n}\\n",
            structs: "proven mod app.geometry\\n\\npub struct Point {\\n    pub var x: i64\\n    pub var y: i64\\n\\n    pub fun distSq() -> i64 {\\n        (self.x *% self.x) +% (self.y *% self.y)\\n    }\\n\\n    pub mutating fun moveBy(dx: i64, dy: i64) {\\n        self.x +%= dx\\n        self.y +%= dy\\n    }\\n}\\n\\npub fun main() -> i32 {\\n    var p = Point(x: 3, y: 4)\\n    p.moveBy(dx: 2, dy: 8)\\n    let d: i64 = p.distSq()\\n    var buf = Span<i64>(stack: 8)\\n    var sum: i64 = 0\\n    for i in 0..buf.count {\\n        buf[i] = ((i as i64) +% 1) *% ((i as i64) +% 1)\\n        sum +%= buf[i]\\n    }\\n    IO.println(\\"distSq=\\\\(d) sumSquares8=\\\\(sum)\\")\\n    0\\n}\\n\\ntest \\"structs, mutating methods, and Spans execute in WASM\\" {\\n    var p = Point(x: 3, y: 4)\\n    p.x = 6\\n    p.moveBy(dx: 0, dy: 4)\\n    expect(p.distSq() == 100)\\n    let xs: Span<i64> = [10, 20, 30]\\n    expect(xs.count == 3 && xs[0] +% xs[1] +% xs[2] == 60)\\n}\\n",
            enums: "proven mod app.status\\n\\npub enum Status: u8 {\\n    case ok = 1\\n    case warn = 2\\n    case err = 3\\n}\\n\\npub fun score(_ s: Status) -> i64 {\\n    switch s {\\n        case .ok { 100 }\\n        case .warn, .err { 10 }\\n        default { 0 }\\n    }\\n}\\n\\npub fun nextStep(_ n: i64) -> i64? {\\n    if n <= 0 { return nil }\\n    n\\n}\\n\\npub fun main() -> i32 {\\n    var cur: i64 = 5\\n    var acc: i64 = 0\\n    while let v = nextStep(cur) limit 32 {\\n        acc +%= v\\n        cur -%= 1\\n    }\\n    let s: i64 = score(Status.ok) +% score(.err)\\n    IO.println(\\"statusScore=\\\\(s) countdown5=\\\\(acc)\\")\\n    0\\n}\\n\\ntest \\"enums, switch, and while let run dynamically\\" {\\n    expect(Status.ok.rawValue == 1 && score(.ok) == 100)\\n    expect((nextStep(0) ?? 42) == 42)\\n}\\n",
            collatz: "proven mod app.collatz\\n\\npub struct MathBox {\\n    pub static fun collatzSteps(_ start: i64) -> i64 {\\n        var n: i64 = start\\n        var steps: i64 = 0\\n        while n > 1 limit 256 {\\n            if n % 2 == 0 {\\n                n = n / 2\\n            } else {\\n                n = n *% 3 +% 1\\n            }\\n            steps +%= 1\\n        }\\n        steps\\n    }\\n}\\n\\npub fun fact(_ n: i64) -> i64 {\\n    if n <= 1 { 1 } else { n *% fact(n -% 1) }\\n}\\n\\npub fun main() -> i32 {\\n    let f: i64 = fact(7)\\n    let c: i64 = MathBox.collatzSteps(27)\\n    IO.println(\\"fact(7)=\\\\(f) collatz(27)=\\\\(c)\\")\\n    0\\n}\\n\\ntest \\"factorial & Collatz execute dynamically\\" {\\n    expect(fact(7) == 5040)\\n    expect(MathBox.collatzSteps(27) == 111)\\n}\\n",
            liar: "proven mod app.liar\\n\\n/// Intentionally violates its ensures postcondition — click Check & Verify!\\npub fun badClamp(_ value: i64, max: i64) -> i64\\nspec {\\n    requires max >= 0\\n    ensures result >= 0 && result <= max\\n} {\\n    value\\n}\\n",
            lint: "proven mod app.style_demo\\n\\npub fun bad_snake_name(_ x: i64) -> i64 {\\nx +% 1\\n}\\n\\ntest \\"runs but triggers W0032 lint\\" {\\n    expect(bad_snake_name(41) == 42)\\n}\\n"
          };
          const TOK_CLS = ["", "tok-kw", "tok-type", "tok-fn", "tok-prop", "tok-string", "tok-num", "tok-attr", "tok-comment"];
          const stage = document.getElementById("al-pg-stage");
          const ed = document.getElementById("al-pg-stage-input");
          const hlPre = document.getElementById("al-pg-stage-overlay");
          const st = document.getElementById("al-pg-status");
          const ot = document.getElementById("al-pg-out-title");
          const bg = document.getElementById("al-pg-badge");
          const op = document.getElementById("al-pg-out");
          if (!stage || !ed || !hlPre || !st || !ot || !bg || !op) return;
          const utf8Dec = new TextDecoder();
          stage.classList.add("al-pg-hl-on");
          let cli = null;
          function syncScroll() {
            hlPre.scrollTop = ed.scrollTop;
            hlPre.scrollLeft = ed.scrollLeft;
          }
          function renderHighlight() {
            if (!cli) return;
            const txt = ed.value;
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
            hlPre.replaceChildren(frag);
            syncScroll();
          }
          ed.addEventListener("input", renderHighlight);
          async function runWasmJit(src, t0) {
            const wasmBytes = cli.compileWasm(src);
            if (wasmBytes.length === 0 || !WebAssembly.validate(wasmBytes)) return null;
            const lines = [];
            let cur = "";
            let mem = null;
            const { instance } = await WebAssembly.instantiate(wasmBytes, {
              env: {
                al_print_i64(v) { cur += String(v); },
                al_print_f64(v) { cur += Object.is(v, -0) ? "-0.0" : String(v); },
                al_print_str(ptr, len) {
                  if (ptr === 0 && len === 0) { lines.push(cur); cur = ""; }
                  else if (mem) { cur += utf8Dec.decode(new Uint8Array(mem.buffer, ptr, len)); }
                }
              }
            });
            mem = instance.exports.memory || null;
            const exp = instance.exports;
            const testNames = Object.keys(exp).filter(function(k) { return k.startsWith("__al_test_") && typeof exp[k] === "function"; }).sort();
            let passed = 0, fails = 0;
            for (const tn of testNames) {
              try {
                const ok = exp[tn]() === 1;
                lines.push((ok ? "[PASS] " : "[FAIL] ") + tn);
                if (ok) passed += 1; else fails += 1;
              } catch (err) {
                lines.push("[FAIL] " + tn + " (" + String(err) + ")");
                fails += 1;
              }
            }
            if (typeof exp.main === "function") {
              const rc = exp.main();
              if (cur.length > 0) { lines.push(cur); cur = ""; }
              lines.push("main() -> " + rc);
            } else if (cur.length > 0) {
              lines.push(cur);
            }
            if (testNames.length > 0) lines.push("al test (WASM JIT): " + passed + "/" + testNames.length);
            if (lines.length === 0) {
              const fns = Object.keys(exp).filter(function(k) { return typeof exp[k] === "function"; });
              lines.push("Compiled " + wasmBytes.length + " B valid WebAssembly 1.0 binary (ZERO LLVM). Exports: " + fns.join(", "));
            }
            return { fails: fails, wasmBytes: wasmBytes.length, dt: (performance.now() - t0).toFixed(1), text: lines.join("\\n") };
          }
          async function runAction(kind) {
            if (!cli) return;
            const t0 = performance.now();
            if (kind === "wasm") {
              const jit = await runWasmJit(ed.value, t0);
              const dt = (performance.now() - t0).toFixed(1);
              ot.textContent = "Zero-LLVM TPDE-WASM Compile & Native JIT";
              if (!jit) {
                bg.textContent = "Compile error · " + dt + " ms";
                op.textContent = "Could not compile to WebAssembly 1.0 (check syntax or unsupported host-only externs).";
                return;
              }
              bg.textContent = "[WASM JIT] " + jit.wasmBytes + " B .wasm · " + jit.dt + " ms";
              op.textContent = "Compiled " + jit.wasmBytes + " B valid WebAssembly 1.0 binary in " + jit.dt + " ms (ZERO LLVM)!\\n" + jit.text;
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
            if (kind === "run") {
              const ver = cli.verify(ed.value);
              const dtV = (performance.now() - t0).toFixed(1);
              if (ver.fails !== 0) {
                ot.textContent = "Check & Verify Failed";
                bg.textContent = ver.fails + " error(s) · " + dtV + " ms";
                op.textContent = ver.text;
                return;
              }
              const jit = await runWasmJit(ed.value, t0);
              if (!jit) {
                ot.textContent = "TPDE-WASM Compile Error";
                bg.textContent = "Unsupported op · " + (performance.now() - t0).toFixed(1) + " ms";
                op.textContent = ver.text + "\\nModule verified cleanly, but uses a host-only feature outside pure wasm32.";
                return;
              }
              ot.textContent = "Run Output [WASM JIT]";
              bg.textContent = "[WASM JIT] " + (jit.fails === 0 ? "PASS" : jit.fails + " fail") + " · " + jit.wasmBytes + " B .wasm · " + jit.dt + " ms";
              op.textContent = jit.text;
              return;
            }
            const r = kind === "verify" ? cli.verify(ed.value) : cli.lint(ed.value);
            ot.textContent = kind === "verify" ? "Check & Verify Output" : "Lint Output";
            bg.textContent = (r.fails === 0 ? "PASS" : r.fails + " issue(s)") + " · " + (performance.now() - t0).toFixed(1) + " ms";
            op.textContent = r.text;
          }
          document.getElementById("al-pg-preset").addEventListener("change", function(e) {
            ed.value = PRESETS[e.target.value] || PRESETS.contracts;
            ed.dispatchEvent(new Event("input"));
            runAction("run");
          });
          document.getElementById("al-pg-run").addEventListener("click", function() { runAction("run"); });
          document.getElementById("al-pg-wasm").addEventListener("click", function() { runAction("wasm"); });
          document.getElementById("al-pg-verify").addEventListener("click", function() { runAction("verify"); });
          document.getElementById("al-pg-lint").addEventListener("click", function() { runAction("lint"); });
          document.getElementById("al-pg-format").addEventListener("click", function() { runAction("format"); });
          (async () => {
            try {
              const preload = document.querySelector('link[rel="preload"][type="application/wasm"]');
              const meta = document.querySelector('meta[name="es-wasm:al-wasm"]');
              const wasmUrl = (preload && preload.getAttribute("href")) || (meta && meta.getAttribute("content"));
              if (!wasmUrl) throw new Error("Missing es-wasm:al-wasm asset metadata");
              let memRef = null, bumpPtr = 0, witness = "";
              const enc = new TextEncoder(), dec = new TextDecoder();
              const imports = {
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
              };
              const res = await fetch(wasmUrl);
              if (!res.ok) throw new Error("Failed to stream WASM (" + res.status + ")");
              const cl = Number(res.headers.get("content-length") || 0);
              let instance = null;
              if (WebAssembly.instantiateStreaming) {
                try { instance = (await WebAssembly.instantiateStreaming(res.clone(), imports)).instance; } catch (_e) {}
              }
              let byteLen = cl;
              if (!instance) {
                const buf = await res.arrayBuffer();
                byteLen = buf.byteLength;
                instance = (await WebAssembly.instantiate(buf, imports)).instance;
              }
              const { memory, __heap_base, pg_check_verify, pg_lint_source, pg_format_source, pg_compile_wasm, pg_tokenize } = instance.exports;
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
                compileWasm(txt) { const saved = bumpPtr; const { len } = putSrc(txt); const n = pg_compile_wasm(srcOff, len, outOff, 32768, outLenOff, workOff, 40960, workLenOff) >>> 0; const out = new Uint8Array(memory.buffer, outOff, n).slice(); bumpPtr = saved; return out; },
                verify(txt) { witness = ""; const saved = bumpPtr; const { len } = putSrc(txt); const p = pg_check_verify(srcOff, len, outOff, 32768, outLenOff, workOff, 40960, workLenOff) >>> 0; const b = dec.decode(new Uint8Array(memory.buffer, outOff, p & 0xFFFF)); bumpPtr = saved; return { fails: p >>> 16, text: witness.trim() ? witness.trim() + "\\n" + b : b }; },
                lint(txt) { const { len } = putSrc(txt); const p = pg_lint_source(srcOff, len, outOff, 32768, outLenOff) >>> 0; return { fails: p >>> 16, text: dec.decode(new Uint8Array(memory.buffer, outOff, p & 0xFFFF)) }; },
                format(txt) { const { len } = putSrc(txt); const n = pg_format_source(srcOff, len, outOff, 32768, outLenOff) >>> 0; return dec.decode(new Uint8Array(memory.buffer, outOff, n)); }
              };
              st.textContent = "Real al Compiler WASM ready" + (byteLen > 0 ? " (" + (byteLen / 1024).toFixed(0) + " KiB streamed)" : " (streamed)");
              renderHighlight();
              runAction("run");
            } catch (err) {
              st.textContent = "WASM init failed"; op.textContent = String(err);
            }
          })();
        })();
        """
}
