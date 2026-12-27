import SwiftUI

// MARK: - NetworkToolsView (Tools tab)

/// Tools tab: "Recently Used" (four shortcuts from the local usage log) and
/// the ten tools as two-column cards in three groups. Ten fixed tools need
/// no search field.
struct NetworkToolsView: View {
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

    private var recentTools: [DiagnosticToolType] {
        DiagnosticToolType.tools(from: usage.log.recent(limit: 4))
    }

    private var toolsContent: some View {
        UnifiedCardPage {
            if !recentTools.isEmpty {
                recentSection
            }
            ForEach(DiagnosticToolGroup.allCases) { group in
                UnifiedCardSection(title: group.title) {
                    UnifiedToolCardGrid(items: group.tools.map(\.cardItem)) { item in
                        destination(for: item)
                    }
                }
            }
            SectionFootnote(text: "Tools run on this device. Some query public DNS, RDAP, or IP lookup services.")
                .padding(.horizontal, DesignTokens.Spacing.xs)
        }
        .keyboardDismissible()
        .stableNavigationBarBackground()
        .navigationTitle("Tools")
    }

    private var recentSection: some View {
        UnifiedCardSection(title: "Recently Used", trailing: {
            Button("Clear") {
                HapticManager.selection()
                usage.clear()
            }
            .foregroundStyle(.tint)
            .frame(minHeight: DesignTokens.Touch.minimum)
            .contentShape(Rectangle())
            .accessibilityHint("Clears the tool history kept on this device")
        }) {
            ToolShortcutRow(tools: recentTools)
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
