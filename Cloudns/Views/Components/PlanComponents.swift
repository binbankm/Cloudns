import SwiftUI

// MARK: - PlanBadge

/// Unified plan label driven by the zone's real plan:
/// "Available" / "Requires Pro" (etc.) / "Paid Add-on". Replaces hard-coded FREE/PRO/ADD-ON labels.
struct PlanBadge: View {
    let feature: CloudflareFeature
    let zoneId: String

    @ObservedObject private var store = ZonePlanStore.shared

    var body: some View {
        let status = CloudflareFeatureCatalog.status(feature, tier: store.tier(for: zoneId))
        Text(title(for: status))
            .capsuleBadge(tone(for: status))
            .accessibilityLabel(Text(title(for: status)))
    }

    private func title(for status: FeatureStatus) -> String {
        switch status {
        case .available:
            return String(localized: "Available")
        case .requiresAddOn:
            return String(localized: "Paid Add-on")
        case .requiresUpgrade(let tier), .requirementUnverified(let tier):
            return String(localized: "Requires \(tier.displayName)")
        }
    }

    private func tone(for status: FeatureStatus) -> BadgeTone {
        switch status {
        case .available: return .success
        case .requiresAddOn: return .warning
        case .requiresUpgrade: return .warning
        case .requirementUnverified: return .neutral
        }
    }
}

// MARK: - UpgradeLink

/// "Upgrade on Cloudflare" link to the official dashboard.
struct CloudflareUpgradeLink: View {
    var body: some View {
        if let url = CloudflareUpgradeLinks.dashboard {
            Link(destination: url) {
                Label("Upgrade on Cloudflare", systemImage: AppSymbol.upgrade)
                    .font(.footnote.weight(.semibold))
            }
        }
    }
}

// MARK: - QuotaSection

/// "Used n / limit" section for rule pages. When the plan is unknown only the used count is shown.
struct QuotaSection: View {
    @Environment(\.themeAccent) private var themeAccent
    let usage: QuotaUsage
    let tier: PlanTier
    /// When `false` the limit is informational only (e.g. counting rules are not fully documented).
    var enforced: Bool = true
    var note: LocalizedStringKey?

    var body: some View {
        if !usage.isLimitKnown || note != nil {
            Section {
                content
            } footer: {
                VStack(alignment: .leading, spacing: 2) {
                    if !usage.isLimitKnown {
                        FeatureFooter(text: "Plan limit unknown. Cloudflare decides when a rule is created.")
                    }
                    if let note {
                        FeatureFooter(text: note)
                    }
                }
            }
        } else {
            Section {
                content
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Plan Quota")
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text(usageText)
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(usage.isFull && enforced ? StatusTone.warning.textColor : Color.secondary)
            }
            if let fraction = usage.fraction {
                ProgressView(value: fraction)
                    .tint(usage.isFull ? StatusTone.warning.color : themeAccent)
            }
            // The reached state stays in the card with its upgrade link (state + action);
            // plain explanations move to the section footer below.
            if usage.isFull && enforced {
                Text("Quota reached on the current plan (\(tier.displayName)). Delete a rule or upgrade to add more.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                CloudflareUpgradeLink()
            }
        }
        .padding(.vertical, 2)
    }

    private var usageText: String {
        if let limit = usage.limit {
            return String(localized: "Used \(usage.used) / \(limit)")
        }
        return String(localized: "Used \(usage.used)")
    }
}

// MARK: - PlanRestrictionSection

/// Shown only when an error message looks like a plan restriction: localized explanation,
/// the original Cloudflare message and an upgrade link.
struct PlanRestrictionSection: View {
    let message: String?

    var body: some View {
        if let message, PlanErrorTranslator.isPlanRestriction(message) {
            Section {
                PlanRestrictionContent(message: message)
            }
        }
    }
}

/// Error section for sheets: always shows the error; adds the plan explanation and upgrade link when relevant.
struct PlanAwareErrorSection: View {
    let message: String?

    var body: some View {
        if let message, !message.isEmpty {
            Section {
                if PlanErrorTranslator.isPlanRestriction(message) {
                    PlanRestrictionContent(message: message)
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: AppSymbol.warning)
                            .foregroundStyle(StatusTone.error.textColor)
                        ErrorMessageText(message, font: .caption, alignment: .leading)
                            .foregroundStyle(StatusTone.error.textColor)
                    }
                }
            }
        }
    }
}

struct PlanRestrictionContent: View {
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: AppSymbol.lock)
                    .foregroundStyle(StatusTone.warning.textColor)
                Text(PlanErrorTranslator.localizedExplanation)
                    .font(.subheadline)
            }
            Text(verbatim: message)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            CloudflareUpgradeLink()
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Setting gate

/// Disables a zone setting control when Cloudflare reports `editable: false` (or, if not reported,
/// when the documented catalog says the known plan cannot change it) and explains why.
struct ZoneSettingGateModifier: ViewModifier {
    let settingId: String
    let zoneId: String

    @ObservedObject private var store = ZonePlanStore.shared
    @ObservedObject private var reads = ZoneSettingReadStatus.shared

    func body(content: Content) -> some View {
        let lock = store.settingLock(settingId, zoneId: zoneId)
        let unreadable = reads.didFail(settingId, zoneId: zoneId)
        VStack(alignment: .leading, spacing: 4) {
            content
                .disabled(lock != nil || unreadable)
            if unreadable {
                // The value shown is not Cloudflare's: block edits so nothing is written over an unknown state.
                Label {
                    Text("Couldn't load the current value. Pull to refresh.")
                } icon: {
                    Image(systemName: StatusTone.warning.symbol)
                }
                .font(.caption)
                .foregroundStyle(StatusTone.warning.textColor)
            } else if let lock {
                Label {
                    Text(verbatim: lock.message)
                } icon: {
                    Image(systemName: AppSymbol.lock)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .task {
            await store.ensureLoaded(zoneId: zoneId)
        }
    }
}

extension View {
    /// Applies plan-based editability to a zone setting row.
    func zoneSettingGate(_ settingId: String, zoneId: String) -> some View {
        modifier(ZoneSettingGateModifier(settingId: settingId, zoneId: zoneId))
    }

    /// Loads the zone plan (cached) when the view appears.
    func loadsZonePlan(_ zoneId: String) -> some View {
        task {
            await ZonePlanStore.shared.ensureLoaded(zoneId: zoneId)
        }
    }
}
