import SwiftUI
import UniformTypeIdentifiers

// MARK: - R2BucketDetailView

// Apple HIG Compliant Cloudflare R2 Object Storage Bucket Explorer

struct R2BucketDetailView: View {
    let accountId: String
    let bucket: R2Bucket
    @StateObject private var viewModel: R2BucketDetailViewModel
    @State private var showingUploadSheet = false
    @State private var selectedObject: R2Object?
    @State private var objectToDelete: R2Object?
    @State private var showingDeleteConfirm = false

    init(accountId: String, bucket: R2Bucket) {
        self.accountId = accountId
        self.bucket = bucket
        _viewModel = StateObject(wrappedValue: R2BucketDetailViewModel(accountId: accountId, bucket: bucket))
    }

    var body: some View {
        List {
            Section {
                ResourceHeaderCard(
                    systemImage: AppSymbol.r2,
                    title: bucket.name
                )
                .cardListRow()
            }

            if bucket.creationDate != nil || bucket.location != nil {
                Section("Bucket Information") {
                    if let created = bucket.creationDate,
                       let date = DateFormatters.parseISO8601(created) {
                        LabeledValueRow(
                            title: "Created",
                            value: date.displayFormatted(date: .abbreviated, time: .omitted)
                        )
                    }

                    if let loc = bucket.location {
                        LabeledValueRow(title: "Location", value: loc.uppercased(), isTechnical: true)
                    }
                }
            }

            // Inline empty state: the full-screen version covered the header
            // card and bucket information above.
            if viewModel.hasFetchedData && viewModel.objects.isEmpty && viewModel.errorMessage == nil {
                Section {
                    InlineEmptyRow("This R2 bucket is currently empty. Upload objects to get started.")
                    FeatureButtonRow(title: "Upload Object", icon: AppSymbol.upload, trailing: { RowChevron() }) {
                        showingUploadSheet = true
                    }
                } header: {
                    Text("No Objects in Bucket")
                }
            }

            if !viewModel.filteredObjects.isEmpty {
                Section("Objects (\(viewModel.filteredObjects.count))") {
                    ForEach(viewModel.filteredObjects) { obj in
                        Button {
                            selectedObject = obj
                        } label: {
                            R2ObjectRowView(object: obj)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                copyToClipboard(obj.key, toast: "Object Key Copied")
                            } label: {
                                Label("Copy Key", systemImage: AppSymbol.copy)
                            }

                            Divider()

                            Button(role: .destructive) {
                                HapticManager.impact(.medium)
                                objectToDelete = obj
                                showingDeleteConfirm = true
                            } label: {
                                Label("Delete Object", systemImage: AppSymbol.delete)
                            }
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                            ConfirmDeleteSwipeButton {
                                HapticManager.impact(.medium)
                                objectToDelete = obj
                                showingDeleteConfirm = true
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Objects…",
            isSearchEmpty: viewModel.hasFetchedData && !viewModel.objects.isEmpty && viewModel.filteredObjects.isEmpty && !viewModel.searchText.isEmpty,
            searchQuery: viewModel.searchText,
            errorMessage: viewModel.objects.isEmpty ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchObjects() } }
        )
        .keyboardDismissible()
        .searchable(
            text: $viewModel.searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: "Search Objects in Bucket"
        )
        .navigationTitle(bucket.name)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await viewModel.fetchObjects()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 8) {
                    NavigationLink(destination: R2BucketSettingsView(accountId: accountId, bucketName: bucket.name)) {
                        Image(systemName: AppSymbol.settings)
                    }
                    .accessibilityLabel("Bucket Settings")

                    Button {
                        showingUploadSheet = true
                    } label: {
                        Image(systemName: AppSymbol.add)
                    }
                    .accessibilityLabel("Upload Object")
                }
            }
        }
        .sheet(isPresented: $showingUploadSheet) {
            R2UploadObjectSheetView(viewModel: viewModel)
        }
        .sheet(item: $selectedObject) { obj in
            R2ObjectDetailSheetView(viewModel: viewModel, object: obj)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog("Delete Object", isPresented: $showingDeleteConfirm, titleVisibility: .visible, presenting: objectToDelete) { obj in
            Button("Delete '\(obj.key)'", role: .destructive) {
                Task {
                    do {
                        try await viewModel.deleteObject(key: obj.key)
                        ToastManager.shared.showSuccess("Object Deleted")
                        HapticManager.notification(.success)
                    } catch {
                        ToastManager.shared.showError("Failed to Delete Object")
                        HapticManager.notification(.error)
                    }
                    objectToDelete = nil
                }
            }
            Button("Cancel", role: .cancel) {
                objectToDelete = nil
            }
        } message: { obj in
            Text("Are you sure you want to delete object '\(obj.key)'? This cannot be undone.")
        }
        .task {
            if !viewModel.hasFetchedData {
                await viewModel.fetchObjects()
            }
        }
    }
}

// MARK: - R2ObjectRowView (Inlined & Cohesive)

