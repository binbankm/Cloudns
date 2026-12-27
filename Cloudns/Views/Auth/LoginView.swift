import SwiftUI

// MARK: - LoginView

/// Sign-in with account email and Global API Key. Used on first run (with a way back to the
/// introduction) and from Accounts to add another account (with a close button).
struct LoginView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.themeAccent) private var accent
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AppStorageKey.hasSeenOnboarding) private var hasSeenOnboarding = true
    @StateObject private var viewModel = LoginViewModel()
    @FocusState private var focusedField: LoginField?
    @State private var showingDiscardConfirm = false

    /// Draft protection: typed credentials are not lost to a swipe or an
    /// accidental close/back tap without confirmation.
    private var hasUnsavedChanges: Bool {
        !viewModel.email.isEmpty || !viewModel.apiKey.isEmpty
    }

    /// Called after a successful login when adding an account; nil on the first-run screen.
    var onLoginSuccess: (() -> Void)?

    private var isAddingAccount: Bool { onLoginSuccess != nil }

    var body: some View {
        VStack(spacing: DesignTokens.Spacing.none) {
            topBar

            ScrollView {
                // Same section gap as the unified card pages.
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.section) {
                    header

                    LoginCredentialsSection(viewModel: viewModel, focusedField: $focusedField, submit: submit)

                    if let errorMessage = viewModel.errorMessage {
                        ErrorBanner(message: errorMessage)
                            .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    }

                    Button(action: submit) {
                        Group {
                            if viewModel.isLoading {
                                ProgressView()
                            } else {
                                Text("Log In to Dashboard")
                                    .font(DesignTokens.Typography.body.weight(DesignTokens.Weight.semibold))
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: DesignTokens.Layout.actionButtonLabelMinHeight)
                    }
                    .accentProminentButton()
                    .controlSize(.regular)
                    .disabled(!viewModel.canSubmit)
                    .accessibilityIdentifier("login-submit")

                    LoginKeyGuide()

                    ShellCaptionLabel(title: "Protected by Apple Keychain Isolation", systemImage: AppSymbol.appLock)
                }
                .animation(reduceMotion ? .none : DesignTokens.Motion.standard, value: viewModel.errorMessage)
                .padding(.horizontal, DesignTokens.Spacing.page)
                .padding(.bottom, DesignTokens.Spacing.section)
                .frame(maxWidth: DesignTokens.Layout.authColumnWidth)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .keyboardDismissible()
        }
        .background(DesignTokens.Colors.page.ignoresSafeArea())
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(viewModel.isLoading || hasUnsavedChanges)
        .confirmationDialog("Discard Changes?", isPresented: $showingDiscardConfirm, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { exit() }
            Button("Keep Editing", role: .cancel) {}
        }
        .task {
            NetworkPreheater.warmup()
        }
    }

    /// The onboarding preview panel's theme-tinted card, reused as the login header so the
    /// two shell screens read as one flow: cloud disc, title and one explanation line,
    /// centred like the mock. The brand row stays on the onboarding top bar only.
    private var header: some View {
        VStack(spacing: DesignTokens.Spacing.lg) {
            Image(systemName: AppSymbol.cloud)
                .font(.system(size: DesignTokens.Icon.tile, weight: DesignTokens.Weight.semibold))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(accent)
                .frame(width: DesignTokens.Layout.headerIconDiameter, height: DesignTokens.Layout.headerIconDiameter)
                .background(Circle().fill(DesignTokens.Colors.card))
                .accessibilityHidden(true)
            VStack(spacing: DesignTokens.Spacing.textStack) {
                // Same title size as the onboarding pages, so the two shell screens share
                // one hierarchy.
                Text(isAddingAccount ? LocalizedStringKey("Add Account") : LocalizedStringKey("Log In to Cloudflare Account"))
                    .font(DesignTokens.Typography.title2.weight(DesignTokens.Weight.bold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
                Text(
                    isAddingAccount
                        ? LocalizedStringKey("Enter your Cloudflare credentials.")
                        : LocalizedStringKey("Connect with your account email and Global API Key.")
                )
                .font(DesignTokens.Typography.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, DesignTokens.Spacing.xl)
        .padding(.vertical, DesignTokens.Spacing.section)
        .frame(maxWidth: .infinity)
        .background(accent.opacity(DesignTokens.Opacity.subtle))
        .clipShape(RoundedRectangle(cornerRadius: DesignTokens.Radius.card, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var topBar: some View {
        HStack {
            if isAddingAccount {
                ShellBarButton(systemImage: AppSymbol.close, accessibilityLabel: "Close") {
                    requestExit()
                }
            } else {
                ShellBarButton(title: "Introduction", systemImage: AppSymbol.back) {
                    requestExit()
                }
            }
            Spacer()
        }
        .padding(.horizontal, DesignTokens.Spacing.page)
    }

    private func requestExit() {
        if hasUnsavedChanges {
            showingDiscardConfirm = true
        } else {
            exit()
        }
    }

    private func exit() {
        if isAddingAccount {
            dismiss()
        } else {
            withAnimation(DesignTokens.Motion.spring) {
                hasSeenOnboarding = false
            }
        }
    }

    private func submit() {
        focusedField = nil
        HapticManager.impact(.medium)
        Task {
            await viewModel.login(onSuccess: onLoginSuccess)
        }
    }
}

#Preview {
    LoginView()
}
