internal import Esperluette

@CSSTokens(
    "docs-brand-wrap",
    "docs-brand",
    "docs-monogram",
    "docs-version",
    "docs-workspace",
    "docs-sidebar",
    "docs-sidebar-nav",
    "docs-side-group",
    "docs-side-disclosure",
    "docs-side-summary",
    "docs-side-count",
    "docs-side-label",
    "docs-side-list",
    "docs-side-link",
    "docs-center",
    "docs-main",
    "docs-landing",
    "docs-drawer",
    "docs-toc-drawer",
    "docs-toc-rail",
    "docs-toc-nav",
    "docs-toc-label",
    "docs-toc-list",
    "docs-toc-sub",
    "docs-crumbs",
    "docs-hero",
    "docs-eyebrow",
    "docs-hero-actions",
    "docs-page-head",
    "docs-lede",
    "docs-section",
    "docs-section-lead",
    "docs-grid",
    "docs-card",
    "docs-card-head",
    "docs-card-title",
    "docs-card-eyebrow",
    "docs-card-summary",
    "docs-card-meta",
    "docs-prose",
    "docs-badge",
    "docs-badge-proven",
    "docs-badge-kind",
    "docs-quiet-meta",
    "docs-nested-group",
    "docs-group-label",
    "docs-symbol",
    "docs-symbol-head",
    "docs-symbol-title",
    "docs-symbol-anchor",
    "docs-kind-chip",
    "docs-spec-tags",
    "docs-tag",
    "docs-tag-proof",
    "docs-tag-guarantee",
    "docs-tag-warn",
    "docs-table-wide-col",
    "docs-table-kind-col",
    "docs-callout",
    "docs-callout-warn",
    "docs-callout-label",
    "docs-meta-row",
    "docs-stats",
    "docs-stat",
    "docs-stat-value",
    "docs-stat-label",
    "docs-pager",
    "docs-pager-card",
    "docs-pager-next",
    "docs-pager-label",
    "docs-pager-title",
    "docs-footer",
    "docs-footer-links",
    "docs-footer-meta"
)
enum DocsTheme {
    static let docsImportStrip = CSSClass("docs-import-strip", preserveName: true)
    static let docsSymbolSig = CSSClass("docs-symbol-sig", preserveName: true)
    static let docsPgRoot = CSSClass("docs-pg-root", preserveName: true)
    static let docsPgRow = CSSClass("docs-pg-row", preserveName: true)
    static let docsPgSelect = CSSClass("docs-pg-select", preserveName: true)
    static let docsPgBtn = CSSClass("docs-pg-btn", preserveName: true)
    static let docsPgBtnPrimary = CSSClass("docs-pg-btn-primary", preserveName: true)
    static let docsPgStatus = CSSClass("docs-pg-status", preserveName: true)
    static let docsPgEditor = CSSClass("docs-pg-editor", preserveName: true)
    static let docsPgMetrics = CSSClass("docs-pg-metrics", preserveName: true)
    static let docsPgOutput = CSSClass("docs-pg-output", preserveName: true)
    static let docsPgInput = CSSClass("docs-pg-input", preserveName: true)

    static var displayTitleSize: CSSLength {
        .clamp(
            min: .rem(1.85),
            preferred: .calc(.rem(1.25) + .vw(2.2)),
            max: .rem(2.65)
        )
    }

    static func squircleRadius(_ radius: CSSLength) -> CSSRuleItem {
        CSSRuleItem.supports(.supportsCornerShape(.squircle)) {
            .cornerShape(.squircle).borderRadius(radius)
        }
    }

    static var styleSheet: AemiCSS.StyleSheet {
        ThemeStyleSheet.base + workspaceSheet + contentSheet + proseSheet + playgroundSheet
    }

