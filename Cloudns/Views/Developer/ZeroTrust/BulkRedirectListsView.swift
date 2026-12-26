import Foundation
import SwiftUI

// MARK: - BulkRedirectListsView

// Apple HIG Compliant Cloudflare Account-Level Bulk Redirect Lists

struct BulkRedirectListsView: View {
    let accountId: String
    @StateObject private var viewModel: BulkRedirectsViewModel
    @State private var showingCreateSheet = false
    @State private var listToDelete: RedirectList?
    @State private var showingDeleteAlert = false

    init(accountId: String) {
        self.accountId = accountId
        _viewModel = StateObject(wrappedValue: BulkRedirectsViewModel(accountId: accountId))
    }

    var body: some View {
        List {
            FeatureHintSection(summary: "High-volume URL redirects at account level")
            if !viewModel.lists.isEmpty {
                rulesStatusSection
            }
            if !viewModel.filteredLists.isEmpty {
                Section("Redirect Lists (\(viewModel.lists.count))") {
                    ForEach(viewModel.filteredLists) { item in
                        NavigationLink(destination: RedirectListDetailView(accountId: accountId, list: item)) {
                            listRow(item)
                        }
                        .contextMenu {
                            Button {
                                copyToClipboard(item.name, toast: "List Name Copied")
                            } label: {
                                Label("Copy List Name", systemImage: AppSymbol.copy)
                            }

                            Button {
                                copyToClipboard(item.id, toast: "List ID Copied")
                            } label: {
                                Label("Copy List ID", systemImage: AppSymbol.copy)
                            }

                            ruleToggleButton(for: item)

                            Divider()

                            Button(role: .destructive) {
                                HapticManager.impact(.medium)
                                listToDelete = item
                                showingDeleteAlert = true
                            } label: {
                                Label("Delete List", systemImage: AppSymbol.delete)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            ConfirmDeleteSwipeButton {
                                HapticManager.impact(.medium)
                                listToDelete = item
                                showingDeleteAlert = true
                            }
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: false) {
                            ruleToggleButton(for: item)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Redirect Lists…",
            isEmpty: viewModel.hasFetchedData && viewModel.lists.isEmpty && viewModel.errorMessage == nil,
            emptyTitle: "No Bulk Redirect Lists",
            emptyDescription: "Bulk Redirects allow you to define thousands of URL redirects at the account level.",
            emptyActionTitle: "Create List",
            emptyAction: { showingCreateSheet = true },
            isSearchEmpty: viewModel.hasFetchedData && !viewModel.lists.isEmpty && viewModel.filteredLists.isEmpty && !viewModel.searchText.isEmpty,
            searchQuery: viewModel.searchText,
            errorMessage: viewModel.lists.isEmpty ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchLists() } }
        )
        .scrollDismissesKeyboard(.interactively)
        .searchable(
            text: $viewModel.searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search Lists"
        )
        .navigationTitle("Redirect Lists")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingCreateSheet = true
                } label: {
                    Image(systemName: AppSymbol.add)
                }
                .accessibilityLabel("Create List")
            }
        }
        .sheet(isPresented: $showingCreateSheet) {
            CreateBulkRedirectListSheetView(viewModel: viewModel)
        }
        .confirmationDialog("Delete List", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: listToDelete) { item in
            Button("Delete '\(item.name)'", role: .destructive) {
                Task {
                    if await viewModel.succeeded({ await viewModel.deleteList(id: item.id) }) {
                        ToastManager.shared.showSuccess("Redirect List Deleted")
                        HapticManager.notification(.success)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { item in
            Text("Are you sure you want to delete redirect list '\(item.name)'?")
        }
        .refreshable {
            await viewModel.fetchLists()
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchLists()
            }
        }
    }

    /// Explains whether lists are actually applied: a list does nothing until a Bulk Redirect rule enables it.
    @ViewBuilder
    private var rulesStatusSection: some View {
        if let error = viewModel.rulesErrorMessage {
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Couldn't load Bulk Redirect rules")
                            .font(.subheadline.weight(.medium))
                        Text(verbatim: error)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: AppSymbol.warning)
                        .foregroundStyle(StatusTone.warning.textColor)
                }
                Button("Try Again") {
                    Task { await viewModel.fetchRules() }
                }
            }
        } else if viewModel.inactiveListCount > 0 {
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(viewModel.inactiveListCount) lists are not in effect")
                            .font(.subheadline.weight(.medium))
                        Text("A redirect list only takes effect after a Bulk Redirect rule enables it. Touch and hold a list to enable it.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: AppSymbol.warning)
                        .foregroundStyle(StatusTone.warning.textColor)
                }
            }
        }
    }

    @ViewBuilder
    private func ruleToggleButton(for item: RedirectList) -> some View {
        switch viewModel.status(for: item) {
        case .active:
            Button {
                Task {
                    if await viewModel.disable(item) {
                        HapticManager.notification(.success)
                        ToastManager.shared.showSuccess("Redirect Rule Disabled")
                    }
                }
            } label: {
                Label("Disable Redirects", systemImage: AppSymbol.pause)
            }
            .tint(StatusTone.inactive.color)
        case .disabled, .notEnabled:
            Button {
                Task {
                    if await viewModel.enable(item) {
                        HapticManager.notification(.success)
                        ToastManager.shared.showSuccess("Redirect Rule Enabled")
                    }
                }
            } label: {
                Label("Enable Redirects", systemImage: AppSymbol.resume)
            }
            .tint(StatusTone.success.color)
        case .none:
            EmptyView()
        }
    }

    @ViewBuilder
    private func statusBadge(for item: RedirectList) -> some View {
        if viewModel.busyListNames.contains(item.name) {
            ProgressView()
                .controlSize(.small)
        } else {
            switch viewModel.status(for: item) {
            case .active:
                Text("Active").capsuleBadge(.success)
            case .disabled:
                Text("Rule Disabled").capsuleBadge(.neutral)
            case .notEnabled:
                Text("Not Enabled").capsuleBadge(.warning)
            case .none:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private func listRow(_ item: RedirectList) -> some View {
        IconListRow(
            title: Text(verbatim: item.name),
            subtitle: listSubtitle(item),
            systemImage: AppIcon.bulkRedirects.symbol
        ) {
            statusBadge(for: item)
        }
    }

    private func listSubtitle(_ item: RedirectList) -> Text? {
        var parts: [Text] = []
        if let desc = item.description, !desc.isEmpty {
            parts.append(Text(verbatim: desc))
        }
        if let count = item.count {
            parts.append(Text("\(count) items"))
        }
        guard let first = parts.first else { return nil }
        return parts.dropFirst().reduce(first) { $0 + Text(verbatim: " · ") + $1 }
    }
}

// MARK: - CreateBulkRedirectListSheetView (Inlined & Cohesive)

struct CreateBulkRedirectListSheetView: View {
    @ObservedObject var viewModel: BulkRedirectsViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var description = ""
    @State private var isCreating = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(
                        title: "List Name", text: $name,
                        prompt: "legacy_domains", keyboard: .asciiCapable, isTechnical: true
                    )
                    .submitLabel(.next)

                    LabeledFormField(title: "Description (Optional)", text: $description)
                        .submitLabel(.done)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("New Redirect List")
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
                            let success = await viewModel.createList(
                                name: name.trimmingCharacters(in: .whitespaces),
                                description: description.isEmpty ? nil : description
                            )
                            if success {
                                HapticManager.notification(.success)
                                ToastManager.shared.showSuccess("Redirect List Created")
                                dismiss()
                            } else {
                                HapticManager.notification(.error)
                            }
                            isCreating = false
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || isCreating)
                }
            }
            .interactiveDismissDisabled(isCreating)
        }
    }
}
