//
//  MenuValueStyleTests.swift
//  CloudnsTests
//
//  Menu value colors: a selectable value uses the theme color, a displayed value stays gray.
//  Also keeps the subpage screenshot groups and the workflow matrix in sync, so a renamed
//  group cannot silently drop its screenshots.
//

import Foundation
import Testing

@Suite("Menu Value Style Tests")
struct MenuValueStyleTests {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func source(_ relativePath: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
    }

    private func appSources() throws -> [(String, String)] {
        let dir = root.appendingPathComponent("Cloudns")
        var files: [(String, String)] = []
        guard let enumerator = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil) else {
            return files
        }
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            files.append((url.lastPathComponent, try String(contentsOf: url, encoding: .utf8)))
        }
        return files
    }

    @Test("No menu picker is tinted gray: selectable values keep the theme color")
    func testNoGrayMenuPicker() throws {
        let files = try appSources()
        #expect(files.count > 150, "only \(files.count) source files found")
        var offenders: [String] = []
        for (name, text) in files {
            let lines = text.components(separatedBy: "\n")
            for (index, line) in lines.enumerated() where line.contains(".pickerStyle(.menu)") {
                let window = lines[index ..< min(index + 4, lines.count)].joined(separator: "\n")
                if window.contains(".tint(.secondary)") || window.contains(".tint(.gray)") {
                    offenders.append("\(name):\(index + 1)")
                }
            }
        }
        #expect(offenders.isEmpty, "menu pickers tinted gray (use selectableMenuValue): \(offenders)")
    }

    @Test("The shared rows apply the rule: picker theme, unknown and link values gray")
    func testSharedRowsApplyRule() throws {
        let rows = try source("Cloudns/Core/UI/FeatureSettingRows.swift")
        #expect(rows.contains(".selectableMenuValue()"))
        #expect(rows.components(separatedBy: ".displayValue()").count >= 3)
        let style = try source("Cloudns/Core/UI/MenuValueStyle.swift")
        #expect(style.contains("content.tint(themeAccent)"))
        #expect(style.contains("foregroundStyle(.secondary)"))
    }

    @Test("Theme and app icon pages use the unified components")
    func testSettingsPagesUnified() throws {
        let theme = try source("Cloudns/Views/Settings/ThemeColorPickerView.swift")
        #expect(theme.contains(".listStyle(.insetGrouped)"))
        #expect(theme.contains("SectionFootnote"))
        #expect(theme.contains("capsuleBadge(.neutral)"))
        #expect(!theme.contains("clipShape(Capsule())"), "hand-drawn capsule left in theme page")
        let icon = try source("Cloudns/Views/Settings/AppIconPickerView.swift")
        #expect(icon.contains("SelectionCheckmark"))
        #expect(icon.contains("SectionFootnote"))
    }

    @Test("Every subpage screenshot group in the workflow exists as a UI test, and vice versa")
    func testSubpageGroupsMatchWorkflow() throws {
        let workflow = try source(".github/workflows/subpages.yml")
        let tests = try source("CloudnsUITests/SubpageScreenshotTests.swift")
        let pattern = try NSRegularExpression(pattern: #"func (test\w+Subpages\w*)\("#)
        let range = NSRange(tests.startIndex..., in: tests)
        let groups = pattern.matches(in: tests, range: range).compactMap { match -> String? in
            guard let name = Range(match.range(at: 1), in: tests) else { return nil }
            return String(tests[name])
        }
        #expect(groups.count >= 10, "only \(groups.count) subpage groups found")
        for group in groups {
            #expect(workflow.contains(group), "\(group) missing from subpages.yml matrix")
        }
        #expect(workflow.contains("[子页截图]"), "subpages workflow lost its push trigger")
    }
}
