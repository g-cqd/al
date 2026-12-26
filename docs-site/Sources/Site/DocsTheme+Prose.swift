internal import Esperluette

extension DocsTheme {
    static var proseSheet: AemiCSS.StyleSheet {
        let bodyInk: CSSColor = .colorMix(in: .oklab, .var(ThemeVars.fg), 90, .var(ThemeVars.bg))
        return StyleSheet {
            Layer(.components) {
                Rule(docsProse) {
                    fontSize(0.95.rem)
                    lineHeight(.unitless(1.68))
                    color(bodyInk)
                    Descendant(.element("p")) {
                        margin(.blockEnd, 0.95.rem)
                    }
                    Descendant(.element("h2")) {
                        fontFamily(ThemeVars.fontDisplay)
                        fontSize(1.35.rem)
                        fontWeight(.semibold)
                        letterSpacing(-0.02.em)
                        lineHeight(.unitless(1.25))
                        color(ThemeVars.fg)
                        margin(.block, 2.4.rem, 0.8.rem)
                        padding(.blockStart, 1.25.rem)
                        border(.blockStart, 1.px, .solid, .var(ThemeVars.rule))
                        Qualifier(.pseudoClass("first-child")) {
                            margin(.blockStart, .zero)
                            padding(.blockStart, .zero)
                            border(.blockStart, .zero, .none, .transparent)
                        }
                    }
                    Descendant(.element("h3")) {
                        fontFamily(ThemeVars.fontDisplay)
                        fontSize(1.08.rem)
                        fontWeight(.semibold)
                        letterSpacing(-0.015.em)
                        color(ThemeVars.fg)
                        margin(.block, 1.75.rem, 0.55.rem)
                    }
                    Descendant(.element("h4")) {
                        fontFamily(ThemeVars.fontMono)
                        fontSize(0.76.rem)
                        fontWeight(.semibold)
                        textTransform(.uppercase)
                        letterSpacing(0.06.em)
                        color(ThemeVars.muted)
                        margin(.block, 1.15.rem, 0.45.rem)
                    }
                    Descendant(.element("li") + .element("li")) {
                        margin(.blockStart, 0.4.rem)
                    }
                    Descendant(.element("strong")) {
                        color(ThemeVars.fg)
                        fontWeight(.semibold)
                    }
                    Descendant(.element("blockquote")) {
                        position(.relative)
                        margin(.block, 1.25.rem)
                        padding(0.85.rem, 1.15.rem, 0.85.rem, 1.45.rem)
                        border(1.px, .solid, .var(ThemeVars.rule))
                        borderRadius(10.px)
                        background(ThemeVars.surface)
                        color(ThemeVars.muted)
                        Before {
                            content(.string(""))
                            position(.absolute)
                            inset(.block, 0.6.rem)
                            inset(.inlineStart, 0.55.rem)
                            width(3.px)
                            borderRadius(999.px)
                            background(ThemeVars.fg)
                        }
                    }
                }
                Rule(.class(docsProse) >> .element("ul"), .class(docsProse) >> .element("ol")) {
                    padding(.inlineStart, 1.35.rem)
                    margin(.blockEnd, 1.rem)
                }
            }
        }
    }

    static var playgroundSheet: AemiCSS.StyleSheet {
        StyleSheet {
            Layer(.components) {
                Rule(docsPgRoot) {
                    display(.grid)
                    gap(0.9.rem)
                }
                Rule(docsPgRow) {
                    display(.flex)
                    flexWrap(.wrap)
                    gap(0.5.rem)
                    alignItems(.center)
                }
                Rule(docsPgSelect) {
                    padding(0.4.rem, 0.65.rem)
                    borderRadius(6.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface)
                    color(ThemeVars.fg)
                }
                Rule(docsPgBtn) {
                    padding(0.42.rem, 0.8.rem)
                    borderRadius(6.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface)
                    color(ThemeVars.fg)
                    cursor(.pointer)
                }
                Rule(docsPgBtnPrimary) {
                    padding(0.42.rem, 0.8.rem)
                    borderRadius(6.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface2)
                    color(ThemeVars.fg)
                    fontWeight(.semibold)
                    cursor(.pointer)
                }
                Rule(docsPgStatus) {
                    fontSize(0.82.rem)
                    color(ThemeVars.muted)
                }
                Rule(docsPgEditor) {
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
                Rule(docsPgMetrics) {
                    display(.flex)
                    flexWrap(.wrap)
                    gap(0.45.rem)
                    fontSize(0.82.rem)
                    color(ThemeVars.muted)
                }
                Rule(docsPgOutput) {
                    margin(.zero)
                    padding(0.75.rem)
                    borderRadius(8.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface)
                    overflow(.auto)
                }
                Rule(docsPgInput) {
                    width(7.5.rem)
                    padding(0.35.rem)
                    borderRadius(6.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface)
                    color(ThemeVars.fg)
                }
            }
        }
    }
}