struct R2ObjectRowView: View {
    let object: R2Object

    private var fileIcon: String {
        let ext = (object.key as NSString).pathExtension.lowercased()
        switch ext {
        case "jpg", "jpeg", "png", "webp", "gif", "svg": return AppSymbol.photo
        case "mp4", "mov", "webm": return AppSymbol.film
        case "mp3", "wav", "aac": return AppSymbol.waveform
        case "json", "js", "ts", "html", "css", "py": return AppSymbol.code
        case "zip", "tar", "gz": return AppSymbol.bundle
        case "pdf": return AppSymbol.fileTextFill
        default: return AppSymbol.file
        }
    }

    var body: some View {
        IconListRow(
            title: Text(verbatim: object.key),
            subtitle: subtitle,
            systemImage: fileIcon
        )
    }

    private var subtitle: Text {
        let size = ByteCountFormatter.string(fromByteCount: Int64(object.size), countStyle: .file)
        guard let uploaded = object.uploaded, let date = DateFormatters.parseISO8601(uploaded) else {
            return Text(verbatim: size)
        }
        return Text(verbatim: "\(size) · \(date.displayFormatted(date: .abbreviated, time: .omitted))")
    }
}

// MARK: - R2UploadObjectSheetView (Inlined & Cohesive)

struct R2UploadObjectSheetView: View {
    @ObservedObject var viewModel: R2BucketDetailViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var objectKey = ""
    @State private var textContent = ""
    @State private var contentType = "text/plain"
    @State private var isUploading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(
                        title: "Object Key", text: $objectKey,
                        prompt: "my-file.txt", keyboard: .asciiCapable, isTechnical: true
                    )
                    LabeledFormField(
                        title: "Content Type", text: $contentType,
                        prompt: "text/plain", keyboard: .asciiCapable, isTechnical: true
                    )
                } footer: {
                    FeatureFooter(text: "Path/filename in the bucket (e.g. assets/config.json).")
                }

                Section("Text Content") {
                    TextEditor(text: $textContent)
                        .font(.caption.monospaced())
                        .frame(minHeight: 140)
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("Upload Object")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Upload") {
                        Task {
                            isUploading = true
                            errorMessage = nil
                            do {
                                let data = textContent.data(using: .utf8) ?? Data()
                                try await viewModel.uploadObject(
                                    key: objectKey.trimmingCharacters(in: .whitespaces),
                                    data: data,
                                    contentType: contentType
                                )
                                ToastManager.shared.showSuccess("Object Uploaded")
                                HapticManager.notification(.success)
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                                HapticManager.notification(.error)
                            }
                            isUploading = false
                        }
                    }
                    .disabled(objectKey.trimmingCharacters(in: .whitespaces).isEmpty || isUploading)
                }
            }
            .interactiveDismissDisabled(isUploading)
        }
    }
}

// MARK: - R2ObjectDetailSheetView (Inlined & Cohesive)

struct R2ObjectDetailSheetView: View {
    @ObservedObject var viewModel: R2BucketDetailViewModel
    let object: R2Object
    @Environment(\.dismiss) private var dismiss
    @State private var showingDeleteConfirm = false
    @State private var isDeleting = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ResourceHeaderCard(
                        systemImage: AppSymbol.file,
                        title: object.key,
                        badges: object.storageClass.flatMap { $0.isEmpty ? nil : $0 }.map {
                            [HeaderBadge(verbatim: $0, style: .neutral)]
                        } ?? [HeaderBadge("Unknown", style: .neutral)]
                    )
                    .cardListRow()
                }

                Section("Object Details") {
                    LabeledValueRow(
                        title: "Size",
                        value: ByteCountFormatter.string(
                            fromByteCount: Int64(object.size), countStyle: .file
                        ),
                        isTechnical: true
                    )
                    if let etag = object.etag {
                        LabeledValueRow(title: "ETag", value: etag, isTechnical: true)
                    }
                    if let uploaded = object.uploaded,
                       let date = DateFormatters.parseISO8601(uploaded) {
                        LabeledValueRow(
                            title: "Uploaded",
                            value: date.displayFormatted(date: .abbreviated, time: .standard)
                        )
                    }
                }

                Section {
                    FeatureDestructiveRow(title: "Delete Object", icon: AppSymbol.delete) {
                        showingDeleteConfirm = true
                    }
                    .disabled(isDeleting)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Object Info")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Delete Object", isPresented: $showingDeleteConfirm, titleVisibility: .visible) {
                Button("Delete '\(object.key)'", role: .destructive) {
                    Task {
                        isDeleting = true
                        do {
                            try await viewModel.deleteObject(key: object.key)
                            ToastManager.shared.showSuccess("Object Deleted")
                            HapticManager.notification(.success)
                            dismiss()
                        } catch {
                            ToastManager.shared.showError("Failed to Delete Object")
                            HapticManager.notification(.error)
                        }
                        isDeleting = false
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Are you sure you want to delete object '\(object.key)'? This cannot be undone.")
            }
        }
    }
}
