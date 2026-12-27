import Foundation

struct SecurityGraphQLData: Codable, Sendable {
    let viewer: SecurityGraphQLViewer
}

struct SecurityGraphQLViewer: Codable, Sendable {
    let zones: [SecurityGraphQLZone]
}

struct SecurityGraphQLZone: Codable, Sendable {
    let firewallEventsAdaptive: [SecurityEvent]?
}

struct SecurityEvent: Codable, Identifiable, Equatable, Sendable {
    var id: String { datetime + clientIP + ruleId }

    let action: String
    let clientIP: String
    let clientCountryName: String
    let clientAsn: String?
    let datetime: String
    let source: String
    let edgeResponseStatus: Int?
    let host: String
    let ruleId: String

    enum CodingKeys: String, CodingKey {
        case action
        case clientIP
        case clientCountryName
        case clientAsn
        case datetime
        case source
        case edgeResponseStatus
        case host = "clientRequestHTTPHost"
        case ruleId
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.action = (try? container.decode(String.self, forKey: .action)) ?? ""
        self.clientIP = (try? container.decode(String.self, forKey: .clientIP)) ?? ""
        self.clientCountryName = (try? container.decode(String.self, forKey: .clientCountryName)) ?? ""

        if let asnStr = try? container.decode(String.self, forKey: .clientAsn) {
            self.clientAsn = asnStr
        } else if let asnInt = try? container.decode(Int.self, forKey: .clientAsn) {
            self.clientAsn = String(asnInt)
        } else {
            self.clientAsn = nil
        }

        self.datetime = (try? container.decode(String.self, forKey: .datetime)) ?? ""
        self.source = (try? container.decode(String.self, forKey: .source)) ?? ""
        self.edgeResponseStatus = try? container.decodeIfPresent(Int.self, forKey: .edgeResponseStatus)
        self.host = (try? container.decode(String.self, forKey: .host)) ?? ""
        self.ruleId = (try? container.decode(String.self, forKey: .ruleId)) ?? UUID().uuidString
    }
}
