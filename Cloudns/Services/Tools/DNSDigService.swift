import Foundation

/// DNS lookup over 1.1.1.1 and a latency benchmark of the public resolvers.
protocol DNSDigServiceProtocol: Sendable {
    func performDNSLookup(domain: String, type: String, dnssec: Bool) async throws -> DNSLookupResult
    func performDNSBenchmark(domain: String, type: String) async throws -> DNSBenchmarkResult
}

final class DNSDigService: DNSDigServiceProtocol {
    static let shared = DNSDigService()

    private init() {}

    func performDNSLookup(domain: String, type: String, dnssec: Bool) async throws -> DNSLookupResult {
        let host = DiagnosticInput.host(from: domain)
        guard !host.isEmpty else { throw APIError.invalidURL }
        let (response, latencyMs) = try await DoHClient.query(
            endpoint: "https://1.1.1.1/dns-query",
            name: host,
            type: type,
            dnssec: dnssec
        )
        let answers = (response.answers ?? []).map { answer in
            DNSAnswerItem(
                name: answer.name,
                typeName: DoHClient.typeName(answer.type),
                ttl: answer.ttl,
                data: answer.data
            )
        }
        let rawRFC = answers.map { answer in
            let name = answer.name.hasSuffix(".") ? answer.name : answer.name + "."
            return "\(name)\t\(answer.ttl)\tIN\t\(answer.typeName)\t\(answer.data)"
        }.joined(separator: "\n")
        return DNSLookupResult(
            status: response.status,
            answers: answers,
            latencyMs: latencyMs,
            isDNSSECValidated: response.authenticatedData ?? false,
            rawResponseRFC: rawRFC
        )
    }

    func performDNSBenchmark(domain: String, type: String) async throws -> DNSBenchmarkResult {
        let host = DiagnosticInput.host(from: domain)
        guard !host.isEmpty else { throw APIError.invalidURL }

        let items = await withTaskGroup(of: (Int, DNSBenchmarkItem).self) { group in
            for (index, resolver) in PublicResolver.all.enumerated() {
                group.addTask {
                    do {
                        let (response, latencyMs) = try await DoHClient.query(
                            endpoint: resolver.endpoint,
                            name: host,
                            type: type
                        )
                        // A DNS-level error is a failed probe, not a fast answer.
                        guard response.status == 0 else {
                            return (index, DNSBenchmarkItem(resolverName: resolver.name, resolverIP: resolver.ip))
                        }
                        return (index, DNSBenchmarkItem(
                            resolverName: resolver.name,
                            resolverIP: resolver.ip,
                            latencyMs: latencyMs,
                            resolvedRecords: (response.answers ?? []).map(\.data)
                        ))
                    } catch {
                        return (index, DNSBenchmarkItem(resolverName: resolver.name, resolverIP: resolver.ip))
                    }
                }
            }
            var collected: [(Int, DNSBenchmarkItem)] = []
            for await item in group {
                collected.append(item)
            }
            return collected
        }

        // Fastest first; failures keep catalog order at the end.
        let sorted = items.sorted { lhs, rhs in
            switch (lhs.1.latencyMs, rhs.1.latencyMs) {
            case let (left?, right?): return left < right
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return lhs.0 < rhs.0
            }
        }.map(\.1)
        return DNSBenchmarkResult(items: sorted)
    }
}
