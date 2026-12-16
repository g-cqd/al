internal import Esperluette

extension DocsTheme {
    static var contentSheet: AemiCSS.StyleSheet {
        let provenBg: CSSColor = .colorMix(in: .oklab, .var(ThemeVars.fg), 6, .var(ThemeVars.surface2))
        let warnBg: CSSColor = .colorMix(in: .oklab, .hex("#d97706"), 9, .var(ThemeVars.surface))
        let warnBorder: CSSColor = .colorMix(in: .oklab, .hex("#d97706"), 36, .var(ThemeVars.rule))
        return StyleSheet {
            Layer(.components) {
                Rule(docsCrumbs) {
                    margin(.blockEnd, 0.9.rem)
                    color(ThemeVars.muted)
                    fontSize(0.8125.rem)
                    Descendant(.element("ol")) {
                        display(.flex)
                        flexWrap(.wrap)
                        alignItems(.center)
                        gap(0.4.rem)
                    }
                    Descendant(.element("a")) {
                        color(ThemeVars.muted)
                        textDecoration(.none)
                        Hover { color(ThemeVars.fg) }
                    }
                    Descendant(.element("li") + .element("li")) {
                        Before {
                            content(.string("/"))
                            color(ThemeVars.faint)
                            margin(.inlineEnd, 0.4.rem)
                        }
                    }
                }
                Rule(docsHero) {
                    padding(.blockEnd, 2.25.rem)
                    margin(.blockEnd, 2.5.rem)
                    border(.blockEnd, 1.px, .solid, .var(ThemeVars.rule))
                    Descendant(.element("h1")) {
                        fontFamily(ThemeVars.fontDisplay)
                        fontSize(displayTitleSize)
                        fontWeight(.semibold)
                        letterSpacing(-0.028.em)
                        lineHeight(.unitless(1.08))
                        margin(.block, 0.55.rem, 0.9.rem)
                    }
                }
                Rule(docsEyebrow) {
                    display(.inlineBlock)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.74.rem)
                    fontWeight(.medium)
                    letterSpacing(0.06.em)
                    textTransform(.uppercase)
                    fontVariantNumeric(.tabularNums)
                    color(ThemeVars.muted)
                }
                Rule(docsLede) {
                    fontSize(1.05.rem)
                    lineHeight(.unitless(1.62))
                    color(ThemeVars.muted)
                    maxWidth(44.rem)
                    margin(.blockEnd, 1.15.rem)
                }
                Rule(docsHeroActions) {
                    display(.flex)
                    flexWrap(.wrap)
                    gap(0.75.rem)
                    margin(.block, 1.35.rem, 1.75.rem)
                }
                Rule(docsPageHead) {
                    padding(.blockEnd, 1.6.rem)
                    margin(.blockEnd, 2.rem)
                    border(.blockEnd, 1.px, .solid, .var(ThemeVars.rule))
                    Descendant(.element("h1")) {
                        fontFamily(ThemeVars.fontDisplay)
                        fontSize(displayTitleSize)
                        fontWeight(.semibold)
                        letterSpacing(-0.025.em)
                        lineHeight(.unitless(1.12))
                        margin(.block, 0.35.rem, 0.75.rem)
                    }
                }
                Rule(docsImportStrip) {
                    display(.block)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.82.rem)
                    padding(0.5.rem, 0.75.rem)
                    borderRadius(8.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface2)
                    overflowX(.auto)
                    margin(.block, 0.75.rem, 0.85.rem)
                    Descendant(.element("pre")) {
                        margin(.zero)
                        padding(.zero)
                        border(.zero, .none, .transparent)
                        background(.transparent)
                    }
                }
                Rule(docsSection) {
                    margin(.blockStart, 2.75.rem)
                    Child(.element("h2")) {
                        fontFamily(ThemeVars.fontDisplay)
                        fontSize(1.32.rem)
                        fontWeight(.semibold)
                        letterSpacing(-0.02.em)
                        color(ThemeVars.fg)
                        padding(.blockEnd, 0.55.rem)
                        margin(.blockEnd, 1.1.rem)
                        border(.blockEnd, 1.px, .solid, .var(ThemeVars.rule))
                    }
                }
                Rule(docsSectionLead) {
                    fontSize(0.92.rem)
                    color(ThemeVars.muted)
                    lineHeight(.unitless(1.55))
                    margin(.blockEnd, 1.1.rem)
                    maxWidth(44.rem)
                }
                Rule(docsStats) {
                    display(.grid)
                    gridTemplateColumns(.repeatAutoFit(11.rem, 1.fr))
                    gap(0.9.rem)
                    margin(.block, 1.75.rem)
                }
                Rule(docsStat) {
                    border(1.px, .solid, .var(ThemeVars.rule))
                    borderRadius(12.px)
                    squircleRadius(16.px)
                    padding(1.rem, 1.15.rem)
                    background(ThemeVars.surface)
                }
                Rule(docsStatValue) {
                    display(.block)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(1.45.rem)
                    fontWeight(.semibold)
                    fontVariantNumeric(.tabularNums)
                    letterSpacing(-0.02.em)
                    color(ThemeVars.fg)
                }
                Rule(docsStatLabel) {
                    display(.block)
                    fontSize(0.8.rem)
                    color(ThemeVars.muted)
                    margin(.blockStart, 0.2.rem)
                }
                Rule(docsGrid) {
                    display(.grid)
                    gridTemplateColumns(.repeatAutoFill(16.5.rem, 1.fr))
                    gap(0.95.rem)
                }
                Rule(docsCard) {
                    display(.flex)
                    flexDirection(.column)
                    gap(0.42.rem)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    borderRadius(12.px)
                    squircleRadius(16.px)
                    padding(1.1.rem, 1.2.rem)
                    background(ThemeVars.surface)
                    textDecoration(.none)
                    color(ThemeVars.fg)
                    transition("border-color", 140.ms, .ease)
                    Hover { borderColor(ThemeVars.faint) }
                }
                Rule(docsCardHead) {
                    display(.flex)
                    alignItems(.center)
                    justifyContent(.spaceBetween)
                    gap(0.5.rem)
                }
                Rule(docsCardEyebrow) {
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.7.rem)
                    fontWeight(.medium)
                    letterSpacing(0.06.em)
                    textTransform(.uppercase)
                    color(ThemeVars.muted)
                }
                Rule(docsCardTitle) {
                    fontFamily(ThemeVars.fontDisplay)
                    fontSize(1.0.rem)
                    fontWeight(.semibold)
                    letterSpacing(-0.015.em)
                    color(ThemeVars.fg)
                }
                Rule(docsCardSummary) {
                    fontSize(0.86.rem)
                    color(ThemeVars.muted)
                    lineHeight(.unitless(1.54))
                }
                Rule(docsCardMeta) {
                    margin(.blockStart, .auto)
                    padding(.blockStart, 0.45.rem)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.73.rem)
                    fontVariantNumeric(.tabularNums)
                    color(ThemeVars.muted)
                }
                Rule(docsMetaRow) {
                    display(.flex)
                    flexWrap(.wrap)
                    alignItems(.center)
                    gap(0.45.rem)
                    margin(.blockStart, 0.55.rem)
                }
                Rule(docsBadge) {
                    display(.inlineBlock)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.72.rem)
                    fontVariantNumeric(.tabularNums)
                    padding(0.16.rem, 0.52.rem)
                    borderRadius(999.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface2)
                    color(ThemeVars.muted)
                    textDecoration(.none)
                    Hover { borderColor(ThemeVars.faint) }
                }
                Rule(docsBadgeProven) {
                    background(provenBg)
                    color(ThemeVars.fg)
                    fontWeight(.semibold)
                }
                Rule(docsBadgeKind) {
                    color(ThemeVars.fg)
                    fontWeight(.medium)
                }
                Rule(docsQuietMeta) {
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.76.rem)
                    fontVariantNumeric(.tabularNums)
                    color(ThemeVars.muted)
                    margin(.block, 0.35.rem, .zero)
                }
                Rule(docsNestedGroup) {
                    padding(.inlineStart, 1.05.rem)
                    border(.inlineStart, 2.px, .solid, .var(ThemeVars.rule))
                    margin(.blockStart, 1.25.rem)
                }
                Rule(docsSymbol) {
                    padding(.block, 1.15.rem, 0.35.rem)
                    border(.blockStart, 1.px, .solid, .var(ThemeVars.rule))
                    margin(.blockEnd, 0.9.rem)
                    FirstChild {
                        border(.blockStart, .zero, .none, .transparent)
                        padding(.blockStart, .zero)
                    }
                }
                Rule(docsSymbolHead) {
                    display(.flex)
                    flexWrap(.wrap)
                    alignItems(.baseline)
                    justifyContent(.spaceBetween)
                    gap(0.5.rem)
                    margin(.blockEnd, 0.55.rem)
                    Descendant(.element("h3")) {
                        fontFamily(ThemeVars.fontMono)
                        fontSize(1.0.rem)
                        fontWeight(.semibold)
                        letterSpacing(-0.015.em)
                        color(ThemeVars.fg)
                        margin(.zero)
                    }
                }
                Rule(docsSymbolMeta) {
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.73.rem)
                    color(ThemeVars.muted)
                }
                Rule(docsSymbolMetaProven) {
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.73.rem)
                    fontWeight(.semibold)
                    color(ThemeVars.fg)
                }
                Rule(docsSymbolSig) {
                    display(.block)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.83.rem)
                    lineHeight(.unitless(1.52))
                    padding(0.7.rem, 0.9.rem)
                    borderRadius(9.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface2)
                    overflowX(.auto)
                    margin(.blockEnd, 0.85.rem)
                    Descendant(.element("pre")) {
                        margin(.zero)
                        padding(.zero)
                        border(.zero, .none, .transparent)
                        background(.transparent)
                    }
                }
                Rule(docsSpecLine) {
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.78.rem)
                    color(ThemeVars.muted)
                    padding(0.4.rem, 0.65.rem)
                    borderRadius(7.px)
                    background(ThemeVars.surface2)
                    margin(.blockEnd, 0.8.rem)
                }
                Rule(docsCallout) {
                    position(.relative)
                    margin(.block, 0.85.rem)
                    padding(0.75.rem, 1.rem, 0.75.rem, 1.25.rem)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    borderRadius(10.px)
                    background(ThemeVars.surface2)
                    fontSize(0.89.rem)
                    Before {
                        content(.string(""))
                        position(.absolute)
                        inset(.block, 0.55.rem)
                        inset(.inlineStart, 0.45.rem)
                        width(3.px)
                        borderRadius(999.px)
                        background(ThemeVars.fg)
                    }
                }
                Rule(docsCalloutWarn) {
                    background(warnBg)
                    borderColor(warnBorder)
                }
                Rule(docsCalloutLabel) {
                    display(.block)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.72.rem)
                    fontWeight(.semibold)
                    textTransform(.uppercase)
                    letterSpacing(0.06.em)
                    color(ThemeVars.fg)
                    margin(.blockEnd, 0.25.rem)
                }
                Rule(docsPager) {
                    display(.grid)
                    gridTemplateColumns(.repeat(.count(2), .minmax(.zero, 1.fr)))
                    gap(1.rem)
                    margin(.blockStart, 3.rem)
                    padding(.blockStart, 1.75.rem)
                    border(.blockStart, 1.px, .solid, .var(ThemeVars.rule))
                    Media(.maxWidth(36.rem)) {
                        gridTemplateColumns(.length(1.fr))
                    }
                    Media(.print) { display(.none) }
                }
                Rule(docsPagerCard) {
                    display(.flex)
                    flexDirection(.column)
                    gap(0.25.rem)
                    padding(0.95.rem, 1.15.rem)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    borderRadius(12.px)
                    squircleRadius(16.px)
                    background(ThemeVars.surface)
                    textDecoration(.none)
                    transition("border-color", 140.ms, .ease)
                    Hover { borderColor(ThemeVars.faint) }
                }
                Rule(docsPagerNext) {
                    textAlign(.end)
                }
                Rule(docsPagerLabel) {
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.7.rem)
                    letterSpacing(0.05.em)
                    textTransform(.uppercase)
                    color(ThemeVars.muted)
                }
                Rule(docsPagerTitle) {
                    fontFamily(ThemeVars.fontMono)
                    fontWeight(.semibold)
                    fontSize(0.9.rem)
                    color(ThemeVars.fg)
                }
                Rule(docsFooter) {
                    margin(.blockStart, 3.5.rem)
                    padding(.blockStart, 1.5.rem)
                    border(.blockStart, 1.px, .solid, .var(ThemeVars.rule))
                    display(.flex)
                    flexDirection(.column)
                    gap(0.75.rem)
                    fontSize(0.84.rem)
                    color(ThemeVars.muted)
                }
                Rule(docsFooterLinks, docsFooterMeta) {
                    display(.flex)
                    flexWrap(.wrap)
                    justifyContent(.spaceBetween)
                    alignItems(.center)
                    gap(1.rem)
                }
            }
        }
    }
}
