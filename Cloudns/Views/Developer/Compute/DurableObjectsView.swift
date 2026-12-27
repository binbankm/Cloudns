import Foundation
import SwiftUI

// MARK: - DurableObjectsView

// Apple HIG Compliant Cloudflare Durable Objects Namespace Browser

struct DurableObjectsView: View {
    let accountId: String
    @StateObject private var viewModel: DurableObjectsViewModel

    init(accountId: String) {
        self.accountId = accountId
        _viewModel = StateObject(wrappedValue: DurableObjectsViewModel(accountId: accountId))
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchNamespaces() }) {
            if !viewModel.namespaces.isEmpty {
                UnifiedCardSection(title: Text("Namespaces (\(viewModel.namespaces.count))")) {
                    UnifiedCardGroup {
                        ForEach(Array(viewModel.namespaces.enumerated()), id: \.element.id) { index, ns in
                            NavigationLink(destination: DurableObjectNamespaceDetailView(accountId: accountId, namespace: ns)) {
                                HStack(spacing: DesignTokens.Spacing.md) {
                                    nsRow(ns)
                                    RowChevron()
                                }
                                .unifiedCardRow()
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    copyToClipboard(ns.id, toast: "Namespace ID Copied")
                                } label: {
                                    Label("Copy Namespace ID", systemImage: AppSymbol.copy)
                                }

                                if let s = ns.script {
                                    Button {
                                        copyToClipboard(s, toast: "Script Name Copied")
                                    } label: {
                                        Label("Copy Script Name", systemImage: AppSymbol.copy)
                                    }
                                }
                            }
                            if index < viewModel.namespaces.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }
            }
        }
        .keyboardDismissible()
        .navigationTitle("Durable Objects")
        .navigationBarTitleDisplayMode(.inline)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Durable Objects…",
            isEmpty: viewModel.hasFetchedData && viewModel.namespaces.isEmpty,
            emptyTitle: "No Durable Objects",
            emptySystemImage: AppSymbol.durableObjects,
            emptyDescription: "Durable Objects namespaces are created via Wrangler migrations inside your Worker code.",
            emptyActionTitle: "Refresh",
            emptyAction: { Task { await viewModel.fetchNamespaces() } },
            errorMessage: (viewModel.hasFetchedData && viewModel.namespaces.isEmpty) ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchNamespaces() } }
        )
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchNamespaces()
            }
        }
    }

    @ViewBuilder
    private func nsRow(_ ns: DurableObjectNamespace) -> some View {
        // No class badge: the class is already the name's suffix, and a long
        // badge squeezed the name into a mid-word wrap. The class is shown
        // on the detail page.
        IconListRow(
            title: Text(verbatim: ns.displayName),
            subtitle: ns.script.map { Text("Script: \($0)") },
            systemImage: AppSymbol.durableObjects
        ) {
            EmptyView()
        }
    }
}
