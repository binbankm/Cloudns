import SwiftUI

// MARK: - DNSPreset Model

struct DNSPresetItem: Identifiable {
    let id = UUID()
    let type: String
    let nameSuffix: String
    let content: String
    let priority: Int?
    let proxied: Bool
    let ttl: Int
    let comment: String?
}

struct DNSPresetGroup: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let category: String
    let items: [DNSPresetItem]
}

// MARK: - Preset Library Definitions

enum DNSPresetLibrary {
    static func getPresets(zoneName: String) -> [DNSPresetGroup] {
        emailPresets(zoneName: zoneName) + hostingPresets(zoneName: zoneName)
    }

    private static func emailPresets(zoneName: String) -> [DNSPresetGroup] {
        chinaEmailPresets(zoneName: zoneName) + globalEmailPresets(zoneName: zoneName)
    }

    private static func chinaEmailPresets(zoneName: String) -> [DNSPresetGroup] {
        [
            DNSPresetGroup(
                id: "tencent_exmail",
                title: "Tencent Exmail",
                subtitle: "Tencent enterprise email MX & SPF records",
                icon: AppSymbol.email,
                category: "Enterprise Email",
                items: [
                    DNSPresetItem(
                        type: "MX",
                        nameSuffix: "@",
                        content: "mxbiz1.qq.com",
                        priority: 5,
                        proxied: false,
                        ttl: 1,
                        comment: "Tencent Exmail Primary"
                    ),
                    DNSPresetItem(
                        type: "MX",
                        nameSuffix: "@",
                        content: "mxbiz2.qq.com",
                        priority: 10,
                        proxied: false,
                        ttl: 1,
                        comment: "Tencent Exmail Secondary"
                    ),
                    spf(include: "spf.mail.qq.com", comment: "Tencent Exmail SPF")
                ]
            ),
            DNSPresetGroup(
                id: "feishu_mail",
                title: "Feishu / Lark Mail",
                subtitle: "Feishu enterprise email MX & SPF records",
                icon: AppSymbol.send,
                category: "Enterprise Email",
                items: [
                    DNSPresetItem(type: "MX", nameSuffix: "@", content: "mx.feishu.cn", priority: 5, proxied: false, ttl: 1, comment: "Feishu Mail Primary"),
                    spf(include: "spf.feishu.cn", comment: "Feishu Mail SPF")
                ]
            ),
            DNSPresetGroup(
                id: "netease_mail",
                title: "NetEase Qiye Mail",
                subtitle: "163 NetEase enterprise email MX & SPF",
                icon: AppSymbol.emailBadge,
                category: "Enterprise Email",
                items: [
                    DNSPresetItem(
                        type: "MX",
                        nameSuffix: "@",
                        content: "mxhz01.qiye.163.com",
                        priority: 5,
                        proxied: false,
                        ttl: 1,
                        comment: "NetEase Mail Primary"
                    ),
                    DNSPresetItem(
                        type: "MX",
                        nameSuffix: "@",
                        content: "mxhz02.qiye.163.com",
                        priority: 10,
                        proxied: false,
                        ttl: 1,
                        comment: "NetEase Mail Secondary"
                    ),
                    spf(include: "spf.163.com", comment: "NetEase Mail SPF")
                ]
            )
        ]
    }

    private static func globalEmailPresets(zoneName: String) -> [DNSPresetGroup] {
        [
            DNSPresetGroup(
                id: "google_workspace",
                title: "Google Workspace",
                subtitle: "Gmail custom domain routing & SPF",
                icon: AppSymbol.google,
                category: "Enterprise Email",
                items: [
                    DNSPresetItem(type: "MX", nameSuffix: "@", content: "smtp.google.com", priority: 1, proxied: false, ttl: 1, comment: "Google Workspace MX"),
                    spf(include: "_spf.google.com", comment: "Google Workspace SPF")
                ]
            ),
            DNSPresetGroup(
                id: "microsoft_365",
                title: "Microsoft 365",
                subtitle: "Outlook custom domain SPF & autodiscover",
                icon: AppSymbol.company,
                category: "Enterprise Email",
                items: [
                    spf(include: "spf.protection.outlook.com", policy: "-all", comment: "Microsoft 365 SPF"),
                    DNSPresetItem(
                        type: "CNAME",
                        nameSuffix: "autodiscover",
                        content: "autodiscover.outlook.com",
                        priority: nil,
                        proxied: false,
                        ttl: 1,
                        comment: "Outlook Autodiscover"
                    )
                ]
            ),
            DNSPresetGroup(
                id: "icloud_mail",
                title: "iCloud+ Custom Domain",
                subtitle: "Apple iCloud+ email MX & SPF",
                icon: AppSymbol.apple,
                category: "Enterprise Email",
                items: [
                    DNSPresetItem(
                        type: "MX",
                        nameSuffix: "@",
                        content: "mx01.mail.icloud.com",
                        priority: 10,
                        proxied: false,
                        ttl: 1,
                        comment: "iCloud Mail Primary"
                    ),
                    DNSPresetItem(
                        type: "MX",
                        nameSuffix: "@",
                        content: "mx02.mail.icloud.com",
                        priority: 10,
                        proxied: false,
                        ttl: 1,
                        comment: "iCloud Mail Secondary"
                    ),
                    spf(include: "icloud.com", comment: "iCloud Mail SPF")
                ]
            )
        ]
    }

