internal import Esperluette

struct DocsTOC: View {
    let headings: [MarkdownHeading]
    let asLandmark: Bool

    init(headings: [MarkdownHeading], asLandmark: Bool = true) {
        self.headings = headings
        self.asLandmark = asLandmark
    }

    var body: some View {
        let visible = headings.filter { $0.level == 2 || $0.level == 3 }
        if !visible.isEmpty {
            if asLandmark {
                nav(classes: .class(DocsTheme.docsTocNav)) {
                    p("On this page").class(DocsTheme.docsTocLabel)
                    tocList(visible)
                }
                .ariaLabel("On this page")
            } else {
                div(classes: .class(DocsTheme.docsTocNav)) {
                    tocList(visible)
                }
            }
        }
    }

    private func tocList(_ items: [MarkdownHeading]) -> HTMLFlow {
        ol(classes: [DocsTheme.docsTocList, ThemeClasses.plainList]) {
            for heading in items {
                li(classes: heading.level == 3 ? .class(DocsTheme.docsTocSub) : []) {
                    a(heading.title, href: "#\(heading.id)")
                }
            }
        }
    }
}
