import Foundation

// MARK: - DNS Propagation Models

/// One public resolver's answer. Resolvers are anycast services, so the node is the provider —
/// no city or region is claimed for where the answer came from.
public struct DNSPropagationNode: Identifiable, Equatable, Sendable {
    public var id: String { provider }
    public let provider: String
    public let endpointHost: String
    public let resolvedRecords: [String]
    public let latencyMs: Double?
    public let status: NodeStatus

    public enum NodeStatus: String, Sendable {
        /// Returns the expected value, or agrees with the majority of resolvers.
        case matched
        /// Answers, but with a different value than expected / than the majority.
        case divergent
        /// No usable answer (transport failure, DNS error, or empty answer).
        case failed
    }

    public init(
        provider: String,
        endpointHost: String,
        resolvedRecords: [String] = [],
        latencyMs: Double? = nil,
        status: NodeStatus = .failed
    ) {
        self.provider = provider
        self.endpointHost = endpointHost
        self.resolvedRecords = resolvedRecords
        self.latencyMs = latencyMs
        self.status = status
    }
}

public struct DNSPropagationResult: Equatable, Sendable {
    public let nodes: [DNSPropagationNode]
    public let expectedValue: String?

    public var matchedCount: Int {
        nodes.filter { $0.status == .matched }.count
    }

    public var propagationPercent: Int {
        guard !nodes.isEmpty else { return 0 }
        return Int((Double(matchedCount) / Double(nodes.count)) * 100)
    }

    public init(nodes: [DNSPropagationNode], expectedValue: String? = nil) {
        self.nodes = nodes
        self.expectedValue = expectedValue
    }
}
