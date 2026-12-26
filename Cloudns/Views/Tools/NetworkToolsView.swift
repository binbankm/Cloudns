import SwiftUI

// MARK: - NetworkToolsView (Tools tab)

/// Tools tab: a fixed search field, "Recently Used" (four shortcuts from the local usage log) and
/// the ten tools as two-column cards in three groups.
struct NetworkToolsView: View {
    @State private var searchText = ""
    @ObservedObject private var usage = ToolUsageStore.shared

    let embeddedInNavigation: Bool

    init(embeddedInNavigation: Bool = false) {
        self.embeddedInNavigation = embeddedInNavigation
    }

    var body: some View {
        if embeddedInNavigation {
            toolsContent
                .navigationBarTitleDisplayMode(.inline)
        } else {
            NavigationStack {
                toolsContent
                    .navigationBarTitleDisplayMode(.large)
            }
        }
    }

    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var matches: [DiagnosticToolType] {
        DiagnosticToolType.matching(searchText)
    }

    private var recentTools: [DiagnosticToolType] {
        DiagnosticToolType.tools(from: usage.log.recent(limit: 4))
    }

    private var toolsContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: LayoutSpacing.section) {
                if isSearching {
                    searchResults
                } else {
                    if !recentTools.isEmpty {
                        recentSection
                    }
                    ForEach(DiagnosticToolGroup.allCases) { group in
                        VStack(alignment: .leading, spacing: LayoutSpacing.headerToContent) {
                            SectionHeaderBar(group.title)
                            ToolCardGrid(items: group.tools.map(\.cardItem)) { item in
                                destination(for: item)
                            }
                        }
                    }
                    SectionFootnote(text: "Diagnostics run from your device. Some tools query public DNS resolvers, RDAP registries, or IP lookup providers.")
                }
            }
            .padding(.horizontal, LayoutSpacing.page)
            .padding(.top, 8)
            .padding(.bottom, LayoutSpacing.tabBarClearance)
            .readableContentWidth()
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .keyboardDismissible()
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search Diagnostics & Tools"
        )
        .navigationTitle("Tools")
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: LayoutSpacing.headerToContent) {
            SectionHeaderBar(title: "Recently Used") {
                Button("Clear") {
                    HapticManager.selection()
                    usage.clear()
                }
                .foregroundStyle(.tint)
                .accessibilityHint("Clears the tool history kept on this device")
            }
            ToolShortcutRow(tools: recentTools)
        }
    }

    @ViewBuilder
    private var searchResults: some View {
        if matches.isEmpty {
            NativeEmptyStateView(
                title: "No Results",
                systemImage: AppSymbol.search,
                description: "No diagnostics tools matching '\(searchText)'."
            )
            .frame(maxWidth: .infinity)
            .padding(.top, 40)
        } else {
            VStack(alignment: .leading, spacing: LayoutSpacing.headerToContent) {
                SectionHeaderBar("Matching Tools (\(matches.count))")
                ToolCardGrid(items: matches.map(\.cardItem)) { item in
                    destination(for: item)
                }
            }
        }
    }

    @ViewBuilder
    private func destination(for item: ToolCardItem) -> some View {
        if let tool = DiagnosticToolType(rawValue: item.id) {
            TrackedToolDestination(tool: tool)
        }
    }
}

extension NetworkToolsView.DiagnosticToolType {
    /// The tool as a card in the Tools tab grid.
    var cardItem: ToolCardItem {
        ToolCardItem(id: id, title: Text(title), subtitle: Text(summary), systemImage: icon)
    }
}
