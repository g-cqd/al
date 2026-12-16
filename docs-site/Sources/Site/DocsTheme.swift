internal import Esperluette

@CSSTokens(
    "docs-brand-wrap",
    "docs-brand",
    "docs-monogram",
    "docs-workspace",
    "docs-sidebar",
    "docs-sidebar-nav",
    "docs-side-group",
    "docs-side-label",
    "docs-side-list",
    "docs-side-link",
    "docs-center",
    "docs-main",
    "docs-landing",
    "docs-drawer",
    "docs-hero",
    "docs-eyebrow",
    "docs-hero-actions",
    "docs-page-head",
    "docs-lede",
    "docs-section",
    "docs-grid",
    "docs-card",
    "docs-card-title",
    "docs-card-eyebrow",
    "docs-card-summary",
    "docs-card-meta",
    "docs-prose",
    "docs-badge",
    "docs-badge-proven",
    "docs-symbol",
    "docs-symbol-head",
    "docs-symbol-sig",
    "docs-member-table",
    "docs-meta-row",
    "docs-stats",
    "docs-stat",
    "docs-stat-value",
    "docs-stat-label",
    "docs-footer",
    "docs-footer-links",
    "docs-footer-meta"
)
enum DocsTheme {
    static var styleSheet: AemiCSS.StyleSheet {
        ThemeStyleSheet.base + layoutSheet + apiSheet
    }

