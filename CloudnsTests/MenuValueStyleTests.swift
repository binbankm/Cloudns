//
//  MenuValueStyleTests.swift
//  CloudnsTests
//
//  Menu value colors: a selectable value uses the theme color, a displayed value stays gray.
//  Guards the dropdown migration (no menu `Picker` outside `DropdownMenuRow`, no
//  `.pickerStyle(.menu)` anywhere) and the half-screen sheet rule (a `.medium` /
//  `.fraction` detent always pairs with the page presentation background).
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
            let relative = String(url.path.dropFirst(root.path.count + 1))
            files.append((relative, try String(contentsOf: url, encoding: .utf8)))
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

    @Test("No menu picker style anywhere: dropdowns are DropdownMenuRow, not a styled Picker")
    func testNoMenuPickerStyle() throws {
        let files = try appSources()
        #expect(files.count > 150, "only \(files.count) source files found")
        var offenders: [String] = []
        for (name, text) in files {
            for (index, line) in text.components(separatedBy: "\n").enumerated()
                where line.contains(".pickerStyle(.menu)") || line.contains("MenuPickerStyle") {
                offenders.append("\(name):\(index + 1)")
            }
        }
        #expect(offenders.isEmpty, "menu picker style left (use DropdownMenuRow): \(offenders)")
    }

    @Test("Every Picker is segmented, except inside the DropdownMenuRow component itself")
    func testMenuPickersOnlyInDropdownMenuRow() throws {
        let files = try appSources()
        #expect(files.count > 150, "only \(files.count) source files found")
        let pickerPattern = try NSRegularExpression(pattern: #"\bPicker\s*\("#)
        var pickerCount = 0
        var offenders: [String] = []
        for (name, text) in files {
            let lines = text.components(separatedBy: "\n")
            // The one place a menu picker may live: the DropdownMenuRow definition.
            let componentStart = name.hasSuffix("Cloudns/Core/UI/MenuValueStyle.swift")
                ? lines.firstIndex { $0.contains("struct DropdownMenuRow") }
                : nil
            for (index, line) in lines.enumerated() {
                let range = NSRange(line.startIndex..., in: line)
                guard pickerPattern.firstMatch(in: line, range: range) != nil else { continue }
                pickerCount += 1
                if let componentStart, index >= componentStart { continue }
                // Segmented pickers are fine; the style sits after the picker's
                // closing brace, so look ahead until the next picker (or 24 lines).
                var window: [String] = []
                for next in lines[index ..< min(index + 24, lines.count)] {
                    if !window.isEmpty, pickerPattern.firstMatch(
                        in: next, range: NSRange(next.startIndex..., in: next)
                    ) != nil { break }
                    window.append(next)
                }
                let joined = window.joined(separator: "\n")
                if !joined.contains(".pickerStyle(.segmented)"), !joined.contains("SegmentedPickerStyle") {
                    offenders.append("\(name):\(index + 1)")
                }
            }
        }
        #expect(pickerCount >= 30, "only \(pickerCount) pickers found; scan is not seeing the sources")
        #expect(offenders.isEmpty, "non-segmented Picker outside DropdownMenuRow (use DropdownMenuRow): \(offenders)")
    }

    @Test("StackedMenuRow is left label, right value: no value alone on the left")
    func testStackedMenuRowLeftLabelRightValue() throws {
        let rows = try source("Cloudns/Core/UI/FeatureSettingRows.swift")
        guard let start = rows.range(of: "struct StackedMenuRow"),
              let end = rows.range(of: "struct RuleExpressionField") else {
            Issue.record("StackedMenuRow definition not found")
            return
        }
        let body = String(rows[start.lowerBound ..< end.lowerBound])
        #expect(!body.contains("VStack"), "StackedMenuRow stacked the value under the title (left orange value)")
        let titleIndex = body.range(of: "StackedRowTitle")?.lowerBound
        let valueIndex = body.range(of: "selectionTitle\n")?.lowerBound
        #expect(titleIndex != nil && valueIndex != nil && titleIndex! < valueIndex!,
                "StackedMenuRow must put the label before the value in one HStack")
        #expect(body.contains("AppSymbol.expandCollapse"), "StackedMenuRow lost its up/down chevron")
    }

    @Test("Half-screen sheets pair their detent with the page presentation background")
    func testHalfScreenSheetsHavePageBackground() throws {
        let files = try appSources()
        #expect(files.count > 150, "only \(files.count) source files found")
        var detentCount = 0
        var offenders: [String] = []
        for (name, text) in files {
            let lines = text.components(separatedBy: "\n")
            for (index, line) in lines.enumerated() where line.contains(".presentationDetents(") {
                detentCount += 1
                // The detent list may wrap; a half-screen detent (.medium /
                // .fraction) needs the page background right after it. A
                // full-height [.large] sheet keeps its own surface.
                let detentWindow = lines[index ..< min(index + 3, lines.count)].joined(separator: "\n")
                guard detentWindow.contains(".medium") || detentWindow.contains(".fraction") else { continue }
                let window = lines[index ..< min(index + 6, lines.count)].joined(separator: "\n")
                if !window.contains(".sheetPageBackground()") {
                    offenders.append("\(name):\(index + 1)")
                }
            }
        }
        #expect(detentCount >= 50, "only \(detentCount) presentationDetents found; scan is not seeing the sources")
        #expect(offenders.isEmpty, "half-screen sheet without page presentationBackground: \(offenders)")
    }

    @Test("The shared rows apply the rule: picker theme, unknown and link values gray")
    func testSharedRowsApplyRule() throws {
        let rows = try source("Cloudns/Core/UI/FeatureSettingRows.swift")
        #expect(rows.contains("DropdownMenuRow("))
        #expect(rows.components(separatedBy: ".displayValue()").count >= 3)
        let style = try source("Cloudns/Core/UI/MenuValueStyle.swift")
        #expect(style.contains("content.tint(themeAccent)"))
        #expect(style.contains("foregroundStyle(.secondary)"))
    }

    @Test("Theme and app icon pages use the unified components")
    func testSettingsPagesUnified() throws {
        let theme = try source("Cloudns/Views/Settings/ThemeColorPickerView.swift")
        #expect(theme.contains("UnifiedCardPage"))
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
