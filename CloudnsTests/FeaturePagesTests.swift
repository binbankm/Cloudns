@testable import Cloudns
import Foundation
import Testing

// MARK: - Custom cache purge input

@Suite("Feature Page Tests")
struct FeaturePagesTests {
    @Test("URL purges accept several values; other targets take the whole input")
    func testPurgeValues() {
        let urls = CachePurgeTarget.url.values(from: " https://a.com/x.css, https://a.com/y.js\nhttps://a.com/z ")
        #expect(urls == ["https://a.com/x.css", "https://a.com/y.js", "https://a.com/z"])
        #expect(CachePurgeTarget.host.values(from: "  assets.a.com  ") == ["assets.a.com"])
        #expect(CachePurgeTarget.tag.values(from: "static-v1") == ["static-v1"])
    }

    @Test("Blank input gives nothing to purge")
    func testBlankPurge() {
        for target in CachePurgeTarget.allCases {
            #expect(target.values(from: "  \n ").isEmpty)
        }
    }

    @Test("Documentation links are official Cloudflare pages")
    func testDocsLinks() {
        let links = [CloudflareDocs.ssl, CloudflareDocs.cache, CloudflareDocs.waf,
                     CloudflareDocs.speed, CloudflareDocs.network, CloudflareDocs.scrapeShield]
        for link in links {
            #expect(link?.host == "developers.cloudflare.com")
        }
    }
}
