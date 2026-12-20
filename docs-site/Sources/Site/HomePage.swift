internal import Esperluette

@Page("/")
struct HomePage: Page {
    @Store(ApiIndexStore.self) private var api
    @Store(BookStore.self) private var chapters

    private static let heroSnippet = """
        ```al
        mod app.score

        /// Keeps a score within 0...max; verified at compile time.
        pub fun clampScore(_ value: i32, max: i32) -> i32
        spec {
            requires max >= 0
            ensures  result >= 0 && result <= max
        } {
            if value < 0 { return 0 }
            if value > max { return max }
            value
        }

        test "clamps below zero and above max" {
            expect(clampScore(-5, max: 100) == 0)
            expect(clampScore(42, max: 100) == 42)
            expect(clampScore(150, max: 100) == 100)
        }
        ```
        """

    var metadata: PageMetadata {
        PageMetadata(
            title: "al · Compiled, Formally Verified Systems Language",
            description:
                "Learn al with The al Book, explore the 16-domain standard library API reference, and look up CLI & language specifications."
        )
    }

    var body: some View {
        let categories = api.groupedCategories
        let firstChapter = chapters.first
        let tourChapter = chapters.count > 1 ? chapters[1] : nil

        DocsLayout(showSidebar: false) {
            section(classes: .class(DocsTheme.docsHero)) {
                span("Compiled · Formally Verified · Zero-Allocation", classes: .class(DocsTheme.docsEyebrow))
                h1("al")
                p(
                    "A compiled systems language with built-in FormalSAT/IC3 verification, deterministic value ownership, structured actors, hardware SIMD, and native LLVM, Metal, and WebAssembly backends."
                )
                .class(DocsTheme.docsLede)
                div(classes: .class(DocsTheme.docsHeroActions)) {
                    if let firstChapter {
                        SiteLink(
                            to: BookChapterRoute(slug: firstChapter.slug),
                            classes: [ThemeClasses.button, ThemeClasses.buttonPrimary]
                        ) {
                            "Get Started"
                        }
                    } else {
                        SiteLink(to: BookIndexPage.self, classes: [ThemeClasses.button, ThemeClasses.buttonPrimary]) {
                            "Get Started"
                        }
                    }
                    if let tourChapter {
                        SiteLink(to: BookChapterRoute(slug: tourChapter.slug), classes: .class(ThemeClasses.button)) {
                            "Take the Tour"
                        }
                    }
                    SiteLink(to: ApiIndexPage.self, classes: .class(ThemeClasses.button)) {
                        "Standard Library"
                    }
                }
                MarkdownView(Self.heroSnippet, classes: .class(DocsTheme.docsProse))
            }

            section(classes: .class(DocsTheme.docsSection)) {
                h2("Where to Start")
                div(classes: .class(DocsTheme.docsGrid)) {
                    if let firstChapter {
                        SiteLink(to: BookChapterRoute(slug: firstChapter.slug), classes: .class(DocsTheme.docsCard)) {
                            span("01 · START", classes: .class(DocsTheme.docsCardEyebrow))
                            span("Get Started", classes: .class(DocsTheme.docsCardTitle))
                            span(
                                "Install the toolchain, run your first program, verify a FormalSAT contract, and execute tests under ThreadSanitizer.",
                                classes: .class(DocsTheme.docsCardSummary)
                            )
                            span("5 min quickstart", classes: .class(DocsTheme.docsCardMeta))
                        }
                    }
                    SiteLink(to: BookIndexPage.self, classes: .class(DocsTheme.docsCard)) {
                        span("02 · LEARN", classes: .class(DocsTheme.docsCardEyebrow))
                        span("The al Book", classes: .class(DocsTheme.docsCardTitle))
                        span(
                            "Progressive language guide from A Tour of al through types, errors, formal proofs, actors, SIMD, and packages.",
                            classes: .class(DocsTheme.docsCardSummary)
                        )
                        span("\(chapters.count) structured chapters", classes: .class(DocsTheme.docsCardMeta))
                    }
                    SiteLink(to: ApiIndexPage.self, classes: .class(DocsTheme.docsCard)) {
                        span("03 · API", classes: .class(DocsTheme.docsCardEyebrow))
                        span("Standard Library", classes: .class(DocsTheme.docsCardTitle))
                        span(
                            "Browse \(api.modules.count) modules across \(categories.count) domains with type-grouped APIs and verified runnable examples.",
                            classes: .class(DocsTheme.docsCardSummary)
                        )
                        span(
                            "\(api.totalPublicSymbols) APIs · \(api.totalDocExamples) verified examples",
                            classes: .class(DocsTheme.docsCardMeta)
                        )
                    }
                    SiteLink(to: ReferenceIndexPage.self, classes: .class(DocsTheme.docsCard)) {
                        span("04 · REFERENCE", classes: .class(DocsTheme.docsCardEyebrow))
                        span("CLI, Syntax & Style", classes: .class(DocsTheme.docsCardTitle))
                        span(
                            "Fast lookup tables for CLI commands, primitive types, checked vs wrapping operators, and canonical formatting rules.",
                            classes: .class(DocsTheme.docsCardSummary)
                        )
                        span("CLI · Language · Style Guide", classes: .class(DocsTheme.docsCardMeta))
                    }
                    SiteLink(to: JournalPage.self, classes: .class(DocsTheme.docsCard)) {
                        span("05 · LIVE JOURNAL", classes: .class(DocsTheme.docsCardEyebrow))
                        span("Roadmap, Decisions & Research", classes: .class(DocsTheme.docsCardTitle))
                        span(
                            "Interactive engineering timeline, precision roadmap, and evidence-linked SOTA research registry built directly from repo history.",
                            classes: .class(DocsTheme.docsCardSummary)
                        )
                        span("Timeline · Roadmap · 26 Studies", classes: .class(DocsTheme.docsCardMeta))
                    }
                }
            }

            section(classes: .class(DocsTheme.docsSection)) {
                h2("Design Pillars")
                div(classes: .class(DocsTheme.docsGrid)) {
                    div(classes: .class(DocsTheme.docsCard)) {
                        span("VERIFICATION", classes: .class(DocsTheme.docsCardEyebrow))
                        span("Built-in FormalSAT & IC3", classes: .class(DocsTheme.docsCardTitle))
                        span(
                            "Write requires, ensures, and invariant clauses in spec blocks; \(api.provenSymbols) standard library APIs are formally proven with zero runtime overhead.",
                            classes: .class(DocsTheme.docsCardSummary)
                        )
                    }
                    div(classes: .class(DocsTheme.docsCard)) {
                        span("MEMORY", classes: .class(DocsTheme.docsCardEyebrow))
                        span("Zero-Allocation Ownership", classes: .class(DocsTheme.docsCardTitle))
                        span(
                            "Value semantics, mutable borrowing (mut), stack Span<T>, and explicit unsafe boundaries without a garbage collector.",
                            classes: .class(DocsTheme.docsCardSummary)
                        )
                    }
                    div(classes: .class(DocsTheme.docsCard)) {
                        span("CONCURRENCY", classes: .class(DocsTheme.docsCardEyebrow))
                        span("Actors, async let & TSan", classes: .class(DocsTheme.docsCardTitle))
                        span(
                            "Compile-time actor isolation, structured TaskGroup parallelism, deadlock-free lock release across await, and --sanitize=thread.",
                            classes: .class(DocsTheme.docsCardSummary)
                        )
                    }
                    div(classes: .class(DocsTheme.docsCard)) {
                        span("BACKENDS", classes: .class(DocsTheme.docsCardEyebrow))
                        span("LLVM, Metal, WASM32 & C11", classes: .class(DocsTheme.docsCardTitle))
                        span(
                            "Emit native ARM64/x86_64 binaries, Apple GPU Metal kernels, compact WebAssembly modules, or portable C11 from one source.",
                            classes: .class(DocsTheme.docsCardSummary)
                        )
                    }
                }
            }
        }
    }
}
