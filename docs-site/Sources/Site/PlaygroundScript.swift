internal import Esperluette

/// Curated VeriGate interactive examples preloaded into the `/playground/` WASM REPL.
struct PlaygroundPreset: Sendable {
    let id: String
    let label: String
    let defaultMode: Int
    let code: String
}

enum PlaygroundPresets {
    static let all: [PlaygroundPreset] = [
        PlaygroundPreset(
            id: "hello",
            label: "1. Hello & Arithmetic",
            defaultMode: 4,
            code: """
                /// VeriGate Hello — functions, wrapping arithmetic, IO.println & tests.
                mod playground.hello

                pub fun sumUpTo(_ n: u64) -> u64 {
                    var total: u64 = 0
                    for i in 1..(n +% 1) {
                        total +%= i
                    }
                    total
                }

                test "sumUpTo matches Gauss formula" {
                    let s: u64 = sumUpTo(10)
                    IO.println("sumUpTo(10) = 55")
                    expect(s == 55)
                }
                """
        ),
        PlaygroundPreset(
            id: "contracts",
            label: "2. Contracts & verify",
            defaultMode: 3,
            code: """
                /// VeriGate Contracts — proven mod, spec preconditions/postconditions & no_alloc.
                proven mod playground.contracts

                pub fun clampPercent(_ x: u64) -> u64
                spec {
                    effects no_alloc, no_recursion
                    requires x <= 1000
                    ensures result <= 100
                } {
                    x <= 100 ? x : 100
                }

                test "clampPercent enforces [0, 100]" {
                    expect(clampPercent(42) == 42)
                    expect(clampPercent(250) == 100)
                }
                """
        ),
        PlaygroundPreset(
            id: "reflect",
            label: "3. Reflection #assert(reflect.*)",
            defaultMode: 3,
            code: """
                /// VeriGate Reflection — zero-cost compile-time layout & kind assertions.
                proven mod playground.reflect_demo

                pub packed struct PacketHeader {
                    pub let version: u8
                    pub let flags: u8
                    pub let streamId: u32
                }

                pub linear struct LeaseToken {
                    pub let id: u64
                    pub consuming fun release() { let _ = self.id }
                }

                pub enum RouteKind {
                    case health
                    case ingress
                    case telemetry
                }

                #assert(reflect.sizeOf(PacketHeader) == 6)
                #assert(reflect.alignOf(PacketHeader) == 1)
                #assert(reflect.hasField(PacketHeader, "streamId"))
                #assert(reflect.caseCount(RouteKind) == 3)
                #assert(reflect.isLinear(LeaseToken))
                #assert(reflect.isValueType(PacketHeader))
                """
        ),
        PlaygroundPreset(
            id: "format",
            label: "4. Raw-String Format",
            defaultMode: 2,
            code: """
                /// Click "Format" to canonicalize spacing while preserving raw JSON bytes #"..."#.
                proven mod playground.raw_format

                pub fun jsonSample()->usize{
                let payload:Span<u8>=#"{"service":"verigate","ok":true,"ports":[80,443]}"#
                payload.count
                }
                """
        ),
        PlaygroundPreset(
            id: "objects",
            label: "5. Box<T> & ObjectPool<T>",
            defaultMode: 4,
            code: """
                /// VeriGate Non-Class Ownership — linear Box<T> and O(1) slot-reusing ObjectPool<T>.
                proven mod playground.objects

                pub linear struct SessionBox {
                    pub let id: u64
                    pub var hits: u64

                    pub mutating fun record() -> u64 {
                        self.hits +%= 1
                        self.hits
                    }

                    pub consuming fun release() -> u64 {
                        self.hits
                    }
                }

                test "linear SessionBox tracks hits and consumes cleanly" {
                    var s = SessionBox(id: 7, hits: 0)
                    expect(s.record() == 1)
                    expect(s.record() == 2)
                    expect((consume s).release() == 2)
                }
                """
        ),
        PlaygroundPreset(
            id: "budget",
            label: "6. @budget Violation Demo",
            defaultMode: 3,
            code: """
                /// Click "Verify" to see @budget(maxHeapAllocs: 0) reject heap Span(capacity: 64).
                proven mod playground.budget_demo

                @budget(maxHeapAllocs: 0)
                pub fun accidentalHeapAlloc() -> usize {
                    var buf = Span<u8>(capacity: 64)
                    let c: usize = buf.count
                    buf.deallocate()
                    c
                }
                """
        )
    ]
}

/// Route-scoped, SRI-fingerprinted external script powering the `/playground/` WASM REPL.
/// Zero external JS imports (`WebAssembly.instantiate(bytes, {})`) — talks directly to `al_repl.wasm`.
enum PlaygroundScript {
    static let script: SiteScript = .external(path: "playground.js", content: source)

