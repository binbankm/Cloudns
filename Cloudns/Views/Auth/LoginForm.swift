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
        VStack(alignment: .leading, spacing: 6) {
            // SectionHeaderBar pads 4 pt itself; the rest aligns it with the card content.
            SectionHeaderBar("Account")
                .padding(.horizontal, LayoutSpacing.cardPadding - 4)

            VStack(spacing: 0) {
                emailRow
                CardRowDivider()
                apiKeyRow
            }
            .adaptiveCardSurface()

            SectionFootnote(
                text: "Your key is stored only on this device and is used to call the Cloudflare API directly."
            )
            .padding(.horizontal, LayoutSpacing.cardPadding)
        }
    }

    /// Caption over the field, so the row still says what it is once something is typed
    /// (a placeholder-only field loses its meaning, as in `LabeledFormField`).
    private func fieldLabel(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    private var emailRow: some View {
        HStack(spacing: LayoutSpacing.iconText) {
            ListRowIcon(icon: AppSymbol.email, isActive: focusedField.wrappedValue == .email || !viewModel.email.isEmpty)
            VStack(alignment: .leading, spacing: 2) {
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
                        .frame(width: LayoutSpacing.minTapTarget, height: LayoutSpacing.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear email")
            }
        }
        .padding(.leading, LayoutSpacing.cardPadding)
        .padding(.trailing, 4)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
    }

    private var apiKeyRow: some View {
        HStack(spacing: LayoutSpacing.iconText) {
            ListRowIcon(icon: AppSymbol.key, isActive: focusedField.wrappedValue == .apiKey || !viewModel.apiKey.isEmpty)

            VStack(alignment: .leading, spacing: 2) {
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
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.tint)
                .frame(minHeight: LayoutSpacing.minTapTarget)
                .padding(.trailing, 10)
                .buttonStyle(.plain)
            } else {
                Button {
                    isShowingApiKey.toggle()
                    HapticManager.selection()
                } label: {
                    Image(systemName: isShowingApiKey ? AppSymbol.conceal : AppSymbol.reveal)
                        .font(.subheadline)
                        .subtleForeground()
                        .frame(width: LayoutSpacing.minTapTarget, height: LayoutSpacing.minTapTarget)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isShowingApiKey ? Text("Hide API key") : Text("Show API key"))
                .accessibilityIdentifier("login-api-key-visibility")
            }
        }
        .padding(.leading, LayoutSpacing.cardPadding)
        .padding(.trailing, 4)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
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
        VStack(alignment: .leading, spacing: 0) {
            Button {
                HapticManager.selection()
                withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
            } label: {
                HStack(spacing: LayoutSpacing.iconText) {
                    ListRowIcon(icon: AppSymbol.documentation)
                    Text("How to Get Your Global API Key")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: AppSymbol.collapse)
                        .font(.caption.weight(.semibold))
                        .subtleForeground()
                        .rotationEffect(.degrees(isExpanded ? 0 : 180))
                }
                .padding(.horizontal, LayoutSpacing.cardPadding)
                .frame(minHeight: 50)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("login-key-guide")

            if isExpanded {
                CardRowDivider()
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(Self.steps.enumerated()), id: \.offset) { _, step in
                        HStack(alignment: .firstTextBaseline, spacing: LayoutSpacing.iconText) {
                            // The symbol table's numbered glyphs, in the same icon column
                            // as the guide's own row icon, instead of a hand-drawn circle.
                            Image(systemName: step.symbol)
                                .font(.body)
                                .foregroundStyle(.tint)
                                .frame(width: IconSpec.listRow.columnWidth)
                                .accessibilityHidden(true)
                            Text(step.text)
                                .font(.footnote)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let url = CloudflareDocs.apiTokensDashboard {
                        Link(destination: url) {
                            Label("Open API Tokens Page", systemImage: AppSymbol.externalLink)
                                .font(.footnote.weight(.medium))
                        }
                        .padding(.leading, IconSpec.listRow.columnWidth + LayoutSpacing.iconText)
                        .frame(minHeight: LayoutSpacing.minTapTarget)
                    }
                }
                .padding(.horizontal, LayoutSpacing.cardPadding)
                .padding(.vertical, 12)
            }
        }
        .adaptiveCardSurface()
    }
}
