import SwiftUI

// MARK: - WorkerRoutesView

// Apple HIG Compliant Cloudflare Worker Domain & Route Management

struct WorkerRoutesView: View {
    let accountId: String
    let scriptName: String
    let fallbackRoutes: [String]

    @State private var customDomains: [WorkerCustomDomain] = []
    @State private var isLoading = false
    @State private var hasFetchedData = false
    @State private var errorMessage: String?
    @State private var showingAttachSheet = false
    @State private var domainToDelete: WorkerCustomDomain?
    @State private var showingDeleteAlert = false

    var body: some View {
        contentView
            .navigationTitle("Domains & Routes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingAttachSheet = true
                    } label: {
                        Image(systemName: AppSymbol.add)
                    }
                    .accessibilityLabel("Attach Custom Domain")
                }
            }
            .sheet(isPresented: $showingAttachSheet) {
                WorkerAttachDomainSheetView(accountId: accountId, scriptName: scriptName) {
                    Task { await fetchDomains() }
                }
                .presentationDetents([.medium, .large])
                .sheetPageBackground()
                .presentationDragIndicator(.visible)
            }
            .confirmationDialog("Detach Domain", isPresented: $showingDeleteAlert, titleVisibility: .visible, presenting: domainToDelete) { dom in
                Button("Detach '\(dom.hostname)'", role: .destructive) {
                    Task {
                        do {
                            try await WorkerService.shared.detachWorkerDomain(accountId: accountId, domainId: dom.id)
                            ToastManager.shared.showSuccess("Domain Detached")
                            HapticManager.notification(.success)
                            await fetchDomains()
                        } catch {
                            ToastManager.shared.showError("Failed to Detach Domain")
                            HapticManager.notification(.error)
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { dom in
                Text("Are you sure you want to detach custom domain '\(dom.hostname)' from Worker '\(scriptName)'?")
            }
            .task {
                if !hasFetchedData {
                    await fetchDomains()
                }
            }
    }

    @ViewBuilder
    private var contentView: some View {
        UnifiedCardPage(onRefresh: { await fetchDomains() }) {
            if hasFetchedData, !customDomains.isEmpty, let errorMessage {
                ErrorBanner(message: errorMessage)
            }

            // MARK: - Custom Domains

            UnifiedCardSection(
                title: Text("Custom Domains (\(customDomains.count))"),
                trailing: { EmptyView() },
                content: {
                    UnifiedCardGroup {
                        if let errorMessage, customDomains.isEmpty, hasFetchedData {
                            PlanAwareErrorSection.Row(message: errorMessage)
                            UnifiedCardDivider()
                            FeatureButtonRow(title: "Try Again", icon: AppSymbol.refresh, trailing: { RowChevron() }) {
                                Task { await fetchDomains() }
                            }
                        } else if customDomains.isEmpty && hasFetchedData {
                            InlineEmptyRow("No custom domains attached.").unifiedCardRow()
                        } else {
                            ForEach(Array(customDomains.enumerated()), id: \.element.id) { index, dom in
                                domainRow(dom)
                                    .unifiedCardRow()
                                    .contextMenu {
                                        Button {
                                            copyToClipboard(dom.hostname, toast: "Hostname Copied")
                                        } label: {
                                            Label("Copy Hostname", systemImage: AppSymbol.copy)
                                        }

                                        Divider()

                                        Button(role: .destructive) {
                                            domainToDelete = dom
                                            showingDeleteAlert = true
                                            HapticManager.impact(.medium)
                                        } label: {
                                            Label("Detach Domain", systemImage: AppSymbol.delete)
                                        }
                                    }
                                    .accessibilityAction(named: Text("Detach Domain")) {
                                        HapticManager.impact(.medium)
                                        domainToDelete = dom
                                        showingDeleteAlert = true
                                    }
                                if index < customDomains.count - 1 {
                                    UnifiedCardDivider()
                                }
                            }
                        }
                    }
                },
                footer: {
                    FeatureFooter(text: "Custom domains map directly to this Worker without requiring DNS or SSL certificate configuration.")
                }
            )

            // MARK: - Standard Zone Routes

            if !fallbackRoutes.isEmpty {
                UnifiedCardSection(
                    title: Text("Zone Routes (\(fallbackRoutes.count))"),
                    trailing: { EmptyView() },
                    content: {
                        UnifiedCardGroup {
                            ForEach(Array(fallbackRoutes.enumerated()), id: \.offset) { index, route in
                                IconListRow(
                                    title: Text(verbatim: route),
                                    systemImage: AppSymbol.transform
                                )
                                .unifiedCardRow()
                                .contextMenu {
                                    Button {
                                        copyToClipboard(route, toast: "Route Copied")
                                    } label: {
                                        Label("Copy Route Pattern", systemImage: AppSymbol.copy)
                                    }
                                }
                                if index < fallbackRoutes.count - 1 {
                                    UnifiedCardDivider()
                                }
                            }
                        }
                    },
                    footer: {
                        FeatureFooter(text: "Enterprise/Zone routes pattern-matched against Cloudflare Edge requests.")
                    }
                )
            }
        }
        .listState(
            isLoading: isLoading && !hasFetchedData,
            loadingMessage: "Loading Routes…",
            isEmpty: hasFetchedData && customDomains.isEmpty && fallbackRoutes.isEmpty,
            emptyTitle: "No Routes Configured",
            emptySystemImage: AppSymbol.link,
            emptyDescription: "Attach a custom hostname to route requests to this Worker.",
            emptyActionTitle: "Attach Domain",
            emptyAction: { showingAttachSheet = true },
            errorMessage: (hasFetchedData && customDomains.isEmpty && fallbackRoutes.isEmpty) ? errorMessage.map { LocalizedStringKey($0) } : nil,
            retryAction: { Task { await fetchDomains() } }
        )
    }

    @ViewBuilder
    private func domainRow(_ dom: WorkerCustomDomain) -> some View {
        IconListRow(
            title: Text(verbatim: dom.hostname),
            subtitle: dom.zoneName.flatMap { zone in
                dom.hostname.lowercased().hasSuffix("." + zone.lowercased()) || dom.hostname.lowercased() == zone.lowercased()
                    ? nil : Text(verbatim: zone)
            },
            systemImage: AppSymbol.link
        )
    }

    private func fetchDomains() async {
        isLoading = true
        errorMessage = nil
        do {
            self.customDomains = try await WorkerService.shared.getWorkerCustomDomains(accountId: accountId, scriptName: scriptName)
            self.hasFetchedData = true
        } catch {
            self.errorMessage = error.localizedDescription
            self.hasFetchedData = true
        }
        isLoading = false
    }
}

// MARK: - WorkerAttachDomainSheetView (Inlined & Cohesive)

struct WorkerAttachDomainSheetView: View {
    let accountId: String
    let scriptName: String
    let onAttached: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var hostname = ""

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String { String(describing: hostname) }
    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var isAttaching = false
    @State private var errorMessage: String?

    private var trimmedHostname: String {
        hostname.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var isValidHostname: Bool {
        let labels = trimmedHostname.split(separator: ".", omittingEmptySubsequences: false)
        return labels.count >= 2 && labels.allSatisfy { label in
            !label.isEmpty && label.count <= 63
                && !label.hasPrefix("-") && !label.hasSuffix("-")
                && label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
        }
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(
                            title: "Custom Domain", text: $hostname,
                            prompt: "api.example.com", keyboard: .URL, isTechnical: true
                        )
                        .submitLabel(.done)
                    }
                } footer: {
                    FeatureFooter(text: "Enter the hostname (e.g. api.example.com) to attach to this Worker.")
                }

                if let errorMessage, !errorMessage.isEmpty {
                    UnifiedCardGroup {
                        PlanAwareErrorSection.Row(message: errorMessage)
                    }
                }
            }
            .keyboardDismissible()
            .navigationTitle("Attach Domain")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                        .disabled(isAttaching)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Attach") {
                        guard !isAttaching else { return }
                        isAttaching = true
                        errorMessage = nil
                        Task {
                            do {
                                let trimmedHost = hostname
                                    .trimmingCharacters(in: .whitespaces)
                                    .lowercased()
                                    .trimmingCharacters(in: CharacterSet(charactersIn: "."))
                                let (zones, _) = try await ZoneService.shared.getZones()
                                // Dot-boundary match, longest zone wins. The old
                                // `hasSuffix(zone.name)` matched `evil-example.com`
                                // against `example.com`, and the fallback attached the
                                // hostname to the first zone in the account.
                                let matchedZone = zones
                                    .filter { trimmedHost == $0.name.lowercased() || trimmedHost.hasSuffix("." + $0.name.lowercased()) }
                                    .max(by: { $0.name.count < $1.name.count })
                                guard let targetZoneId = matchedZone?.id else {
                                    throw NSError(
                                        domain: "WorkerRoutes", code: -1,
                                        userInfo: [NSLocalizedDescriptionKey: String(localized: "This hostname does not belong to any zone in this account.")]
                                    )
                                }

                                try await WorkerService.shared.attachWorkerDomain(
                                    accountId: accountId,
                                    scriptName: scriptName,
                                    hostname: trimmedHost,
                                    zoneId: targetZoneId
                                )
                                HapticManager.notification(.success)
                                ToastManager.shared.showSuccess("Domain Attached")
                                onAttached()
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                                HapticManager.notification(.error)
                            }
                            isAttaching = false
                        }
                    }
                    .disabled(!isValidHostname || isAttaching)
                }
            }
            .interactiveDismissDisabled(isAttaching || hasUnsavedChanges)
            .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep Editing", role: .cancel) {}
            }
            .onAppear {
                if initialDraftFingerprint == nil { initialDraftFingerprint = draftFingerprint }
            }
            .savingOverlay(isPresented: isAttaching)
        }
    }
}
