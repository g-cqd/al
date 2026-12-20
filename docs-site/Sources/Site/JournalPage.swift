internal import Esperluette

@Page("/journal", aliases: ["/roadmap", "/research", "/changelog"])
struct JournalPage: Page {
    @Store(JournalEntryStore.self) private var entries
    @Store(RoadmapStore.self) private var roadmap
    @Store(EvidenceRegistryStore.self) private var registry

    var metadata: PageMetadata {
        PageMetadata(
            title: "Journal & Research · al",
            description:
                "Live engineering journal, precision roadmap, and evidence-linked SOTA research registry constructed directly from the al repository.",
            scripts: [JournalInteractionScript.script]
        )
    }

    var body: some View {
        let kinds = ["all", "milestone", "decision", "audit", "research", "performance"]
        let domains = ["all"] + registry.domains
        let shippedPhases = roadmap.phases.filter { $0.status == "shipped" }.count
        let shippedStudies = registry.studies.filter { $0.status == "shipped" }.count
        let headings: [MarkdownHeading] = [
            MarkdownHeading(level: 2, title: "Roadmap & Phases", id: "roadmap"),
            MarkdownHeading(level: 2, title: "Engineering Timeline", id: "timeline"),
            MarkdownHeading(level: 2, title: "Cited Studies & Repo Evidence", id: "evidence")
        ]

        DocsLayout(section: .journal, showSidebar: true, headings: headings) {
            div(classes: .class(DocsTheme.docsPageHead)) {
                span("Live Repository Journal · Updated \(roadmap.updated)", classes: .class(DocsTheme.docsEyebrow))
                h1("Journal & Research")
                p(
                    "Chronological record of al's architecture decisions, verified milestones, security audits, and peer-reviewed studies — built automatically from docs/journal/ and docs/research/EVIDENCE_REGISTRY.json."
                )
                .class(DocsTheme.docsLede)
                div(classes: .class(DocsTheme.docsStats)) {
                    statBlock("\(entries.count)", "Journal entries")
                    statBlock("\(shippedPhases)/\(roadmap.phases.count)", "Roadmap phases shipped")
                    statBlock("\(shippedStudies)/\(registry.studies.count)", "SOTA studies in code")
                    statBlock("100%", "Evidence-linked")
                }
            }

            div(.custom("data-journal-root", "")) {
                filterBar(kinds: kinds, domains: domains)
                roadmapSection
                timelineSection
                evidenceSection
            }
        }
    }

    @HTMLFlowBuilder
    private func statBlock(_ value: String, _ label: String) -> [HTMLTreeEntry] {
        div(classes: .class(DocsTheme.docsStat)) {
            span(value, classes: .class(DocsTheme.docsStatValue))
            span(label, classes: .class(DocsTheme.docsStatLabel))
        }
    }

    @HTMLFlowBuilder
    private func filterBar(kinds: [String], domains: [String]) -> [HTMLTreeEntry] {
        div(classes: .class(JournalTheme.jControls)) {
            div(classes: .class(JournalTheme.jRow)) {
                input(
                    type: "search",
                    classes: .class(JournalTheme.jSearch),
                    .placeholder("Filter entries, commits, papers, or files…"),
                    .ariaLabel("Filter journal and studies"),
                    .custom("data-journal-search", "")
                )
                button(
                    type: .button,
                    classes: .class(JournalTheme.jPill),
                    .hidden(),
                    .custom("data-journal-clear", "")
                ) {
                    "Clear filters"
                }
                span(
                    "\(entries.count) / \(entries.count) entries",
                    classes: .class(DocsTheme.docsQuietMeta),
                    .custom("data-journal-count", "")
                )
                span("·", classes: .class(DocsTheme.docsQuietMeta))
                span(
                    "\(registry.studies.count) / \(registry.studies.count) studies",
                    classes: .class(DocsTheme.docsQuietMeta),
                    .custom("data-study-count", "")
                )
            }
            div(classes: .class(JournalTheme.jRow)) {
                span("Entry:", classes: .class(DocsTheme.docsQuietMeta))
                for kind in kinds {
                    button(
                        type: .button,
                        classes: .class(JournalTheme.jPill),
                        .custom("data-filter-group", "kind"),
                        .custom("data-filter-value", kind),
                        .custom("aria-pressed", kind == "all" ? "true" : "false")
                    ) {
                        kind
                    }
                }
            }
            div(classes: .class(JournalTheme.jRow)) {
                span("Study domain:", classes: .class(DocsTheme.docsQuietMeta))
                for domain in domains {
                    button(
                        type: .button,
                        classes: .class(JournalTheme.jPill),
                        .custom("data-filter-group", "domain"),
                        .custom("data-filter-value", domain),
                        .custom("aria-pressed", domain == "all" ? "true" : "false")
                    ) {
                        domain
                    }
                }
            }
        }
    }

    @HTMLFlowBuilder
    private var roadmapSection: [HTMLTreeEntry] {
        section(id: "roadmap", classes: .class(DocsTheme.docsSection)) {
            h2("Roadmap & Phases")
            p(
                "Click any phase card to filter the timeline below. Status advances only when exit criteria pass on main."
            )
            .class(DocsTheme.docsSectionLead)
            div(classes: .class(JournalTheme.jRoadmap)) {
                for phase in roadmap.phases {
                    let statusClass = Self.statusBadgeClass(phase.status)
                    button(
                        type: .button,
                        classes: .class(JournalTheme.jPhase),
                        .custom("data-filter-group", "phase"),
                        .custom("data-filter-value", phase.id),
                        .custom("aria-pressed", "false")
                    ) {
                        span(classes: .class(JournalTheme.jPhaseHead)) {
                            span(phase.id, classes: .class(DocsTheme.docsEyebrow))
                            span(phase.status, classes: [DocsTheme.docsBadge, statusClass])
                        }
                        span(phase.name, classes: .class(DocsTheme.docsCardTitle))
                        span(phase.window, classes: .class(JournalTheme.jPhaseWindow))
                        span(phase.objective, classes: .class(DocsTheme.docsCardSummary))
                        span("Exit: \(phase.exitCriteria)", classes: .class(DocsTheme.docsCardMeta))
                    }
                }
            }
        }
    }

