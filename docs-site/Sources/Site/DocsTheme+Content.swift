internal import Esperluette

extension DocsTheme {
    static var contentSheet: AemiCSS.StyleSheet {
        let provenBg: CSSColor = .colorMix(in: .oklab, .var(ThemeVars.fg), 6, .var(ThemeVars.surface2))
        let guaranteeBg: CSSColor = .colorMix(in: .oklab, .hex("#059669"), 10, .var(ThemeVars.surface))
        let guaranteeBorder: CSSColor = .colorMix(in: .oklab, .hex("#059669"), 32, .var(ThemeVars.rule))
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
                    fontSize(0.83.rem)
                    lineHeight(.unitless(1.5))
                    padding(0.55.rem, 0.85.rem)
                    borderRadius(8.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface2)
                    overflowX(.auto)
                    margin(.block, 0.75.rem, 0.85.rem)
                    Descendant(.element("code")) {
                        background(.transparent)
                        border(.zero, .none, .transparent)
                        padding(.zero)
                        fontSize(1.em)
                        fontWeight(.regular)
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
                    margin(.blockStart, 1.5.rem)
                }
                Rule(docsGroupLabel) {
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.72.rem)
                    fontWeight(.semibold)
                    letterSpacing(0.08.em)
                    textTransform(.uppercase)
                    color(ThemeVars.muted)
                    margin(.block, 1.75.rem, 0.75.rem)
                    padding(.blockEnd, 0.35.rem)
                    border(.blockEnd, 1.px, .solid, .var(ThemeVars.rule))
                }
                Rule(docsSymbol) {
                    padding(0.2.rem, .zero, 0.35.rem, 1.rem)
                    border(.inlineStart, 2.px, .solid, .var(ThemeVars.rule))
                    margin(.block, 1.4.rem, 1.65.rem)
                    custom("scroll-margin-top", "5.5rem")
                }
                Rule(CSSSelector.compound([.class(docsSymbol), .pseudoClass("target")])) {
                    borderColor(ThemeVars.fg)
                }
                Rule(docsSymbolHead) {
                    display(.flex)
                    flexWrap(.wrap)
                    alignItems(.center)
                    justifyContent(.spaceBetween)
                    gap(0.5.rem, 0.85.rem)
                    margin(.blockEnd, 0.65.rem)
                }
                Rule(docsSymbolTitle) {
                    display(.inlineFlex)
                    alignItems(.center)
                    gap(0.5.rem)
                    minWidth(.zero)
                    Descendant(.element("h3")) {
                        fontFamily(ThemeVars.fontMono)
                        fontSize(1.04.rem)
                        fontWeight(.semibold)
                        letterSpacing(-0.015.em)
                        color(ThemeVars.fg)
                        margin(.zero)
                    }
                }
                Rule(docsSymbolAnchor) {
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.85.rem)
                    color(ThemeVars.faint)
                    textDecoration(.none)
                    Hover { color(ThemeVars.fg) }
                }
                Rule(docsKindChip) {
                    display(.inlineBlock)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.7.rem)
                    fontWeight(.semibold)
                    letterSpacing(0.03.em)
                    padding(0.12.rem, 0.44.rem)
                    borderRadius(5.px)
                    background(ThemeVars.surface2)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    color(ThemeVars.muted)
                }
                Rule(docsSpecTags) {
                    display(.flex)
                    flexWrap(.wrap)
                    alignItems(.center)
                    gap(0.35.rem)
                }
                Rule(docsTag) {
                    display(.inlineBlock)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.7.rem)
                    fontWeight(.medium)
                    padding(0.14.rem, 0.48.rem)
                    borderRadius(999.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface2)
                    color(ThemeVars.muted)
                    whiteSpace(.nowrap)
                }
                Rule(docsTagProof) {
                    background(provenBg)
                    borderColor(ThemeVars.faint)
                    color(ThemeVars.fg)
                    fontWeight(.semibold)
                }
                Rule(docsTagGuarantee) {
                    background(guaranteeBg)
                    borderColor(guaranteeBorder)
                    color(ThemeVars.fg)
                }
                Rule(docsTagWarn) {
                    background(warnBg)
                    borderColor(warnBorder)
                    color(ThemeVars.fg)
                }
                Rule(docsSymbolSig) {
                    display(.block)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.83.rem)
                    lineHeight(.unitless(1.55))
                    padding(0.72.rem, 0.95.rem)
                    borderRadius(9.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface2)
                    overflowX(.auto)
                    margin(.block, .zero, 0.9.rem)
                    Descendant(.element("code")) {
                        background(.transparent)
                        border(.zero, .none, .transparent)
                        padding(.zero)
                        fontSize(1.em)
                        fontWeight(.regular)
                    }
                }
                Rule(docsTableWideCol) {
                    minWidth(17.rem)
                }
                Rule(docsTableKindCol) {
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.76.rem)
                    color(ThemeVars.muted)
                    whiteSpace(.nowrap)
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
