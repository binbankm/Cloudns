import SwiftUI

// MARK: - PagesDomainsView

// Apple HIG Compliant Cloudflare Pages Custom Domains Management

struct PagesDomainsView: View {
    let accountId: String
    let projectName: String
    @ObservedObject var viewModel: PagesProjectDetailViewModel

    @State private var showingAddDomainSheet = false
    @State private var domainToDelete: PagesDomain?
    @State private var showingDeleteAlert = false

    var body: some View {
        contentView
            .navigationTitle("Custom Domains")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAddDomainSheet = true
                    } label: {
                        Image(systemName: AppSymbol.add)
                    }
                    .accessibilityLabel("Add Custom Domain")
                }
            }
            .refreshable {
                await viewModel.fetchProjectDetails()
            }
            .sheet(isPresented: $showingAddDomainSheet) {
                AddPagesDomainSheetView(viewModel: viewModel)
            }
            .confirmationDialog("Delete Domain", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: domainToDelete) { dom in
                Button("Delete '\(dom.name)'", role: .destructive) {
                    Task {
                        do {
                            try await viewModel.deleteDomain(name: dom.name)
                            ToastManager.shared.showSuccess("Custom Domain Removed")
                            HapticManager.notification(.success)
                        } catch {
                            ToastManager.shared.showError("Failed to Remove Domain")
                            HapticManager.notification(.error)
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { dom in
                Text("Are you sure you want to remove domain '\(dom.name)' from this Pages project?")
            }
    }

    @ViewBuilder
    private var contentView: some View {
        List {
            if !viewModel.domains.isEmpty {
                Section(header: Text("Connected Domains (\(viewModel.domains.count))")) {
                    ForEach(viewModel.domains) { domain in
                        domainRow(domain)
                            .contextMenu {
                                Button {
                                    copyToClipboard(domain.name, toast: "Domain Copied")
                                } label: {
                                    Label("Copy Domain", systemImage: AppSymbol.copy)
                                }

                                if let url = URL(string: "https://\(domain.name)") {
                                    Link(destination: url) {
                                        Label("Open Domain in Safari", systemImage: AppSymbol.openInSafari)
                                    }
                                }

                                Divider()

                                Button(role: .destructive) {
                                    domainToDelete = domain
                                    showingDeleteAlert = true
                                    HapticManager.impact(.medium)
                                } label: {
                                    Label("Delete Domain", systemImage: AppSymbol.delete)
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                ConfirmDeleteSwipeButton {
                                    HapticManager.impact(.medium)
                                    domainToDelete = domain
                                    showingDeleteAlert = true
                                }
                            }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Custom Domains…",
            isEmpty: viewModel.hasFetchedData && viewModel.domains.isEmpty,
            emptyTitle: "No Custom Domains",
            emptySystemImage: AppSymbol.domain,
            emptyDescription: "Connect your own apex domain or subdomain to serve this Pages project.",
            emptyActionTitle: "Add Domain",
            emptyAction: { showingAddDomainSheet = true },
            errorMessage: viewModel.domains.isEmpty
                ? viewModel.domainsError.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchProjectDetails() } }
        )
    }

    @ViewBuilder
    private func domainRow(_ domain: PagesDomain) -> some View {
        IconListRow(
            title: Text(verbatim: domain.name),
            systemImage: AppSymbol.domain,
            isActive: domain.status.map { $0.lowercased() == "active" } ?? false
        ) {
            if let status = domain.status, !status.isEmpty {
                APIValueLabel.text(status)
                    .capsuleBadge(status.lowercased() == "active" ? .success : .warning)
            } else {
                Text("Unknown").capsuleBadge(.neutral)
            }
        }
    }
}

// MARK: - AddPagesDomainSheetView (Inlined & Cohesive)

struct AddPagesDomainSheetView: View {
    @ObservedObject var viewModel: PagesProjectDetailViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var domain = ""
    @State private var isAdding = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(
                        title: "Domain Name", text: $domain,
                        prompt: "blog.example.com", keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.done)
                } footer: {
                    FeatureFooter(text: "Enter the custom domain or subdomain you want to route to this project (e.g. blog.example.com).")
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Add Custom Domain")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        Task {
                            isAdding = true
                            errorMessage = nil
                            do {
                                try await viewModel.addDomain(name: domain.trimmingCharacters(in: .whitespaces))
                                ToastManager.shared.showSuccess("Domain Connected")
                                HapticManager.notification(.success)
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                                HapticManager.notification(.error)
                            }
                            isAdding = false
                        }
                    }
                    .disabled(domain.trimmingCharacters(in: .whitespaces).isEmpty || isAdding)
                }
            }
            .interactiveDismissDisabled(isAdding)
        }
    }
}
