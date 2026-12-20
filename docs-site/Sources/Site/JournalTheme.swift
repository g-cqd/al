internal import Esperluette

@CSSTokens(
    "j-controls",
    "j-row",
    "j-pill",
    "j-search",
    "j-roadmap",
    "j-phase",
    "j-phase-head",
    "j-phase-window",
    "j-timeline",
    "j-entry",
    "j-entry-head",
    "j-entry-meta",
    "j-entry-title",
    "j-entry-summary",
    "j-entry-links",
    "j-study-btn",
    "j-commit",
    "j-evidence-list",
    "j-study-card",
    "j-study-reason",
    "j-status-shipped",
    "j-status-progress",
    "j-status-planned"
)
enum JournalTheme {
    static var sheet: AemiCSS.StyleSheet {
        let activeBg: CSSColor = .colorMix(in: .oklab, .var(ThemeVars.fg), 11, .var(ThemeVars.surface))
        let okBg: CSSColor = .colorMix(in: .oklab, .hex("#059669"), 10, .var(ThemeVars.surface))
        let okBorder: CSSColor = .colorMix(in: .oklab, .hex("#059669"), 35, .var(ThemeVars.rule))
        let progBg: CSSColor = .colorMix(in: .oklab, .hex("#d97706"), 10, .var(ThemeVars.surface))
        let progBorder: CSSColor = .colorMix(in: .oklab, .hex("#d97706"), 36, .var(ThemeVars.rule))

        return StyleSheet {
            Layer(.components) {
                Rule(jControls) {
                    display(.flex)
                    flexDirection(.column)
                    gap(0.65.rem)
                    padding(0.9.rem, 1.rem)
                    margin(.block, 1.25.rem, 1.75.rem)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    borderRadius(10.px)
                    background(ThemeVars.surface)
                }
                Rule(jRow) {
                    display(.flex)
                    flexWrap(.wrap)
                    alignItems(.center)
                    gap(0.45.rem)
                }
                Rule(jPill) {
                    display(.inlineFlex)
                    alignItems(.center)
                    gap(0.3.rem)
                    padding(0.28.rem, 0.65.rem)
                    borderRadius(999.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface2)
                    color(ThemeVars.muted)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.75.rem)
                    cursor(.pointer)
                    Hover {
                        color(ThemeVars.fg)
                        borderColor(ThemeVars.fg)
                    }
                    Qualifier(.attr("aria-pressed", equals: "true")) {
                        background(activeBg)
                        color(ThemeVars.fg)
                        borderColor(ThemeVars.fg)
                        fontWeight(.semibold)
                    }
                }
                Rule(jSearch) {
                    flexGrow(1)
                    minWidth(12.rem)
                    padding(0.4.rem, 0.75.rem)
                    borderRadius(8.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface2)
                    color(ThemeVars.fg)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.82.rem)
                }
                Rule(jRoadmap) {
                    display(.grid)
                    gridTemplateColumns(.repeatAutoFill(17.rem, 1.fr))
                    gap(0.85.rem)
                    margin(.blockEnd, 1.5.rem)
                }
                Rule(jPhase) {
                    display(.flex)
                    flexDirection(.column)
                    gap(0.4.rem)
                    padding(0.95.rem, 1.05.rem)
                    borderRadius(10.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface)
                    textAlign(.left)
                    cursor(.pointer)
                    Hover { borderColor(ThemeVars.fg) }
                    Qualifier(.attr("aria-pressed", equals: "true")) {
                        background(activeBg)
                        borderColor(ThemeVars.fg)
                    }
                }
                Rule(jPhaseHead) {
                    display(.flex)
                    justifyContent(.spaceBetween)
                    alignItems(.center)
                    gap(0.5.rem)
                    width(.percent(100))
                }
                Rule(jPhaseWindow) {
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.72.rem)
                    color(ThemeVars.muted)
                }
                Rule(jTimeline) {
                    display(.flex)
                    flexDirection(.column)
                    gap(0.95.rem)
                }
                Rule(jEntry) {
                    padding(1.1.rem, 1.25.rem)
                    borderRadius(10.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface)
                    Qualifier(.attr("hidden")) { display(.none) }
                }
                Rule(jEntryHead) {
                    display(.flex)
                    flexWrap(.wrap)
                    alignItems(.center)
                    justifyContent(.spaceBetween)
                    gap(0.5.rem)
                    margin(.blockEnd, 0.45.rem)
                }
                Rule(jEntryMeta) {
                    display(.inlineFlex)
                    flexWrap(.wrap)
                    alignItems(.center)
                    gap(0.45.rem)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.75.rem)
                    color(ThemeVars.muted)
                }
                Rule(jEntryTitle) {
                    display(.block)
                    fontFamily(ThemeVars.fontDisplay)
                    fontSize(1.1.rem)
                    fontWeight(.semibold)
                    color(ThemeVars.fg)
                    textDecoration(.none)
                    margin(.blockEnd, 0.4.rem)
                    Hover { textDecoration(.underline) }
                }
                Rule(jEntrySummary) {
                    fontSize(0.92.rem)
                    lineHeight(.unitless(1.55))
                    color(ThemeVars.muted)
                    margin(.blockEnd, 0.7.rem)
                }
                Rule(jEntryLinks) {
                    display(.flex)
                    flexWrap(.wrap)
                    alignItems(.center)
                    gap(0.4.rem)
                }
                Rule(jStudyBtn) {
                    display(.inlineFlex)
                    alignItems(.center)
                    padding(0.16.rem, 0.48.rem)
                    borderRadius(6.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface2)
                    color(ThemeVars.fg)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.72.rem)
                    cursor(.pointer)
                    Hover { borderColor(ThemeVars.fg) }
                    Qualifier(.attr("aria-pressed", equals: "true")) {
                        background(activeBg)
                        borderColor(ThemeVars.fg)
                        fontWeight(.semibold)
                    }
                }
                Rule(jCommit) {
                    display(.inlineBlock)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.72.rem)
                    padding(0.12.rem, 0.42.rem)
                    borderRadius(5.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    color(ThemeVars.muted)
                    textDecoration(.none)
                    Hover {
                        color(ThemeVars.fg)
                        borderColor(ThemeVars.fg)
                    }
                }
                Rule(jEvidenceList) {
                    display(.flex)
                    flexDirection(.column)
                    gap(0.75.rem)
                }
                Rule(jStudyCard) {
                    padding(0.95.rem, 1.15.rem)
                    borderRadius(10.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface)
                    Qualifier(.attr("hidden")) { display(.none) }
                }
                Rule(jStudyReason) {
                    fontSize(0.9.rem)
                    lineHeight(.unitless(1.52))
                    color(ThemeVars.muted)
                    margin(.block, 0.45.rem, 0.6.rem)
                }
                Rule(jStatusShipped) {
                    background(okBg)
                    borderColor(okBorder)
                    color(ThemeVars.fg)
                }
                Rule(jStatusProgress) {
                    background(progBg)
                    borderColor(progBorder)
                    color(ThemeVars.fg)
                }
                Rule(jStatusPlanned) {
                    background(ThemeVars.surface2)
                    color(ThemeVars.muted)
                }
            }
        }
    }
}
