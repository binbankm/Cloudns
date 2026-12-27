import SwiftUI

// MARK: - TurnstileDetailView

// Apple HIG Compliant Cloudflare Turnstile Inspection, Key Rotation & Multi-Language Code Integration

struct TurnstileDetailView: View {
    @State var widget: TurnstileWidget
    var viewModel: TurnstileViewModel?

    @State private var selectedTab = "frontend"
    @State private var frontendFramework = "html"
    @State private var backendLang = "node"

    @State private var showingEditSheet = false
    @State private var showingRotateAlert = false
    @State private var isRotatingSecret = false
    @State private var currentSecret: String?
    @State private var isSecretRevealed = false

    init(widget: TurnstileWidget, viewModel: TurnstileViewModel? = nil) {
        _widget = State(initialValue: widget)
        self.viewModel = viewModel
        _currentSecret = State(initialValue: widget.secret)
    }

    var body: some View {
        UnifiedCardPage {
            ResourceHeaderCard(
                systemImage: AppSymbol.turnstile,
                title: widget.name,
                badges: widget.mode.flatMap { $0.isEmpty ? nil : $0 }.map {
                    [HeaderBadge(verbatim: APIValueLabel.string($0), style: .neutral)]
                } ?? []
            )

            // MARK: - Keys & Overview

            UnifiedCardSection(title: "Widget Credentials") {
                UnifiedCardGroup {
                    DeveloperStackedValueRow(title: "Sitekey (Public)", value: widget.sitekey, copyToast: "Sitekey Copied")
                    if let secret = currentSecret, !secret.isEmpty {
                        UnifiedCardDivider()
                        // Masked by default, like the tunnel token; reveal is explicit.
                        HStack(spacing: DesignTokens.Spacing.md) {
                            // Same stacked shape as the sitekey row above:
                            // footnote label, callout monospaced value.
                            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                                Text("Secret Key (Private)")
                                    .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold))
                                    .foregroundStyle(.secondary)
                                Text(verbatim: isSecretRevealed ? secret : "••••••••")
                                    .font(DesignTokens.Typography.callout.monospaced())
                                    .foregroundStyle(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                            Spacer()
                            Button {
                                copyToClipboard(secret, toast: "Secret Key Copied")
                            } label: {
                                Image(systemName: AppSymbol.copy)
                                    .font(DesignTokens.Typography.caption)
                                    .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Touch.minimum)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Copy Secret Key")
                            Button {
                                HapticManager.impact(.light)
                                withAnimation(DesignTokens.Motion.standard) {
                                    isSecretRevealed.toggle()
                                }
                            } label: {
                                Image(systemName: isSecretRevealed ? AppSymbol.conceal : AppSymbol.reveal)
                                    .font(DesignTokens.Typography.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Touch.minimum)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(isSecretRevealed ? Text("Hide Secret Key") : Text("Reveal Secret Key"))
                        }
                        .unifiedCardRow()
                    }
                    if let domains = widget.domains, !domains.isEmpty {
                        UnifiedCardDivider()
                        DeveloperStackedValueRow(title: "Allowed Domains", value: domains.joined(separator: ", "), copyToast: "Copied")
                    }
                }
            }

            // MARK: - Management Actions

            if viewModel != nil {
                UnifiedCardSection(title: "Management") {
                    UnifiedCardGroup {
                        FeatureButtonRow(title: "Edit Widget Settings", icon: AppSymbol.edit, trailing: { RowChevron() }) {
                            showingEditSheet = true
                        }
                        UnifiedCardDivider()
                        FeatureDestructiveRow(
                            title: "Rotate Secret Key", icon: AppSymbol.sync,
                            isRunning: isRotatingSecret
                        ) {
                            showingRotateAlert = true
                        }
                    }
                }
            }

            // MARK: - Code Integration Guide

            UnifiedCardSection(title: "Integration Code Generator") {
                UnifiedCardGroup {
                    VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                        Picker("Layer", selection: $selectedTab) {
                            Text("Client-side").tag("frontend")
                            Text("Server Verification").tag("backend")
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: selectedTab) { _ in
                            HapticManager.selection()
                        }

                        if selectedTab == "frontend" {
                            Picker("Framework", selection: $frontendFramework) {
                                Text("HTML / JS").tag("html")
                                Text("React / Next.js").tag("react")
                            }
                            .pickerStyle(.segmented)
                            .onChange(of: frontendFramework) { _ in
                                HapticManager.selection()
                            }
                        } else {
                            Picker("Language", selection: $backendLang) {
                                Text("Node.js").tag("node")
                                Text("Python").tag("python")
                                Text("Go").tag("go")
                            }
                            .pickerStyle(.segmented)
                            .onChange(of: backendLang) { _ in
                                HapticManager.selection()
                            }
                        }

                        ScrollView(.horizontal) {
                            Text(verbatim: snippetCode)
                                .font(DesignTokens.Typography.caption.monospaced())
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                        }
                        .scrollIndicators(.visible)
                    }
                    .padding(DesignTokens.Spacing.cardPadding)
                    UnifiedCardDivider()
                    FeatureButtonRow(title: "Copy Code Snippet", icon: AppSymbol.copy, trailing: { EmptyView() }) {
                        copyToClipboard(snippetCode, toast: "Code Snippet Copied")
                    }
                }
            }
        }
        .navigationTitle("Turnstile Widget")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingEditSheet) {
            Group {
                if let vm = viewModel {
                    EditTurnstileWidgetSheetView(viewModel: vm, widget: widget) { updated in
                        self.widget = updated
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .sheetPageBackground()
            .presentationDragIndicator(.visible)
        }
        .alert("Rotate Secret Key", isPresented: $showingRotateAlert) {
            Button("Cancel", role: .cancel) {}
            Button("Rotate & Invalidate Old Key", role: .destructive) {
                rotateSecret(invalidateImmediately: true)
            }
            Button("Rotate (Keep Old Key Valid)") {
                rotateSecret(invalidateImmediately: false)
            }
        } message: {
            Text(
                """
                Rotating the secret key will generate a new secret key for backend token verification. \
                Existing backend deployments using the old secret key might be affected.
                """
            )
        }
    }

    private func rotateSecret(invalidateImmediately: Bool) {
        guard let vm = viewModel else { return }
        isRotatingSecret = true
        Task {
            do {
                let newSecret = try await vm.rotateSecret(sitekey: widget.sitekey, invalidateImmediately: invalidateImmediately)
                self.currentSecret = newSecret
                HapticManager.notification(.success)
                ToastManager.shared.showSuccess("Secret Key Rotated")
            } catch {
                HapticManager.notification(.error)
                ToastManager.shared.showError(raw: error.localizedDescription)
            }
            isRotatingSecret = false
        }
    }

    private var snippetCode: String {
        if selectedTab == "frontend" {
            if frontendFramework == "html" {
                return """
                <!-- 1. Include Turnstile script in <head> -->
                <script src="https://challenges.cloudflare.com/turnstile/v0/api.js" async defer></script>

                <!-- 2. Place widget inside your <form> -->
                <form action="/login" method="POST">
                  <div class="cf-turnstile" data-sitekey="\(widget.sitekey)" data-theme="auto"></div>
                  <button type="submit">Submit</button>
                </form>
                """
            } else {
                return """
                // npm install @marsidev/react-turnstile
                import { Turnstile } from '@marsidev/react-turnstile';

                export default function LoginForm() {
                  return (
                    <form onSubmit={handleSubmit}>
                      <Turnstile
                        siteKey="\(widget.sitekey)"
                        onSuccess={(token) => setToken(token)}
                      />
                      <button type="submit">Log in</button>
                    </form>
                  );
                }
                """
            }
        } else {
            switch backendLang {
            case "node":
                return """
                // POST to Cloudflare Siteverify API
                const response = await fetch('https://challenges.cloudflare.com/turnstile/v0/siteverify', {
                  method: 'POST',
                  headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
                  body: new URLSearchParams({
                    secret: process.env.TURNSTILE_SECRET_KEY,
                    response: req.body['cf-turnstile-response'],
                    remoteip: req.ip
                  })
                });
                const outcome = await response.json();
                if (outcome.success) {
                  // Captcha verified!
                }
                """
            case "python":
                return """
                import requests, os

                verify_res = requests.post(
                    'https://challenges.cloudflare.com/turnstile/v0/siteverify',
                    data={
                        'secret': os.environ.get('TURNSTILE_SECRET_KEY'),
                        'response': token,
                        'remoteip': client_ip
                    }
                ).json()

                if verify_res.get('success'):
                    # Captcha token is valid
                """
            case "go":
                return """
                resp, err := http.PostForm("https://challenges.cloudflare.com/turnstile/v0/siteverify",
                    url.Values{
                        "secret":   {os.Getenv("TURNSTILE_SECRET_KEY")},
                        "response": {token},
                    })
                """
            default: return ""
            }
        }
    }
}

// MARK: - EditTurnstileWidgetSheetView (Inlined & Cohesive)

struct EditTurnstileWidgetSheetView: View {
    @ObservedObject var viewModel: TurnstileViewModel
    let widget: TurnstileWidget
    let onUpdated: (TurnstileWidget) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var name: String

    @State private var showingDiscardConfirm = false
    @State private var initialDraftFingerprint: String?

    /// Draft protection: swipe-to-dismiss is disabled and Cancel asks
    /// first while any editable field differs from its value when
    /// the sheet opened (captured on first appear).
    private var draftFingerprint: String {
        [
            String(describing: name),
            String(describing: domainsText),
            String(describing: mode)
        ].joined(separator: "\u{1}")
    }

    private var hasUnsavedChanges: Bool {
        initialDraftFingerprint != nil && initialDraftFingerprint != draftFingerprint
    }

    @State private var domainsText: String
    @State private var mode: String
    @State private var isSaving = false
    @State private var errorMessage: String?

    let modes = ["managed", "non-interactive", "invisible"]

    init(viewModel: TurnstileViewModel, widget: TurnstileWidget, onUpdated: @escaping (TurnstileWidget) -> Void) {
        self.viewModel = viewModel
        self.widget = widget
        self.onUpdated = onUpdated
        _name = State(initialValue: widget.name)
        _domainsText = State(initialValue: (widget.domains ?? []).joined(separator: ", "))
        _mode = State(initialValue: widget.mode ?? "managed")
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection {
                    UnifiedCardGroup {
                        LabeledFormField(title: "Widget Name", text: $name)
                            .submitLabel(.next)
                        UnifiedCardDivider()
                        DeveloperStackedFormField(
                            title: "Allowed Domains", text: $domainsText,
                            prompt: "example.com, app.example.com", keyboard: .URL, isTechnical: true
                        )
                    }
                } footer: {
                    FeatureFooter(text: "Comma or newline separated list of hostnames.")
                }

                UnifiedCardGroup {
                    DropdownMenuRow(
                        title: "Verification Mode", icon: AppSymbol.turnstile,
                        selection: mode,
                        options: modes.map { FeatureOption(value: $0, titleText: APIValueLabel.text($0)) }
                    ) { mode = $0 }
                        .unifiedCardRow()
                }

                PlanAwareErrorSection(message: errorMessage)
            }
            .keyboardDismissible()
            .navigationTitle("Edit Widget")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { if hasUnsavedChanges { showingDiscardConfirm = true } else { dismiss() } }
                        .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard !isSaving else { return }
                        isSaving = true
                        errorMessage = nil
                        Task {
                            var seen = Set<String>()
                            let domains = domainsText.components(separatedBy: CharacterSet(charactersIn: ",\n "))
                                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                                .filter { !$0.isEmpty && seen.insert($0).inserted }
                            do {
                                try await viewModel.updateWidget(
                                    sitekey: widget.sitekey,
                                    name: name.trimmingCharacters(in: .whitespaces),
                                    domains: domains,
                                    mode: mode,
                                    region: widget.region
                                )
                                let updated = TurnstileWidget(
                                    sitekey: widget.sitekey,
                                    name: name.trimmingCharacters(in: .whitespaces),
                                    mode: mode,
                                    domains: domains,
                                    region: widget.region,
                                    secret: widget.secret,
                                    createdOn: widget.createdOn,
                                    modifiedOn: widget.modifiedOn
                                )
                                onUpdated(updated)
                                HapticManager.notification(.success)
                                ToastManager.shared.showSuccess("Widget Updated")
                                dismiss()
                            } catch {
                                errorMessage = error.localizedDescription
                                HapticManager.notification(.error)
                            }
                            isSaving = false
                        }
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || domainsText.trimmingCharacters(in: .whitespaces).isEmpty || isSaving)
                }
            }
            .interactiveDismissDisabled(isSaving || hasUnsavedChanges)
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
