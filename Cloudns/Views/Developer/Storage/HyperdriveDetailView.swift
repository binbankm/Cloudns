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
        List {
            Section {
                ResourceHeaderCard(
                    systemImage: AppSymbol.hyperdrive,
                    title: current.name,
                    badges: headerBadges
                )
                .cardListRow()
            }

            Section("Accelerator Overview") {
                LabeledValueRow(title: "Config ID", value: current.id, isTechnical: true)
            }

            if let origin = current.origin {
                Section("Origin Database") {
                    LabeledValueRow(
                        title: "Scheme",
                        value: origin.scheme?.uppercased() ?? "",
                        isTechnical: true,
                        emptyText: "Unknown"
                    )

                    if let host = origin.host, !host.isEmpty {
                        LabeledValueRow(title: "Host", value: host, isTechnical: true)
                    }

                    LabeledValueRow(
                        title: "Port",
                        value: origin.port.map { "\($0)" } ?? "",
                        isTechnical: true,
                        emptyText: "Unknown"
                    )

                    if let db = origin.database, !db.isEmpty {
                        LabeledValueRow(title: "Database Name", value: db, isTechnical: true)
                    }

                    if let user = origin.user, !user.isEmpty {
                        LabeledValueRow(title: "User", value: user, isTechnical: true)
                    }
                }
            }

            if let maxAge = current.caching?.maxAge {
                Section("Query Caching") {
                    LabeledValueRow(title: "Max Age", value: "\(maxAge)s", isTechnical: true)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(current.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Edit") { showingEdit = true }
            }
        }
        .sheet(isPresented: $showingEdit) {
            HyperdriveEditSheet(config: current, viewModel: viewModel)
        }
    }
}
