import SwiftUI

// MARK: - ContentView

struct ContentView: View {
    // MARK: - Properties

    @AppStorage(AppStorageKey.isLoggedIn) private var isLoggedIn = false
    @AppStorage(AppStorageKey.hasSeenOnboarding) private var hasSeenOnboarding = false
    @AppStorage(AppStorageKey.isAppLockEnabled) private var isAppLockEnabled = false
    @AppStorage(AppStorageKey.themePreference) private var themePreference = "system"
    @State private var selectedTab: AppTab = .dashboard
    @State private var tabViewResetId = UUID()
    @ObservedObject private var authManager = AppAuthManager.shared
    @ObservedObject private var networkMonitor = NetworkMonitor.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ObservedObject private var router = DeepLinkRouter.shared
    @ObservedObject private var themeManager = ThemeManager.shared

    /// Deep link received while the app was locked; opened only after a successful unlock.
    @State private var pendingDeepLink: URL?

    /// Whether the App Lock shield window must cover every window (including sheets).
    private var shouldShowLockShield: Bool {
        hasSeenOnboarding && isLoggedIn && isAppLockEnabled && (!authManager.isUnlocked || scenePhase != .active)
    }

    // MARK: - Body

    var body: some View {
        Group {
            if DemoGallery.isActive {
                // Debug-only screenshot harness; always false in Release builds.
                DemoGallery.root()
            } else if !hasSeenOnboarding {
                OnboardingView()
                    .transition(.opacity)
            } else if isLoggedIn {
                mainRootLayout
                    .transition(.opacity)
                    .id(tabViewResetId)
                    .onReceive(NotificationCenter.default.publisher(for: .localCachePurged)) { _ in
                        tabViewResetId = UUID()
                    }
                    .onReceive(NotificationCenter.default.publisher(for: .accountSwitched)) { _ in
                        router.activeDestination = nil
                        tabViewResetId = UUID()
                    }
                    .onChange(of: selectedTab) { _ in HapticManager.selection() }
                    .overlay(alignment: .top) {
                        if !networkMonitor.isConnected {
                            SolidStatusCapsule(
                                title: "Offline Mode · Showing Cached Data",
                                tone: .warning,
                                systemImage: AppSymbol.offline
                            )
                            .padding(.top, DesignTokens.Spacing.xs)
                            .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .animation(reduceMotion ? .none : DesignTokens.Motion.spring, value: networkMonitor.isConnected)
                    .overlay {
                        if isAppLockEnabled {
                            let shouldMask = !authManager.isUnlocked || scenePhase != .active

                            ZStack {
                                Rectangle()
                                    .fill(DesignTokens.Material.overlay)
                                    .ignoresSafeArea()

                                VStack(spacing: DesignTokens.Spacing.md) {
                                    Image(systemName: AppSymbol.appLock)
                                        .font(DesignTokens.Typography.title2)
                                        .dimmedSecondaryForeground(0.6)
                                        .accessibilityHidden(true)
                                    Text("App Lock")
                                        .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.semibold))
                                        .foregroundStyle(.secondary)
                                }
                                .accessibilityElement(children: .combine)
                            }
                            .contentShape(Rectangle())
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isButton)
                            .onTapGesture {
                                if !authManager.isUnlocked {
                                    HapticManager.impact(.light)
                                    authManager.authenticate()
                                }
                            }
                            .opacity(shouldMask ? 1 : 0)
                            .allowsHitTesting(!authManager.isUnlocked && scenePhase == .active)
                            .animation(reduceMotion ? .none : DesignTokens.Motion.fast, value: shouldMask)
                        }
                    }
            } else {
                LoginView()
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? .none : DesignTokens.Motion.standard, value: isLoggedIn)
        .animation(reduceMotion ? .none : DesignTokens.Motion.standard, value: hasSeenOnboarding)
        .overlay(alignment: .top) {
            ToastOverlay()
        }
        .preferredColorScheme(themePreference == "light" ? ColorScheme.light : (themePreference == "dark" ? ColorScheme.dark : nil))
        .themeAccent(themeManager.currentColor)
        .monospacedDigit()
        .onAppear {
            _ = AccountManager.shared
            WidgetDataStore.shared.notifyWidgetsToReload()
            AppLockShieldController.shared.setVisible(shouldShowLockShield)
            if isAppLockEnabled && !authManager.isUnlocked {
                authManager.authenticate()
            }
        }
        .onChange(of: shouldShowLockShield) { visible in
            AppLockShieldController.shared.setVisible(visible)
        }
        .onChange(of: authManager.isUnlocked) { unlocked in
            guard unlocked, let url = pendingDeepLink else { return }
            pendingDeepLink = nil
            DeepLinkRouter.shared.handle(url: url, currentTab: $selectedTab)
        }
        .onChange(of: scenePhase) { newPhase in
            if newPhase == .active {
                NotificationCenter.default.post(name: .appWillEnterForeground, object: nil)
                authManager.handleAppWillEnterForeground()
                Task { await WidgetSnapshotRefresher.refresh(force: false) }
            } else if newPhase == .background {
                authManager.handleAppDidEnterBackground()
                WidgetBackgroundRefresh.schedule()
            }
        }
        .onOpenURL { url in
            // Never open a deep link (e.g. from a widget) while the app is locked:
            // queue it and open it after Face ID / passcode succeeds.
            if isAppLockEnabled && !authManager.isUnlocked {
                pendingDeepLink = url
                authManager.authenticate()
            } else {
                DeepLinkRouter.shared.handle(url: url, currentTab: $selectedTab)
            }
        }
        .sheet(item: $router.activeDestination) { dest in
            NavigationStack {
                switch dest {
                case .dig:
                    toolSheet { DNSDigToolView() }
                case .trace:
                    toolSheet { CFTraceToolView() }
                case .status:
                    toolSheet { CloudflareStatusView() }
                case .ipranges:
                    toolSheet { CFIpRangesToolView() }
                case .headers:
                    toolSheet { HTTPHeaderInspectorView() }
                case .cert:
                    toolSheet { CertInspectToolView() }
                case .propagation:
                    toolSheet { DNSPropagationView() }
                case .latency:
                    toolSheet { EdgeLatencyTestView() }
                case .iplookup:
                    toolSheet { IPLookupToolView() }
                case .whois:
                    toolSheet { WhoisToolView() }
                case .cidr:
                    toolSheet { CIDRCalculatorView() }
                case .zone(let id):
                    ZoneDetailDeepLinkWrapper(zoneId: id) {
                        router.activeDestination = nil
                    }
                case .worker(let id):
                    WorkerDetailDeepLinkWrapper(workerId: id) {
                        router.activeDestination = nil
                    }
                case .pages(let id):
                    PagesDetailDeepLinkWrapper(projectId: id) {
                        router.activeDestination = nil
                    }
                }
            }
            .preferredColorScheme(themePreference == "light" ? ColorScheme.light : (themePreference == "dark" ? ColorScheme.dark : nil))
            .themeAccent(themeManager.currentColor)
            .monospacedDigit()
            .presentationDragIndicator(.visible)
        }
    }

