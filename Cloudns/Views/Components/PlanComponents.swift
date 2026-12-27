import SwiftUI

// MARK: - PlanBadge

/// Plan tier label, always visible. The text names the lowest tier the
/// feature is available from — "Free+" / "Pro+" / "Business+" /
/// "Enterprise" / "Paid Add-on" — never the zone's current plan, so a
/// "Free+" badge on a Pro zone cannot be read as "this zone is Free".
/// The tone says whether this zone's plan includes it (green), needs an
/// upgrade or add-on (amber), or the plan is unknown (gray — an unknown
/// plan never gets the green "included" look, even for all-plans features).
struct PlanBadge: View {
    let feature: CloudflareFeature
    let zoneId: String

    @ObservedObject private var store = ZonePlanStore.shared

    var body: some View {
        let tier = store.tier(for: zoneId)
        let status = CloudflareFeatureCatalog.status(feature, tier: tier)
        Text(verbatim: title)
            .capsuleBadge(tone(for: status, tier: tier))
            .accessibilityLabel(Text(verbatim: accessibilityTitle(tier: tier)))
    }

    private var title: String {
        switch CloudflareFeatureCatalog.spec(feature).availability {
        case .allPlans:
            return "\(PlanTier.free.displayName)+"
        case .minimum(let tier):
            // Enterprise is the top tier; "Enterprise+" would promise a tier above it.
            return tier == .enterprise ? tier.displayName : "\(tier.displayName)+"
        case .paidAddOn:
            return String(localized: "Paid Add-on")
        }
    }

    private func accessibilityTitle(tier: PlanTier) -> String {
        let requirement: String
        switch CloudflareFeatureCatalog.spec(feature).availability {
        case .allPlans:
            requirement = String(localized: "Available from the \(PlanTier.free.displayName) plan")
        case .minimum(let required):
            requirement = String(localized: "Available from the \(required.displayName) plan")
        case .paidAddOn:
            requirement = String(localized: "Paid Add-on")
        }
        guard tier.isKnown else {
            return "\(requirement). \(PlanTier.unknown.displayName)"
        }
        return requirement
    }

    private func tone(for status: FeatureStatus, tier: PlanTier) -> BadgeTone {
        guard tier.isKnown else { return .neutral }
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
                    .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold))
                    .padding(.vertical, DesignTokens.Spacing.xxs)
                    .contentShape(Rectangle())
            }
        }
    }
}

// MARK: - QuotaSection

/// "Used n / limit" card for rule pages. When the plan is unknown only the used count is shown.
struct QuotaSection: View {
    @Environment(\.themeAccent) private var themeAccent
    let usage: QuotaUsage
    let tier: PlanTier
    /// When `false` the limit is informational only (e.g. counting rules are not fully documented).
    var enforced: Bool = true
    var note: LocalizedStringKey?

    var body: some View {
        if !usage.isLimitKnown || note != nil {
            UnifiedCardSection {
                UnifiedCardGroup { content.unifiedCardRow() }
            } footer: {
                VStack(alignment: .leading, spacing: DesignTokens.Spacing.xxs) {
                    if !usage.isLimitKnown {
                        FeatureFooter(text: "Plan limit unknown. Cloudflare decides when a rule is created.")
                    }
                    if let note {
                        FeatureFooter(text: note)
                    }
                }
            }
        } else {
            UnifiedCardGroup { content.unifiedCardRow() }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            HStack {
                Text("Plan Quota")
                    .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.medium))
                Spacer()
                Text(usageText)
                    .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold).monospacedDigit())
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
                    .font(DesignTokens.Typography.footnote)
                    .foregroundStyle(.secondary)
                    .lineSpacing(DesignTokens.Typography.lineSpacing)
                    .fixedSize(horizontal: false, vertical: true)
                CloudflareUpgradeLink()
            }
        }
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
            UnifiedCardGroup { PlanRestrictionContent(message: message).unifiedCardRow() }
        }
    }
}

/// Error card for sheets: always shows the error; adds the plan explanation and upgrade link when relevant.
struct PlanAwareErrorSection: View {
    let message: String?

    var body: some View {
        if let message, !message.isEmpty {
            UnifiedCardGroup {
                if PlanErrorTranslator.isPlanRestriction(message) {
                    PlanRestrictionContent(message: message).unifiedCardRow()
                } else {
                    HStack(spacing: DesignTokens.Spacing.md) {
                        Image(systemName: AppSymbol.warning)
                            .foregroundStyle(StatusTone.error.textColor)
                        ErrorMessageText(message, font: .caption, alignment: .leading)
                            .foregroundStyle(StatusTone.error.textColor)
                    }
                    .unifiedCardRow()
                }
            }
        }
    }
}

struct PlanRestrictionContent: View {
    let message: String
    /// Icon column scales with Dynamic Type exactly like `ListRowIcon`
    /// (capped at 1.5×), so the explanation, Details and upgrade link below
    /// all start in the same text column.
    @ScaledMetric(relativeTo: .body) private var scaledIconColumn: CGFloat = DesignTokens.Icon.Spec.listRow.columnWidth

