import Foundation
import SwiftUI

// MARK: - R2BucketSettingsView

// Apple HIG Compliant Cloudflare R2 Bucket Configuration, Managed Domains & CORS Rules

struct R2BucketSettingsView: View {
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
        UnifiedCardPage(onRefresh: { await viewModel.fetchSettings() }) {
            ResourceHeaderCard(systemImage: AppSymbol.r2, title: bucketName)
            if !viewModel.hasFetchedData {
                UnifiedCardGroup {
                    ToolLoadingRow(message: "Loading Bucket Settings…")
                }
            }
            if viewModel.hasFetchedData {
                // MARK: - r2.dev Managed Domain

                UnifiedCardSection(
                    title: Text("Public Access (r2.dev)"),
                    trailing: { EmptyView() },
                    content: {
                        UnifiedCardGroup {
                            FeatureToggleRow(
                                title: "Enable r2.dev Subdomain", icon: AppSymbol.domain, settingId: nil,
                                isOn: viewModel.isManagedDomainEnabled,
                                isReady: !viewModel.failedSections.contains(.managedDomain)
                            ) { newValue in
                                Task { await viewModel.toggleManagedDomain(enabled: newValue) }
                            }
                            if viewModel.failedSections.contains(.managedDomain) {
                                UnifiedCardDivider()
                                SectionLoadFailedRow()
                                    .unifiedCardRow()
                            }

                            if viewModel.isManagedDomainEnabled, let domain = viewModel.managedDomain?.domain {
                                UnifiedCardDivider()
                                ToolCopyValueRow(
                                    value: "https://\(domain)", systemImage: AppSymbol.link,
                                    toast: "Public URL Copied", copyMenuTitle: "Copy Public URL"
                                )
                                .unifiedCardRow()
                            }
                        }
                    },
                    footer: {
                        FeatureFooter(text: "Allows public read access to objects in this bucket using a Cloudflare-managed r2.dev subdomain.")
                    }
                )

                customDomainsSection

                // MARK: - CORS Rules

                UnifiedCardSection(
                    title: Text("CORS Rules (\(viewModel.corsRules.count))"),
                    trailing: { EmptyView() },
                    content: {
                        UnifiedCardGroup {
                            if viewModel.failedSections.contains(.cors) {
                                SectionLoadFailedRow()
                                    .unifiedCardRow()
                            } else if viewModel.corsRules.isEmpty {
                                InlineEmptyRow("No CORS rules configured.")
                                    .unifiedCardRow()
                            } else {
                                ForEach(Array(viewModel.corsRules.enumerated()), id: \.offset) { index, rule in
                                    corsRuleRow(rule)
                                        .unifiedCardRow()
                                        .contextMenu {
                                            Button(role: .destructive) {
                                                corsIndexToDelete = index
                                                showingDeleteCORSConfirm = true
                                                HapticManager.impact(.medium)
                                            } label: {
                                                Label("Delete CORS Rule", systemImage: AppSymbol.delete)
                                            }
                                        }
                                        .accessibilityAction(named: Text("Delete")) {
                                            corsIndexToDelete = index
                                            showingDeleteCORSConfirm = true
                                            HapticManager.impact(.medium)
                                        }
                                    if index < viewModel.corsRules.count - 1 {
                                        UnifiedCardDivider()
                                    }
                                }
                            }
                            UnifiedCardDivider()
                            FeatureButtonRow(title: "Add CORS Rule", icon: AppSymbol.add, trailing: { RowChevron() }) {
                                showingAddCORSSheet = true
                            }
                            // Saving replaces the whole CORS list, so it waits until the current list is known.
                            .disabled(viewModel.failedSections.contains(.cors))
                        }
                    },
                    footer: {
                        FeatureFooter(text: "Cross-Origin Resource Sharing rules for browser requests.")
                    }
                )

                // MARK: - Lifecycle Rules

                R2LifecycleSection(viewModel: viewModel, editingIndex: $lifecycleEditingIndex, showingEditor: $showingLifecycleEditor)
            }
        }
        .navigationTitle("Bucket Settings")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingAddCORSSheet) {
            AddCORSRuleSheetView(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingAttachDomainSheet) {
            R2AttachDomainSheet(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $domainToEdit) { domain in
            R2EditDomainSheet(viewModel: viewModel, domain: domain)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showingLifecycleEditor) {
            R2LifecycleRuleSheet(viewModel: viewModel, index: lifecycleEditingIndex)
                .presentationDragIndicator(.visible)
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
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchSettings()
            }
        }
    }

    @ViewBuilder
    private var customDomainsSection: some View {
        // MARK: - Custom Domains

        UnifiedCardSection(
            title: Text("Connected Custom Domains (\(viewModel.customDomains.count))"),
            trailing: { EmptyView() },
            content: {
                UnifiedCardGroup {
                    if viewModel.failedSections.contains(.customDomains) {
                        SectionLoadFailedRow()
                            .unifiedCardRow()
                    } else if viewModel.customDomains.isEmpty {
                        InlineEmptyRow("No custom domains connected.")
                            .unifiedCardRow()
                    } else {
                        ForEach(Array(viewModel.customDomains.enumerated()), id: \.element.id) { index, domain in
                            Button {
                                domainToEdit = domain
                            } label: {
                                customDomainRow(domain)
                                    .unifiedCardRow()
                            }
                            .buttonStyle(.plain)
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
                            .accessibilityAction(named: Text("Delete")) {
                                domainToDelete = domain
                                showingDeleteDomainConfirm = true
                                HapticManager.impact(.medium)
                            }
                            .accessibilityAction(named: Text("Edit")) {
                                domainToEdit = domain
                            }
                            if index < viewModel.customDomains.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                    UnifiedCardDivider()
                    FeatureButtonRow(title: "Connect Custom Domain", icon: AppSymbol.add, trailing: { RowChevron() }) {
                        showingAttachDomainSheet = true
                    }
                }
            },
            footer: {
                FeatureFooter(text: "Custom domains configured for public bucket access.")
            }
        )
    }

    @ViewBuilder
    private func customDomainRow(_ domain: R2CustomDomain) -> some View {
        HStack(spacing: DesignTokens.Spacing.md) {
            IconListRow(
                title: Text(verbatim: domain.domain),
                subtitle: (domain.zoneName ?? domain.zoneId).map { Text(verbatim: $0) },
                systemImage: AppSymbol.domain,
                isActive: domain.status?.lowercased() == "active"
            ) {
                if let status = domain.status, !status.isEmpty {
                    APIValueLabel.text(status)
                        .capsuleBadge(status.lowercased() == "active" ? .success : .warning)
                }
            }
            RowChevron()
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

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: originsText),
            String(describing: allowedMethods),
            String(describing: maxAgeText),
            String(describing: headersText)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var allowedMethods: Set<String> = ["GET", "HEAD"]
    @State private var maxAgeText = "3600"
    @State private var headersText = "*"
    @State private var isSaving = false
    @State private var errorMessage: String?

    let allMethods = ["GET", "PUT", "POST", "DELETE", "HEAD"]

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        DeveloperStackedFormField(
                            title: "Allowed Origins", text: $originsText,
                            prompt: "https://example.com, *", keyboard: .URL, isTechnical: true
                        )
                        UnifiedCardDivider()
                        DeveloperStackedFormField(
                            title: "Allowed Headers", text: $headersText,
                            prompt: "content-type, *", keyboard: .asciiCapable, isTechnical: true
                        )
                        UnifiedCardDivider()
                        LabeledFormField(
                            title: "Max Age (Seconds)", text: $maxAgeText,
                            prompt: "3600", keyboard: .numberPad, isTechnical: true
                        )
                    }
                } footer: {
                    FeatureFooter(text: "Comma-separated origins (e.g. https://example.com, *) and headers (e.g. content-type, *).")
                }

                UnifiedCardSection(title: "Allowed HTTP Methods") {
                    UnifiedCardGroup {
                        ForEach(Array(allMethods.enumerated()), id: \.element) { index, method in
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
                            if index < allMethods.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("Add CORS Rule")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard !isSaving else { return }
                        isSaving = true
                        errorMessage = nil
                        Task {
                            let origins = Self.uniqueValues(originsText)
                            let headers = Self.uniqueValues(headersText)
                            let rule = R2CORSRule(
                                allowedOrigins: origins,
                                // Canonical order, not Set iteration order.
                                allowedMethods: allMethods.filter { allowedMethods.contains($0) },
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
            .interactiveDismissDisabled(isSaving || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
        }
    }

    /// Comma/space/newline separated values, trimmed and de-duplicated in entry order.
    private static func uniqueValues(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.components(separatedBy: CharacterSet(charactersIn: ",\n "))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
