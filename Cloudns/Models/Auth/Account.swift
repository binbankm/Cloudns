import Foundation

struct Account: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
}
