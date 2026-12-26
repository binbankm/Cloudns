@testable import Cloudns
import Foundation
import Testing

// MARK: - API value labels

@Suite("API Value Label Tests")
struct APIValueLabelTests {
    @Test("Zone status values map to localization keys")
    func zoneStatus() {
        #expect(APIValueLabel.key(for: "active") == "Active")
        #expect(APIValueLabel.key(for: "Pending") == "Pending")
        #expect(APIValueLabel.key(for: "initializing") == "Initializing")
        #expect(APIValueLabel.key(for: "moved") == "Moved")
    }

    @Test("Setup type uses its own table, so full is not the SSL mode")
    func setupType() {
        #expect(APIValueLabel.key(for: "full", kind: .zoneSetupType) == "Full Setup")
        #expect(APIValueLabel.key(for: "partial", kind: .zoneSetupType) == "Partial (CNAME) Setup")
        #expect(APIValueLabel.key(for: "secondary", kind: .zoneSetupType) == "Secondary DNS")
        #expect(APIValueLabel.key(for: "full") == nil)
    }

    @Test("Hyphenated and underscored values normalize the same way")
    func normalization() {
        #expect(APIValueLabel.key(for: "pending-disabled") == "Disabling")
        #expect(APIValueLabel.key(for: "pending_validation") == "Pending Validation")
        #expect(APIValueLabel.key(for: "  JS_CHALLENGE ") == "JS Challenge")
        #expect(APIValueLabel.key(for: "whitelist") == "Allow")
        #expect(APIValueLabel.key(for: "exceededCpu") == "CPU Limit Exceeded")
    }

    @Test("Unknown values fall back to readable raw text")
    func fallback() {
        #expect(APIValueLabel.key(for: "some_new_state") == nil)
        #expect(APIValueLabel.fallback("some_new_state") == "Some New State")
        #expect(APIValueLabel.string("some-new-state") == "Some New State")
    }
}