    static let source = """
        (function () {
          var root = document.querySelector("[data-pg-root]");
          if (!root) return;

          var editor = root.querySelector("[data-pg-editor]");
          var consoleEl = root.querySelector("[data-pg-console]");
          var statusEl = root.querySelector("[data-pg-status]");
          var timeEl = root.querySelector("[data-pg-time]");
          var bytesEl = root.querySelector("[data-pg-bytes]");
          var presetEl = root.querySelector("[data-pg-preset]");
          var shareBtn = root.querySelector("[data-pg-share]");
          var modeBtns = Array.prototype.slice.call(root.querySelectorAll("[data-pg-mode]"));
          var wasmUrl = root.getAttribute("data-wasm-url") || "../wasm/al_repl.wasm";

          var presetData = {};
          var presetNodes = root.querySelectorAll("template[data-pg-preset-code]");
          for (var i = 0; i < presetNodes.length; i++) {
            var n = presetNodes[i];
            presetData[n.getAttribute("data-pg-preset-code")] = {
              code: n.content ? n.content.textContent : n.textContent,
              mode: parseInt(n.getAttribute("data-pg-default-mode") || "4", 10)
            };
          }

          var encoder = new TextEncoder();
          var decoder = new TextDecoder("utf-8");
          var wasmExports = null;
          var wasmReady = false;
          var modeNames = ["Check", "Lint", "Format", "Verify", "Run"];

          function setStatus(kind, text) {
            if (!statusEl) return;
            statusEl.textContent = text;
            statusEl.className = statusEl.getAttribute("data-base-class") || "";
            var cls = statusEl.getAttribute("data-cls-" + kind);
            if (cls) statusEl.className += " " + cls;
          }

          function updateCounts() {
            if (!bytesEl || !editor) return;
            var txt = editor.value || "";
            var lines = txt ? txt.split("\\n").length : 0;
            var bytes = encoder.encode(txt).length;
            bytesEl.textContent = lines + " lines · " + bytes + " B";
          }

          function toBase64Url(str) {
            var bytes = encoder.encode(str);
            var bin = "";
            for (var i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
            return btoa(bin).replace(/\\+/g, "-").replace(/\\//g, "_").replace(/=+$/, "");
          }

          function fromBase64Url(b64) {
            var s = b64.replace(/-/g, "+").replace(/_/g, "/");
            while (s.length % 4) s += "=";
            var bin = atob(s);
            var bytes = new Uint8Array(bin.length);
            for (var i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
            return decoder.decode(bytes);
          }

          function setButtonsEnabled(enabled) {
            for (var i = 0; i < modeBtns.length; i++) modeBtns[i].disabled = !enabled;
          }

          function runMode(mode) {
            if (!wasmReady || !wasmExports) {
              setStatus("wait", "WASM not loaded");
              return;
            }
            var src = editor.value || "";
            var encoded = encoder.encode(src);
            var inPtr = wasmExports.al_repl_in_ptr();
            var inCap = wasmExports.al_repl_in_cap();
            if (encoded.length > inCap) {
              setStatus("err", "Input exceeds " + inCap + " B");
              consoleEl.textContent = "Error: source is " + encoded.length + " bytes (limit " + inCap + " bytes).";
              return;
            }
            var mem = new Uint8Array(wasmExports.memory.buffer);
            mem.set(encoded, inPtr);
            var t0 = performance.now();
            var rc = 1;
            var outText = "";
            try {
              rc = wasmExports.al_repl_mode(mode, encoded.length);
              var outPtr = wasmExports.al_repl_out_ptr();
              var outLen = wasmExports.al_repl_out_len();
              var outView = new Uint8Array(wasmExports.memory.buffer, outPtr, outLen);
              outText = decoder.decode(outView);
            } catch (err) {
              setStatus("err", "WASM trap");
              consoleEl.textContent = "WASM trap during " + (modeNames[mode] || mode) + ":\\n" + String(err);
              return;
            }
            var dt = (performance.now() - t0).toFixed(2);
            if (timeEl) timeEl.textContent = (modeNames[mode] || "Mode") + " · " + dt + " ms · exit " + rc;
            if (mode === 2 && rc === 0 && outText.length > 0) {
              editor.value = outText;
              updateCounts();
              consoleEl.textContent = "Formatted cleanly (" + outText.length + " bytes, " + dt + " ms).";
              setStatus("ok", "Format OK");
              return;
            }
            consoleEl.textContent = outText || (rc === 0 ? "OK (0 diagnostics)" : "Exited with code " + rc);
            setStatus(rc === 0 ? "ok" : "err", (modeNames[mode] || "Mode") + (rc === 0 ? " OK" : " (" + rc + ")"));
          }

          function loadInitialCode() {
            var params = new URLSearchParams(window.location.search);
            var shared = params.get("code");
            if (shared) {
              try {
                editor.value = fromBase64Url(shared);
                updateCounts();
                return 4;
              } catch (_e) {}
            }
            var initialId = presetEl ? presetEl.value : "hello";
            if (presetData[initialId]) {
              editor.value = presetData[initialId].code;
              updateCounts();
              return presetData[initialId].mode;
            }
            updateCounts();
            return 4;
          }

          async function bootWasm() {
            setButtonsEnabled(false);
            setStatus("wait", "Loading al_repl.wasm…");
            try {
              var resp = await fetch(wasmUrl);
              if (!resp.ok) throw new Error("HTTP " + resp.status + " fetching " + wasmUrl);
              var inst;
              if (WebAssembly.instantiateStreaming && (resp.headers.get("content-type") || "").indexOf("wasm") !== -1) {
                inst = (await WebAssembly.instantiateStreaming(resp, {})).instance;
              } else {
                var buf = await resp.arrayBuffer();
                inst = (await WebAssembly.instantiate(buf, {})).instance;
              }
              wasmExports = inst.exports;
              wasmReady = true;
              setButtonsEnabled(true);
              setStatus("ok", "WASM Ready");
              runMode(initialMode);
            } catch (err) {
              setStatus("err", "WASM Unavailable");
              consoleEl.textContent =
                "al_repl.wasm could not be loaded (" + String(err) + ").\\n" +
                "Place the compiled pure-al WASM bundle at docs-site/public/wasm/al_repl.wasm and rebuild.";
            }
          }

          for (var b = 0; b < modeBtns.length; b++) {
            modeBtns[b].addEventListener("click", function (ev) {
              var m = parseInt(ev.currentTarget.getAttribute("data-pg-mode") || "4", 10);
              runMode(m);
            });
          }

          if (presetEl) {
            presetEl.addEventListener("change", function () {
              var p = presetData[presetEl.value];
              if (!p) return;
              editor.value = p.code;
              updateCounts();
              if (wasmReady) runMode(p.mode);
            });
          }

          if (shareBtn) {
            shareBtn.addEventListener("click", function () {
              var encoded = toBase64Url(editor.value || "");
              var url = new URL(window.location.href);
              url.searchParams.set("code", encoded);
              var href = url.toString();
              if (window.history && window.history.replaceState) {
                window.history.replaceState(null, "", href);
              }
              if (navigator.clipboard && navigator.clipboard.writeText) {
                navigator.clipboard.writeText(href).then(function () {
                  setStatus("ok", "Link Copied");
                }, function () {
                  setStatus("ok", "URL Updated");
                });
              } else {
                setStatus("ok", "URL Updated");
              }
            });
          }

          editor.addEventListener("input", updateCounts);
          editor.addEventListener("keydown", function (ev) {
            if ((ev.metaKey || ev.ctrlKey) && ev.key === "Enter") {
              ev.preventDefault();
              runMode(ev.shiftKey ? 3 : 4);
              return;
            }
            if (ev.key === "Tab") {
              ev.preventDefault();
              var s = editor.selectionStart;
              var e = editor.selectionEnd;
              editor.value = editor.value.slice(0, s) + "    " + editor.value.slice(e);
              editor.selectionStart = editor.selectionEnd = s + 4;
              updateCounts();
            }
          });

          var initialMode = loadInitialCode();
          bootWasm();
        })();
        """
}

