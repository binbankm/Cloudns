import SwiftUI

// MARK: - LoginView

/// Sign-in with account email and Global API Key. Used on first run (with a way back to the
/// introduction) and from Accounts to add another account (with a close button).
struct LoginView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(AppStorageKey.hasSeenOnboarding) private var hasSeenOnboarding = true
    @StateObject private var viewModel = LoginViewModel()
    @FocusState private var focusedField: LoginField?

    /// Called after a successful login when adding an account; nil on the first-run screen.
    var onLoginSuccess: (() -> Void)?

    private var isAddingAccount: Bool { onLoginSuccess != nil }

    var body: some View {
        VStack(spacing: 0) {
            topBar

            ScrollView {
                VStack(alignment: .leading, spacing: LayoutSpacing.page) {
                    header

                    LoginCredentialsSection(viewModel: viewModel, focusedField: $focusedField, submit: submit)

                    if let errorMessage = viewModel.errorMessage {
                        ErrorBanner(message: errorMessage)
                    }

                    Button(action: submit) {
                        Group {
                            if viewModel.isLoading {
                                ProgressView()
                            } else {
                                Text("Log In to Dashboard")
                                    .font(.body.weight(.semibold))
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 40)
                    }
                    .accentProminentButton()
                    .controlSize(.large)
                    .disabled(!viewModel.canSubmit)
                    .accessibilityIdentifier("login-submit")

                    LoginKeyGuide()

                    ShellCaptionLabel(title: "Protected by Apple Keychain Isolation", systemImage: AppSymbol.appLock)
                        .padding(.top, 4)
                }
                .padding(.horizontal, LayoutSpacing.page)
                .padding(.bottom, 24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .task {
            NetworkPreheater.warmup()
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    focusedField = nil
                }
            }
        }
    }

    /// Brand row, title and one explanation line — the same shell shape as onboarding,
    /// without a big icon block above the form.
    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            AppBrandLabel()
            Text(isAddingAccount ? LocalizedStringKey("Add Account") : LocalizedStringKey("Log In to Cloudflare Account"))
                .font(.title3.weight(.bold))
                .foregroundStyle(.primary)
            Text(
                isAddingAccount
                    ? LocalizedStringKey("Enter your Cloudflare credentials.")
                    : LocalizedStringKey("Connect with your account email and Global API Key.")
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var topBar: some View {
        HStack {
            if isAddingAccount {
                ShellBarButton(systemImage: AppSymbol.close, accessibilityLabel: "Close") {
                    dismiss()
                }
            } else {
                ShellBarButton(title: "Introduction", systemImage: AppSymbol.back) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        hasSeenOnboarding = false
                    }
                }
            }
            Spacer()
        }
        .padding(.horizontal, LayoutSpacing.page)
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
