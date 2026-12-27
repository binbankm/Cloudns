@testable import Cloudns
import Foundation
import SwiftUI
import Testing
import UIKit

// MARK: - Login and onboarding

@Suite("Auth Page Tests")
@MainActor
struct AuthPagesTests {
    @Test("Login is enabled only when both email and key have text")
    func testCanSubmit() {
        let viewModel = LoginViewModel()
        #expect(!viewModel.canSubmit)
        viewModel.email = "name@example.com"
        #expect(!viewModel.canSubmit)
        viewModel.apiKey = "   "
        #expect(!viewModel.canSubmit)
        viewModel.apiKey = "abc123"
        #expect(viewModel.canSubmit)
    }

    @Test("Paste trims the clipboard and ignores blank text")
    func testPasteAPIKey() {
        let viewModel = LoginViewModel()
        let pasteboard = UIPasteboard.withUniqueName()
        defer { UIPasteboard.remove(withName: pasteboard.name) }

        pasteboard.string = "  \n "
        #expect(!viewModel.pasteAPIKey(from: pasteboard))
        #expect(viewModel.apiKey.isEmpty)

        pasteboard.string = "  abc123\n"
        #expect(viewModel.pasteAPIKey(from: pasteboard))
        #expect(viewModel.apiKey == "abc123")
    }

    @Test("Onboarding has four pages with distinct ids and a preview each")
    func testOnboardingPages() {
        let pages = OnboardingPage.all(biometryIcon: AppSymbol.key, biometryBadge: "Biometric Privacy")
        #expect(pages.count == 4)
        #expect(Set(pages.map(\.id)) == [0, 1, 2, 3])
        #expect(pages.allSatisfy { !$0.preview.rows.isEmpty })
    }

    @Test("The key guide links to Cloudflare's API Tokens page")
    func testKeyGuideLink() {
        #expect(CloudflareDocs.apiTokensDashboard?.host == "dash.cloudflare.com")
        #expect(CloudflareDocs.apiTokensDashboard?.path == "/profile/api-tokens")
    }
}
