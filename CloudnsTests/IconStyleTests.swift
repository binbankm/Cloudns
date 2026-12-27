//
//  IconStyleTests.swift
//  CloudnsTests
//
//  Entry icons: no tile, one theme color, one symbol table. Checks contrast, the symbol table and that no
//  raw SF Symbol name is written outside the table.
//

@testable import Cloudns
import Foundation
import Testing
import UIKit

// MARK: - Theme-colored icons

@Suite("Theme Icon Contrast Tests")
@MainActor
struct ThemeIconContrastTests {
    @Test("Every preset theme color is at least 3:1 as an icon on light and dark list surfaces")
    func testPresetIconContrast() {
        for theme in AppThemeColor.allCases {
            guard let pair = theme.presetPalette else { continue }
            let onWhite = ColorContrast.ratio(pair.light, .white)
            let onGrouped = ColorContrast.ratio(pair.light, ColorContrast.lightGroupedBackground)
            let onDark = ColorContrast.ratio(pair.dark, ColorContrast.darkCardBackground)
            #expect(onWhite >= ColorContrast.minimumGraphicRatio, "\(theme) light on white = \(onWhite)")
            #expect(onGrouped >= ColorContrast.minimumGraphicRatio, "\(theme) light on grouped = \(onGrouped)")
            #expect(onDark >= ColorContrast.minimumGraphicRatio, "\(theme) dark on card = \(onDark)")
        }
    }

    @Test("A custom theme color is adjusted to stay readable as an icon")
    func testCustomIconContrast() {
        for raw in ["#FFFF00", "#00FFFF", "#111111", "#FF9500"] {
            guard let color = RGBColor(hex: raw) else { continue }
            let pair = ThemeManager.readablePalette(for: color)
            #expect(ColorContrast.ratio(pair.light, ColorContrast.lightGroupedBackground) >= ColorContrast.minimumGraphicRatio, "\(raw) light")
            #expect(ColorContrast.ratio(pair.dark, ColorContrast.darkCardBackground) >= ColorContrast.minimumGraphicRatio, "\(raw) dark")
        }
    }

    @Test("Icon specs keep a fixed column at least as wide as the glyph")
    func testIconSpecs() {
        for spec in DesignTokens.Icon.Spec.allCases {
            #expect(spec.columnWidth >= spec.pointSize, "\(spec)")
        }
        #expect(DesignTokens.Icon.Spec.listRow.columnWidth == 28)
    }

    @Test("List entries draw the outline form of a filled symbol when one exists")
    func testOutlineForm() {
        #expect(ListRowIcon.outline(of: "bolt.fill") == "bolt")
        #expect(ListRowIcon.outline(of: "globe") == "globe")
        #expect(ListRowIcon.outline(of: "cylinder.split.1x2.fill") == "cylinder.split.1x2")
    }
}

// MARK: - Account avatars

@Suite("Avatar Palette Tests")
@MainActor
struct AvatarPaletteTests {
    @Test("White initials on every avatar color are at least 3:1 in light and dark mode")
    func testWhiteOnAvatars() {
        #expect(AccountAvatarView.palette.count == 7)
        for pair in AccountAvatarView.palette {
            #expect(ColorContrast.ratio(.white, pair.light) >= ColorContrast.minimumGraphicRatio, "\(pair.light.hex)")
            #expect(ColorContrast.ratio(.white, pair.dark) >= ColorContrast.minimumGraphicRatio, "\(pair.dark.hex)")
        }
    }

    @Test("Avatar colors are distinct")
    func testDistinctAvatars() {
        #expect(Set(AccountAvatarView.palette.map(\.light.hex)).count == AccountAvatarView.palette.count)
    }

    @Test("Avatar colors are stable across launches")
    func testStableAvatarIndex() {
        // FNV-1a is deterministic; String.hashValue is not.
        let first = AccountAvatarView.stableIndex(for: "example.com", count: 7)
        #expect(first == AccountAvatarView.stableIndex(for: "example.com", count: 7))
        // Fixed FNV-1a value: the same on every launch and every device.
        #expect(first == 1)
        #expect((0 ..< 7).contains(AccountAvatarView.stableIndex(for: "cloudns", count: 7)))
    }
}

// MARK: - Symbol table