    private static var workspaceSheet: AemiCSS.StyleSheet {
        let activeBg: CSSColor = .colorMix(in: .oklab, .var(ThemeVars.fg), 7.5, .transparent)
        return StyleSheet {
            Layer(.overrides) {
                Rule(.root) {
                    set(ThemeVars.measure, 82.rem)
                }
                Rule(ThemeClasses.masthead) {
                    CSSRuleItem.paddingBlock(0.95.rem, 0.9.rem)
                    margin(.blockEnd, 1.5.rem)
                }
                Rule(docsBrandWrap) {
                    display(.inlineFlex)
                    alignItems(.center)
                    gap(0.6.rem)
                }
                Rule(docsBrand) {
                    display(.inlineFlex)
                    alignItems(.center)
                    gap(0.5.rem)
                    fontFamily(ThemeVars.fontDisplay)
                    fontSize(0.95.rem)
                    fontWeight(.semibold)
                    letterSpacing(-0.02.em)
                    textDecoration(.none)
                    color(ThemeVars.fg)
                }
                Rule(docsMonogram) {
                    display(.inlineFlex)
                    alignItems(.center)
                    justifyContent(.center)
                    width(1.5.rem)
                    height(1.5.rem)
                    borderRadius(6.px)
                    background(ThemeVars.fg)
                    color(ThemeVars.bg)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.78.rem)
                    fontWeight(.semibold)
                    squircleRadius(8.px)
                }
                Rule(docsVersion) {
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.7.rem)
                    fontVariantNumeric(.tabularNums)
                    color(ThemeVars.muted)
                    background(ThemeVars.surface2)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    borderRadius(999.px)
                    padding(0.1.rem, 0.48.rem)
                }
            }
            Layer(.layout) {
                Rule(docsLanding) {
                    maxWidth(58.rem)
                    margin(.inline, .auto)
                    padding(.blockStart, 1.25.rem)
                }
                Rule(docsWorkspace) {
                    display(.grid)
                    gridTemplateColumns(.length(16.5.rem), .minmax(.zero, 46.rem), .length(14.rem))
                    gap(.column, 2.5.rem)
                    alignItems(.start)
                    Media(.maxWidth(76.rem)) {
                        gridTemplateColumns(.length(16.rem), .minmax(.zero, 1.fr))
                    }
                    Media(.maxWidth(58.rem)) {
                        gridTemplateColumns(.minmax(.zero, 1.fr))
                    }
                }
                Rule(docsSidebar) {
                    position(.sticky)
                    inset(.blockStart, 4.75.rem)
                    maxHeight(.calc("100vh - 5.5rem"))
                    overflowY(.auto)
                    padding(.blockEnd, 2.rem)
                    padding(.inlineEnd, 1.15.rem)
                    border(.inlineEnd, 1.px, .solid, .var(ThemeVars.rule))
                    Media(.maxWidth(58.rem)) { display(.none) }
                    Media(.print) { display(.none) }
                }
                Rule(docsCenter) {
                    minWidth(.zero)
                }
                Rule(docsMain) {
                    minWidth(.zero)
                }
                Rule(docsTocRail) {
                    position(.sticky)
                    inset(.blockStart, 4.75.rem)
                    maxHeight(.calc("100vh - 5.5rem"))
                    overflowY(.auto)
                    padding(.blockEnd, 2.rem)
                    Media(.maxWidth(76.rem)) { display(.none) }
                    Media(.print) { display(.none) }
                }
            }
            Layer(.components) {
                Rule(docsSidebarNav) {
                    display(.flex)
                    flexDirection(.column)
                    gap(0.85.rem)
                }
                Rule(docsSideGroup) {
                    display(.flex)
                    flexDirection(.column)
                    gap(0.3.rem)
                    padding(.blockEnd, 0.75.rem)
                    border(.blockEnd, 1.px, .solid, .var(ThemeVars.rule))
                }
                Rule(docsSideDisclosure) {
                    borderRadius(8.px)
                    Descendant(.element("ul")) {
                        margin(.blockStart, 0.25.rem)
                        padding(.inlineStart, 0.45.rem)
                        border(.inlineStart, 1.px, .solid, .var(ThemeVars.rule))
                    }
                }
                Rule(docsSideSummary) {
                    display(.flex)
                    alignItems(.center)
                    justifyContent(.spaceBetween)
                    gap(0.5.rem)
                    cursor(.pointer)
                    padding(0.34.rem, 0.5.rem)
                    borderRadius(7.px)
                    fontFamily(ThemeVars.fontDisplay)
                    fontSize(0.84.rem)
                    fontWeight(.medium)
                    color(ThemeVars.fg)
                    Hover { background(activeBg) }
                }
                Rule(docsSideCount) {
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.7.rem)
                    fontVariantNumeric(.tabularNums)
                    color(ThemeVars.muted)
                    background(ThemeVars.surface2)
                    borderRadius(999.px)
                    padding(0.06.rem, 0.42.rem)
                }
                Rule(docsSideLabel, docsTocLabel) {
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.7.rem)
                    fontWeight(.semibold)
                    letterSpacing(0.08.em)
                    textTransform(.uppercase)
                    color(ThemeVars.muted)
                    margin(.blockEnd, 0.25.rem)
                }
                Rule(docsSideList) {
                    display(.flex)
                    flexDirection(.column)
                    gap(0.1.rem)
                }
                Rule(docsSideLink) {
                    display(.block)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.79.rem)
                    lineHeight(.unitless(1.38))
                    color(ThemeVars.muted)
                    textDecoration(.none)
                    padding(0.3.rem, 0.55.rem)
                    borderRadius(7.px)
                    Hover {
                        color(ThemeVars.fg)
                        background(activeBg)
                    }
                    Qualifier(.attr("aria-current", equals: "page")) {
                        color(ThemeVars.fg)
                        fontWeight(.semibold)
                        background(activeBg)
                    }
                }
                Rule(docsDrawer, docsTocDrawer) {
                    display(.none)
                    margin(.blockEnd, 1.rem)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    borderRadius(10.px)
                    background(ThemeVars.surface)
                    padding(0.65.rem, 0.95.rem)
                    squircleRadius(14.px)
                    Media(.print) { display(.none) }
                    Descendant(.element("summary")) {
                        cursor(.pointer)
                        fontFamily(ThemeVars.fontMono)
                        fontSize(0.78.rem)
                        fontWeight(.medium)
                        color(ThemeVars.fg)
                    }
                }
                Rule(docsDrawer) {
                    Media(.maxWidth(58.rem)) { display(.block) }
                }
                Rule(docsTocDrawer) {
                    Media(.maxWidth(76.rem)) { display(.block) }
                }
                Rule(docsTocNav) {
                    display(.flex)
                    flexDirection(.column)
                    gap(0.45.rem)
                }
                Rule(docsTocList) {
                    display(.flex)
                    flexDirection(.column)
                    gap(0.15.rem)
                    border(.inlineStart, 1.px, .solid, .var(ThemeVars.rule))
                    padding(.inlineStart, 0.65.rem)
                    fontSize(0.8.rem)
                    lineHeight(.unitless(1.38))
                    Descendant(.element("a")) {
                        display(.block)
                        padding(0.24.rem, 0.48.rem)
                        borderRadius(6.px)
                        color(ThemeVars.muted)
                        textDecoration(.none)
                        Hover {
                            color(ThemeVars.fg)
                            background(activeBg)
                        }
                    }
                }
                Rule(docsTocSub) {
                    padding(.inlineStart, 0.65.rem)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.75.rem)
                }
            }
        }
    }
}