    @HTMLFlowBuilder
    private var timelineSection: [HTMLTreeEntry] {
        section(id: "timeline", classes: .class(DocsTheme.docsSection)) {
            h2("Engineering Timeline")
            p(
                "Reverse-chronological record generated from docs/journal/entries/. Click any study tag (S-xx) to cross-filter."
            )
            .class(DocsTheme.docsSectionLead)
            div(classes: .class(JournalTheme.jTimeline)) {
                for doc in entries {
                    let fm = doc.frontMatter
                    let searchBlob =
                        "\(fm.id) \(fm.date) \(fm.title) \(fm.kind) \(fm.phase) \(fm.summary) \(fm.commits) \(fm.studies)"
                    article(
                        classes: .class(JournalTheme.jEntry),
                        .custom("data-journal-entry", ""),
                        .custom("data-kind", fm.kind),
                        .custom("data-phase", fm.phase),
                        .custom("data-studies", fm.studyIDs.joined(separator: ",")),
                        .custom("data-search", searchBlob)
                    ) {
                        div(classes: .class(JournalTheme.jEntryHead)) {
                            div(classes: .class(JournalTheme.jEntryMeta)) {
                                span(fm.id, classes: .class(DocsTheme.docsEyebrow))
                                span(fm.date)
                                span(fm.phase, classes: .class(DocsTheme.docsBadge))
                                span(fm.kind, classes: [DocsTheme.docsBadge, DocsTheme.docsBadgeKind])
                            }
                            span(fm.status, classes: [DocsTheme.docsBadge, Self.statusBadgeClass(fm.status)])
                        }
                        SiteLink(to: JournalEntryRoute(slug: doc.slug), classes: .class(JournalTheme.jEntryTitle)) {
                            fm.title
                        }
                        p(fm.summary).class(JournalTheme.jEntrySummary)
                        div(classes: .class(JournalTheme.jEntryLinks)) {
                            for sid in fm.studyIDs {
                                button(
                                    type: .button,
                                    classes: .class(JournalTheme.jStudyBtn),
                                    .custom("data-study-jump", sid),
                                    .custom("aria-pressed", "false")
                                ) {
                                    sid
                                }
                            }
                            for sha in fm.commitList.prefix(6) {
                                a(href: "\(AlSiteURLs.repository)/commit/\(sha)", classes: .class(JournalTheme.jCommit))
                                {
                                    sha
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    @HTMLFlowBuilder
    private var evidenceSection: [HTMLTreeEntry] {
        section(id: "evidence", classes: .class(DocsTheme.docsSection)) {
            h2("Cited Studies & Repo Evidence")
            p("Every paper or multi-pass audit used in al is paired with its exact rationale and live files/commits.")
                .class(DocsTheme.docsSectionLead)
            div(classes: .class(JournalTheme.jEvidenceList)) {
                for study in registry.studies {
                    let evPaths = study.evidence.map { "\($0.path) \($0.commit) \($0.note)" }.joined(separator: " ")
                    let searchBlob =
                        "\(study.id) \(study.title) \(study.authors) \(study.venue) \(study.domain) \(study.reason) \(evPaths)"
                    article(
                        id: "study-\(study.id)",
                        classes: .class(JournalTheme.jStudyCard),
                        .custom("data-study-row", ""),
                        .custom("data-study-id", study.id),
                        .custom("data-domain", study.domain),
                        .custom("data-search", searchBlob)
                    ) {
                        div(classes: .class(JournalTheme.jEntryHead)) {
                            div(classes: .class(JournalTheme.jEntryMeta)) {
                                button(
                                    type: .button,
                                    classes: .class(JournalTheme.jStudyBtn),
                                    .custom("data-study-jump", study.id),
                                    .custom("aria-pressed", "false")
                                ) {
                                    study.id
                                }
                                span("\(study.year)")
                                span(study.domain, classes: .class(DocsTheme.docsBadge))
                                span(study.venue)
                            }
                            span(study.status, classes: [DocsTheme.docsBadge, Self.statusBadgeClass(study.status)])
                        }
                        div(classes: .class(DocsTheme.docsCardTitle)) {
                            if !study.doi.isEmpty {
                                a(href: "https://doi.org/\(study.doi)") { study.title }
                            } else if let rp = study.repoPath {
                                a(href: "\(AlSiteURLs.repository)/blob/main/\(rp)") { study.title }
                            } else {
                                span(study.title)
                            }
                        }
                        p("\(study.authors) — \(study.reason)").class(JournalTheme.jStudyReason)
                        div(classes: .class(JournalTheme.jEntryLinks)) {
                            for ev in study.evidence {
                                a(
                                    href: "\(AlSiteURLs.repository)/commit/\(ev.commit)",
                                    classes: .class(JournalTheme.jCommit)
                                ) {
                                    "\(ev.path) @ \(ev.commit)"
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    static func statusBadgeClass(_ status: String) -> CSSClass {
        switch status {
            case "shipped": JournalTheme.jStatusShipped
            case "in_progress": JournalTheme.jStatusProgress
            default: JournalTheme.jStatusPlanned
        }
    }
}
