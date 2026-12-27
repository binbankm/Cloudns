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
        UnifiedCardPage(onRefresh: { await viewModel.fetchObjects() }) {
            // No header card: it only repeated the navigation title, with
            // no badge, subtitle or action of its own.
            if bucket.creationDate != nil || bucket.location != nil {
                UnifiedCardSection(title: "Bucket Information") {
                    UnifiedCardGroup {
                        if let created = bucket.creationDate,
                           let date = DateFormatters.parseISO8601(created) {
                            LabeledValueRow(
                                title: "Created",
                                value: date.displayFormatted(date: .abbreviated, time: .omitted)
                            )
                            if bucket.location != nil {
                                UnifiedCardDivider()
                            }
                        }

                        if let loc = bucket.location {
                            LabeledValueRow(title: "Location", value: loc.uppercased(), isTechnical: true)
                        }
                    }
                }
            }

            // Inline empty state: the full-screen version covered the header
            // card and bucket information above.
            if viewModel.hasFetchedData && viewModel.objects.isEmpty && viewModel.errorMessage == nil {
                UnifiedCardSection(title: "No Objects in Bucket") {
                    UnifiedCardGroup {
                        InlineEmptyRow("This R2 bucket is currently empty. Upload objects to get started.")
                            .unifiedCardRow()
                        UnifiedCardDivider()
                        FeatureButtonRow(title: "Upload Object", icon: AppSymbol.upload, trailing: { RowChevron() }) {
                            showingUploadSheet = true
                        }
                    }
                }
            }

            if !viewModel.filteredObjects.isEmpty {
                UnifiedCardSection(title: "Objects (\(viewModel.filteredObjects.count))") {
                    UnifiedCardRows(items: viewModel.filteredObjects) { obj in
                        Button {
                            selectedObject = obj
                        } label: {
                            HStack(spacing: DesignTokens.Spacing.md) {
                                R2ObjectRowView(object: obj)
                                RowChevron()
                            }
                            .unifiedCardRow()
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
                        .accessibilityAction(named: Text("Delete")) {
                            HapticManager.impact(.medium)
                            objectToDelete = obj
                            showingDeleteConfirm = true
                        }
                    }
                }
            }
        }
        .listState(
            isLoading: !viewModel.hasFetchedData && viewModel.isLoading,
            loadingMessage: "Loading Objects…",
            isSearchEmpty: viewModel.hasFetchedData && !viewModel.objects.isEmpty && viewModel.filteredObjects.isEmpty && !viewModel.searchText.isEmpty,
            searchQuery: viewModel.searchText,
            errorMessage: viewModel.objects.isEmpty ? viewModel.errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await viewModel.fetchObjects() } }
        )
        .keyboardDismissible()
        .expandableSearch(
            text: $viewModel.searchText,
            prompt: "Search Objects in Bucket"
        )
        .navigationTitle(bucket.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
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
        .sheet(isPresented: $showingUploadSheet) {
            R2UploadObjectSheetView(viewModel: viewModel)
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $selectedObject) { obj in
            R2ObjectDetailSheetView(viewModel: viewModel, object: obj)
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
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

    var fileIcon: String {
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

    private enum Mode: String, CaseIterable {
        case file
        case text
    }

    @State private var mode: Mode = .file

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: mode),
            String(describing: objectKey),
            String(describing: textContent),
            String(describing: contentType),
            String(describing: selectedFile),
            String(describing: selectedFileSize)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var objectKey = ""
    @State private var textContent = ""
    @State private var contentType = "application/octet-stream"
    @State private var selectedFile: URL?
    @State private var selectedFileSize: Int64?
    @State private var showingFileImporter = false
    @State private var isUploading = false
    @State private var errorMessage: String?

    private var trimmedKey: String {
        objectKey.trimmingCharacters(in: .whitespaces)
    }

    private var keyAlreadyExists: Bool {
        !trimmedKey.isEmpty && viewModel.objects.contains { $0.key == trimmedKey }
    }

    private var canUpload: Bool {
        guard !trimmedKey.isEmpty, !isUploading else { return false }
        switch mode {
        case .text:
            return !textContent.isEmpty
        case .file:
            // The API path caps uploads at 300 MB (see the footer); fail here, not mid-upload.
            return selectedFile != nil && (selectedFileSize ?? 0) <= 300 * 1024 * 1024
        }
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardGroup {
                    Picker("Upload Object", selection: $mode) {
                        Text("File").tag(Mode.file)
                        Text("Text").tag(Mode.text)
                    }
                    .pickerStyle(.segmented)
                    .padding(DesignTokens.Spacing.cardPadding)
                    .onChange(of: mode) { newMode in
                        // Keep the type honest for whichever body is sent, both ways.
                        if newMode == .text, contentType == "application/octet-stream" {
                            contentType = "text/plain"
                        } else if newMode == .file, contentType == "text/plain", selectedFile == nil {
                            contentType = "application/octet-stream"
                        }
                    }
                }

                if mode == .file {
                    UnifiedCardSection {
                        UnifiedCardGroup {
                            if let selectedFile {
                                LabeledValueRow(
                                    title: "Selected File", value: selectedFile.lastPathComponent, isTechnical: true)
                                if let selectedFileSize {
                                    UnifiedCardDivider()
                                    LabeledValueRow(
                                        title: "File Size",
                                        value: ByteCountFormatter.string(
                                            fromByteCount: selectedFileSize, countStyle: .file),
                                        isTechnical: true)
                                }
                            } else {
                                InlineEmptyRow("No File Selected")
                                    .unifiedCardRow()
                            }
                            UnifiedCardDivider()
                            FeatureButtonRow(title: "Choose File", icon: AppSymbol.importFile, trailing: { RowChevron() }) {
                                showingFileImporter = true
                            }
                        }
                    } footer: {
                        FeatureFooter(text: "Files up to 300 MB can be uploaded through the Cloudflare API.")
                    }
                }

                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Object Key", text: $objectKey,
                            prompt: "my-file.txt", keyboard: .asciiCapable, isTechnical: true
                        )
                        UnifiedCardDivider()
                        LabeledFormField(
                            title: "Content Type", text: $contentType,
                            prompt: "application/octet-stream", keyboard: .asciiCapable, isTechnical: true
                        )
                    }
                } footer: {
                    if keyAlreadyExists {
                        FeatureFooter(text: "An object with this key already exists and will be overwritten.")
                    } else {
                        FeatureFooter(text: "Path/filename in the bucket (e.g. assets/config.json).")
                    }
                }

                if mode == .text {
                    UnifiedCardSection(title: "Text Content") {
                        UnifiedCardGroup {
                            TextEditor(text: $textContent)
                                .scrollContentBackground(.hidden)
                                .font(DesignTokens.Typography.caption.monospaced())
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .frame(minHeight: DesignTokens.Layout.editorMinHeight)
                                .padding(DesignTokens.Spacing.cardPadding)
                        }
                    }
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("Upload Object")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .fileImporter(
                isPresented: $showingFileImporter,
                allowedContentTypes: [.item],
                allowsMultipleSelection: false
            ) { result in
                handleFileSelection(result)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                        .disabled(isUploading)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Upload") { Task { await upload() } }
                        .disabled(!canUpload)
                }
            }
            .interactiveDismissDisabled(isUploading || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
        }
    }

    private func handleFileSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            selectedFile = url
            objectKey = url.lastPathComponent
            if let type = UTType(filenameExtension: url.pathExtension),
               let mimeType = type.preferredMIMEType {
                contentType = mimeType
            } else {
                contentType = "application/octet-stream"
            }
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
            selectedFileSize = (attributes?[.size] as? NSNumber)?.int64Value
            errorMessage = nil
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
    }

    private func upload() async {
        isUploading = true
        errorMessage = nil
        do {
            switch mode {
            case .text:
                try await viewModel.uploadObject(
                    key: trimmedKey,
                    data: textContent.data(using: .utf8) ?? Data(),
                    contentType: contentType)
            case .file:
                guard let selectedFile else { isUploading = false; return }
                // The picker URL is security-scoped; access must be held
                // for the whole streamed upload, not just the selection.
                let accessing = selectedFile.startAccessingSecurityScopedResource()
                defer { if accessing { selectedFile.stopAccessingSecurityScopedResource() } }
                try await viewModel.uploadObjectFromFile(
                    key: trimmedKey, fileURL: selectedFile, contentType: contentType)
            }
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

// MARK: - R2ObjectDetailSheetView (Inlined & Cohesive)

struct R2ObjectDetailSheetView: View {
    @ObservedObject var viewModel: R2BucketDetailViewModel
    let object: R2Object
    @Environment(\.dismiss) private var dismiss
    @State private var showingDeleteConfirm = false
    @State private var isDeleting = false

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                ResourceHeaderCard(
                    systemImage: R2ObjectRowView(object: object).fileIcon,
                    title: object.key,
                    badges: object.storageClass.flatMap { $0.isEmpty ? nil : $0 }.map {
                        [HeaderBadge(verbatim: $0, style: .neutral)]
                    } ?? []
                )

                UnifiedCardSection(title: "Object Details") {
                    UnifiedCardGroup {
                        LabeledValueRow(
                            title: "Size",
                            value: ByteCountFormatter.string(
                                fromByteCount: Int64(object.size), countStyle: .file
                            ),
                            isTechnical: true
                        )
                        if let etag = object.etag {
                            UnifiedCardDivider()
                            LabeledValueRow(title: "ETag", value: etag, isTechnical: true)
                        }
                        if let uploaded = object.uploaded,
                           let date = DateFormatters.parseISO8601(uploaded) {
                            UnifiedCardDivider()
                            LabeledValueRow(
                                title: "Uploaded",
                                value: date.displayFormatted(date: .abbreviated, time: .standard)
                            )
                        }
                    }
                }

                UnifiedCardGroup {
                    FeatureButtonRow(title: "Copy Key", icon: AppSymbol.copy, trailing: { RowChevron() }) {
                        copyToClipboard(object.key, toast: "Object Key Copied")
                    }
                    UnifiedCardDivider()
                    FeatureDestructiveRow(title: "Delete Object", icon: AppSymbol.delete) {
                        showingDeleteConfirm = true
                    }
                    .disabled(isDeleting)
                }
            }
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
