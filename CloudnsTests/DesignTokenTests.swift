import Foundation
import Testing

struct DesignTokenTests {
    /// Every visual value comes from `DesignTokens` (Shared/DesignTokens.swift),
    /// in the app and the widgets alike. This scans both source trees for
    /// hard-coded design values and for the retired parallel token systems.
    @Test func noHardCodedDesignValues() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let patterns = [
            #"cornerRadius:\s*[0-9]"#,
            #"spacing:\s*[0-9]"#,
            #"\.padding\((\.[a-zA-Z]+,\s*)?[0-9]"#,
            #"lineWidth:\s*[0-9]"#,
            #"\.system\(size:\s*[0-9]"#,
            #"radius:\s*[0-9]"#,
            #"\.opacity\([0-9]"#,
            #"\.weight\(\."#,
            #"\.fontWeight\(\."#,
            #"\.font\(\.(largeTitle|title2|title3|title|headline|body|callout|subheadline|footnote|caption2|caption)[).]"#,
            #"duration:\s*[0-9]"#,
            #"\.spring\(response:\s*[0-9]"#,
            #"\.easeInOut\(duration:\s*[0-9]"#,
            #"\.easeOut\(duration:\s*[0-9]"#,
            #"EdgeInsets\(top:\s*[0-9]"#,
            #"\.minimumScaleFactor\([0-9]"#,
            #"\.lineSpacing\([0-9]"#,
            #"\.tracking\([0-9]"#,
            #"shadow\(.*y:\s*[0-9]"#,
            #"\.offset\(x:\s*-?[0-9]"#,
            #"minLength:\s*[0-9]"#,
            #"\bLayoutSpacing\b"#,
            #"\bCardStyle\b"#,
            #"\bBadgeMetrics\b"#,
            #"\bIconSpec\b"#,
            #"\bIconStyle\b"#,
            // Sizes: every frame dimension comes from a token, never a number.
            #"\.frame\([^)]*[0-9]"#,
            #"ScaledMetric[^=]*=\s*[0-9]"#,
            // Containers: unified 18-radius cards everywhere; the system
            // Form / grouped-list surfaces (system radius) must not return.
            // The plain DNS / log lists and the iPad sidebar are the only
            // list styles allowed.
            #"\bForm\s*\{"#,
            #"listStyle\(\.(insetGrouped|grouped|inset|automatic)"#,
            // Animation: always a Motion token, never a bare or default one.
            #"withAnimation\s*\{"#,
            #"withAnimation\(\."#,
            #"\.default, value:"#,
            #"nil\s*:\s*\.default"#,
        ]
        let regexes = try patterns.map { try NSRegularExpression(pattern: $0) }
        var violations: [String] = []
        for tree in ["Cloudns", "CloudnsWidgets"] {
            let dir = root.appendingPathComponent(tree)
            guard let enumerator = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil) else {
                Issue.record("\(tree) sources not found")
                return
            }
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                let text = try String(contentsOf: url, encoding: .utf8)
                for (index, line) in text.components(separatedBy: "\n").enumerated() {
                    for regex in regexes where regex.firstMatch(
                        in: line, range: NSRange(line.startIndex..., in: line)
                    ) != nil {
                        violations.append(
                            "\(tree)/\(url.lastPathComponent):\(index + 1) "
                                + line.trimmingCharacters(in: .whitespaces)
                        )
                    }
                }
            }
        }
        #expect(violations.isEmpty, "Use DesignTokens instead:\n\(violations.joined(separator: "\n"))")
    }
}
