internal import Esperluette
internal import Foundation

struct JournalFrontMatter: Sendable, Decodable, Hashable {
    let id: String
    let date: String
    let title: String
    let kind: String
    let phase: String
    let status: String
    let commits: String
    let studies: String
    let summary: String

    var commitList: [String] {
        commits.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    var studyIDs: [String] {
        studies.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}

struct RoadmapPhase: Sendable, Decodable {
    let id: String
    let name: String
    let window: String
    let status: String
    let objective: String
    let exitCriteria: String
    let entries: [String]
    let studies: [String]

    enum CodingKeys: String, CodingKey {
        case id, name, window, status, objective, entries, studies
        case exitCriteria = "exit_criteria"
    }
}

struct ProjectRoadmap: Sendable, Decodable {
    let schemaVersion: Int
    let updated: String
    let phases: [RoadmapPhase]

    enum CodingKeys: String, CodingKey {
        case updated, phases
        case schemaVersion = "schema_version"
    }

    static let empty = ProjectRoadmap(schemaVersion: 1, updated: "", phases: [])
}

struct StudyEvidence: Sendable, Decodable {
    let path: String
    let commit: String
    let note: String
}

struct ResearchStudy: Sendable, Decodable {
    let id: String
    let title: String
    let authors: String
    let year: Int
    let venue: String
    let doi: String
    let repoPath: String?
    let domain: String
    let status: String
    let reason: String
    let evidence: [StudyEvidence]
}

struct EvidenceRegistry: Sendable, Decodable {
    let schemaVersion: Int
    let updated: String
    let studies: [ResearchStudy]

    enum CodingKeys: String, CodingKey {
        case updated, studies
        case schemaVersion = "schema_version"
    }

    static let empty = EvidenceRegistry(schemaVersion: 1, updated: "", studies: [])

    func study(id: String) -> ResearchStudy? {
        studies.first { $0.id == id }
    }

    var domains: [String] {
        Array(Set(studies.map(\.domain))).sorted()
    }
}

struct JournalEntryStore: SiteStore {
    static var provider: some DataProvider<[MarkdownDocument<JournalFrontMatter>]> {
        MarkdownDirectoryProvider<JournalFrontMatter>(directory: .custom("../docs/journal/entries"))
            .sorted { lhs, rhs in
                if lhs.frontMatter.date != rhs.frontMatter.date {
                    return lhs.frontMatter.date > rhs.frontMatter.date
                }
                return lhs.frontMatter.id > rhs.frontMatter.id
            }
    }

    static var defaultValue: [MarkdownDocument<JournalFrontMatter>] { [] }
}

struct RoadmapStore: SiteStore {
    static var provider: some DataProvider<ProjectRoadmap> {
        FileProvider<ProjectRoadmap>.json("../docs/journal/ROADMAP.json")
    }

    static var defaultValue: ProjectRoadmap { .empty }
}

struct EvidenceRegistryStore: SiteStore {
    static var provider: some DataProvider<EvidenceRegistry> {
        FileProvider<EvidenceRegistry>.json("../docs/research/EVIDENCE_REGISTRY.json")
    }

    static var defaultValue: EvidenceRegistry { .empty }
}

struct JournalGuidelinesStore: SiteStore {
    static var provider: some DataProvider<String> {
        FileProvider<String>.text("../docs/journal/GUIDELINES.md")
    }

    static var defaultValue: String { "" }
}

struct JournalEntryRoute: SiteRoute {
    let slug: String

    var routePath: String {
        RoutePath.join(JournalPage.routePath, slug)
    }
}