/// Lightweight client-side enhancer attached to Book/Reference/Style Guide pages:
/// injects a subtle "Open in Playground ↗" button on every `<pre><code class="lang-al">` snippet.
enum PlaygroundEmbedScript {
    static let script: SiteScript = .external(path: "playground-embed.js", content: source)

    static let source = """
        (function () {
          var navLink = document.querySelector('header nav a[href*="playground"]');
          var pgBase = navLink ? navLink.getAttribute("href") : "/playground/";
          if (!pgBase) return;
          var blocks = document.querySelectorAll("pre > code.lang-al, pre > code.language-al");
          if (!blocks.length) return;
          var encoder = new TextEncoder();

          function toBase64Url(str) {
            var bytes = encoder.encode(str);
            var bin = "";
            for (var i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
            return btoa(bin).replace(/\\+/g, "-").replace(/\\//g, "_").replace(/=+$/, "");
          }

          for (var i = 0; i < blocks.length; i++) {
            var codeEl = blocks[i];
            var pre = codeEl.parentElement;
            if (!pre || pre.querySelector("[data-pg-open]")) continue;
            var txt = (codeEl.textContent || "").trim();
            if (!txt || txt.length > 16384) continue;
            pre.style.position = "relative";
            var a = document.createElement("a");
            a.setAttribute("data-pg-open", "1");
            a.className = "pg-open-btn";
            a.textContent = "Open in Playground ↗";
            a.href = pgBase + "?code=" + toBase64Url(txt);
            pre.appendChild(a);
          }
        })();
        """
}
