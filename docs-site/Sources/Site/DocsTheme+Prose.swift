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

    static let docsPgHead = CSSClass("al-pg-head", preserveName: true)
    static let docsPgStage = CSSClass("al-pg-stage", preserveName: true)
    static let docsPgHighlightActive = CSSClass("al-pg-hl-on", preserveName: true)
    static let docsPgHighlight = CSSClass("al-pg-hl", preserveName: true)
    static let docsPgInputOverlay = CSSClass("al-pg-input", preserveName: true)

    private static let playgroundTokenPalette: [(token: String, light: String, dark: String)] = [
        ("tok-type", "#0f68a0", "#5dd8ff"),
        ("tok-fn", "#2c666d", "#72c7b4"),
        ("tok-prop", "#2e5082", "#a5bef0"),
        ("tok-string", "#c41a16", "#fc6a5d"),
        ("tok-num", "#1c00cf", "#d9c878"),
        ("tok-attr", "#7a4018", "#fd9c4f")
    ]

    static var playgroundSheet: AemiCSS.StyleSheet {
        let selBg: CSSColor = .colorMix(in: .oklab, .var(ThemeVars.fg), 22, .transparent)
        let fgVar = "var(\(ThemeVars.fg.name.rawValue))"
        let activeInputSel: CSSSelector = .compound([.class(docsPgStage), .class(docsPgHighlightActive)])
            >> .class(docsPgInputOverlay)
        let stageInputSel: CSSSelector = .class(docsPgStage) >> .class(docsPgInputOverlay)
        return StyleSheet {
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
                Rule(docsPgHead) {
                    justifyContent(.spaceBetween)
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
                Rule(docsPgStage) {
                    position(.relative)
                    height(24.rem)
                    minHeight(15.rem)
                    custom("resize", "vertical")
                    overflow(.hidden)
                    borderRadius(8.px)
                    border(1.px, .solid, .var(ThemeVars.rule))
                    background(ThemeVars.surface)
                    Qualifier(.pseudoClass("focus-within")) {
                        outline(2.px, .solid, .var(ThemeVars.fg))
                        outlineOffset(1.px)
                    }
                }
                Rule(.class(docsPgHighlight), stageInputSel) {
                    position(.absolute)
                    inset(.zero)
                    width(100.pct)
                    height(100.pct)
                    minHeight(.zero)
                    margin(.zero)
                    padding(0.75.rem)
                    border(.zero, .none, .transparent)
                    borderRadius(.zero)
                    boxSizing(.borderBox)
                    overflow(.auto)
                    fontFamily(ThemeVars.fontMono)
                    fontSize(0.88.rem)
                    lineHeight(.unitless(1.5))
                    letterSpacing(.zero)
                    tabSize(4)
                    whiteSpace(.pre)
                    overflowWrap(.normal)
                    custom("word-break", "normal")
                    custom("scrollbar-gutter", "stable")
                }
                Rule(docsPgHighlight) {
                    pointerEvents(.none)
                    background(.transparent)
                    color(ThemeVars.fg)
                    Descendant(.element("code")) {
                        custom("font", "inherit")
                        background(.transparent)
                        border(.zero, .none, .transparent)
                        padding(.zero)
                        color(.inherit)
                    }
                }
                Rule(stageInputSel) {
                    custom("resize", "none")
                    background(.transparent)
                    custom("outline", "none")
                }
                Rule(activeInputSel, preserved: true) {
                    color(.transparent)
                    custom("-webkit-text-fill-color", "transparent")
                    custom("caret-color", fgVar)
                    Qualifier(.pseudoElement("selection")) {
                        background(selBg)
                    }
                }
                Rule(.class(docsPgHighlight) >> .class(.preserved("tok-kw")), preserved: true) {
                    color(.lightDark(.validatedHex("#9b2393"), .validatedHex("#fc5fa3")))
                    fontWeight(.regular)
                }
                for (token, light, dark) in playgroundTokenPalette {
                    Rule(.class(docsPgHighlight) >> .class(.preserved(token)), preserved: true) {
                        color(.lightDark(.validatedHex(light), .validatedHex(dark)))
                    }
                }
                Rule(.class(docsPgHighlight) >> .class(.preserved("tok-comment")), preserved: true) {
                    color(ThemeVars.muted)
                    fontStyle(.italic)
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
