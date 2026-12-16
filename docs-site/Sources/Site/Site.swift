internal import Esperluette

@main
struct AlDocsSite: Site {
    var configuration: SiteConfiguration {
        SiteConfiguration(
            title: "al",
            summary: "Compiled, formally verified systems language — automatic stdlib API reference.",
            host: AlSiteURLs.host,
            baseURL: AlSiteURLs.baseURL,
            locales: [.english],
            styleSheet: DocsTheme.styleSheet
        ) {
            $0.hosting = .githubPages
            $0.agentDiscovery.enabled = true
        }
    }

    @Stores
    var stores: [SiteStoreRegistration] {
        ApiIndexStore.self
        StyleGuideStore.self
    }

    @Routes
    func routes(in context: SiteBuildContext) throws -> [SitePageEntry] {
        HomePage()
        ApiIndexPage()
            .children {
                Pages(context.store(ApiIndexStore.self).modules) { mod in
                    ApiModulePage(module: mod)
                }
            }
        StyleGuidePage()
        NotFoundPage()
    }
}
