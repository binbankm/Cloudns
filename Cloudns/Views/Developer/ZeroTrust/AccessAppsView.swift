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
        List {
            FeatureHintSection(summary: "Zero Trust identity & security policies")
            if !viewModel.filteredApps.isEmpty {
                Section("Protected Applications (\(viewModel.filteredApps.count))") {
                    ForEach(viewModel.filteredApps) { app in
                        NavigationLink(destination: AccessAppDetailView(accountId: accountId, app: app)) {
                            appRow(app)
                        }
                        .contentShape(Rectangle())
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
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            ConfirmDeleteSwipeButton {
                                HapticManager.impact(.medium)
                                appToDelete = app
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
        .searchable(
            text: $viewModel.searchText,
            placement: .navigationBarDrawer(displayMode: .always),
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
        .refreshable {
            await viewModel.fetchApps()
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
    @State private var domain = ""
    @State private var sessionDuration = "24h"
    @State private var isCreating = false
    @State private var errorMessage: String?

    let durationOptions = [
        ("15 Minutes", "15m"),
        ("1 Hour", "1h"),
        ("24 Hours", "24h"),
        ("7 Days", "168h"),
        ("1 Month", "720h")
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(title: "App Name", text: $name, prompt: "Jira Internal", autocapitalization: .words)
                        .submitLabel(.next)

                    LabeledFormField(
                        title: "Domain", text: $domain,
                        prompt: "jira.example.com", keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.done)
                }

                Section {
                    Picker(selection: $sessionDuration) {
                        ForEach(durationOptions, id: \.1) { label, value in
                            Text(LocalizedStringKey(label)).tag(value)
                        }
                    } label: {
                        FeatureRowLabel(title: "Session Duration", icon: AppSymbol.clock)
                    }
                    .selectableMenuValue()
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("New Access App")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        Task {
                            isCreating = true
                            errorMessage = nil
                            do {
                                try await viewModel.createApp(
                                    name: name.trimmingCharacters(in: .whitespaces),
                                    domain: domain.trimmingCharacters(in: .whitespaces),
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
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || domain.trimmingCharacters(in: .whitespaces).isEmpty || isCreating)
                }
            }
            .interactiveDismissDisabled(isCreating)
        }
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
