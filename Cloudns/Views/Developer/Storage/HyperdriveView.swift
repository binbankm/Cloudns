import Foundation
import SwiftUI

// MARK: - HyperdriveView

// Apple HIG Compliant Cloudflare Hyperdrive Regional Database Accelerators

struct HyperdriveView: View {
    let accountId: String
    @StateObject private var viewModel: HyperdriveViewModel
    @State private var showingCreateSheet = false
    @State private var configToDelete: HyperdriveConfig?
    @State private var showingDeleteAlert = false

    init(accountId: String) {
        self.accountId = accountId
        _viewModel = StateObject(wrappedValue: HyperdriveViewModel(accountId: accountId))
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchConfigs() }) {
            if !viewModel.configs.isEmpty {
                UnifiedCardSection(title: "Database Accelerators (\(viewModel.configs.count))") {
                    UnifiedCardRows(items: viewModel.configs) { config in
                        NavigationLink(destination: HyperdriveDetailView(accountId: accountId, config: config, viewModel: viewModel)) {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                configRow(config)
                                RowChevron()
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                copyToClipboard(config.name, toast: "Config Name Copied")
                            } label: {
                                Label("Copy Name", systemImage: AppSymbol.copy)
                            }

                            Button {
                                copyToClipboard(config.id, toast: "Config ID Copied")
                            } label: {
                                Label("Copy Config ID", systemImage: AppSymbol.copy)
                            }

                            Divider()

                            Button(role: .destructive) {
                                HapticManager.impact(.medium)
                                configToDelete = config
                                showingDeleteAlert = true
                            } label: {
                                Label("Delete Accelerator", systemImage: AppSymbol.delete)
                            }
                        }
                        .accessibilityAction(named: Text("Delete")) {
                            HapticManager.impact(.medium)
                            configToDelete = config
                            showingDeleteAlert = true
                        }
                    }
                }
            }
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Hyperdrive Configs…",
            isEmpty: viewModel.hasFetchedData && viewModel.configs.isEmpty && viewModel.errorMessage == nil,
            emptyTitle: "No Hyperdrive Configs",
            emptySystemImage: AppSymbol.hyperdrive,
            emptyDescription: "Hyperdrive accelerates database queries from Workers to existing regional databases.",
            emptyActionTitle: "Create Config",
            emptyAction: { showingCreateSheet = true },
            errorMessage: viewModel.configs.isEmpty ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchConfigs() } }
        )
        .navigationTitle("Hyperdrive")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingCreateSheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Create Accelerator")
            }
        }
        .sheet(isPresented: $showingCreateSheet) {
            CreateHyperdriveSheetView(viewModel: viewModel)
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog("Delete Hyperdrive", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: configToDelete) { cfg in
            Button("Delete '\(cfg.name)'", role: .destructive) {
                Task {
                    if await viewModel.succeeded({ await viewModel.deleteConfig(id: cfg.id) }) {
                        ToastManager.shared.showSuccess("Hyperdrive Accelerator Deleted")
                        HapticManager.notification(.success)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { cfg in
            Text("Are you sure you want to delete '\(cfg.name)'? Worker bindings connected to this accelerator will stop functioning.")
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchConfigs()
            }
        }
    }

    @ViewBuilder
    private func configRow(_ config: HyperdriveConfig) -> some View {
        IconListRow(
            title: Text(verbatim: config.name),
            subtitle: originText(config),
            systemImage: AppSymbol.hyperdrive
        ) {
            EmptyView()
        }
    }

    private func originText(_ config: HyperdriveConfig) -> Text? {
        guard let origin = config.origin, let host = origin.host else { return nil }
        // Only show what the API returned; never guess scheme or port.
        var text = origin.scheme.map { "\($0)://" } ?? ""
        text += host
        if let port = origin.port { text += ":\(port)" }
        if let database = origin.database, !database.isEmpty { text += "/\(database)" }
        return Text(verbatim: text)
    }
}

// MARK: - CreateHyperdriveSheetView (Inlined & Cohesive)

struct CreateHyperdriveSheetView: View {
    @ObservedObject var viewModel: HyperdriveViewModel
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
            String(describing: host),
            String(describing: port),
            String(describing: database),
            String(describing: user),
            String(describing: password),
            String(describing: scheme)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var host = ""
    @State private var port = "5432"
    @State private var database = ""
    @State private var user = ""
    @State private var password = ""
    @State private var scheme = "postgres"
    @State private var isSaving = false
    @State private var errorMessage: String?

    private var canSave: Bool {
        let required = [name, host, database, user, password]
        let portValue = Int(port.trimmingCharacters(in: .whitespaces))
        return !isSaving
            && required.allSatisfy { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            && portValue.map { (1 ... 65535).contains($0) } == true
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardGroup {
                    LabeledFormField(
                        title: "Configuration Name", text: $name,
                        prompt: "my-postgres-hyperdrive", isTechnical: true
                    )
                }

                UnifiedCardSection(title: "Origin Database") {
                    UnifiedCardGroup {
                        DropdownMenuRow(
                            title: "Scheme", icon: AppSymbol.database,
                            selection: scheme,
                            options: [
                                FeatureOption(value: "postgres", verbatim: "PostgreSQL"),
                                FeatureOption(value: "mysql", verbatim: "MySQL")
                            ]
                        ) { scheme = $0 }
                            .unifiedCardRow()
                        UnifiedCardDivider()
                            .onChange(of: scheme) { newScheme in
                                // Follow the scheme's default port only while untouched.
                                if port == "5432" || port == "3306" {
                                    port = newScheme == "mysql" ? "3306" : "5432"
                                }
                            }
                        LabeledFormField(
                            title: "Host", text: $host,
                            prompt: "db.example.com", keyboard: .URL, isTechnical: true
                        )
                        UnifiedCardDivider()
                        LabeledFormField(
                            title: "Port", text: $port,
                            prompt: "5432", keyboard: .numberPad, isTechnical: true
                        )
                        UnifiedCardDivider()
                        LabeledFormField(title: "Database Name", text: $database, isTechnical: true)
                        UnifiedCardDivider()
                        LabeledFormField(title: "User", text: $user, isTechnical: true)
                        UnifiedCardDivider()
                        LabeledFormField(title: "Password", text: $password, isTechnical: true, isSecure: true)
                    }
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("New Hyperdrive")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }.disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        Task {
                            isSaving = true
                            errorMessage = nil
                            let input = HyperdriveOriginInput(
                                host: host.trimmingCharacters(in: .whitespaces),
                                port: Int(port.trimmingCharacters(in: .whitespaces)) ?? 5432,
                                database: database.trimmingCharacters(in: .whitespaces),
                                user: user.trimmingCharacters(in: .whitespaces),
                                password: password,
                                scheme: scheme
                            )
                            let payload = HyperdriveCreate(name: name.trimmingCharacters(in: .whitespaces), origin: input)
                            let ok = await viewModel.createConfig(payload: payload)
                            if ok {
                                ToastManager.shared.showSuccess("Hyperdrive Created")
                                HapticManager.notification(.success)
                                dismiss()
                            } else {
                                errorMessage = viewModel.errorMessage
                                    ?? String(localized: "Failed to Create Hyperdrive")
                                HapticManager.notification(.error)
                            }
                            isSaving = false
                        }
                    }
                    .disabled(!canSave)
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
}
