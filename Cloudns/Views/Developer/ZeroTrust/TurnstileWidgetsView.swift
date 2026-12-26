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
        List {
            FeatureHintSection(summary: "Smart bot detection without puzzles")
            if !viewModel.widgets.isEmpty {
                Section("Active Widgets (\(viewModel.widgets.count))") {
                    ForEach(viewModel.widgets) { widget in
                        NavigationLink(destination: TurnstileDetailView(widget: widget, viewModel: viewModel)) {
                            TurnstileWidgetRowView(widget: widget)
                        }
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
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            ConfirmDeleteSwipeButton {
                                HapticManager.impact(.medium)
                                widgetToDelete = widget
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
        }
        .confirmationDialog("Delete Turnstile Widget", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: widgetToDelete) { widget in
            Button("Delete '\(widget.name)'", role: .destructive) {
                Task {
                    do {
                        try await viewModel.deleteWidget(sitekey: widget.sitekey)
                        ToastManager.shared.showSuccess("Widget Deleted")
                        HapticManager.notification(.success)
                    } catch {
                        HapticManager.notification(.error)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { widget in
            Text("Are you sure you want to delete widget '\(widget.name)' (\(widget.sitekey))? Any websites using this sitekey will fail human verification.")
        }
        .refreshable {
            await viewModel.fetchWidgets()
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
            } else {
                Text("Unknown").capsuleBadge(.neutral)
            }
        }
    }
}

// MARK: - CreateTurnstileWidgetSheetView (Inlined & Cohesive)

struct CreateTurnstileWidgetSheetView: View {
    @ObservedObject var viewModel: TurnstileViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var domainsText = ""
    @State private var mode = "managed"
    @State private var isCreating = false
    @State private var errorMessage: String?

    let modes = ["managed", "non-interactive", "invisible"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(title: "Widget Name", text: $name, prompt: "Login Page")
                        .submitLabel(.next)
                    LabeledFormField(
                        title: "Allowed Domains", text: $domainsText,
                        prompt: "example.com, app.example.com", keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.done)
                } footer: {
                    FeatureFooter(text: "Comma or newline separated list of hostnames (e.g. example.com, app.example.com).")
                }

                Section {
                    Picker(selection: $mode) {
                        ForEach(modes, id: \.self) { modeName in
                            Text(LocalizedStringKey(modeName.capitalized)).tag(modeName)
                        }
                    } label: {
                        FeatureRowLabel(title: "Verification Mode", icon: AppSymbol.turnstile)
                    }
                    .selectableMenuValue()
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("New Turnstile Widget")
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
                            let domains = domainsText.components(separatedBy: CharacterSet(charactersIn: ",\n "))
                                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                                .filter { !$0.isEmpty }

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
            .interactiveDismissDisabled(isCreating)
        }
    }
}
