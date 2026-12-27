import SwiftUI

// MARK: - HyperdriveDetailView

// Apple HIG Compliant Cloudflare Hyperdrive Database Accelerator Details

struct HyperdriveDetailView: View {
    let accountId: String
    let config: HyperdriveConfig
    @ObservedObject var viewModel: HyperdriveViewModel
    @State private var showingEdit = false

    /// Refreshed copy after an edit, falling back to the value we were pushed with.
    private var current: HyperdriveConfig { viewModel.configs.first { $0.id == config.id } ?? config }

    private var headerBadges: [HeaderBadge] {
        switch current.caching?.disabled {
        case true: return [HeaderBadge("Cache Disabled", style: .status(.inactive))]
        case false: return [HeaderBadge("Cache Enabled", style: .status(.success))]
        case nil: return [HeaderBadge("Unknown", style: .neutral)]
        }
    }

    var body: some View {
        UnifiedCardPage {
            ResourceHeaderCard(
                systemImage: AppSymbol.hyperdrive,
                title: current.name,
                badges: headerBadges
            )

            UnifiedCardSection(title: "Accelerator Overview") {
                UnifiedCardGroup {
                    LabeledValueRow(title: "Config ID", value: current.id, isTechnical: true)
                }
            }

            if let origin = current.origin {
                UnifiedCardSection(title: "Origin Database") {
                    UnifiedCardGroup {
                        LabeledValueRow(
                            title: "Scheme",
                            value: origin.scheme?.uppercased() ?? "",
                            isTechnical: true,
                            emptyText: "Unknown"
                        )
                        UnifiedCardDivider()

                        if let host = origin.host, !host.isEmpty {
                            LabeledValueRow(title: "Host", value: host, isTechnical: true)
                            UnifiedCardDivider()
                        }

                        LabeledValueRow(
                            title: "Port",
                            value: origin.port.map { "\($0)" } ?? "",
                            isTechnical: true,
                            emptyText: "Unknown"
                        )

                        if let db = origin.database, !db.isEmpty {
                            UnifiedCardDivider()
                            LabeledValueRow(title: "Database Name", value: db, isTechnical: true)
                        }

                        if let user = origin.user, !user.isEmpty {
                            UnifiedCardDivider()
                            LabeledValueRow(title: "User", value: user, isTechnical: true)
                        }
                    }
                }
            }

            if let caching = current.caching, caching.disabled != true {
                UnifiedCardSection(title: "Query Caching") {
                    UnifiedCardGroup {
                        if let maxAge = caching.maxAge {
                            LabeledValueRow(title: "Max Age", value: "\(maxAge)s", isTechnical: true)
                            if caching.staleWhileRevalidate != nil {
                                UnifiedCardDivider()
                            }
                        }
                        if let stale = caching.staleWhileRevalidate {
                            LabeledValueRow(title: "Stale While Revalidate", value: "\(stale)s", isTechnical: true)
                        }
                    }
                }
            }
        }
        .navigationTitle("Hyperdrive")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { showingEdit = true }
            }
        }
        .sheet(isPresented: $showingEdit) {
            HyperdriveEditSheet(config: current, viewModel: viewModel)
                .presentationDragIndicator(.visible)
        }
    }
}
