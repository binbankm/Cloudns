import SwiftUI
import UniformTypeIdentifiers

// MARK: - Modifiers

struct DNSRecordsSheetsModifier: ViewModifier {
    let zoneName: String
    let zoneId: String
    @Binding var showingExportSheet: Bool
    @Binding var showingPresetsSheet: Bool
    @Binding var showingImporter: Bool
    @Binding var showingForm: Bool
    @Binding var recordToEdit: DNSRecord?
    @ObservedObject var viewModel: DNSRecordsViewModel

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $showingExportSheet) {
                DNSExportSheetView(
                    zoneName: zoneName,
                    zoneId: zoneId,
                    records: viewModel.records,
                    viewModel: viewModel
                )
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $showingPresetsSheet) {
                DNSPresetsSheetView(
                    zoneName: zoneName,
                    zoneId: zoneId,
                    viewModel: viewModel
                )
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
            }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.plainText, UTType(filenameExtension: "txt") ?? .plainText, UTType(filenameExtension: "zone") ?? .plainText],
                allowsMultipleSelection: false
            ) { result in
                handleImportResult(result)
            }
            .sheet(isPresented: $showingForm) {
                DNSRecordFormView(viewModel: viewModel)
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $recordToEdit) { record in
                DNSRecordFormView(viewModel: viewModel, existingRecord: record)
                    .presentationDragIndicator(.visible)
            }
    }

    private func handleImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            guard url.startAccessingSecurityScopedResource() else {
                ToastManager.shared.showError("Access Denied")
                return
            }
            Task {
                defer { url.stopAccessingSecurityScopedResource() }
                do {
                    try await viewModel.importRecords(fileURL: url)
                } catch {
                    ToastManager.shared.showError(raw: error.localizedDescription)
                    return
                }
                if let importError = viewModel.errorMessage {
                    // importRecords surfaces failure through errorMessage, not
                    // a throw; a success toast here was a false success.
                    ToastManager.shared.showError(raw: importError)
                } else {
                    ToastManager.shared.showSuccess("Records Imported Successfully")
                }
            }
        case .failure:
            ToastManager.shared.showError("Import Failed")
        }
    }
}

struct DNSRecordsDialogsModifier: ViewModifier {
    @Binding var showingSingleDeleteDialog: Bool
    @Binding var showingBatchDeleteDialog: Bool
    @Binding var recordToDelete: DNSRecord?
    @Binding var multiSelection: Set<String>
    var editMode: Binding<EditMode>?
    @ObservedObject var viewModel: DNSRecordsViewModel

    func body(content: Content) -> some View {
        content
            .alert(
                "Delete DNS Record",
                isPresented: $showingSingleDeleteDialog
            ) {
                if let record = recordToDelete {
                    Button("Delete \"\(record.name)\"", role: .destructive) {
                        deleteRecord(record)
                    }
                }
                Button("Cancel", role: .cancel) {
                    recordToDelete = nil
                }
            } message: {
                if let record = recordToDelete {
                    Text(
                        """
                        Are you sure you want to delete the \(record.type) record for \(record.name)? \
                        Traffic resolving to this record will stop immediately.
                        """
                    )
                }
            }
            .alert(
                "Delete Selected Records",
                isPresented: $showingBatchDeleteDialog
            ) {
                Button("Delete \(multiSelection.count) Records", role: .destructive) {
                    deleteSelectedRecords()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Are you sure you want to delete \(multiSelection.count) DNS records? This action cannot be undone.")
            }
    }

    private func deleteSelectedRecords() {
        let ids = multiSelection
        let count = ids.count
        Task {
            do {
                try await viewModel.deleteRecords(withIds: ids)
                multiSelection.subtract(ids)
                editMode?.wrappedValue = .inactive
                ToastManager.shared.showSuccess("\(count) Records Deleted")
            } catch {
                // Cloudflare's batch endpoint is all-or-nothing: if any ID no longer exists (Code 81044)
                // nothing is deleted. Say so and reload, so the list matches Cloudflare again.
                if count > 1 {
                    ToastManager.shared.showError("No records were deleted: the batch is all-or-nothing. List refreshed.")
                    await viewModel.fetchRecords(isRefresh: true)
                } else {
                    ToastManager.shared.showError("Failed to Delete Record")
                }
            }
        }
    }

    private func deleteRecord(_ record: DNSRecord) {
        Task {
            do {
                try await viewModel.deleteRecord(recordId: record.id)
                ToastManager.shared.showSuccess("DNS Record Deleted")
            } catch {
                ToastManager.shared.showError("Failed to Delete Record")
            }
            recordToDelete = nil
        }
    }
}