    private static func hostingPresets(zoneName: String) -> [DNSPresetGroup] {
        [
            DNSPresetGroup(
                id: "github_pages",
                title: "GitHub Pages",
                subtitle: "4 Apex IPv4 addresses for fast GitHub Pages CDN",
                icon: AppSymbol.domain,
                category: "Web Hosting",
                items: [
                    DNSPresetItem(type: "A", nameSuffix: "@", content: "185.199.108.153", priority: nil, proxied: false, ttl: 1, comment: "GitHub Pages"),
                    DNSPresetItem(type: "A", nameSuffix: "@", content: "185.199.109.153", priority: nil, proxied: false, ttl: 1, comment: "GitHub Pages"),
                    DNSPresetItem(type: "A", nameSuffix: "@", content: "185.199.110.153", priority: nil, proxied: false, ttl: 1, comment: "GitHub Pages"),
                    DNSPresetItem(type: "A", nameSuffix: "@", content: "185.199.111.153", priority: nil, proxied: false, ttl: 1, comment: "GitHub Pages")
                ]
            ),
            DNSPresetGroup(
                id: "vercel",
                title: "Vercel",
                subtitle: "Apex A record pointing to 76.76.21.21",
                icon: AppSymbol.triangle,
                category: "Web Hosting",
                items: [
                    DNSPresetItem(type: "A", nameSuffix: "@", content: "76.76.21.21", priority: nil, proxied: false, ttl: 1, comment: "Vercel Apex")
                ]
            ),
            DNSPresetGroup(
                id: "dmarc_quarantine",
                title: "DMARC Protection",
                subtitle: "Prevent email spoofing with quarantine policy",
                icon: AppSymbol.waf,
                category: "Security & Anti-Spoof",
                items: [
                    DNSPresetItem(
                        type: "TXT",
                        nameSuffix: "_dmarc",
                        content: "v=DMARC1; p=quarantine; pct=100",
                        priority: nil,
                        proxied: false,
                        ttl: 1,
                        comment: "DMARC Policy"
                    )
                ]
            )
        ]
    }

    /// An SPF TXT record on the apex that authorises one provider's mail servers.
    private static func spf(include: String, policy: String = "~all", comment: String) -> DNSPresetItem {
        DNSPresetItem(type: "TXT", nameSuffix: "@", content: "v=spf1 include:\(include) \(policy)", priority: nil, proxied: false, ttl: 1, comment: comment)
    }
}

// MARK: - DNSPresetsSheetView

// Apple HIG Compliant 1-Click DNS Presets (iOS 16.0+)

struct DNSPresetsSheetView: View {
    let zoneName: String
    let zoneId: String
    @ObservedObject var viewModel: DNSRecordsViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedGroup: DNSPresetGroup?
    @State private var isApplying = false
    /// Records already created by a partially failed apply (keyed by content,
    /// since preset items get fresh UUIDs on every rebuild), so retrying does
    /// not try to create them again and report them as failures.
    @State private var appliedItemKeys: Set<String> = []

    private func appliedKey(group: DNSPresetGroup, item: DNSPresetItem) -> String {
        "\(group.id)|\(item.type)|\(item.nameSuffix)|\(item.content)"
    }

    /// Scales with Dynamic Type so the content column stays aligned.
    @ScaledMetric(relativeTo: .caption2) private var typeColumnWidth: CGFloat = DesignTokens.Layout.dnsTypeColumnWidth

    private var presets: [DNSPresetGroup] {
        DNSPresetLibrary.getPresets(zoneName: zoneName)
    }

    private var categories: [String] {
        // Fixed order (email, hosting, security), not alphabetical.
        ["Enterprise Email", "Web Hosting", "Security & Anti-Spoof"]
            .filter { category in presets.contains { $0.category == category } }
    }

