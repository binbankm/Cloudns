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
                NativeLoadingStateView(message: "Loading Worker…")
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

        // 2. Fetch Workers list to match. A missing worker (or a failed fetch) is an
        // error state, never a fabricated script with invented routes/dates.
        do {
            let workers = try await WorkerService.shared.listWorkers(accountId: accountId)
            if let matched = workers.first(where: { $0.id == workerId || $0.id_field == workerId || $0.id_name == workerId }) {
                self.loadedWorker = matched
            } else {
                self.errorMessage = String(localized: "Not Found")
            }
        } catch {
            self.errorMessage = error.localizedDescription
        }
        self.isLoading = false
    }
}
