import SwiftUI
import UniformTypeIdentifiers

// MARK: - TextDocument (FileDocument for Export)

struct TextDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }

    var url: URL?

    init(url: URL?) {
        self.url = url
    }

    init(configuration: ReadConfiguration) throws {
        // Not used for exporting
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        if let url = url {
            return try FileWrapper(url: url)
        }
        return FileWrapper(regularFileWithContents: Data())
    }
}

// MARK: - DNSExportSheetView

// Apple HIG Compliant DNS Zone File Exporter (iOS 16+ ShareLink Integrated)

struct DNSExportSheetView: View {
    let zoneName: String
    let zoneId: String
    /// Kept for the demo gallery call site; the summary uses the server-side
    /// total from the view model, not this loaded-page snapshot.
    let records: [DNSRecord]
    @ObservedObject var viewModel: DNSRecordsViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var exportedContent: String = ""
    @State private var exportedFileURL: URL?
    @State private var isLoading = true
    @State private var showingFileExporter = false
    @State private var exportError: String?

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                if isLoading {
                    UnifiedCardGroup {
                        ToolLoadingRow(message: "Generating BIND Zone File…")
                            .unifiedCardRow()
                    }
                } else if let exportError {
                    // No copy / share / save of an empty file after a failed export.
                    PlanAwareErrorSection(message: exportError)
                    UnifiedCardGroup {
                        Button {
                            Task { await loadExportedContent() }
                        } label: {
                            IconListRow("Retry", systemImage: AppSymbol.sync)
                                .unifiedCardRow()
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    // MARK: - Summary Section

                    UnifiedCardSection(title: "Zone File Summary") {
                        UnifiedCardGroup {
                            // Server-side total, not the loaded page: records.count
                            // understated zones with more than one page.
                            IconListRow(
                                title: Text(verbatim: zoneName),
                                subtitle: Text(verbatim: "BIND RFC 1035"),
                                systemImage: AppSymbol.domain
                            ) {
                                Text("\(viewModel.totalCount) Records")
                                    .capsuleBadge(.accent)
                            }
                            .unifiedCardRow()
                        }
                    }

                    // MARK: - Export Actions

                    UnifiedCardSection(title: "Actions") {
                        UnifiedCardGroup {
                            Button {
                                copyToClipboard(exportedContent, toast: "BIND Zone File Copied")
                            } label: {
                                IconListRow("Copy All Records", systemImage: AppSymbol.copy)
                                    .unifiedCardRow()
                            }
                            .buttonStyle(.plain)
                            UnifiedCardDivider()

                            if let url = exportedFileURL {
                                ShareLink(
                                    item: url,
                                    subject: Text("\(zoneName) DNS Zone File"),
                                    message: Text("Cloudflare BIND zone file exported via Cloudns")
                                ) {
                                    IconListRow("Share Zone File", systemImage: AppSymbol.share)
                                        .unifiedCardRow()
                                }
                                .buttonStyle(.plain)
                                UnifiedCardDivider()
                            }

                            Button {
                                HapticManager.impact(.light)
                                showingFileExporter = true
                            } label: {
                                IconListRow("Save to Files", systemImage: AppSymbol.saveToFiles)
                                    .unifiedCardRow()
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // MARK: - Zone File Content Preview

                    UnifiedCardSection(title: "Zone File Content") {
                        UnifiedCardGroup {
                            // No nested scroll view inside the list (scroll trap);
                            // the preview flows with the page and stays selectable.
                            Text(verbatim: exportedContent)
                                .font(DesignTokens.Typography.caption.monospaced())
                                .foregroundStyle(.primary)
                                .lineSpacing(DesignTokens.Typography.lineSpacingTight)
                                .fixedSize(horizontal: false, vertical: true)
                                .unifiedCardRow()
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            .navigationTitle("Export Zone File")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .task {
                await loadExportedContent()
            }
            .fileExporter(
                isPresented: $showingFileExporter,
                document: TextDocument(url: exportedFileURL),
                contentType: .plainText,
                defaultFilename: "\(zoneName).txt"
            ) { result in
                switch result {
                case .success:
                    ToastManager.shared.showSuccess("Zone File Saved")
                    HapticManager.notification(.success)
                case .failure:
                    ToastManager.shared.showError("Failed to Save File")
                    HapticManager.notification(.error)
                }
            }
        }
    }

    private func loadExportedContent() async {
        isLoading = true
        exportError = nil
        do {
            let fileURL = try await DNSService.shared.exportDNSRecords(zoneId: zoneId)
            // An unreadable or empty export is a failure, not a blank file
            // the user can copy/share as if it succeeded.
            let content = try String(contentsOf: fileURL, encoding: String.Encoding.utf8)
            guard !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw CocoaError(.fileReadCorruptFile)
            }
            exportedContent = content
            exportedFileURL = fileURL
        } catch {
            exportedContent = ""
            exportedFileURL = nil
            exportError = APIError.formatCloudflareError(error.localizedDescription)
        }
        isLoading = false
    }
}
