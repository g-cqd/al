internal import Esperluette

/// Route-scoped, SRI-fingerprinted external script powering interactive minimal filtering on `/journal`.
/// Attached ONLY to `JournalPage.metadata.scripts` so every other page stays `script-src 'none'`.
enum JournalInteractionScript {
    static let script: SiteScript = .external(path: "journal.js", content: source)

    static let source = """
        (function () {
          var root = document.querySelector("[data-journal-root]");
          if (!root) return;

          var state = { kind: "all", phase: "all", domain: "all", study: "", query: "" };
          var entries = Array.prototype.slice.call(root.querySelectorAll("[data-journal-entry]"));
          var studies = Array.prototype.slice.call(root.querySelectorAll("[data-study-row]"));
          var countEl = root.querySelector("[data-journal-count]");
          var studyCountEl = root.querySelector("[data-study-count]");
          var searchEl = root.querySelector("[data-journal-search]");
          var clearBtn = root.querySelector("[data-journal-clear]");

          function setActive(group, value) {
            var btns = root.querySelectorAll('[data-filter-group="' + group + '"]');
            for (var i = 0; i < btns.length; i++) {
              var on = btns[i].getAttribute("data-filter-value") === value;
              btns[i].setAttribute("aria-pressed", on ? "true" : "false");
            }
          }

          function apply() {
            var q = state.query.trim().toLowerCase();
            var shownEntries = 0;
            for (var i = 0; i < entries.length; i++) {
              var el = entries[i];
              var okKind = state.kind === "all" || el.getAttribute("data-kind") === state.kind;
              var okPhase = state.phase === "all" || el.getAttribute("data-phase") === state.phase;
              var studyAttr = el.getAttribute("data-studies") || "";
              var okStudy = !state.study || studyAttr.split(",").indexOf(state.study) !== -1;
              var hay = (el.getAttribute("data-search") || "").toLowerCase();
              var okQuery = !q || hay.indexOf(q) !== -1;
              var show = okKind && okPhase && okStudy && okQuery;
              el.hidden = !show;
              if (show) shownEntries++;
            }
            var shownStudies = 0;
            for (var j = 0; j < studies.length; j++) {
              var s = studies[j];
              var okDom = state.domain === "all" || s.getAttribute("data-domain") === state.domain;
              var sid = s.getAttribute("data-study-id") || "";
              var okSel = !state.study || sid === state.study;
              var shay = (s.getAttribute("data-search") || "").toLowerCase();
              var okSq = !q || shay.indexOf(q) !== -1;
              var showS = okDom && okSel && okSq;
              s.hidden = !showS;
              if (showS) shownStudies++;
            }
            if (countEl) countEl.textContent = shownEntries + " / " + entries.length + " entries";
            if (studyCountEl) studyCountEl.textContent = shownStudies + " / " + studies.length + " studies";
            if (clearBtn) {
              var dirty = state.kind !== "all" || state.phase !== "all" || state.domain !== "all" || !!state.study || !!q;
              clearBtn.hidden = !dirty;
            }
            setActive("kind", state.kind);
            setActive("phase", state.phase);
            setActive("domain", state.domain);
            var studyPills = root.querySelectorAll("[data-study-jump]");
            for (var k = 0; k < studyPills.length; k++) {
              var on = !!state.study && studyPills[k].getAttribute("data-study-jump") === state.study;
              studyPills[k].setAttribute("aria-pressed", on ? "true" : "false");
            }
          }

          root.addEventListener("click", function (ev) {
            var btn = ev.target && ev.target.closest ? ev.target.closest("[data-filter-group], [data-study-jump], [data-journal-clear]") : null;
            if (!btn) return;
            if (btn.hasAttribute("data-journal-clear")) {
              state = { kind: "all", phase: "all", domain: "all", study: "", query: "" };
              if (searchEl) searchEl.value = "";
              apply();
              return;
            }
            var group = btn.getAttribute("data-filter-group");
            if (group) {
              var val = btn.getAttribute("data-filter-value") || "all";
              state[group] = state[group] === val && val !== "all" ? "all" : val;
              apply();
              return;
            }
            var sid = btn.getAttribute("data-study-jump");
            if (sid) {
              state.study = state.study === sid ? "" : sid;
              apply();
            }
          });

          if (searchEl) {
            searchEl.addEventListener("input", function () {
              state.query = searchEl.value || "";
              apply();
            });
          }
          apply();
        })();
        """
}
