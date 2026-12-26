import SwiftUI

// MARK: - AddZoneView

// Apple HIG Compliant Add Domain Flow with Interactive Nameserver Guide (iOS 16.0+)

struct AddZoneView: View {
    @ObservedObject var viewModel: ZonesViewModel
    @Binding var isPresented: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var domainName = ""
    @State private var createdZone: Zone?
    @State private var isSubmitting = false
    @State private var showingDiscardAlert = false

    init(viewModel: ZonesViewModel = ZonesViewModel(), isPresented: Binding<Bool> = .constant(true)) {
        self.viewModel = viewModel
        self._isPresented = isPresented
    }

    /// Strips a pasted scheme / path / trailing dot so `https://Example.com/` adds `example.com`.
    private var normalizedDomain: String {
        var value = domainName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["https://", "http://"] where value.hasPrefix(prefix) {
            value = String(value.dropFirst(prefix.count))
        }
        if let slash = value.firstIndex(of: "/") { value = String(value[..<slash]) }
        while value.hasSuffix(".") { value = String(value.dropLast()) }
        return value
    }

    private var hasChanges: Bool {
        !domainName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @Environment(\.themeAccent) private var themeAccent

    var body: some View {
        Group {
            if let zone = createdZone {
                NavigationStack {
                    List {
                        Section(
                            header: Text("Assigned Nameservers"),
                            footer: FeatureFooter(text: "Update the nameservers at your domain registrar to the ones assigned above.")
                        ) {
                            ForEach(zone.nameServers ?? [], id: \.self) { ns in
                                Button {
                                    copyToClipboard(ns, toast: "Nameserver Copied")
                                } label: {
                                    IconListRow(title: Text(verbatim: ns), systemImage: AppSymbol.dnsRecords) {
                                        Image(systemName: AppSymbol.copy)
                                            .foregroundStyle(themeAccent)
                                            .accessibilityHidden(true)
                                    }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Copy Nameserver \(ns)")
                            }

                            FeatureButtonRow(
                                title: "Copy All Nameservers", icon: AppSymbol.copy,
                                trailing: { EmptyView() }
                            ) {
                                let all = (zone.nameServers ?? []).joined(separator: "\n")
                                copyToClipboard(all, toast: "All Nameservers Copied")
                            }
                        }

                        Section {
                            IconListRow(
                                title: Text("Log in to your domain registrar (e.g. GoDaddy, Namecheap, Aliyun)"),
                                systemImage: AppSymbol.step1
                            )
                            IconListRow(
                                title: Text("Find the DNS or Nameserver settings for \(zone.name)"),
                                systemImage: AppSymbol.step2
                            )
                            IconListRow(
                                title: Text("Replace existing nameservers with the Cloudflare ones above"),
                                systemImage: AppSymbol.step3
                            )
                            IconListRow(
                                title: Text("Save and wait for propagation (up to 24 hours)"),
                                systemImage: AppSymbol.step4
                            )
                        } header: {
                            Text("What to do next")
                        } footer: {
                            FeatureFooter(
                                text:
                                "Your domain will show as Pending until Cloudflare detects the nameserver update. This can take a few minutes to 24 hours."
                            )
                        }
                    }
                    .listStyle(.insetGrouped)
                    .navigationTitle("Setup Nameservers")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") {
                                isPresented = false
                                dismiss()
                            }
                            .font(.body.weight(.bold))
                            .foregroundStyle(themeAccent)
                        }
                    }
                }
            } else {
                NavigationStack {
                    Form {
                        Section(
                            footer: FeatureFooter(text: "Enter the root domain you want to add to Cloudflare, e.g. example.com")
                        ) {
                            LabeledFormField(
                                title: "Domain", text: $domainName,
                                prompt: "example.com", keyboard: .URL, isTechnical: true
                            )
                        }

                        PlanAwareErrorSection(message: viewModel.addZoneError)

                        Section {
                            Button {
                                Task {
                                    isSubmitting = true
                                    if let newZone = await viewModel.addZone(name: normalizedDomain) {
                                        ToastManager.shared.showSuccess("Domain Added")
                                        HapticManager.success()
                                        createdZone = newZone
                                    } else {
                                        // The error section above shows the reason; no second toast.
                                        HapticManager.error()
                                    }
                                    isSubmitting = false
                                }
                            } label: {
                                HStack {
                                    Spacer()
                                    if isSubmitting {
                                        ProgressView()
                                            .padding(.trailing, 6)
                                    }
                                    Text(isSubmitting ? LocalizedStringKey("Adding…") : LocalizedStringKey("Add Domain"))
                                        .font(.body.weight(.semibold))
                                    Spacer()
                                }
                                .foregroundStyle(
                                    normalizedDomain.isEmpty || !normalizedDomain.contains(".") || isSubmitting
                                        ? Color(uiColor: .tertiaryLabel) : themeAccent
                                )
                            }
                            .disabled(normalizedDomain.isEmpty || !normalizedDomain.contains(".") || isSubmitting)
                        }
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .navigationTitle("Add Domain")
                    .navigationBarTitleDisplayMode(.inline)
                    .presentationDragIndicator(.visible)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") {
                                if hasChanges {
                                    showingDiscardAlert = true
                                } else {
                                    isPresented = false
                                    dismiss()
                                }
                            }
                            .font(.body)
                        }
                    }
                    .interactiveDismissDisabled(hasChanges && !isSubmitting)
                    .confirmationDialog("Discard Domain?", isPresented: $showingDiscardAlert, titleVisibility: .visible) {
                        Button("Discard", role: .destructive) {
                            isPresented = false
                            dismiss()
                        }
                        Button("Keep Editing", role: .cancel) {}
                    }
                }
            }
        }
    }
}
