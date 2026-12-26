import SwiftUI

// MARK: - DurableObjectNamespaceDetailView

// Apple HIG Compliant Cloudflare Durable Objects Namespace Detail & Instance Inspector

struct DurableObjectNamespaceDetailView: View {
    let accountId: String
    let namespace: DurableObjectNamespace

    @State private var objects: [DurableObjectInstance] = []
    @State private var nextCursor: String?
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                ResourceHeaderCard(
                    systemImage: AppSymbol.durableObjects,
                    title: namespace.displayName
                )
                .cardListRow()
            }

            Section(header: Text("Namespace Details")) {
                LabeledValueRow(title: "Namespace ID", value: namespace.id, isTechnical: true)

                if let scr = namespace.script {
                    LabeledValueRow(title: "Bound Worker Script", value: scr, isTechnical: true)
                }

                if let cls = namespace.class {
                    LabeledValueRow(title: "Exported Class", value: cls, isTechnical: true)
                }
            }

            Section {
                if isLoading && objects.isEmpty {
                    ToolLoadingRow(message: "Loading instances…")
                } else if let err = errorMessage, objects.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: AppSymbol.warning)
                            .foregroundStyle(StatusTone.error.textColor)
                            .accessibilityHidden(true)
                        ErrorMessageText(err, font: .caption, alignment: .leading)
                    }
                } else if objects.isEmpty {
                    InlineEmptyRow("No active instances discovered in this namespace.")
                } else {
                    ForEach(objects) { obj in
                        instanceRow(obj)
                            .contextMenu {
                                Button {
                                    copyToClipboard(obj.id, toast: "Instance ID Copied")
                                } label: {
                                    Label("Copy Instance ID", systemImage: AppSymbol.copy)
                                }
                            }
                    }

                    if nextCursor != nil {
                        FeatureButtonRow(
                            title: "Load More", icon: AppSymbol.refresh,
                            trailing: { if isLoadingMore { ProgressView() } }
                        ) {
                            Task { await loadMore() }
                        }
                        .disabled(isLoadingMore)
                    }

                    if let err = errorMessage, !objects.isEmpty {
                        ErrorMessageText(err, font: .caption, alignment: .leading)
                    }
                }
            } header: {
                Text("Active Instances (\(objects.count))")
            } footer: {
                FeatureFooter(text: "Instances are spun up on-demand at the edge nearest to incoming coordination requests.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(namespace.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await fetchObjects()
        }
        .task {
            await fetchObjects()
        }
    }

    @ViewBuilder
    private func instanceRow(_ obj: DurableObjectInstance) -> some View {
        IconListRow(
            title: Text(verbatim: obj.id),
            systemImage: AppSymbol.durableObjects,
            // Unknown stored-data state is not "inactive".
            isActive: obj.hasStoredData != false,
            tone: obj.hasStoredData == true ? .success : nil
        ) {
            if obj.hasStoredData == true {
                Text("Persistent Data").capsuleBadge(.success)
            }
        }
    }

    private func fetchObjects() async {
        isLoading = true
        errorMessage = nil
        do {
            let res = try await DurableObjectService.shared.listDOObjects(accountId: accountId, namespaceId: namespace.id)
            self.objects = res.items
            self.nextCursor = res.cursor
        } catch {
            self.errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadMore() async {
        guard let cursor = nextCursor, !isLoadingMore else { return }
        isLoadingMore = true
        errorMessage = nil
        do {
            let res = try await DurableObjectService.shared.listDOObjects(
                accountId: accountId, namespaceId: namespace.id, cursor: cursor
            )
            let known = Set(objects.map(\.id))
            objects.append(contentsOf: res.items.filter { !known.contains($0.id) })
            nextCursor = res.cursor
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoadingMore = false
    }
}
