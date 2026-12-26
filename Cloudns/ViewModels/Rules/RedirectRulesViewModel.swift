import Combine
import Foundation
import SwiftUI

/// Single redirects (`http_request_dynamic_redirect` entry point).
/// Parameters: rules/url-forwarding/single-redirects/parameters (`from_value`: `target_url` with
/// `value` or `expression`, `status_code`, `preserve_query_string`).
@MainActor
final class RedirectRulesViewModel: RulesetPhaseViewModel {
    static let phase = RulesetPhase.singleRedirect

    func fetchRules(zoneId: String) async {
        await loadPhase(zoneId: zoneId, phase: Self.phase)
    }
}

/// Builds and reads the redirect action parameters edited by the redirect form.
enum RedirectRuleForm {
    static let statusCodes = [301, 302, 307, 308]

    static func parameters(target: String, isDynamic: Bool, statusCode: Int, preserveQueryString: Bool) -> ActionParameters {
        let trimmed = target.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetUrl = isDynamic
            ? ActionParameters.TargetUrl(value: nil, expression: trimmed)
            : ActionParameters.TargetUrl(value: trimmed, expression: nil)
        return ActionParameters(
            from_value: ActionParameters.FromValue(
                status_code: statusCode,
                target_url: targetUrl,
                preserve_query_string: preserveQueryString
            )
        )
    }

    /// Target shown in the list: the static URL, or the expression for dynamic redirects.
    static func targetDescription(of rule: WAFRule) -> String? {
        let target = rule.action_parameters?.from_value?.target_url
        return target?.value ?? target?.expression
    }
}
