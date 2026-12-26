import SwiftUI

// MARK: - WorkerDetailDeepLinkWrapper

// Apple HIG Compliant Deep Link & Spotlight Resolver for Cloudflare Workers

struct WorkerDetailDeepLinkWrapper: View {
    let workerId: String
    let onDismiss: () -> Void

    @State private var loadedWorker: WorkerScript?
    @State private var accountId: String = ""
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let worker = loadedWorker, !accountId.isEmpty {
                WorkerDetailView(accountId: accountId, worker: worker)
            } else if isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Loading Worker…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // Cloudflare's own wording stays under "Details"; the summary is localized.
                NativeErrorStateView(message: errorMessage ?? String(localized: "Unable to load worker")) {
                    Task { await loadWorker() }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") {
                    onDismiss()
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(.tint)
            }
        }
        .task {
            await loadWorker()
        }
    }

    private func loadWorker() async {
        errorMessage = nil
        guard WidgetIdentifier.isUsable(workerId) else {
            onDismiss()
            return
        }

        isLoading = true

        // 1. Resolve Account ID
        self.accountId = await CloudflareAccountSelection.resolveAccountId()

        guard !accountId.isEmpty else {
            errorMessage = String(localized: "No Active Cloudflare Account Found")
            isLoading = false
            return
        }

        // 2. Fetch Workers list to match
        if let workers = try? await WorkerService.shared.listWorkers(accountId: accountId),
           let matched = workers.first(where: { $0.id == workerId || $0.id_field == workerId || $0.id_name == workerId }) {
            self.loadedWorker = matched
            self.isLoading = false
        } else {
            // Fallback: Create WorkerScript with ID directly
            self.loadedWorker = WorkerScript(id: workerId)
            self.isLoading = false
        }
    }
}