@Suite("Symbol Table Tests")
struct SymbolTableTests {
    @Test("Every symbol in the table exists")
    func testSymbolTable() {
        #expect(AppSymbol.all.count > 150)
        for name in AppSymbol.all {
            #expect(UIImage(systemName: name) != nil, "missing symbol \(name)")
        }
    }

    @Test("One symbol has one meaning: no symbol appears twice in the table")
    func testUniqueSymbols() {
        var seen: [String: Int] = [:]
        for name in AppSymbol.all { seen[name, default: 0] += 1 }
        let duplicates = seen.filter { $0.value > 1 }.map(\.key).sorted()
        #expect(duplicates.isEmpty, "duplicated: \(duplicates)")
    }

    @Test("No two features share a glyph: feature icons are outline-unique")
    func testFeatureIconsUnique() {
        var seen: [String: Int] = [:]
        for icon in AppIcon.all { seen[ListRowIcon.outline(of: icon.symbol), default: 0] += 1 }
        let duplicates = seen.filter { $0.value > 1 }.map(\.key).sorted()
        #expect(duplicates.isEmpty, "features sharing a glyph: \(duplicates)")
    }

    @Test("Outline duplicates in the table are only same-concept variants")
    func testOutlineDuplicatesAllowlisted() {
        // Filled/outline pairs of one concept: pause state, proxy on/off, favourite,
        // catch-all/inbox tray, image file type, table display mode, document file type,
        // notifications, members, the terminal glyph (Tools tab and command rows) and
        // verified/DNSSEC. Anything else drawing the same outline is a second meaning.
        let allowed: Set<String> = [
            "pause.circle", "cloud", "bookmark", "tray", "photo", "tablecells",
            "doc.text", "bell.badge", "person.2", "terminal", "checkmark.shield"
        ]
        var seen: [String: Int] = [:]
        for name in AppSymbol.all { seen[ListRowIcon.outline(of: name), default: 0] += 1 }
        let duplicates = Set(seen.filter { $0.value > 1 }.map(\.key))
        #expect(duplicates.isSubset(of: allowed), "new outline duplicates: \(duplicates.subtracting(allowed).sorted())")
    }

    @Test("The widget table uses the same names and values as the app table")
    func testWidgetTableMatches() throws {
        let app = try SourceTree.symbolTable(at: "Cloudns/Core/UI/AppSymbol.swift")
        let widgets = try SourceTree.symbolTable(at: "CloudnsWidgets/AppSymbol.swift")
        #expect(app.count > 150)
        #expect(!widgets.isEmpty)
        for (name, value) in widgets {
            #expect(app[name] == value, "widget AppSymbol.\(name) = \(value), app = \(app[name] ?? "missing")")
        }
    }
}

// MARK: - Monochrome icons and opaque bars

@Suite("Monochrome And Opaque Bar Tests")
struct MonochromeAndOpaqueBarTests {
    @Test("Icons render monochrome: no hierarchical, multicolor or palette rendering")
    func testMonochromeRendering() throws {
        let files = try SourceTree.swiftFiles()
        #expect(files.count > 150, "only \(files.count) source files found")
        var offenders: [String] = []
        for (path, text) in files {
            for mode in [".hierarchical", ".multicolor", ".palette"] where text.contains("symbolRenderingMode(\(mode))") {
                offenders.append("\(path) \(mode)")
            }
        }
        #expect(offenders.isEmpty, "non-monochrome icon rendering: \(offenders)")
    }

    @Test("Tab bar and toolbars are opaque like the navigation bar")
    func testOpaqueBars() throws {
        let text = try String(
            contentsOf: SourceTree.root.appendingPathComponent("Cloudns/App/CloudnsApp.swift"),
            encoding: .utf8
        )
        #expect(!text.contains("configureWithDefaultBackground"), "a bar still uses the translucent default")
        #expect(text.contains("tabBarAppearance.configureWithOpaqueBackground()"))
        #expect(text.contains("toolbarAppearance.configureWithOpaqueBackground()"))
        #expect(text.contains("navBarAppearance.configureWithOpaqueBackground()"))
    }
}

// MARK: - No raw symbol names

