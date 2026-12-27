import Foundation
import SwiftUI

// MARK: - AccessAppsView

// Apple HIG Compliant Cloudflare Zero Trust Access Protected Applications

struct AccessAppsView: View {
    let accountId: String
    @StateObject private var viewModel: AccessAppsViewModel
    @State private var appToDelete: AccessApp?
    @State private var showingDeleteAlert = false
    @State private var showingAddSheet = false

    init(accountId: String) {
        self.accountId = accountId
        _viewModel = StateObject(wrappedValue: AccessAppsViewModel(accountId: accountId))
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchApps() }) {
            if !viewModel.filteredApps.isEmpty {
                UnifiedCardSection(title: "Protected Applications (\(viewModel.filteredApps.count))") {
                    UnifiedCardRows(items: viewModel.filteredApps) { app in
                        NavigationLink(destination: AccessAppDetailView(accountId: accountId, app: app)) {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                appRow(app)
                                RowChevron()
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                copyToClipboard(app.domain, toast: "Domain Copied")
                            } label: {
                                Label("Copy Domain", systemImage: AppSymbol.copy)
                            }

                            Button {
                                copyToClipboard(app.name, toast: "App Name Copied")
                            } label: {
                                Label("Copy App Name", systemImage: AppSymbol.copy)
                            }

                            Divider()

                            Button(role: .destructive) {
                                HapticManager.impact(.medium)
                                appToDelete = app
                                showingDeleteAlert = true
                            } label: {
                                Label("Delete Application", systemImage: AppSymbol.delete)
                            }
                        }
                        .accessibilityAction(named: Text("Delete")) {
                            HapticManager.impact(.medium)
                            appToDelete = app
                            showingDeleteAlert = true
                        }
                    }
                }
            }
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Access Applications…",
            isEmpty: viewModel.hasFetchedData && viewModel.apps.isEmpty && viewModel.errorMessage == nil,
            emptyTitle: "No Access Applications",
            emptySystemImage: AppSymbol.access,
            emptyDescription: "Zero Trust Access secures self-hosted and SaaS applications with identity-driven policies.",
            emptyActionTitle: "Add Application",
            emptyAction: { showingAddSheet = true },
            isSearchEmpty: viewModel.hasFetchedData && !viewModel.apps.isEmpty && viewModel.filteredApps.isEmpty && !viewModel.searchText.isEmpty,
            searchQuery: viewModel.searchText,
            errorMessage: viewModel.apps.isEmpty ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchApps() } }
        )
        .keyboardDismissible()
        .expandableSearch(
            text: $viewModel.searchText,
            prompt: "Search Applications"
        )
        .navigationTitle("Access Applications")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingAddSheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Add Access Application")
            }
        }
        .sheet(isPresented: $showingAddSheet) {
            AddAccessAppSheetView(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog("Delete Application", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: appToDelete) { app in
            Button("Delete '\(app.name)'", role: .destructive) {
                Task {
                    if await viewModel.succeeded({ await viewModel.deleteApp(id: app.id) }) {
                        ToastManager.shared.showSuccess("Application Deleted")
                        HapticManager.notification(.success)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { app in
            Text("Are you sure you want to delete '\(app.name)'? Traffic to \(app.domain) will no longer be protected by Zero Trust.")
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchApps()
            }
        }
    }

    @ViewBuilder
    private func appRow(_ app: AccessApp) -> some View {
        IconListRow(
            title: Text(verbatim: app.name),
            subtitle: Text(verbatim: app.domain),
            systemImage: AppSymbol.access
        ) {
            if let type = app.type {
                Text(verbatim: AccessAppTypeLabel.text(for: type))
                    .capsuleBadge(.neutral)
            }
        }
    }
}

// MARK: - AddAccessAppSheetView (Inlined & Cohesive)

struct AddAccessAppSheetView: View {
    @ObservedObject var viewModel: AccessAppsViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: name),
            String(describing: domain),
            String(describing: sessionDuration)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var domain = ""
    @State private var sessionDuration = "24h"
    @State private var isCreating = false
    @State private var errorMessage: String?

    // Same options and labels as the editor, so create/edit cannot drift.
    private var durationOptions: [String] { AccessAppEditSheet.durations }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardGroup {
                    LabeledFormField(title: "App Name", text: $name, prompt: String(localized: "Jira Internal"), autocapitalization: .words)
                        .submitLabel(.next)
                    UnifiedCardDivider()
                    LabeledFormField(
                        title: "Domain", text: $domain,
                        prompt: "jira.example.com", keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.done)
                }

                UnifiedCardGroup {
                    DropdownMenuRow(
                        title: "Session Duration", icon: AppSymbol.clock,
                        selection: sessionDuration,
                        options: durationOptions.map {
                            FeatureOption(value: $0, title: AccessAppEditSheet.durationLabel($0))
                        }
                    ) { sessionDuration = $0 }
                        .unifiedCardRow()
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("New Access App")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isCreating)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        Task {
                            isCreating = true
                            errorMessage = nil
                            do {
                                try await viewModel.createApp(
                                    name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                                    domain: Self.normalizedDomain(domain),
                                    sessionDuration: sessionDuration
                                )
                                HapticManager.notification(.success)
                                ToastManager.shared.showSuccess("Access App Created")
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                                HapticManager.notification(.error)
                            }
                            isCreating = false
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || Self.normalizedDomain(domain).isEmpty || isCreating)
                }
            }
            .interactiveDismissDisabled(isCreating || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
        }
    }

    /// Accepts a pasted URL ("https://app.example.com/path") as the bare host
    /// the API expects, instead of failing creation on the scheme.
    static func normalizedDomain(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for scheme in ["https://", "http://"] where value.hasPrefix(scheme) {
            value = String(value.dropFirst(scheme.count))
        }
        return value.split(separator: "/").first.map(String.init) ?? ""
    }
}

// MARK: - Access application type label

/// Readable, localized name for an Access application `type` (the API sends raw values like `self_hosted`).
enum AccessAppTypeLabel {
    static func text(for type: String) -> String {
        switch type.lowercased() {
        case "self_hosted": return String(localized: "Self-hosted")
        case "saas": return "SaaS"
        case "ssh": return "SSH"
        case "vnc": return "VNC"
        case "app_launcher": return String(localized: "App Launcher")
        case "bookmark": return String(localized: "Bookmark")
        case "infrastructure": return String(localized: "Infrastructure")
        case "biso": return String(localized: "Browser Isolation")
        case "warp": return "WARP"
        default:
            return type.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}