    var body: some View {
        NavigationStack {
            UnifiedCardPage {
                ForEach(categories, id: \.self) { category in
                    let categoryPresets = presets.filter { $0.category == category }
                    UnifiedCardSection(title: Text(LocalizedStringKey(category))) {
                        UnifiedCardGroup {
                            ForEach(Array(categoryPresets.enumerated()), id: \.element.id) { index, preset in
                                Button {
                                    HapticManager.selection()
                                    selectedGroup = preset
                                } label: {
                                    HStack(spacing: DesignTokens.Spacing.md) {
                                        IconListRow(
                                            title: Text(LocalizedStringKey(preset.title)),
                                            subtitle: Text(LocalizedStringKey(preset.subtitle)),
                                            systemImage: preset.icon
                                        ) {
                                            Text("\(preset.items.count) records")
                                                .capsuleBadge(.neutral)
                                        }
                                        RowChevron()
                                    }
                                    .unifiedCardRow()
                                }
                                .buttonStyle(.plain)
                                if index < categoryPresets.count - 1 {
                                    UnifiedCardDivider()
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("DNS Presets")
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
            .sheet(item: $selectedGroup) { group in
                presetDetailSheet(for: group)
                    .presentationDragIndicator(.visible)
            }
        }
        .presentationDetents([.medium, .large])
        .sheetPageBackground()
        .presentationDragIndicator(.visible)
    }

    @ViewBuilder
    private func presetDetailSheet(for group: DNSPresetGroup) -> some View {
        NavigationStack {
            UnifiedCardPage {
                UnifiedCardSection(title: Text("Records to Create (\(group.items.count))")) {
                    UnifiedCardGroup {
                        ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                            VStack(alignment: .leading, spacing: DesignTokens.Spacing.xs) {
                                HStack(spacing: DesignTokens.Spacing.iconText) {
                                    // Same fixed type column and category color as DNSRecordRowView.
                                    Text(verbatim: item.type)
                                        .frame(width: min(typeColumnWidth, DesignTokens.Layout.dnsTypeColumnMaxWidth), alignment: .center)
                                        .categoryBadge(color: DNSRecordRowView.typeColor(for: item.type))

                                    Text(verbatim: item.nameSuffix == "@" ? zoneName : "\(item.nameSuffix).\(zoneName)")
                                        .font(DesignTokens.Typography.subheadline.monospaced().weight(DesignTokens.Weight.medium))
                                        .lineLimit(2)
                                        .minimumScaleFactor(DesignTokens.Typography.minimumScale)
                                        .fixedSize(horizontal: false, vertical: true)

                                    Spacer(minLength: DesignTokens.Spacing.md)

                                    if let prio = item.priority {
                                        Text("Pri \(prio)")
                                            .capsuleBadge(.neutral)
                                    }
                                }

                                Text(verbatim: item.content)
                                    .font(DesignTokens.Typography.caption.monospaced())
                                    .foregroundStyle(.secondary)
                                    .lineSpacing(DesignTokens.Typography.lineSpacingTight)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                            .unifiedCardRow()
                            if index < group.items.count - 1 {
                                UnifiedCardDivider()
                            }
                        }
                    }
                }

                ToolRunButton(
                    title: "Apply Preset to \(zoneName)",
                    runningTitle: "Adding Records…",
                    systemImage: AppSymbol.presets,
                    isRunning: isApplying
                ) {
                    Task {
                        await applyPreset(group: group)
                    }
                }
            }
            .navigationTitle(LocalizedStringKey(group.title))
            .navigationBarTitleDisplayMode(.inline)
            .presentationDragIndicator(.visible)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        selectedGroup = nil
                    }
                    .disabled(isApplying)
                }
            }
            .interactiveDismissDisabled(isApplying)
        }
    }

    private func applyPreset(group: DNSPresetGroup) async {
        isApplying = true
        HapticManager.impact(.medium)

        var successCount = group.items.filter { appliedItemKeys.contains(appliedKey(group: group, item: $0)) }.count
        for item in group.items where !appliedItemKeys.contains(appliedKey(group: group, item: item)) {
            let recordName = item.nameSuffix == "@" ? zoneName : "\(item.nameSuffix).\(zoneName)"
            let payload = DNSRecordPayload(
                type: item.type,
                name: recordName,
                content: item.content,
                ttl: item.ttl,
                proxied: item.proxied,
                priority: item.priority,
                comment: item.comment,
                data: nil
            )

            do {
                try await viewModel.addRecord(payload: payload)
                appliedItemKeys.insert(appliedKey(group: group, item: item))
                successCount += 1
            } catch {
                // Continue with remaining records
            }
        }

        isApplying = false

        if successCount == group.items.count {
            selectedGroup = nil
            ToastManager.shared.showSuccess("DNS Presets Applied (\(successCount))")
            dismiss()
        } else if successCount > 0 {
            // Partial: keep the sheet open and say so; a plain success hid the failures
            // (usually records that already exist).
            ToastManager.shared.showError("Some records could not be created (\(successCount) of \(group.items.count)). They may already exist.")
        } else {
            ToastManager.shared.showError("Failed to Apply Presets")
        }
    }
}
