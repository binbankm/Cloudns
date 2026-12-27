import Foundation
import SwiftUI

// MARK: - AI Gateway logs

//
// Read-only list of one gateway's request logs:
//   GET accounts/{account_id}/ai-gateway/gateways/{gateway_id}/logs
// (developers.cloudflare.com/api/resources/ai_gateway/subresources/logs/methods/list, checked 2026-12-26).
// The endpoint lists "API Email + API Key", so the shared JSON client can read it.
//
// Only the newest page is loaded (`list`, `per_page=50`, the endpoint maximum; default order is
// `created_at` descending) instead of `listAllPages`: a gateway can hold millions of logs, and
// Cloudflare notes that paging further re-reads every earlier page, so following all pages would be
// slow and heavy for a screen that only needs recent requests.
//
// No delete action: the documented DELETE removes logs in bulk by `filters` on the whole collection
// (and how `filters` serialises in the query string is unverified); deleting a single log by id is
// not documented, so nothing destructive is offered here.

enum AIGatewayLogSpecs {
    static func logs(
        accountId: String,
        gatewayId: String,
        client: CloudflareJSONClientProtocol = CloudflareJSONClient.shared
    ) -> ResourceSpec {
        let base = "accounts/\(accountId)/ai-gateway/gateways/\(gatewayId)/logs"
        return ResourceSpec(
            title: "Gateway Logs",
            itemTitle: "Gateway Log",
            icon: AppSymbol.auditLogs,
            hintSummary: "Requests routed through this gateway, newest first. Tap a log to see its details.",
            hintDetail: "Newer accounts store gateway logs in Workers Logs, so an empty list may not mean no requests. Only the 50 most recent logs are shown.",
            docsURL: URL(string: "https://developers.cloudflare.com/ai-gateway/observability/logging/legacy-logs/"),
            emptyTitle: "No Gateway Logs",
            emptyDescription: "No logs were returned. Newer accounts store gateway logs in Workers Logs, which may not appear here.",
            rowTitle: rowTitle,
            rowSubtitle: rowSubtitle,
            detailRows: detailRows,
            api: ResourceAPI(
                list: { try await client.list(base, query: [URLQueryItem(name: "per_page", value: "50")]) }
            )
        )
    }

    // MARK: Rows

    static func rowTitle(_ item: JSONValue) -> String {
        switch (item.text(at: "provider"), item.text(at: "model")) {
        case let (provider?, model?):
            return "\(provider) / \(model)"
        case let (provider?, nil):
            return provider
        case let (nil, model?):
            return model
        case (nil, nil):
            return item.text(at: "path") ?? item.text(at: "id") ?? "—"
        }
    }

    static func rowSubtitle(_ item: JSONValue) -> String? {
        var parts: [String] = []
        if item.text(at: "status_code") == nil, let success = item["success"]?.boolValue {
            parts.append(success ? String(localized: "Success") : String(localized: "Failed"))
        }
        if item["cached"]?.boolValue == true {
            parts.append(String(localized: "Cached"))
        }
        if let statusCode = item.text(at: "status_code") {
            parts.append(statusCode)
        }
        let tokensIn = item["tokens_in"]?.intValue
        let tokensOut = item["tokens_out"]?.intValue
        if tokensIn != nil || tokensOut != nil {
            let total = (tokensIn ?? 0) + (tokensOut ?? 0)
            parts.append(String(localized: "\(total.formatted()) tokens"))
        }
        if let cost = number(at: "cost", in: item) {
            parts.append(costText(cost))
        }
        if let created = createdText(item) {
            parts.append(created)
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    static func detailRows(_ item: JSONValue) -> [(String, String)] {
        var rows: [(String, String)] = []
        func add(_ title: String, _ value: String?) {
            if let value, !value.isEmpty {
                rows.append((title, value))
            }
        }
        func addBool(_ title: String, _ path: String) {
            if let value = item[path]?.boolValue {
                rows.append((title, value ? String(localized: "Yes") : String(localized: "No")))
            }
        }

        add("ID", item.text(at: "id"))
        add("Created", createdText(item))
        add("Provider", item.text(at: "provider"))
        add("Model", item.text(at: "model"))
        add("Model Type", item.text(at: "model_type"))
        add("Path", item.text(at: "path"))
        add("Request Type", item.text(at: "request_type"))
        addBool("Success", "success")
        addBool("Cached", "cached")
        add("Status Code", item.text(at: "status_code"))
        // The unit of `duration` is not documented, so the raw value is shown as returned.
        add("Duration", item.text(at: "duration"))
        add("Input Tokens", item.text(at: "tokens_in"))
        add("Output Tokens", item.text(at: "tokens_out"))
        add("Cost", number(at: "cost", in: item).map(costText))
        add("Custom Cost", number(at: "custom_cost", in: item).map(costText))
        add("Request Content Type", item.text(at: "request_content_type"))
        add("Response Content Type", item.text(at: "response_content_type"))
        add("Step", item.text(at: "step"))
        addBool("Collect Log Payload", "collect_log_payload")
        add("Metadata", item.text(at: "metadata"))
        return rows
    }

    // MARK: Formatting

    private static func createdText(_ item: JSONValue) -> String? {
        guard let raw = item.text(at: "created_at") else { return nil }
        guard let date = DateFormatters.parseISO8601(raw) else { return raw }
        return date.displayFormatted(date: .abbreviated, time: .shortened)
    }

    private static func number(at path: String, in item: JSONValue) -> Double? {
        guard let value = item[path], value != .null else { return nil }
        if case .number(let number) = value { return number }
        return value.stringValue.flatMap(Double.init)
    }

    /// Costs are fractions of a cent, so significant digits keep small amounts readable (`$0.0000123`).
    private static func costText(_ cost: Double) -> String {
        cost == 0 ? "$0" : String(format: "$%.6g", cost)
    }
}

/// Recent request logs for one AI Gateway.
struct AIGatewayLogsView: View {
    let accountId: String
    let gatewayId: String

    var body: some View {
        ResourceListView(spec: AIGatewayLogSpecs.logs(accountId: accountId, gatewayId: gatewayId))
    }
}