    private static var layoutSheet: AemiCSS.StyleSheet {
        let activeBg: CSSColor = .colorMix(in: .oklab, .var(ThemeVars.fg), 7.5, .transparent)
        return StyleSheet {
            Layer(.overrides) {
                Rule(.root) {
                    set(ThemeVars.measure, 78.rem)
                }
                Rule(docsBrandWrap) {
                    display(.inlineFlex)
                    alignItems(.center)
                    gap(0.6.rem)
                }
                Rule(docsBrand) {
                    display(.inlineFlex)
                    alignItems(.center)
                    gap(0.45.rem)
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
                    fontSize(0.8.rem)
                    fontWeight(.semibold)
                }
            }
            Layer(.layout) {
                Rule(docsLanding) {
                    maxWidth(60.rem)
                    margin(.inline, .auto)
                    padding(.blockStart, 1.5.rem)
                }
                Rule(docsWorkspace) {
                    display(.grid)
                    gridTemplateColumns(.length(16.rem), .minmax(.zero, 1.fr))
                    gap(.column, 2.25.rem)
                    alignItems(.start)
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
                    padding(.inlineEnd, 1.rem)
                    border(.inlineEnd, 1.px, .solid, .var(ThemeVars.rule))
                    Media(.maxWidth(58.rem)) { display(.none) }
                }
                Rule(docsCenter) {
                    minWidth(.zero)
                }
                Rule(docsMain) {
                    minWidth(.zero)
                }
                Rule(docsDrawer) {
                    display(.none)
                    margin(.blockEnd, 1.rem)
                    Media(.maxWidth(58.rem)) { display(.block) }
                }
            }
            Layer(.components) {
                Rule(docsSidebarNav) {
                    display(.flex)
                    flexDirection(.column)
                    gap(1.1.rem)
                }
                Rule(docsSideGroup) {
                    display(.flex)
                    flexDirection(.column)
                    gap(0.3.rem)
                }
                Rule(docsSideLabel) {
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.72.rem)
                    fontWeight(.semibold)
                    textTransform(.uppercase)
                    letterSpacing(0.06.em)
                    color(ThemeVars.muted)
                    margin(.blockEnd, 0.2.rem)
                }
                Rule(docsSideList) {
                    display(.flex)
                    flexDirection(.column)
                    gap(0.15.rem)
                }
                Rule(docsSideLink) {
                    display(.block)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.8.rem)
                    color(ThemeVars.muted)
                    textDecoration(.none)
                    padding(0.25.rem, 0.5.rem)
                    borderRadius(6.px)
                    Hover { color(ThemeVars.fg) }
                    Qualifier(.attr("aria-current", equals: "page")) {
                        color(ThemeVars.fg)
                        fontWeight(.medium)
                        background(activeBg)
                    }
                }
            }
        }
    }

    private static var apiSheet: AemiCSS.StyleSheet {
        StyleSheet {
            Layer(.components) {
                Rule(docsHero) {
                    padding(.blockEnd, 2.rem)
                    margin(.blockEnd, 2.25.rem)
                    border(.blockEnd, 1.px, .solid, .var(ThemeVars.rule))
                }
                Rule(docsEyebrow) {
                    display(.inlineBlock)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.76.rem)
                    textTransform(.uppercase)
                    letterSpacing(0.06.em)
                    color(ThemeVars.muted)
                    margin(.blockEnd, 0.5.rem)
                }
                Rule(docsLede) {
                    fontSize(1.0625.rem)
                    lineHeight(.unitless(1.6))
                    color(ThemeVars.muted)
                    maxWidth(46.rem)
                    margin(.blockEnd, 1.25.rem)
                }
                Rule(docsHeroActions) {
                    display(.flex)
                    flexWrap(.wrap)
                    gap(0.75.rem)
                    margin(.blockEnd, 1.5.rem)
                }
                Rule(docsSection) {
                    margin(.blockStart, 2.5.rem)
                }
                Rule(docsStats) {
                    display(.grid)
                    gridTemplateColumns(.repeatAutoFit(11.rem, 1.fr))
                    gap(0.9.rem)
                    margin(.block, 1.5.rem)
                }
                Rule(docsStat) {
                    border(1.px, .solid, .var(ThemeVars.rule))
                    borderRadius(10.px)
                    padding(0.9.rem, 1.rem)
                    background(ThemeVars.surface2)
                }
                Rule(docsStatValue) {
                    display(.block)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(1.35.rem)
                    fontWeight(.semibold)
                    color(ThemeVars.fg)
                }
                Rule(docsStatLabel) {
                    display(.block)
                    fontSize(0.8.rem)
                    color(ThemeVars.muted)
                }
                Rule(docsGrid) {
                    display(.grid)
                    gridTemplateColumns(.repeatAutoFill(16.5.rem, 1.fr))
                    gap(0.9.rem)
                }
                Rule(docsCard) {
                    display(.flex)
                    flexDirection(.column)
                    gap(0.35.rem)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    borderRadius(10.px)
                    padding(0.95.rem, 1.05.rem)
                    textDecoration(.none)
                    color(ThemeVars.fg)
                    Hover { borderColor(ThemeVars.faint) }
                }
                Rule(docsCardEyebrow) {
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.72.rem)
                    textTransform(.uppercase)
                    color(ThemeVars.muted)
                }
                Rule(docsCardTitle) {
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.92.rem)
                    fontWeight(.semibold)
                    color(ThemeVars.fg)
                }
                Rule(docsCardSummary) {
                    fontSize(0.85.rem)
                    color(ThemeVars.muted)
                    lineHeight(.unitless(1.5))
                }
                Rule(docsCardMeta) {
                    margin(.blockStart, .auto)
                    padding(.blockStart, 0.35.rem)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.74.rem)
                    color(ThemeVars.muted)
                }
                Rule(docsPageHead) {
                    padding(.blockEnd, 1.5.rem)
                    margin(.blockEnd, 1.75.rem)
                    border(.blockEnd, 1.px, .solid, .var(ThemeVars.rule))
                }
                Rule(docsMetaRow) {
                    display(.flex)
                    flexWrap(.wrap)
                    alignItems(.center)
                    gap(0.45.rem)
                    margin(.blockStart, 0.5.rem)
                }
                Rule(docsBadge) {
                    display(.inlineBlock)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.72.rem)
                    padding(0.14.rem, 0.5.rem)
                    borderRadius(999.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface2)
                    color(ThemeVars.muted)
                    textDecoration(.none)
                }
                Rule(docsBadgeProven) {
                    color(ThemeVars.fg)
                    fontWeight(.semibold)
                }
                Rule(docsSymbol) {
                    border(1.px, .solid, .var(ThemeVars.rule))
                    borderRadius(10.px)
                    padding(1.rem, 1.15.rem)
                    margin(.blockEnd, 1.rem)
                }
                Rule(docsSymbolHead) {
                    display(.flex)
                    flexWrap(.wrap)
                    alignItems(.center)
                    justifyContent(.spaceBetween)
                    gap(0.5.rem)
                    margin(.blockEnd, 0.5.rem)
                }
                Rule(docsSymbolSig) {
                    display(.block)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.84.rem)
                    padding(0.55.rem, 0.75.rem)
                    borderRadius(8.px)
                    background(ThemeVars.surface2)
                    overflowX(.auto)
                    margin(.blockEnd, 0.75.rem)
                }
                Rule(docsMemberTable) {
                    width(.percent(100))
                    borderCollapse(.collapse)
                    fontSize(0.85.rem)
                    margin(.blockStart, 0.75.rem)
                }
                Rule(docsFooter) {
                    margin(.blockStart, 3.rem)
                    padding(.blockStart, 1.25.rem)
                    border(.blockStart, 1.px, .solid, .var(ThemeVars.rule))
                    display(.flex)
                    flexWrap(.wrap)
                    justifyContent(.spaceBetween)
                    gap(0.75.rem)
                    fontSize(0.82.rem)
                    color(ThemeVars.muted)
                }
                Rule(docsFooterLinks) {
                    display(.flex)
                    flexWrap(.wrap)
                    gap(1.rem)
                }
            }
        }
    }
}
