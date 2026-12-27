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
            .sheet(isPresented: $showingAddDomainSheet) {
                AddPagesDomainSheetView(viewModel: viewModel)
                    .presentationDetents([.medium, .large])
                    .sheetPageBackground()
                    .presentationDragIndicator(.visible)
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
        UnifiedCardPage(onRefresh: { await viewModel.fetchProjectDetails() }) {
            if !viewModel.domains.isEmpty {
                UnifiedCardSection(title: Text("Connected Domains (\(viewModel.domains.count))")) {
                    UnifiedCardGroup {
                        ForEach(Array(viewModel.domains.enumerated()), id: \.element.id) { index, domain in
                            domainRow(domain)
                                .unifiedCardRow()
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
                                .accessibilityAction(named: Text("Delete Domain")) {
                                    HapticManager.impact(.medium)
                                    domainToDelete = domain
                                    showingDeleteAlert = true
                                }
                            if index < viewModel.domains.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }
            }
        }
        .listState(
            isLoading: !viewModel.hasFetchedData,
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
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchProjectDetails()
            }
        }
    }

    @ViewBuilder
    private func domainRow(_ domain: PagesDomain) -> some View {
        IconListRow(
            title: Text(verbatim: domain.name),
            subtitle: domainSubtitle(domain),
            systemImage: AppSymbol.domain,
            isActive: domain.status.map { $0.lowercased() == "active" } ?? false
        ) {
            if let status = domain.status, !status.isEmpty {
                APIValueLabel.text(status)
                    .capsuleBadge(status.lowercased() == "active" ? .success : .warning)
            }
        }
    }

    private func domainSubtitle(_ domain: PagesDomain) -> Text? {
        var parts: [String] = []
        if let ssl = domain.sslStatus, !ssl.isEmpty, ssl.lowercased() != "active" {
            parts.append(String(localized: "SSL: \(APIValueLabel.string(ssl))"))
        }
        if let verification = domain.verificationStatus, !verification.isEmpty,
           verification.lowercased() != "active" {
            parts.append(String(localized: "Verification: \(APIValueLabel.string(verification))"))
        }
        return parts.isEmpty ? nil : Text(verbatim: parts.joined(separator: " · "))
    }
}

// MARK: - AddPagesDomainSheetView (Inlined & Cohesive)

struct AddPagesDomainSheetView: View {
    @ObservedObject var viewModel: PagesProjectDetailViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var domain = ""

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: domain) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var isAdding = false
    @State private var errorMessage: String?

    /// Accepts a pasted URL and reduces it to the bare host the API expects.
    private var normalizedDomain: String {
        var value = domain.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for scheme in ["https://", "http://"] where value.hasPrefix(scheme) {
            value = String(value.dropFirst(scheme.count))
        }
        value = value.split(separator: "/").first.map(String.init) ?? ""
        value = value.split(separator: ":").first.map(String.init) ?? ""
        return value.hasSuffix(".") ? String(value.dropLast()) : value
    }

    private var isDuplicate: Bool {
        viewModel.domains.contains { $0.name.lowercased() == normalizedDomain }
    }

    private var isValidDomain: Bool {
        let labels = normalizedDomain.split(separator: ".", omittingEmptySubsequences: false)
        return labels.count >= 2 && labels.allSatisfy { label in
            !label.isEmpty && label.count <= 63
                && !label.hasPrefix("-") && !label.hasSuffix("-")
                && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
        }
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Domain Name", text: $domain,
                            prompt: "blog.example.com", keyboard: .URL, isTechnical: true
                        )
                        .submitLabel(.done)
                    }
                } footer: {
                    if isDuplicate {
                        Text("This domain is already connected to this project.")
                            .font(DesignTokens.Typography.footnote)
                            .foregroundStyle(StatusTone.warning.textColor)
                    } else {
                        FeatureFooter(text: "Enter the custom domain or subdomain you want to route to this project (e.g. blog.example.com).")
                    }
                }

                if let errorMessage, !errorMessage.isEmpty {
                    UnifiedCardGroup {
                        PlanAwareErrorSection.Row(message: errorMessage)
                    }
                }
            }
            .keyboardDismissible()
            .navigationTitle("Add Custom Domain")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isAdding)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard !isAdding else { return }
                        Task {
                            isAdding = true
                            errorMessage = nil
                            do {
                                try await viewModel.addDomain(name: normalizedDomain)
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
                    .disabled(!isValidDomain || isDuplicate || isAdding)
                }
            }
            .interactiveDismissDisabled(isAdding || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .savingOverlay(isPresented: isAdding)
        }
    }
}
