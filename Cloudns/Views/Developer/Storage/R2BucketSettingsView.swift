import Foundation
import SwiftUI

// MARK: - R2BucketSettingsView

// Apple HIG Compliant Cloudflare R2 Bucket Configuration, Managed Domains & CORS Rules

struct R2BucketSettingsView: View {
    @Environment(\.themeAccent) private var themeAccent
    let accountId: String
    let bucketName: String
    @StateObject private var viewModel: R2BucketSettingsViewModel
    @State private var showingAddCORSSheet = false
    @State private var domainToDelete: R2CustomDomain?
    @State private var corsIndexToDelete: Int?
    @State private var showingDeleteDomainConfirm = false
    @State private var showingDeleteCORSConfirm = false
    @State private var showingAttachDomainSheet = false
    @State private var domainToEdit: R2CustomDomain?
    @State private var lifecycleEditingIndex: Int?
    @State private var showingLifecycleEditor = false

    init(accountId: String, bucketName: String) {
        self.accountId = accountId
        self.bucketName = bucketName
        _viewModel = StateObject(wrappedValue: R2BucketSettingsViewModel(accountId: accountId, bucketName: bucketName))
    }

    var body: some View {
        List {
            Section {
                ResourceHeaderCard(systemImage: AppSymbol.r2, title: bucketName)
                    .cardListRow()
            }
            if viewModel.hasFetchedData {
                // MARK: - r2.dev Managed Domain

                Section {
                    FeatureToggleRow(
                        title: "Enable r2.dev Subdomain", icon: AppSymbol.domain, settingId: nil,
                        isOn: viewModel.isManagedDomainEnabled,
                        isReady: !viewModel.failedSections.contains(.managedDomain)
                    ) { newValue in
                        Task { await viewModel.toggleManagedDomain(enabled: newValue) }
                    }
                    if viewModel.failedSections.contains(.managedDomain) {
                        SectionLoadFailedRow()
                    }

                    if viewModel.isManagedDomainEnabled, let domain = viewModel.managedDomain?.domain {
                        LabeledValueRow(title: "Public URL", value: "https://\(domain)", isTechnical: true)
                    }
                } header: {
                    Text("Public Access (r2.dev)")
                } footer: {
                    FeatureFooter(text: "Allows public read access to objects in this bucket using a Cloudflare-managed r2.dev subdomain.")
                }

                customDomainsSection

                // MARK: - CORS Rules

                Section {
                    if viewModel.failedSections.contains(.cors) {
                        SectionLoadFailedRow()
                    } else if viewModel.corsRules.isEmpty {
                        InlineEmptyRow("No CORS rules configured.")
                    } else {
                        ForEach(Array(viewModel.corsRules.enumerated()), id: \.offset) { index, rule in
                            corsRuleRow(rule)
                                .contextMenu {
                                    Button(role: .destructive) {
                                        corsIndexToDelete = index
                                        showingDeleteCORSConfirm = true
                                        HapticManager.impact(.medium)
                                    } label: {
                                        Label("Delete CORS Rule", systemImage: AppSymbol.delete)
                                    }
                                }
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    ConfirmDeleteSwipeButton {
                                        corsIndexToDelete = index
                                        showingDeleteCORSConfirm = true
                                        HapticManager.impact(.medium)
                                    }
                                }
                        }
                    }
                } header: {
                    Text("CORS Rules (\(viewModel.corsRules.count))")
                } footer: {
                    FeatureFooter(text: "Cross-Origin Resource Sharing rules for browser requests.")
                }

                // MARK: - Lifecycle Rules

                R2LifecycleSection(viewModel: viewModel, editingIndex: $lifecycleEditingIndex, showingEditor: $showingLifecycleEditor)
            }
        }
        .listStyle(.insetGrouped)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Bucket Settings…"
        )
        .navigationTitle("Bucket Settings")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingAddCORSSheet) {
            AddCORSRuleSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $showingAttachDomainSheet) {
            R2AttachDomainSheet(viewModel: viewModel)
        }
        .sheet(item: $domainToEdit) { domain in
            R2EditDomainSheet(viewModel: viewModel, domain: domain)
        }
        .sheet(isPresented: $showingLifecycleEditor) {
            R2LifecycleRuleSheet(viewModel: viewModel, index: lifecycleEditingIndex)
        }
        .confirmationDialog("Delete Custom Domain", isPresented: $showingDeleteDomainConfirm, titleVisibility: .visible) {
            if let domain = domainToDelete {
                Button("Delete '\(domain.domain)'", role: .destructive) {
                    Task {
                        if await viewModel.succeeded({ await viewModel.deleteCustomDomain(domain: domain.domain) }) {
                            ToastManager.shared.showSuccess("Custom Domain Deleted")
                            HapticManager.notification(.success)
                        }
                        domainToDelete = nil
                    }
                }
            }
            Button("Cancel", role: .cancel) {
                domainToDelete = nil
            }
        } message: {
            Text("Are you sure you want to disconnect this custom domain?")
        }
        .confirmationDialog("Delete CORS Rule", isPresented: $showingDeleteCORSConfirm, titleVisibility: .visible) {
            if let idx = corsIndexToDelete {
                Button("Delete CORS Rule", role: .destructive) {
                    Task {
                        if await viewModel.succeeded({ await viewModel.deleteCORSRule(at: idx) }) {
                            ToastManager.shared.showSuccess("CORS Rule Deleted")
                            HapticManager.notification(.success)
                        }
                        corsIndexToDelete = nil
                    }
                }
            }
            Button("Cancel", role: .cancel) {
                corsIndexToDelete = nil
            }
        } message: {
            Text("Are you sure you want to delete this CORS rule?")
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAddCORSSheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Add CORS Rule")
                // Saving replaces the whole CORS list, so it waits until the current list is known.
                .disabled(!viewModel.hasFetchedData || viewModel.failedSections.contains(.cors))
            }
        }
        .refreshable {
            await viewModel.fetchSettings()
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchSettings()
            }
        }
    }

    @ViewBuilder
    private var customDomainsSection: some View {
        // MARK: - Custom Domains

        Section {
            if viewModel.failedSections.contains(.customDomains) {
                SectionLoadFailedRow()
            } else if viewModel.customDomains.isEmpty {
                InlineEmptyRow("No custom domains connected.")
            } else {
                ForEach(viewModel.customDomains) { domain in
                    customDomainRow(domain)
                        .contextMenu {
                            Button {
                                copyToClipboard(domain.domain, toast: "Domain Copied")
                            } label: {
                                Label("Copy Domain", systemImage: AppSymbol.copy)
                            }

                            Button {
                                domainToEdit = domain
                            } label: {
                                Label("Edit Custom Domain", systemImage: AppSymbol.edit)
                            }

                            Divider()

                            Button(role: .destructive) {
                                domainToDelete = domain
                                showingDeleteDomainConfirm = true
                                HapticManager.impact(.medium)
                            } label: {
                                Label("Delete Custom Domain", systemImage: AppSymbol.delete)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            ConfirmDeleteSwipeButton {
                                domainToDelete = domain
                                showingDeleteDomainConfirm = true
                                HapticManager.impact(.medium)
                            }
                            Button {
                                domainToEdit = domain
                            } label: {
                                Label("Edit", systemImage: AppSymbol.edit)
                            }
                            .tint(themeAccent)
                        }
                }
            }
            FeatureButtonRow(title: "Connect Custom Domain", icon: AppSymbol.add, trailing: { RowChevron() }) {
                showingAttachDomainSheet = true
            }
        } header: {
            Text("Connected Custom Domains (\(viewModel.customDomains.count))")
        } footer: {
            FeatureFooter(text: "Custom domains configured for public bucket access.")
        }
    }

    @ViewBuilder
    private func customDomainRow(_ domain: R2CustomDomain) -> some View {
        IconListRow(
            title: Text(verbatim: domain.domain),
            subtitle: (domain.zoneName ?? domain.zoneId).map { Text(verbatim: $0) },
            systemImage: AppSymbol.domain,
            isActive: domain.status?.lowercased() == "active"
        ) {
            if let status = domain.status, !status.isEmpty {
                APIValueLabel.text(status)
                    .capsuleBadge(status.lowercased() == "active" ? .success : .warning)
            } else {
                Text("Unknown").capsuleBadge(.neutral)
            }
        }
    }

    @ViewBuilder
    private func corsRuleRow(_ rule: R2CORSRule) -> some View {
        IconListRow(
            title: Text("Origins: \(rule.allowedOrigins.joined(separator: ", "))"),
            subtitle: corsSubtitle(rule),
            systemImage: AppSymbol.headers
        ) {
            if let maxAge = rule.maxAgeSeconds {
                Text(verbatim: "\(maxAge)s").capsuleBadge(.neutral)
            }
        }
    }

    private func corsSubtitle(_ rule: R2CORSRule) -> Text {
        var text = Text("Methods: \(rule.allowedMethods.joined(separator: ", "))")
        if let headers = rule.allowedHeaders, !headers.isEmpty {
            text = text + Text(verbatim: "\n") + Text("Headers: \(headers.joined(separator: ", "))")
        }
        return text
    }
}

