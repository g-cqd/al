internal import Esperluette

@Page("/playground", aliases: ["/repl", "/try"])
struct PlaygroundPage: Page {
    var metadata: PageMetadata {
        PageMetadata(
            title: "Playground · al",
            description:
                "Interactive WebAssembly REPL for al — run, verify, check, lint, and format al code directly in the browser with zero server round-trips.",
            scripts: [PlaygroundScript.script]
        )
    }

    var body: some View {
        let initialPreset = PlaygroundPresets.all[0]
        DocsLayout(section: .learn, showSidebar: false) {
            div(classes: .class(DocsTheme.docsPageHead)) {
                span("Zero-Server WebAssembly Compiler · Pure al", classes: .class(DocsTheme.docsEyebrow))
                h1("al Playground")
                p(
                    "Run, formally verify, check, lint, and format al directly in your browser. Powered by a pure-al compiler subset compiled to WebAssembly with zero WASI or JS imports."
                )
                .class(DocsTheme.docsLede)
            }

            div(
                classes: .class(PlaygroundTheme.pgRoot),
                .custom("data-pg-root", ""),
                .custom("data-wasm-url", "../wasm/al_repl.wasm")
            ) {
                div(classes: .class(PlaygroundTheme.pgToolbar)) {
                    div(classes: .class(PlaygroundTheme.pgToolbarGroup)) {
                        select(
                            id: "pg-preset",
                            classes: .class(PlaygroundTheme.pgSelect),
                            .ariaLabel("Choose an interactive example"),
                            .custom("data-pg-preset", "")
                        ) {
                            for preset in PlaygroundPresets.all {
                                option(.verbatim(preset.label), value: preset.id)
                            }
                        }
                        button(
                            type: .button,
                            classes: [PlaygroundTheme.pgBtn, PlaygroundTheme.pgBtnPrimary],
                            .custom("data-pg-mode", "4")
                        ) { "Run" }
                        button(
                            type: .button,
                            classes: .class(PlaygroundTheme.pgBtn),
                            .custom("data-pg-mode", "3")
                        ) { "Verify" }
                        button(
                            type: .button,
                            classes: .class(PlaygroundTheme.pgBtn),
                            .custom("data-pg-mode", "0")
                        ) { "Check" }
                        button(
                            type: .button,
                            classes: .class(PlaygroundTheme.pgBtn),
                            .custom("data-pg-mode", "1")
                        ) { "Lint" }
                        button(
                            type: .button,
                            classes: .class(PlaygroundTheme.pgBtn),
                            .custom("data-pg-mode", "2")
                        ) { "Format" }
                    }

                    div(classes: .class(PlaygroundTheme.pgToolbarGroup)) {
                        button(
                            type: .button,
                            classes: [PlaygroundTheme.pgBtn, PlaygroundTheme.pgBtnSecondary],
                            .custom("data-pg-share", "")
                        ) { "Share URL" }
                        span(
                            "Loading WASM…",
                            classes: [PlaygroundTheme.pgStatus, PlaygroundTheme.pgStatusWait],
                            .custom("data-pg-status", ""),
                            .custom("data-base-class", PlaygroundTheme.pgStatus.name),
                            .custom("data-cls-ok", PlaygroundTheme.pgStatusOk.name),
                            .custom("data-cls-err", PlaygroundTheme.pgStatusErr.name),
                            .custom("data-cls-wait", PlaygroundTheme.pgStatusWait.name)
                        )
                    }
                }

                div(classes: .class(PlaygroundTheme.pgSplit)) {
                    div(classes: .class(PlaygroundTheme.pgPane)) {
                        div(classes: .class(PlaygroundTheme.pgPaneHead)) {
                            span("main.al", classes: .class(PlaygroundTheme.pgPaneTitle))
                            span(
                                "0 lines · 0 B",
                                classes: .class(PlaygroundTheme.pgPaneMeta),
                                .custom("data-pg-bytes", "")
                            )
                        }
                        textarea(
                            .verbatim(initialPreset.code),
                            id: "pg-editor",
                            classes: .class(PlaygroundTheme.pgEditor),
                            .ariaLabel("al source editor"),
                            .custom("spellcheck", "false"),
                            .custom("autocomplete", "off"),
                            .custom("autocorrect", "off"),
                            .custom("autocapitalize", "off"),
                            .custom("data-pg-editor", "")
                        )
                    }

                    div(classes: .class(PlaygroundTheme.pgPane)) {
                        div(classes: .class(PlaygroundTheme.pgPaneHead)) {
                            span("Output", classes: .class(PlaygroundTheme.pgPaneTitle))
                            span(
                                "Ready",
                                classes: .class(PlaygroundTheme.pgPaneMeta),
                                .custom("data-pg-time", "")
                            )
                        }
                        pre(
                            classes: .class(PlaygroundTheme.pgConsole),
                            .custom("data-pg-console", ""),
                            .custom("aria-live", "polite")
                        ) {
                            "Initializing pure-al WebAssembly runtime…"
                        }
                    }
                }

                div(classes: .class(PlaygroundTheme.pgHintBar)) {
                    span {
                        "Shortcuts: "
                        span("Cmd/Ctrl+Enter", classes: .class(PlaygroundTheme.pgKbd))
                        " Run · "
                        span("Shift+Cmd/Ctrl+Enter", classes: .class(PlaygroundTheme.pgKbd))
                        " Verify · "
                        span("Tab", classes: .class(PlaygroundTheme.pgKbd))
                        " indent 4 spaces"
                    }
                    span("Runs 100% client-side via al_repl.wasm (zero network calls after load)")
                }

                for preset in PlaygroundPresets.all {
                    rawHTML(
                        "<template data-pg-preset-code=\"\(preset.id)\" data-pg-default-mode=\"\(preset.defaultMode)\">\(Self.escapeHTML(preset.code))</template>"
                    )
                }
            }
        }
    }

    private static func escapeHTML(_ raw: String) -> String {
        raw
            .replacing("&", with: "&amp;")
            .replacing("<", with: "&lt;")
            .replacing(">", with: "&gt;")
    }
}
