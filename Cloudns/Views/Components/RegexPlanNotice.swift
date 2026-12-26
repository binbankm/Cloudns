import SwiftUI

// MARK: - Regex operator plan check

enum RuleExpressionRegex {
    /// Whether a Rules language expression uses the regex operator (`matches` or its `~` form).
    /// Ignores text inside double-quoted string literals.
    static func usesRegex(_ expression: String) -> Bool {
        var outside = ""
        var inString = false
        var escaped = false
        for char in expression {
            if inString {
                if escaped {
                    escaped = false
                } else if char == "\\" {
                    escaped = true
                } else if char == "\"" {
                    inString = false
                }
                continue
            }
            if char == "\"" {
                inString = true
                outside.append(" ")
            } else {
                outside.append(char)
            }
        }
        let padded = " " + outside.lowercased() + " "
        if padded.range(of: #"[\s)]matches[\s(]"#, options: .regularExpression) != nil { return true }
        return padded.range(of: #"\s~\s"#, options: .regularExpression) != nil
    }
}

/// Hint shown under a rule expression editor when the expression uses `matches` on a plan below Business.
///
/// Live API on a Free zone (2026-12-25): "the use of operator Matches is not allowed, a Business plan or a
/// WAF Advanced plan is required". Not blocked here (an add-on may allow it); Cloudflare decides.
struct RegexPlanNotice: View {
    let expression: String
    let zoneId: String

    @ObservedObject private var store = ZonePlanStore.shared

    private var showsNotice: Bool {
        guard RuleExpressionRegex.usesRegex(expression) else { return false }
        if case .requiresUpgrade = CloudflareFeatureCatalog.status(.wafRegex, tier: store.tier(for: zoneId)) {
            return true
        }
        return false
    }

    var body: some View {
        if showsNotice {
            Label {
                Text("The regex operator (matches) needs a Business plan or WAF Advanced. Cloudflare will reject it on the current plan.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } icon: {
                Image(systemName: AppSymbol.warning)
                    .foregroundStyle(StatusTone.warning.textColor)
            }
            .accessibilityElement(children: .combine)
        }
    }
}
