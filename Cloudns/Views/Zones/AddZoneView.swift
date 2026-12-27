import SwiftUI

// MARK: - AddZoneView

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

    /// Strips a pasted scheme / credentials / port / path / trailing dot so
    /// `https://user@Example.com:443/x` adds `example.com`.
    private var normalizedDomain: String {
        var value = domainName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["https://", "http://"] where value.hasPrefix(prefix) {
            value = String(value.dropFirst(prefix.count))
        }
        if let at = value.lastIndex(of: "@") { value = String(value[value.index(after: at)...]) }
        if let slash = value.firstIndex(where: { "/?#".contains($0) }) { value = String(value[..<slash]) }
        if let colon = value.firstIndex(of: ":") { value = String(value[..<colon]) }
        while value.hasSuffix(".") { value = String(value.dropLast()) }
        return value
    }

    /// Root-domain shape check so obviously invalid input (".com", "a..b", spaces,
    /// numeric TLD) is stopped here instead of failing at Cloudflare with a raw error.
    private var isValidDomain: Bool {
        let labels = normalizedDomain.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, normalizedDomain.count <= 253 else { return false }
        for label in labels {
            guard !label.isEmpty, label.count <= 63,
                  !label.hasPrefix("-"), !label.hasSuffix("-"),
                  label.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) else { return false }
        }
        guard let tld = labels.last else { return false }
        if tld.hasPrefix("xn--") { return tld.count > 4 }
        return tld.count >= 2 && tld.allSatisfy { $0.isLetter }
    }

    private var hasChanges: Bool {
        !domainName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @Environment(\.themeAccent) private var themeAccent

    var body: some View {
        Group {
            if let zone = createdZone {
                NavigationStack {
                    UnifiedCardPage {
                        UnifiedCardSection(title: Text("Assigned Nameservers"), trailing: { EmptyView() }, content: {
                            UnifiedCardGroup {
                                ForEach(zone.nameServers ?? [], id: \.self) { ns in
                                    Button {
                                        copyToClipboard(ns, toast: "Nameserver Copied")
                                    } label: {
                                        HStack(spacing: DesignTokens.Spacing.iconText) {
                                            ListRowIcon(icon: AppSymbol.dnsRecords)
                                            Text(verbatim: ns)
                                                .font(DesignTokens.Typography.subheadline.monospaced())
                                                .foregroundStyle(.primary)
                                                .lineLimit(2)
                                                .fixedSize(horizontal: false, vertical: true)
                                            Spacer(minLength: DesignTokens.Spacing.md)
                                            Image(systemName: AppSymbol.copy)
                                                .foregroundStyle(themeAccent)
                                                .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Touch.minimum)
                                                .accessibilityHidden(true)
                                        }
                                        .unifiedCardRow()
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Copy Nameserver \(ns)")
                                    UnifiedCardDivider()
                                }

                                if (zone.nameServers ?? []).isEmpty {
                                    // Never copy an empty string behind a success toast.
                                    IconListRow(
                                        title: Text("Unavailable"),
                                        subtitle: Text("Couldn't load this section. Pull to refresh."),
                                        systemImage: AppSymbol.warning,
                                        tone: .warning
                                    )
                                    .unifiedCardRow()
                                } else {
                                    FeatureButtonRow(
                                        title: "Copy All Nameservers", icon: AppSymbol.copy,
                                        trailing: { EmptyView() }
                                    ) {
                                        let all = (zone.nameServers ?? []).joined(separator: "\n")
                                        copyToClipboard(all, toast: "All Nameservers Copied")
                                    }
                                }
                            }
                        }, footer: {
                            FeatureFooter(text: "Update the nameservers at your domain registrar to the ones assigned above.")
                        })

                        UnifiedCardSection(title: Text("What to do next"), trailing: { EmptyView() }, content: {
                            UnifiedCardGroup {
                                setupStep(AppSymbol.step1, "Log in to your domain registrar (e.g. GoDaddy, Namecheap, Aliyun)")
                                UnifiedCardDivider()
                                setupStep(AppSymbol.step2, "Find the DNS or Nameserver settings for \(zone.name)")
                                UnifiedCardDivider()
                                setupStep(AppSymbol.step3, "Replace existing nameservers with the Cloudflare ones above")
                                UnifiedCardDivider()
                                setupStep(AppSymbol.step4, "Save and wait for propagation (up to 24 hours)")
                            }
                        }, footer: {
                            FeatureFooter(
                                text:
                                "Your domain will show as Pending until Cloudflare detects the nameserver update. This can take a few minutes to 24 hours."
                            )
                        })
                    }
                    .navigationTitle("Setup Nameservers")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done") {
                                isPresented = false
                                dismiss()
                            }
                        }
                    }
                }
            } else {
                NavigationStack {
                    UnifiedCardPage {
                        UnifiedCardGroup {
                            LabeledFormField(
                                title: "Domain", text: $domainName,
                                prompt: "example.com", keyboard: .URL, isTechnical: true
                            )
                        }

                        PlanAwareErrorSection(message: viewModel.addZoneError)

                        ToolRunButton(
                            title: "Add Domain",
                            runningTitle: "Adding…",
                            systemImage: AppSymbol.add,
                            isRunning: isSubmitting,
                            isDisabled: !isValidDomain,
                            // Why the button is gray, in the one place the
                            // user is looking (was a footer above the field).
                            disabledHint: "Enter the root domain you want to add to Cloudflare, e.g. example.com"
                        ) {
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
                        }
                    }
                    .keyboardDismissible()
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
                            .disabled(isSubmitting)
                        }
                    }
                    .interactiveDismissDisabled(hasChanges || isSubmitting)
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

private extension AddZoneView {
    /// One setup step: numbered glyph in the icon column, prose wrapping to
    /// as many lines as it needs (entry rows cap titles at two lines).
    func setupStep(_ icon: String, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.iconText) {
            ListRowIcon(icon: icon)
            Text(text)
                .font(DesignTokens.Typography.body)
                .foregroundStyle(.primary)
                .lineSpacing(DesignTokens.Typography.lineSpacing)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: DesignTokens.Spacing.none)
        }
        .padding(.horizontal, DesignTokens.Spacing.cardPadding)
        .padding(.vertical, DesignTokens.Spacing.lg)
        .frame(maxWidth: .infinity, minHeight: DesignTokens.Touch.minimum, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
