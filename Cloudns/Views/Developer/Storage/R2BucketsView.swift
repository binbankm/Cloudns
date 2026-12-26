import SwiftUI

// MARK: - R2BucketsView

// Apple HIG Compliant R2 Object Storage Explorer

struct R2BucketsView: View {
    let accountId: String
    @StateObject private var viewModel: R2ViewModel
    @State private var showingCreateSheet = false
    @State private var bucketToDelete: R2Bucket?
    @State private var showingDeleteAlert = false

    init(accountId: String) {
        self.accountId = accountId
        _viewModel = StateObject(wrappedValue: R2ViewModel(accountId: accountId))
    }

    var body: some View {
        List {
            FeatureHintSection(summary: "Zero egress fee S3-compatible storage")
            if !viewModel.filteredBuckets.isEmpty {
                Section(header: Text("R2 Buckets (\(viewModel.filteredBuckets.count))")) {
                    ForEach(viewModel.filteredBuckets) { bucket in
                        NavigationLink {
                            R2BucketDetailView(accountId: accountId, bucket: bucket)
                        } label: {
                            R2BucketRowView(bucket: bucket)
                        }
                        .contextMenu {
                            Button {
                                copyToClipboard(bucket.name, toast: "Bucket Name Copied")
                            } label: {
                                Label("Copy Bucket Name", systemImage: AppSymbol.copy)
                            }

                            Divider()

                            Button(role: .destructive) {
                                HapticManager.impact(.medium)
                                bucketToDelete = bucket
                                showingDeleteAlert = true
                            } label: {
                                Label("Delete Bucket", systemImage: AppSymbol.delete)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            ConfirmDeleteSwipeButton {
                                HapticManager.impact(.medium)
                                bucketToDelete = bucket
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
            loadingMessage: "Loading R2 Buckets…",
            isEmpty: viewModel.hasFetchedData && viewModel.buckets.isEmpty && viewModel.errorMessage == nil,
            emptyTitle: "No R2 Buckets",
            emptySystemImage: AppSymbol.r2,
            emptyDescription: "You haven't created any R2 storage buckets in this account yet.",
            emptyActionTitle: "Create Bucket",
            emptyAction: { showingCreateSheet = true },
            isSearchEmpty: viewModel.hasFetchedData && !viewModel.buckets.isEmpty && viewModel.filteredBuckets.isEmpty && !viewModel.searchText.isEmpty,
            searchQuery: viewModel.searchText,
            errorMessage: viewModel.buckets.isEmpty ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchBuckets() } }
        )
        .keyboardDismissible()
        .searchable(
            text: $viewModel.searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search R2 Buckets"
        )
        .navigationTitle("R2 Object Storage")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await viewModel.fetchBuckets() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingCreateSheet = true } label: { Image(systemName: AppSymbol.add) }
                    .accessibilityLabel("Create R2 Bucket")
                    .keyboardShortcut("n", modifiers: .command)
            }
        }
        .sheet(isPresented: $showingCreateSheet) {
            R2CreateBucketSheetView(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog("Delete Bucket", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: bucketToDelete) { bucket in
            Button("Delete '\(bucket.name)'", role: .destructive) {
                Task {
                    do {
                        try await viewModel.deleteBucket(bucketName: bucket.name)
                        ToastManager.shared.showSuccess("Bucket Deleted")
                        HapticManager.notification(.success)
                    } catch {
                        ToastManager.shared.showError("Failed to Delete Bucket")
                        HapticManager.notification(.error)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { bucket in
            Text("Are you sure you want to delete bucket '\(bucket.name)'? All objects will be permanently lost.")
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchBuckets()
            }
        }
    }
}

// MARK: - R2BucketRowView (Inlined & Cohesive)

struct R2BucketRowView: View {
    let bucket: R2Bucket

    var body: some View {
        IconListRow(
            title: Text(verbatim: bucket.name),
            subtitle: createdText,
            systemImage: AppSymbol.r2
        ) {
            if let loc = bucket.location {
                Text(verbatim: loc.uppercased())
                    .capsuleBadge(.neutral)
            }
        }
    }

    private var createdText: Text? {
        guard let created = bucket.creationDate, let date = DateFormatters.parseISO8601(created) else { return nil }
        return Text("Created \(date.displayFormatted(date: .abbreviated, time: .omitted))")
    }
}

// MARK: - R2CreateBucketSheetView (Inlined & Cohesive)

struct R2CreateBucketSheetView: View {
    @ObservedObject var viewModel: R2ViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var bucketName = ""
    @State private var locationHint = "auto"
    @State private var isCreating = false
    @State private var errorMessage: String?

    let locationHints = [
        ("Automatic (Recommended)", "auto"),
        ("Western North America", "wnam"),
        ("Eastern North America", "enam"),
        ("Western Europe", "weur"),
        ("Eastern Europe", "eeur"),
        ("Asia-Pacific", "apac"),
        ("Oceania", "oc")
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(
                        title: "Bucket Name", text: $bucketName,
                        prompt: "my-bucket", keyboard: .asciiCapable, isTechnical: true
                    )
                } footer: {
                    FeatureFooter(text: "Unique bucket name using lowercase letters, numbers, and hyphens.")
                }

                Section {
                    Picker(selection: $locationHint) {
                        ForEach(locationHints, id: \.1) { label, value in
                            Text(LocalizedStringKey(label)).tag(value)
                        }
                    } label: {
                        FeatureRowLabel(title: "Location Hint", icon: AppSymbol.location)
                    }
                    .selectableMenuValue()
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("New R2 Bucket")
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
                                try await viewModel.createBucket(
                                    name: bucketName.trimmingCharacters(in: .whitespaces),
                                    locationHint: locationHint == "auto" ? nil : locationHint
                                )
                                ToastManager.shared.showSuccess("Bucket Created")
                                HapticManager.notification(.success)
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                                HapticManager.notification(.error)
                            }
                            isCreating = false
                        }
                    }
                    .disabled(bucketName.trimmingCharacters(in: .whitespaces).isEmpty || isCreating)
                }
            }
            .interactiveDismissDisabled(isCreating)
        }
    }
}