@Suite("No Raw Symbol Tests")
struct NoRawSymbolTests {
    @Test("No SF Symbol name is written outside AppSymbol.swift")
    func testNoRawSymbolNames() throws {
        let files = try SourceTree.swiftFiles()
        // The scan has to actually find the source; an empty result would hide every mistake.
        #expect(files.count > 150, "only \(files.count) source files found")
        var offenders: [String] = []
        for (path, text) in files where !path.hasSuffix("/AppSymbol.swift") {
            offenders += RawSymbolScanner.findRawSymbols(in: text, file: path)
        }
        #expect(offenders.isEmpty, "raw symbol names (use AppSymbol): \(offenders.prefix(30))")
    }

    @Test("The scanner catches the patterns it is meant to catch")
    func testScannerCatches() {
        let sample = """
        Image(systemName: "plus")
        Label("Edit", systemImage: "pencil")
        ListRowIcon(icon: flag ? "globe" : "bolt.fill")
        var statusIcon: String {
            return "checkmark.circle.fill"
        }
        Image(systemName: AppSymbol.add)
        Text("plus")
        """
        let found = RawSymbolScanner.findRawSymbols(in: sample, file: "Sample.swift")
        #expect(found.count == 5, "\(found)")
    }
}

/// Finds string literals that name an SF Symbol where an icon is expected.
enum RawSymbolScanner {
    /// Lines that pass a symbol: `systemName:`, `systemImage:`, `icon:`, `…Icon…`, `symbol`.
    private static let contextLine = try? NSRegularExpression(pattern: #"(systemName|systemImage|[iI]con|[sS]ymbol)"#)
    /// A `var`/`func` whose name says it returns an icon (`var statusIcon`, `func iconForTask`).
    private static let iconDeclaration = try? NSRegularExpression(pattern: #"\b(var|func)\s+\w*([iI]con|[sS]ymbol)\w*"#)
    private static let literal = try? NSRegularExpression(pattern: #""([a-z0-9]+(?:\.[a-z0-9]+)*)""#)
    /// `return "x"`, `? "x"`, `: "x"` inside such a declaration.
    private static let returned = try? NSRegularExpression(pattern: #"(?:return\s+|\?\s*|:\s*)"([a-z0-9]+(?:\.[a-z0-9]+)*)""#)

    static func findRawSymbols(in text: String, file: String) -> [String] {
        guard let contextLine, let iconDeclaration, let literal, let returned else { return ["scanner regex failed"] }
        var found: [String] = []
        var lastIconDeclaration = -100
        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("//") { continue }
            let range = NSRange(line.startIndex..., in: line)
            if iconDeclaration.firstMatch(in: line, range: range) != nil { lastIconDeclaration = index }
            var names: [String] = []
            if contextLine.firstMatch(in: line, range: range) != nil, !line.contains("http") {
                names += literal.matches(in: line, range: range).compactMap { capture($0, in: line) }
            }
            if index - lastIconDeclaration <= 25 {
                names += returned.matches(in: line, range: range).compactMap { capture($0, in: line) }
            }
            for name in Set(names) where UIImage(systemName: name) != nil {
                found.append("\(file):\(index + 1) \"\(name)\"")
            }
        }
        return found
    }

    private static func capture(_ match: NSTextCheckingResult, in line: String) -> String? {
        guard let range = Range(match.range(at: 1), in: line) else { return nil }
        return String(line[range])
    }
}

/// Reads the app and widget sources from the checkout next to this file.
enum SourceTree {
    static var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    static func swiftFiles() throws -> [(String, String)] {
        var files: [(String, String)] = []
        for folder in ["Cloudns", "CloudnsWidgets"] {
            let dir = root.appendingPathComponent(folder)
            guard let enumerator = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                files.append((folder + "/" + url.lastPathComponent, try String(contentsOf: url, encoding: .utf8)))
            }
        }
        return files
    }

    /// `static let name = "value"` pairs from a symbol table file.
    static func symbolTable(at relativePath: String) throws -> [String: String] {
        let text = try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
        let pattern = try NSRegularExpression(pattern: #"static let (\w+) = "([^"]+)""#)
        var table: [String: String] = [:]
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let name = Range(match.range(at: 1), in: text), let value = Range(match.range(at: 2), in: text) else { continue }
            table[String(text[name])] = String(text[value])
        }
        return table
    }
}
