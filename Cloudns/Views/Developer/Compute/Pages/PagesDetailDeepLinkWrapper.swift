import SwiftUI

// MARK: - PagesDetailDeepLinkWrapper

// Apple HIG Compliant Pages Deep Link Context Resolver

struct PagesDetailDeepLinkWrapper: View {
    let projectId: String
    let onDismiss: () -> Void

    @State private var loadedProject: PagesProject?
    @State private var accountId: String = ""
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let project = loadedProject, !accountId.isEmpty {
                PagesProjectDetailView(accountId: accountId, project: project)
            } else if isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Loading Pages Project…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // Cloudflare's own wording stays under "Details"; the summary is localized.
                NativeErrorStateView(message: errorMessage ?? String(localized: "Unable to load project")) {
                    Task { await loadProject() }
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
            await loadProject()
        }
    }

    private func loadProject() async {
        guard WidgetIdentifier.isUsable(projectId) else {
            onDismiss()
            return
        }

        isLoading = true
        errorMessage = nil

        // 1. Resolve Account ID
        self.accountId = await CloudflareAccountSelection.resolveAccountId()

        guard !accountId.isEmpty else {
            errorMessage = String(localized: "No Active Cloudflare Account Found")
            isLoading = false
            return
        }

        // 2. Fetch Pages Projects list to match
        if let projects = try? await PagesService.shared.listPagesProjects(accountId: accountId),
           let matched = projects.first(where: { $0.id == projectId || $0.name == projectId }) {
            self.loadedProject = matched
            self.isLoading = false
        } else {
            // Fallback: Create PagesProject with ID/name directly
            self.loadedProject = PagesProject(id: projectId, name: projectId)
            self.isLoading = false
        }
    }
}
