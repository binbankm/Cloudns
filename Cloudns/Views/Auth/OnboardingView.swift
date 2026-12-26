import SwiftUI

// MARK: - OnboardingView

/// First-run introduction: four pages, each a feature preview on a theme-tinted panel with a tag,
/// a one-line title and a short description. Skip or finish marks onboarding as seen.
struct OnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(AppStorageKey.hasSeenOnboarding) private var hasSeenOnboarding = false
    @ObservedObject private var authManager = AppAuthManager.shared
    @State private var currentPage = 0

    private var pages: [OnboardingPage] {
        OnboardingPage.all(biometryIcon: authManager.biometryIcon, biometryBadge: authManager.biometryBadgeText)
    }

    private var isLastPage: Bool { currentPage == pages.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            topBar

            TabView(selection: $currentPage) {
                ForEach(pages) { page in
                    OnboardingPageView(page: page)
                        .tag(page.id)
                }
            }
            .tabViewStyle(PageTabViewStyle(indexDisplayMode: .never))
            .onChange(of: currentPage) { _ in
                HapticManager.selection()
            }

            VStack(spacing: 20) {
                pageIndicator
                continueButton
            }
            // Same column cap as the login form, so the button does not stretch across
            // an iPad in landscape.
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
    }

    private var topBar: some View {
        HStack {
            AppBrandLabel()

            Spacer()

            ShellBarButton(title: "Skip") {
                completeOnboarding()
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
    }

    private var pageIndicator: some View {
        PageIndicator(count: pages.count, current: currentPage)
    }

    private var continueButton: some View {
        Button {
            advance()
        } label: {
            Label(isLastPage ? LocalizedStringKey("Get Started") : LocalizedStringKey("Continue"),
                  systemImage: isLastPage ? AppSymbol.select : AppSymbol.next)
                .labelStyle(TrailingIconLabelStyle())
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
                .frame(minHeight: 40)
        }
        .accentProminentButton()
        .controlSize(.large)
    }

    private func advance() {
        guard !isLastPage else {
            HapticManager.impact(.medium)
            completeOnboarding()
            return
        }
        HapticManager.impact(.light)
        withAnimation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.35, dampingFraction: 0.75)) {
            currentPage += 1
        }
    }

    private func completeOnboarding() {
        withAnimation(reduceMotion ? .none : .easeInOut(duration: 0.3)) {
            hasSeenOnboarding = true
        }
        dismiss()
    }
}
