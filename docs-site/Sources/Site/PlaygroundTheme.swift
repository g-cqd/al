internal import Esperluette

@CSSTokens(
    "pg-root",
    "pg-toolbar",
    "pg-toolbar-group",
    "pg-select",
    "pg-btn",
    "pg-btn-primary",
    "pg-btn-secondary",
    "pg-status",
    "pg-status-ok",
    "pg-status-err",
    "pg-status-wait",
    "pg-split",
    "pg-pane",
    "pg-pane-head",
    "pg-pane-title",
    "pg-pane-meta",
    "pg-editor",
    "pg-console",
    "pg-hint-bar",
    "pg-kbd",
    "pg-open-btn"
)
enum PlaygroundTheme {
    static var sheet: AemiCSS.StyleSheet {
        let okBg: CSSColor = .colorMix(in: .oklab, .hex("#059669"), 12, .var(ThemeVars.surface))
        let okBorder: CSSColor = .colorMix(in: .oklab, .hex("#059669"), 40, .var(ThemeVars.rule))
        let errBg: CSSColor = .colorMix(in: .oklab, .hex("#dc2626"), 12, .var(ThemeVars.surface))
        let errBorder: CSSColor = .colorMix(in: .oklab, .hex("#dc2626"), 40, .var(ThemeVars.rule))
        let waitBg: CSSColor = .colorMix(in: .oklab, .hex("#d97706"), 12, .var(ThemeVars.surface))
        let waitBorder: CSSColor = .colorMix(in: .oklab, .hex("#d97706"), 40, .var(ThemeVars.rule))
        let hoverBg: CSSColor = .colorMix(in: .oklab, .var(ThemeVars.fg), 8, .var(ThemeVars.surface2))

        return StyleSheet {
            Layer(.components) {
                Rule(pgRoot) {
                    display(.flex)
                    flexDirection(.column)
                    gap(0.9.rem)
                    margin(.blockEnd, 2.rem)
                }
                Rule(pgToolbar) {
                    display(.flex)
                    flexWrap(.wrap)
                    alignItems(.center)
                    justifyContent(.spaceBetween)
                    gap(0.65.rem)
                    padding(0.75.rem, 0.95.rem)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    borderRadius(10.px)
                    background(ThemeVars.surface)
                }
                Rule(pgToolbarGroup) {
                    display(.flex)
                    flexWrap(.wrap)
                    alignItems(.center)
                    gap(0.45.rem)
                }
                Rule(pgSelect) {
                    padding(0.38.rem, 0.7.rem)
                    borderRadius(8.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface2)
                    color(ThemeVars.fg)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.8.rem)
                    cursor(.pointer)
                }
                Rule(pgBtn) {
                    display(.inlineFlex)
                    alignItems(.center)
                    gap(0.3.rem)
                    padding(0.38.rem, 0.78.rem)
                    borderRadius(8.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface2)
                    color(ThemeVars.fg)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.78.rem)
                    fontWeight(.medium)
                    cursor(.pointer)
                    Hover {
                        background(hoverBg)
                        borderColor(ThemeVars.fg)
                    }
                    Qualifier(.attr("disabled")) {
                        opacity(0.5)
                        cursor(.notAllowed)
                    }
                }
                Rule(pgBtnPrimary) {
                    background(ThemeVars.fg)
                    color(ThemeVars.bg)
                    borderColor(ThemeVars.fg)
                    fontWeight(.semibold)
                    Hover {
                        opacity(0.9)
                    }
                }
                Rule(pgBtnSecondary) {
                    color(ThemeVars.muted)
                    Hover {
                        color(ThemeVars.fg)
                    }
                }
                Rule(pgStatus) {
                    display(.inlineFlex)
                    alignItems(.center)
                    gap(0.35.rem)
                    padding(0.24.rem, 0.62.rem)
                    borderRadius(999.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface2)
                    color(ThemeVars.muted)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.74.rem)
                }
                Rule(pgStatusOk) {
                    background(okBg)
                    borderColor(okBorder)
                    color(ThemeVars.fg)
                }
                Rule(pgStatusErr) {
                    background(errBg)
                    borderColor(errBorder)
                    color(ThemeVars.fg)
                }
                Rule(pgStatusWait) {
                    background(waitBg)
                    borderColor(waitBorder)
                    color(ThemeVars.fg)
                }
                Rule(pgSplit) {
                    display(.grid)
                    gridTemplateColumns(.repeat(.count(2), .minmax(.zero, 1.fr)))
                    gap(0.9.rem)
                    alignItems(.stretch)
                }
                Rule(pgPane) {
                    display(.flex)
                    flexDirection(.column)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    borderRadius(10.px)
                    background(ThemeVars.surface)
                    overflow(.hidden)
                    minHeight(26.rem)
                }
                Rule(pgPaneHead) {
                    display(.flex)
                    alignItems(.center)
                    justifyContent(.spaceBetween)
                    gap(0.5.rem)
                    padding(0.55.rem, 0.85.rem)
                    border(.blockEnd, 1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface2)
                }
                Rule(pgPaneTitle) {
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.75.rem)
                    fontWeight(.semibold)
                    color(ThemeVars.fg)
                }
                Rule(pgPaneMeta) {
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.72.rem)
                    color(ThemeVars.muted)
                }
                Rule(pgEditor) {
                    flexGrow(1)
                    width(.percent(100))
                    minHeight(23.rem)
                    padding(0.9.rem)
                    border(.none)
                    background(ThemeVars.surface)
                    color(ThemeVars.fg)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.84.rem)
                    lineHeight(1.55)
                    custom("resize", "vertical")
                    custom("tab-size", "4")
                    custom("outline", "none")
                }
                Rule(pgConsole) {
                    flexGrow(1)
                    margin(0.px)
                    padding(0.9.rem)
                    minHeight(23.rem)
                    overflow(.auto)
                    background(ThemeVars.surface)
                    color(ThemeVars.fg)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.82.rem)
                    lineHeight(1.55)
                    whiteSpace(.preWrap)
                    custom("word-break", "break-word")
                }
                Rule(pgHintBar) {
                    display(.flex)
                    flexWrap(.wrap)
                    alignItems(.center)
                    justifyContent(.spaceBetween)
                    gap(0.5.rem)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.74.rem)
                    color(ThemeVars.muted)
                }
                Rule(pgKbd) {
                    padding(0.1.rem, 0.38.rem)
                    borderRadius(4.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface2)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.72.rem)
                    color(ThemeVars.fg)
                }
                Rule(pgOpenBtn) {
                    display(.inlineFlex)
                    alignItems(.center)
                    gap(0.25.rem)
                    padding(0.18.rem, 0.52.rem)
                    borderRadius(6.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface2)
                    color(ThemeVars.muted)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.7.rem)
                    textDecoration(.none)
                    position(.absolute)
                    custom("top", "0.45rem")
                    custom("right", "0.5rem")
                    custom("z-index", "2")
                    Hover {
                        color(ThemeVars.fg)
                        borderColor(ThemeVars.fg)
                    }
                }
                Media(.maxWidth(860.px)) {
                    Rule(pgSplit) {
                        gridTemplateColumns(.length(1.fr))
                    }
                }
            }
        }
    }
}
