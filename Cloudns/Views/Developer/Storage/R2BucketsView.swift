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
        UnifiedCardPage(onRefresh: { await viewModel.fetchBuckets() }) {
            FeatureHintSection(summary: "Zero egress fee S3-compatible storage")
            if !viewModel.buckets.isEmpty {
                UnifiedCardSection(title: "R2 Buckets (\(viewModel.buckets.count))") {
                    UnifiedCardRows(items: viewModel.buckets) { bucket in
                        NavigationLink {
                            R2BucketDetailView(accountId: accountId, bucket: bucket)
                        } label: {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                R2BucketRowView(bucket: bucket)
                                RowChevron()
                            }
                            .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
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
                        .accessibilityAction(named: Text("Delete")) {
                            HapticManager.impact(.medium)
                            bucketToDelete = bucket
                            showingDeleteAlert = true
                        }
                    }
                }
            }
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading R2 Buckets…",
            isEmpty: viewModel.hasFetchedData && viewModel.buckets.isEmpty && viewModel.errorMessage == nil,
            emptyTitle: "No R2 Buckets",
            emptySystemImage: AppSymbol.r2,
            emptyDescription: "You haven't created any R2 storage buckets in this account yet.",
            emptyActionTitle: "Create Bucket",
            emptyAction: { showingCreateSheet = true },
            errorMessage: viewModel.buckets.isEmpty ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchBuckets() } }
        )
        .keyboardDismissible()
        .navigationTitle("R2 Object Storage")
        .navigationBarTitleDisplayMode(.inline)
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
                .sheetPageBackground()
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

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { [String(describing: bucketName), String(describing: locationHint)].joined(separator: "\u{1}") }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var locationHint = "auto"
    @State private var isCreating = false

    private var trimmedName: String {
        bucketName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Bucket names: 3-63 chars, lowercase letters, numbers and hyphens.
    private var isValidName: Bool {
        (3 ... 63).contains(trimmedName.count)
            && trimmedName.range(of: "^[a-z0-9]([a-z0-9-]*[a-z0-9])?$", options: .regularExpression) != nil
    }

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
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Bucket Name", text: $bucketName,
                            prompt: "my-bucket", keyboard: .asciiCapable, isTechnical: true
                        )
                    }
                } footer: {
                    if !trimmedName.isEmpty && !isValidName {
                        Text("Unique bucket name using lowercase letters, numbers, and hyphens.")
                            .font(DesignTokens.Typography.footnote)
                            .foregroundStyle(StatusTone.warning.textColor)
                    } else {
                        FeatureFooter(text: "Unique bucket name using lowercase letters, numbers, and hyphens.")
                    }
                }

                UnifiedCardGroup {
                    DropdownMenuRow(
                        title: "Location Hint", icon: AppSymbol.location,
                        selection: locationHint,
                        options: locationHints.map { FeatureOption(value: $0.1, title: LocalizedStringKey($0.0)) }
                    ) { locationHint = $0 }
                        .unifiedCardRow()
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("New R2 Bucket")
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
                            do {
                                try await viewModel.createBucket(
                                    name: trimmedName,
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
                    .disabled(!isValidName || isCreating)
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