// MARK: - AddCORSRuleSheetView (Inlined & Cohesive)

struct AddCORSRuleSheetView: View {
    @ObservedObject var viewModel: R2BucketSettingsViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var originsText = "*"
    @State private var allowedMethods: Set<String> = ["GET", "HEAD"]
    @State private var maxAgeText = "3600"
    @State private var headersText = "*"
    @State private var isSaving = false
    @State private var errorMessage: String?

    let allMethods = ["GET", "PUT", "POST", "DELETE", "HEAD"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(
                        title: "Allowed Origins", text: $originsText,
                        prompt: "https://example.com, *", keyboard: .URL, isTechnical: true
                    )
                } footer: {
                    FeatureFooter(text: "Comma-separated origins (e.g. https://example.com, *).")
                }

                Section("Allowed HTTP Methods") {
                    ForEach(allMethods, id: \.self) { method in
                        FeatureToggleRow(
                            title: LocalizedStringKey(method), icon: AppSymbol.headers,
                            settingId: nil, isOn: allowedMethods.contains(method)
                        ) { isSelected in
                            if isSelected {
                                allowedMethods.insert(method)
                            } else {
                                allowedMethods.remove(method)
                            }
                        }
                    }
                }

                Section {
                    LabeledFormField(
                        title: "Allowed Headers", text: $headersText,
                        prompt: "content-type, *", keyboard: .asciiCapable, isTechnical: true
                    )
                } footer: {
                    FeatureFooter(text: "Comma-separated headers (e.g. content-type, *).")
                }

