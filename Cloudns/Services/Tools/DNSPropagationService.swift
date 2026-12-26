import Foundation

/// DNS propagation: asks the public resolvers for a record and reports which already return the
/// expected value — or, without an expected value, which agree with the majority.
protocol DNSPropagationServiceProtocol: Sendable {
    func performDNSPropagation(domain: String, type: String, expectedValue: String?) async throws -> DNSPropagationResult
}

final class DNSPropagationService: DNSPropagationServiceProtocol {
    static let shared = DNSPropagationService()

    private init() {}

    func performDNSPropagation(domain: String, type: String, expectedValue: String?) async throws -> DNSPropagationResult {
        let host = DiagnosticInput.host(from: domain)
        guard !host.isEmpty else { throw APIError.invalidURL }
        let expected = expectedValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let expectedNormalized = (expected?.isEmpty == false) ? Self.normalize(expected ?? "") : nil

        let probes = await withTaskGroup(of: (Int, DNSPropagationNode).self) { group in
            for (index, resolver) in PublicResolver.all.enumerated() {
                group.addTask {
                    do {
                        let (response, latencyMs) = try await DoHClient.query(
                            endpoint: resolver.endpoint,
                            name: host,
                            type: type
                        )
                        let records = (response.answers ?? []).map(\.data)
                        let answered = response.status == 0 && !records.isEmpty
                        return (index, DNSPropagationNode(
                            provider: resolver.name,
                            endpointHost: resolver.endpointHost,
                            resolvedRecords: records,
                            latencyMs: answered ? latencyMs : nil,
                            status: answered ? .divergent : .failed
                        ))
                    } catch {
                        return (index, DNSPropagationNode(
                            provider: resolver.name,
                            endpointHost: resolver.endpointHost
                        ))
                    }
                }
            }
            var collected: [(Int, DNSPropagationNode)] = []
            for await probe in group {
                collected.append(probe)
            }
            return collected.sorted { $0.0 < $1.0 }.map(\.1)
        }

        let consensus = expectedNormalized == nil ? Self.consensusAnswer(of: probes) : nil
        let nodes = probes.map { node -> DNSPropagationNode in
            guard node.status != .failed else { return node }
            let matched: Bool
            if let expectedNormalized {
                // Exact record match (case/trailing-dot insensitive), never a substring:
                // expecting 1.2.3.4 must not match an answer of 1.2.3.40.
                matched = node.resolvedRecords.contains { Self.normalize($0) == expectedNormalized }
            } else if let consensus {
                matched = Self.answerKey(node.resolvedRecords) == consensus
            } else {
                matched = false
            }
            return DNSPropagationNode(
                provider: node.provider,
                endpointHost: node.endpointHost,
                resolvedRecords: node.resolvedRecords,
                latencyMs: node.latencyMs,
                status: matched ? .matched : .divergent
            )
        }
        return DNSPropagationResult(nodes: nodes, expectedValue: expectedNormalized == nil ? nil : expected)
    }

    /// The answer set most resolvers return, when at least two agree; `nil` when every answer
    /// differs, so nothing is reported as propagated on a split vote.
    private static func consensusAnswer(of nodes: [DNSPropagationNode]) -> String? {
        let keys = nodes.filter { $0.status != .failed }.map { answerKey($0.resolvedRecords) }
        let counts = Dictionary(grouping: keys, by: { $0 }).mapValues(\.count)
        guard let best = counts.max(by: { $0.value < $1.value }), best.value >= 2 else { return nil }
        return best.key
    }

    private static func answerKey(_ records: [String]) -> String {
        records.map(normalize).sorted().joined(separator: "\n")
    }

    private static func normalize(_ record: String) -> String {
        var value = record.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasSuffix(".") {
            value.removeLast()
        }
        return value
    }
}
