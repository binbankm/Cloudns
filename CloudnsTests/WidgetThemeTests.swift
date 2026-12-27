@testable import Cloudns
import Foundation
import Testing

// MARK: - Widget theme

/// The widgets follow the app's theme colour; only colours with meaning stay fixed.
@Suite("Widget Theme Tests")
struct WidgetThemeTests {
    @Test("The widgets' default matches the app's default Cloudflare Orange")
    func defaultMatchesApp() throws {
        let orange = try #require(AppThemeColor.orange.presetPalette)
        #expect(WidgetThemeSnapshot.standard.light == orange.light.hex)
        #expect(WidgetThemeSnapshot.standard.dark == orange.dark.hex)
    }

    @Test("The theme round-trips through JSON")
    func roundTrip() throws {
        let mint = WidgetThemeSnapshot(light: "#067A75", dark: "#63E6E2")
        let decoded = try JSONDecoder().decode(WidgetThemeSnapshot.self, from: JSONEncoder().encode(mint))
        #expect(decoded == mint)
    }

    @Test("Widget views use no fixed decorative colours or coloured icon tiles")
    func noDecorativeColours() throws {
        let folder = SourceTree.root.appendingPathComponent("CloudnsWidgets/WidgetViews")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        #expect(!files.isEmpty)
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            for banned in ["tint: .blue", "tint: .indigo", "tint: .purple", "tint: .orange", "tint: .green", "RoundedRectangle"] {
                #expect(!source.contains(banned), "\(file.lastPathComponent) contains \(banned)")
            }
        }
    }
}
