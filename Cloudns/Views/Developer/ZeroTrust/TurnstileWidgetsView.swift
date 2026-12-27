import SwiftUI

// MARK: - TurnstileWidgetsView

// Apple HIG Compliant Cloudflare Turnstile Smart Captcha Management

struct TurnstileWidgetsView: View {
    let accountId: String
    @StateObject private var viewModel: TurnstileViewModel
    @State private var showingCreateSheet = false
    @State private var widgetToDelete: TurnstileWidget?
    @State private var showingDeleteAlert = false

    init(accountId: String) {
        self.accountId = accountId
        _viewModel = StateObject(wrappedValue: TurnstileViewModel(accountId: accountId))
    }

    var body: some View {
        UnifiedCardPage(onRefresh: { await viewModel.fetchWidgets() }) {
            FeatureHintSection(summary: "Smart bot detection without puzzles")
            if !viewModel.widgets.isEmpty {
                UnifiedCardSection(title: "Active Widgets (\(viewModel.widgets.count))") {
                    UnifiedCardRows(items: viewModel.widgets) { widget in
                        NavigationLink(destination: TurnstileDetailView(widget: widget, viewModel: viewModel)) {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                TurnstileWidgetRowView(widget: widget)
                                RowChevron()
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                copyToClipboard(widget.sitekey, toast: "Sitekey Copied")
                            } label: {
                                Label("Copy Sitekey", systemImage: AppSymbol.copy)
                            }

                            Button {
                                copyToClipboard(widget.name, toast: "Widget Name Copied")
                            } label: {
                                Label("Copy Name", systemImage: AppSymbol.copy)
                            }

                            Divider()

                            Button(role: .destructive) {
                                HapticManager.impact(.medium)
                                widgetToDelete = widget
                                showingDeleteAlert = true
                            } label: {
                                Label("Delete Widget", systemImage: AppSymbol.delete)
                            }
                        }
                        .accessibilityAction(named: Text("Delete")) {
                            HapticManager.impact(.medium)
                            widgetToDelete = widget
                            showingDeleteAlert = true
                        }
                    }
                }
            }
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Turnstile Widgets…",
            isEmpty: viewModel.hasFetchedData && viewModel.widgets.isEmpty && viewModel.errorMessage == nil,
            emptyTitle: "No Turnstile Widgets",
            emptySystemImage: AppSymbol.turnstile,
            emptyDescription: "You haven't created any Turnstile captcha widgets in this account yet.",
            emptyActionTitle: "Add Widget",
            emptyAction: { showingCreateSheet = true },
            errorMessage: viewModel.widgets.isEmpty ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchWidgets() } }
        )
        .keyboardDismissible()
        .navigationTitle("Turnstile")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingCreateSheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Create Turnstile Widget")
            }
        }
        .sheet(isPresented: $showingCreateSheet) {
            CreateTurnstileWidgetSheetView(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog("Delete Turnstile Widget", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: widgetToDelete) { widget in
            Button("Delete '\(widget.name)'", role: .destructive) {
                Task {
                    do {
                        try await viewModel.deleteWidget(sitekey: widget.sitekey)
                        ToastManager.shared.showSuccess("Widget Deleted")
                        HapticManager.notification(.success)
                    } catch {
                        ToastManager.shared.showError(raw: error.localizedDescription)
                        HapticManager.notification(.error)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { widget in
            Text("Are you sure you want to delete widget '\(widget.name)' (\(widget.sitekey))? Any websites using this sitekey will fail human verification.")
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchWidgets()
            }
        }
    }
}

// MARK: - TurnstileWidgetRowView (Inlined & Cohesive)

struct TurnstileWidgetRowView: View {
    let widget: TurnstileWidget

    var body: some View {
        IconListRow(
            title: Text(verbatim: widget.name),
            subtitle: Text("Sitekey: \(widget.sitekey)"),
            systemImage: AppSymbol.turnstile
        ) {
            if let mode = widget.mode, !mode.isEmpty {
                APIValueLabel.text(mode).capsuleBadge(.neutral)
            }
        }
    }
}

// MARK: - CreateTurnstileWidgetSheetView (Inlined & Cohesive)

struct CreateTurnstileWidgetSheetView: View {
    @ObservedObject var viewModel: TurnstileViewModel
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
            String(describing: domainsText),
            String(describing: mode)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var domainsText = ""
    @State private var mode = "managed"
    @State private var isCreating = false
    @State private var errorMessage: String?

    let modes = ["managed", "non-interactive", "invisible"]

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(title: "Widget Name", text: $name, prompt: String(localized: "Login Page"))
                            .submitLabel(.next)
                        UnifiedCardDivider()
                        DeveloperStackedFormField(
                            title: "Allowed Domains", text: $domainsText,
                            prompt: "example.com, app.example.com", keyboard: .URL, isTechnical: true
                        )
                        .submitLabel(.done)
                    }
                } footer: {
                    FeatureFooter(text: "Comma or newline separated list of hostnames (e.g. example.com, app.example.com).")
                }

                UnifiedCardGroup {
                    DropdownMenuRow(
                        title: "Verification Mode", icon: AppSymbol.turnstile,
                        selection: mode,
                        options: modes.map { FeatureOption(value: $0, titleText: APIValueLabel.text($0)) }
                    ) { mode = $0 }
                        .unifiedCardRow()
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("New Turnstile Widget")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                        .disabled(isCreating)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        guard !isCreating else { return }
                        isCreating = true
                        errorMessage = nil
                        Task {
                            var seen = Set<String>()
                            let domains = domainsText.components(separatedBy: CharacterSet(charactersIn: ",\n "))
                                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                                .filter { !$0.isEmpty && seen.insert($0).inserted }

                            do {
                                _ = try await viewModel.createWidget(
                                    name: name.trimmingCharacters(in: .whitespaces),
                                    domains: domains,
                                    mode: mode
                                )
                                HapticManager.notification(.success)
                                ToastManager.shared.showSuccess("Turnstile Widget Created")
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                                HapticManager.notification(.error)
                            }
                            isCreating = false
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || domainsText.trimmingCharacters(in: .whitespaces).isEmpty || isCreating)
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
}
