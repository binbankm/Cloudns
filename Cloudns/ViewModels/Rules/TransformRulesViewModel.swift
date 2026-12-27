import Combine
import Foundation
import SwiftUI

/// Transform rules: URL rewrite (`http_request_transform`), request header
/// (`http_request_late_transform`) and response header (`http_response_headers_transform`) phases.
@MainActor
final class TransformRulesViewModel: RulesetPhaseViewModel {
    static let urlRewritePhase = RulesetPhase.urlRewrite
    static let requestHeaderPhase = RulesetPhase.requestHeaders
    static let responseHeaderPhase = RulesetPhase.responseHeaders

    let zoneId: String

    @Published var selectedPhase: String = TransformRulesViewModel.urlRewritePhase {
        didSet {
            guard oldValue != selectedPhase else { return }
            Task { await fetchTransformRules() }
        }
    }

    init(zoneId: String, wafService: WAFRulesServiceProtocol = WAFRulesService.shared) {
        self.zoneId = zoneId
        super.init(wafService: wafService)
    }

    func fetchTransformRules() async {
        await loadPhase(zoneId: zoneId, phase: selectedPhase)
    }

    /// Creates a URL rewrite rule in `http_request_transform`, whatever tab is showing.
    func createRewriteRule(expression: String, description: String, enabled: Bool, rewritePath: String, rewriteQuery: String? = nil) async -> Bool {
        await saveNewRule(
            zoneId: zoneId,
            phase: Self.urlRewritePhase,
            action: "rewrite",
            expression: expression,
            description: description,
            enabled: enabled,
            actionParameters: TransformRuleForm.rewriteParameters(path: rewritePath, query: rewriteQuery)
        )
    }

    /// Creates a header rule in the given header phase (not the phase of the visible tab).
    func createHeaderRule(phase: String, expression: String, description: String, enabled: Bool, headerName: String, operation: String, value: String?) async -> Bool {
        await saveNewRule(
            zoneId: zoneId,
            phase: phase,
            action: "rewrite",
            expression: expression,
            description: description,
            enabled: enabled,
            actionParameters: TransformRuleForm.headerParameters(name: headerName, operation: operation, value: value)
        )
    }
}

/// Builds and reads the action parameters edited by the transform rule form.
enum TransformRuleForm {
    static func rewriteParameters(path: String, query: String?) -> ActionParameters {
        var params = ActionParameters()
        let trimmedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let pathTarget = trimmedPath.isEmpty ? nil : RewriteTarget(value: trimmedPath, expression: nil)
        let queryTarget = query.flatMap { $0.isEmpty ? nil : RewriteTarget(value: $0, expression: nil) }
        params.uri = URIRewrite(path: pathTarget, query: queryTarget)
        return params
    }

    static func headerParameters(name: String, operation: String, value: String?) -> ActionParameters {
        var params = ActionParameters()
        params.headers = [name: HeaderTransform(operation: operation, value: operation == "set" || operation == "add" ? value : nil, expression: nil)]
        return params
    }

    /// Whether the form can faithfully show and rewrite the rule's action: a static path/query rewrite,
    /// or exactly one header with a static value. Anything else is edited as expression/name only.
    static func canEditAction(of rule: WAFRule, phase: String) -> Bool {
        guard let params = rule.action_parameters else { return false }
        if phase == RulesetPhase.urlRewrite {
            guard let uri = params.uri else { return false }
            return uri.path?.expression == nil && uri.query?.expression == nil
        }
        guard let headers = params.headers, headers.count == 1, let header = headers.values.first else { return false }
        return header.expression == nil
    }
}
