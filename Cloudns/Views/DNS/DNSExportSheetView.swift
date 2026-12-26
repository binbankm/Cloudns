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
    let records: [DNSRecord]
    @ObservedObject var viewModel: DNSRecordsViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.themeAccent) private var themeAccent

    @State private var exportedContent: String = ""
    @State private var exportedFileURL: URL?
    @State private var isLoading = true
    @State private var showingFileExporter = false
    @State private var exportError: String?

    private var contentLines: [String] {
        exportedContent.components(separatedBy: "\n")
    }

    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    Section {
                        ToolLoadingRow(message: "Generating BIND Zone File…")
                    }
                } else if let exportError {
                    // No copy / share / save of an empty file after a failed export.
                    PlanAwareErrorSection(message: exportError)
                    Section {
                        Button {
                            Task { await loadExportedContent() }
                        } label: {
                            IconListRow("Retry", systemImage: AppSymbol.sync)
                        }
                    }
                } else {
                    // MARK: - Summary Section

                    Section(header: Text("Zone File Summary")) {
                        IconListRow(
                            title: Text(verbatim: zoneName),
                            subtitle: Text("Zone Name"),
                            systemImage: AppSymbol.domain
                        ) {
                            Text("\(records.count) Records")
                                .capsuleBadge(.accent)
                        }

                        IconListRow(title: Text("Format"), systemImage: AppSymbol.fileText) {
                            Text(verbatim: "BIND RFC 1035")
                                .font(.callout.monospaced())
                                .displayValue()
                        }
                    }

                    // MARK: - Export Actions

                    Section(header: Text("Actions")) {
                        Button {
                            copyToClipboard(exportedContent, toast: "BIND Zone File Copied")
                        } label: {
                            IconListRow("Copy All Records", systemImage: AppSymbol.copy)
                        }

                        if let url = exportedFileURL {
                            ShareLink(
                                item: url,
                                subject: Text("\(zoneName) DNS Zone File"),
                                message: Text("Cloudflare BIND zone file exported via Cloudns")
                            ) {
                                IconListRow("Share Zone File", systemImage: AppSymbol.share)
                            }
                        }

                        Button {
                            HapticManager.impact(.light)
                            showingFileExporter = true
                        } label: {
                            IconListRow("Save to Files", systemImage: AppSymbol.saveToFiles)
                        }
                    }

                    // MARK: - Zone File Content Preview

                    Section(
                        header: HStack {
                            Text("Zone File Content")
                            Spacer()
                            Text("\(contentLines.count) lines")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        },
                        footer: FeatureFooter(text: "Standard RFC 1035 format. Text wraps naturally without horizontal overflow.")
                    ) {
                        ScrollView(.vertical, showsIndicators: true) {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(Array(contentLines.enumerated()), id: \.offset) { idx, line in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text(verbatim: "\(idx + 1)")
                                            .font(.caption2.monospacedDigit())
                                            .foregroundStyle(.secondary)
                                            .frame(
                                                width: CGFloat(max(2, String(contentLines.count).count)) * 7,
                                                alignment: .trailing
                                            )

                                        Text(verbatim: line)
                                            .font(.caption.monospaced())
                                            .foregroundStyle(lineColor(for: line))
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                            }
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 300)
                        .textSelection(.enabled)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Export Zone File")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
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

    private func lineColor(for line: String) -> Color {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix(";") {
            return .secondary
        } else if trimmed.hasPrefix("$") {
            return themeAccent
        } else if trimmed.contains(" IN ") {
            return .primary
        }
        return .primary
    }

    private func loadExportedContent() async {
        isLoading = true
        exportError = nil
        do {
            let fileURL = try await DNSService.shared.exportDNSRecords(zoneId: zoneId)
            let content = (try? String(contentsOf: fileURL, encoding: String.Encoding.utf8)) ?? ""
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
