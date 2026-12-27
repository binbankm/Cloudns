import SwiftUI

// MARK: - Credentials

/// The two login fields that move keyboard focus.
enum LoginField {
    case email
    case apiKey
}

/// "Account" group: email and Global API Key in one card, with the note that the key stays on this device.
struct LoginCredentialsSection: View {
    @ObservedObject var viewModel: LoginViewModel
    var focusedField: FocusState<LoginField?>.Binding
    let submit: () -> Void

    @State private var isShowingApiKey = false

    var body: some View {
        UnifiedCardSection(
            title: Text("Account"),
            trailing: { EmptyView() },
            content: {
                UnifiedCardGroup {
                    emailRow
                    UnifiedCardDivider()
                    apiKeyRow
                }
            },
            footer: {
                SectionFootnote(
                    text: "Your key is stored only on this device and is used to call the Cloudflare API directly."
                )
            }
        )
    }

    /// Caption over the field, so the row still says what it is once something is typed
    /// (a placeholder-only field loses its meaning, as in `LabeledFormField`).
    private func fieldLabel(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.semibold))
            .foregroundStyle(.secondary)
    }

    private var emailRow: some View {
        HStack(spacing: DesignTokens.Spacing.iconText) {
            ListRowIcon(icon: AppSymbol.email, isActive: focusedField.wrappedValue == .email || !viewModel.email.isEmpty)
            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                fieldLabel("Account Email")
                TextField(verbatimPlaceholder: "name@example.com", text: $viewModel.email)
                    .keyboardType(.emailAddress)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused(focusedField, equals: .email)
                    .submitLabel(.next)
                    .disabled(viewModel.isLoading)
                    .onSubmit { focusedField.wrappedValue = .apiKey }
                    .accessibilityLabel("Account Email")
                    .accessibilityIdentifier("login-email")
            }

            if !viewModel.email.isEmpty, focusedField.wrappedValue == .email {
                Button {
                    viewModel.email = ""
                } label: {
                    Image(systemName: AppSymbol.clearText)
                        .subtleForeground()
                        .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Touch.minimum)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear email")
            }
        }
        .unifiedCardRow()
    }

    private var apiKeyRow: some View {
        HStack(spacing: DesignTokens.Spacing.iconText) {
            ListRowIcon(icon: AppSymbol.key, isActive: focusedField.wrappedValue == .apiKey || !viewModel.apiKey.isEmpty)

            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                fieldLabel("Global API Key")
                // Dots as the prompt: the label above already names the field, so the
                // placeholder no longer repeats it.
                Group {
                    if isShowingApiKey {
                        TextField(text: $viewModel.apiKey, prompt: Text(verbatim: "••••••••••••")) {
                            Text("Global API Key")
                        }
                    } else {
                        SecureField(text: $viewModel.apiKey, prompt: Text(verbatim: "••••••••••••")) {
                            Text("Global API Key")
                        }
                        .textContentType(.none)
                    }
                }
                .keyboardType(.asciiCapable)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused(focusedField, equals: .apiKey)
                .submitLabel(.go)
                .disabled(viewModel.isLoading)
                .onSubmit(submit)
                .accessibilityLabel("Global API Key")
                .accessibilityIdentifier("login-api-key")
            }

            if viewModel.apiKey.isEmpty {
                Button("Paste") {
                    if viewModel.pasteAPIKey() {
                        HapticManager.success()
                    } else {
                        ToastManager.shared.showError("No Text on the Clipboard")
                    }
                }
                .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                .foregroundStyle(.tint)
                .frame(minHeight: DesignTokens.Touch.minimum)
                .buttonStyle(.plain)
            } else {
                Button {
                    isShowingApiKey.toggle()
                    HapticManager.selection()
                } label: {
                    Image(systemName: isShowingApiKey ? AppSymbol.conceal : AppSymbol.reveal)
                        .font(DesignTokens.Typography.subheadline)
                        .subtleForeground()
                        .frame(width: DesignTokens.Touch.minimum, height: DesignTokens.Touch.minimum)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isShowingApiKey ? Text("Hide API key") : Text("Show API key"))
                .accessibilityIdentifier("login-api-key-visibility")
            }
        }
        .unifiedCardRow()
        // A cleared key starts hidden again, so the next paste is not shown in plain text.
        .onChange(of: viewModel.apiKey) { newValue in
            if newValue.isEmpty { isShowingApiKey = false }
        }
    }
}

// MARK: - Key guide

/// Collapsible "How to Get Your Global API Key": the three dashboard steps from Cloudflare's docs
/// (My Profile → API Tokens → API Keys → Global API Key → View). Collapsed by default. The identity
/// check Cloudflare shows before revealing the key is not named, because it differs between accounts.
struct LoginKeyGuide: View {
    @State private var isExpanded = false

    private static let steps: [(symbol: String, text: LocalizedStringKey)] = [
        (AppSymbol.step1, "Sign in to the Cloudflare dashboard, tap your avatar at the top right, then choose My Profile."),
        (AppSymbol.step2, "Open the API Tokens page."),
        (AppSymbol.step3, "In the API Keys section, tap View next to Global API Key, complete the check Cloudflare asks for, then copy the key.")
    ]

    var body: some View {
        UnifiedCardGroup {
            Button {
                HapticManager.selection()
                withAnimation(DesignTokens.Motion.standard) { isExpanded.toggle() }
            } label: {
                HStack(spacing: DesignTokens.Spacing.iconText) {
                    ListRowIcon(icon: AppSymbol.documentation)
                    Text("How to Get Your Global API Key")
                        .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: AppSymbol.collapse)
                        .font(DesignTokens.Typography.caption.weight(DesignTokens.Weight.semibold))
                        .subtleForeground()
                        .rotationEffect(.degrees(isExpanded ? 0 : 180))
                }
                .unifiedCardRow()
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("login-key-guide")

            if isExpanded {
                UnifiedCardDivider()
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.lg) {
                    ForEach(Array(Self.steps.enumerated()), id: \.offset) { _, step in
                        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.iconText) {
                            // The symbol table's numbered glyphs, in the same icon column
                            // as the guide's own row icon, instead of a hand-drawn circle.
                            Image(systemName: step.symbol)
                                .font(DesignTokens.Typography.body)
                                .foregroundStyle(.tint)
                                .frame(width: DesignTokens.Icon.Spec.listRow.columnWidth)
                                .accessibilityHidden(true)
                            Text(step.text)
                                .font(DesignTokens.Typography.footnote)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let url = CloudflareDocs.apiTokensDashboard {
                        Link(destination: url) {
                            Label("Open API Tokens Page", systemImage: AppSymbol.externalLink)
                                .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.medium))
                        }
                        .padding(.leading, DesignTokens.Icon.Spec.listRow.columnWidth + DesignTokens.Spacing.iconText)
                        .frame(minHeight: DesignTokens.Touch.minimum)
                    }
                }
                .padding(.horizontal, DesignTokens.Spacing.cardPadding)
                .padding(.vertical, DesignTokens.Spacing.lg)
            }
        }
    }
}