                Section {
                    LabeledFormField(
                        title: "Max Age (Seconds)", text: $maxAgeText,
                        prompt: "3600", keyboard: .numberPad, isTechnical: true
                    )
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Add CORS Rule")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        Task {
                            isSaving = true
                            errorMessage = nil
                            let origins = originsText.components(separatedBy: CharacterSet(charactersIn: ",\n "))
                                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                                .filter { !$0.isEmpty }
                            let headers = headersText.components(separatedBy: CharacterSet(charactersIn: ",\n "))
                                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                                .filter { !$0.isEmpty }
                            let rule = R2CORSRule(
                                allowedOrigins: origins,
                                allowedMethods: Array(allowedMethods),
                                allowedHeaders: headers,
                                maxAgeSeconds: Int(maxAgeText)
                            )
                            let success = await viewModel.saveCORSRule(rule: rule)
                            if success {
                                ToastManager.shared.showSuccess("CORS Rule Saved")
                                HapticManager.notification(.success)
                                dismiss()
                            } else {
                                ToastManager.shared.showError("Failed to Save CORS Rule")
                                HapticManager.notification(.error)
                            }
                            isSaving = false
                        }
                    }
                    .disabled(
                        allowedMethods.isEmpty || isSaving
                            || originsText.trimmingCharacters(in: .whitespaces).isEmpty
                            || headersText.trimmingCharacters(in: .whitespaces).isEmpty
                            || (!maxAgeText.isEmpty && Int(maxAgeText) == nil)
                    )
                }
            }
            .interactiveDismissDisabled(isSaving)
        }
    }
}