    private var iconColumn: CGFloat {
        min(max(scaledIconColumn, DesignTokens.Icon.Spec.listRow.columnWidth),
            DesignTokens.Icon.Spec.listRow.columnWidth * 1.5)
    }

    private var isNotEnabled: Bool {
        CloudflareErrorPresenter.codes(in: message)
            .contains { CloudflareErrorPresenter.notEnabledCodes.contains($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.md) {
            HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.iconText) {
                Image(systemName: AppSymbol.lock)
                    .font(DesignTokens.Typography.subheadline.weight(DesignTokens.Weight.medium))
                    .foregroundStyle(StatusTone.warning.textColor)
                    .frame(width: iconColumn)
                    .accessibilityHidden(true)
                // For a not-enabled feature the presenter's summary already
                // says what to do; the generic plan explanation would repeat it.
                if isNotEnabled {
                    ErrorMessageText(message, font: .subheadline, alignment: .leading)
                } else {
                    Text(PlanErrorTranslator.localizedExplanation)
                        .font(DesignTokens.Typography.subheadline)
                        .lineSpacing(DesignTokens.Typography.lineSpacing)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !isNotEnabled {
                // Cloudflare's long English original stays folded under Details,
                // indented into the explanation's text column like the link.
                ErrorMessageText(message, font: .footnote, alignment: .leading)
                    .iconColumnTextIndent()
                CloudflareUpgradeLink()
                    .iconColumnTextIndent()
            }
            // Not-enabled (1404/1456): the summary already says to enable the
            // product in the dashboard; an "Upgrade" link would send the user
            // to change plan tier, which does not enable anything.
        }
    }
}

// MARK: - Setting gate

/// One plan/lock notice row: footnote glyph centred in the scaled list-row
/// icon column, text starting where row titles start. Shared by the setting
/// gate below and `RegexPlanNotice`, so every lock hint lines up the same.
struct PlanNoticeRow: View {
    let text: Text
    let systemImage: String
    let iconColor: Color
    let textColor: Color
    @ScaledMetric(relativeTo: .body) private var scaledIconColumn: CGFloat = DesignTokens.Icon.Spec.listRow.columnWidth

    private var iconColumn: CGFloat {
        min(max(scaledIconColumn, DesignTokens.Icon.Spec.listRow.columnWidth),
            DesignTokens.Icon.Spec.listRow.columnWidth * 1.5)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignTokens.Spacing.iconText) {
            Image(systemName: systemImage)
                .font(DesignTokens.Typography.footnote.weight(DesignTokens.Weight.semibold))
                .foregroundStyle(iconColor)
                .frame(width: iconColumn)
                .accessibilityHidden(true)
            text
                .foregroundStyle(textColor)
                .lineSpacing(DesignTokens.Typography.lineSpacing)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: DesignTokens.Spacing.none)
        }
        .font(DesignTokens.Typography.footnote)
    }
}

/// Lock / couldn't-read notice under a gated row. The gate wraps the row after
/// `unifiedCardRow()` padding, so the notice carries the same card padding
/// itself — otherwise it sticks to the card's left edge while the row above
/// starts 16 points in.
private struct GateNoticeRow: View {
    let text: Text
    let systemImage: String
    let color: Color

    var body: some View {
        PlanNoticeRow(text: text, systemImage: systemImage, iconColor: color, textColor: color)
            .padding(.horizontal, DesignTokens.Spacing.cardPadding)
            .padding(.bottom, DesignTokens.Spacing.lg)
    }
}

/// Indents content into the text column of an icon row above it (scaled icon
/// column + icon-text gap, capped like `ListRowIcon`), e.g. an upgrade link
/// under a locked feature row.
private struct IconColumnTextIndent: ViewModifier {
    @ScaledMetric(relativeTo: .body) private var scaledIconColumn: CGFloat = DesignTokens.Icon.Spec.listRow.columnWidth

    private var iconColumn: CGFloat {
        min(max(scaledIconColumn, DesignTokens.Icon.Spec.listRow.columnWidth),
            DesignTokens.Icon.Spec.listRow.columnWidth * 1.5)
    }

    func body(content: Content) -> some View {
        content.padding(.leading, iconColumn + DesignTokens.Spacing.iconText)
    }
}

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
        VStack(alignment: .leading, spacing: DesignTokens.Spacing.sm) {
            content
                .disabled(lock != nil || unreadable)
            if unreadable {
                // The value shown is not Cloudflare's: block edits so nothing is written over an unknown state.
                GateNoticeRow(
                    text: Text("Couldn't load the current value. Pull to refresh."),
                    systemImage: StatusTone.warning.symbol,
                    color: StatusTone.warning.textColor
                )
            } else if let lock {
                GateNoticeRow(
                    text: Text(verbatim: lock.message),
                    systemImage: AppSymbol.lock,
                    color: Color.secondary
                )
            }
        }
        .task {
            await store.ensureLoaded(zoneId: zoneId)
        }
    }
}

extension View {
    /// Indents into the text column of the icon row above (see `IconColumnTextIndent`).
    func iconColumnTextIndent() -> some View {
        modifier(IconColumnTextIndent())
    }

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
