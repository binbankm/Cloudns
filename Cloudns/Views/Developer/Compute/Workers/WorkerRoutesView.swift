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
            .refreshable {
                await fetchDomains()
            }
            .task {
                if !hasFetchedData {
                    await fetchDomains()
                }
            }
    }

    @ViewBuilder
    private var contentView: some View {
        List {
            // MARK: - Custom Domains

            Section(
                header: Text("Custom Domains (\(customDomains.count))"),
                footer: FeatureFooter(text: "Custom domains map directly to this Worker without requiring DNS or SSL certificate configuration.")
            ) {
                if customDomains.isEmpty {
                    InlineEmptyRow("No custom domains attached.")
                } else {
                    ForEach(customDomains) { dom in
                        domainRow(dom)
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
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                ConfirmDeleteSwipeButton("Detach", systemImage: AppSymbol.delete) {
                                    HapticManager.impact(.medium)
                                    domainToDelete = dom
                                    showingDeleteAlert = true
                                }
                            }
                    }
                }
            }

            // MARK: - Standard Zone Routes

            if !fallbackRoutes.isEmpty {
                Section(
                    header: Text("Zone Routes (\(fallbackRoutes.count))"),
                    footer: FeatureFooter(text: "Enterprise/Zone routes pattern-matched against Cloudflare Edge requests.")
                ) {
                    ForEach(fallbackRoutes, id: \.self) { route in
                        IconListRow(
                            title: Text(verbatim: route),
                            systemImage: AppSymbol.transform
                        )
                        .contextMenu {
                            Button {
                                copyToClipboard(route, toast: "Route Copied")
                            } label: {
                                Label("Copy Route Pattern", systemImage: AppSymbol.copy)
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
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
            subtitle: dom.zoneName.map { Text(verbatim: $0) },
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
    @State private var isAttaching = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledFormField(
                        title: "Custom Domain", text: $hostname,
                        prompt: "api.example.com", keyboard: .URL, isTechnical: true
                    )
                    .submitLabel(.done)
                } footer: {
                    FeatureFooter(text: "Enter the hostname (e.g. api.example.com) to attach to this Worker.")
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Attach Domain")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Attach") {
                        Task {
                            isAttaching = true
                            errorMessage = nil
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
                    .disabled(hostname.trimmingCharacters(in: .whitespaces).isEmpty || isAttaching)
                }
            }
            .interactiveDismissDisabled(isAttaching)
        }
    }
}