    /// A tool opened from a deep link, with the same Done button (confirmation
    /// position, trailing) as the app's other read-only sheets.
    @ViewBuilder
    private func toolSheet<Tool: View>(@ViewBuilder tool: () -> Tool) -> some View {
        tool()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { router.activeDestination = nil }
                }
            }
    }

    // MARK: - Adaptive Layout (Compact TabView vs Regular NavigationSplitView)

    @ViewBuilder
    private var mainRootLayout: some View {
        if horizontalSizeClass == .regular {
            NavigationSplitView {
                List(selection: Binding(
                    get: { selectedTab },
                    set: { newTab in
                        if let newTab {
                            selectedTab = newTab
                            HapticManager.selection()
                        }
                    }
                )) {
                    Section {
                        NavigationLink(value: AppTab.dashboard) {
                            Label("Dashboard", systemImage: AppSymbol.tabDashboard)
                        }
                        .accessibilityIdentifier("sidebar.dashboard")
                        NavigationLink(value: AppTab.domains) {
                            Label("Domains", systemImage: AppSymbol.tabDomains)
                        }
                        .accessibilityIdentifier("sidebar.domains")
                        NavigationLink(value: AppTab.developer) {
                            Label("Platform", systemImage: AppSymbol.tabPlatform)
                        }
                        .accessibilityIdentifier("sidebar.developer")
                        NavigationLink(value: AppTab.tools) {
                            Label("Tools", systemImage: AppSymbol.tabTools)
                        }
                        .accessibilityIdentifier("sidebar.tools")
                        NavigationLink(value: AppTab.settings) {
                            Label("Settings", systemImage: AppSymbol.settings)
                        }
                        .accessibilityIdentifier("sidebar.settings")
                    }
                }
                .listStyle(.sidebar)
                .navigationTitle("Cloudns")
            } detail: {
                detailViewForTab(selectedTab)
            }
        } else {
            TabView(selection: $selectedTab) {
                DashboardView()
                    .tabItem {
                        Label("Dashboard", systemImage: AppSymbol.tabDashboard)
                    }
                    .tag(AppTab.dashboard)

                ZonesListView()
                    .tabItem {
                        Label("Domains", systemImage: AppSymbol.tabDomains)
                    }
                    .tag(AppTab.domains)

                DeveloperHubView()
                    .tabItem {
                        Label("Platform", systemImage: AppSymbol.tabPlatform)
                    }
                    .tag(AppTab.developer)

                NetworkToolsView()
                    .tabItem {
                        Label("Tools", systemImage: AppSymbol.tabTools)
                    }
                    .tag(AppTab.tools)

                SettingsView()
                    .tabItem {
                        Label("Settings", systemImage: AppSymbol.settings)
                    }
                    .tag(AppTab.settings)
            }
        }
    }

    @ViewBuilder
    private func detailViewForTab(_ tab: AppTab) -> some View {
        switch tab {
        case .dashboard:
            DashboardView()
        case .domains:
            ZonesListView()
        case .developer:
            DeveloperHubView()
        case .tools:
            NetworkToolsView()
        case .settings:
            SettingsView()
        }
    }
}

// MARK: - Preview

#Preview {
    ContentView()
}
