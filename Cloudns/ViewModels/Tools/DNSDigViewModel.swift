import Combine
import Foundation

@MainActor
final class DNSDigViewModel: BaseLoadableViewModel {
    @Published var domainInput = ""
    @Published var selectedRecordType = "A"
    @Published var dnssecEnabled = false
    @Published var dnsResult: DNSLookupResult?
    @Published var benchmarkResult: DNSBenchmarkResult?
    @Published var showingRFCExport = false

    let recordTypes = ["A", "AAAA", "CNAME", "MX", "TXT", "NS", "SOA", "SRV", "CAA", "HTTPS", "PTR", "DNSKEY", "DS"]

    private let service: DNSDigServiceProtocol

    init(service: DNSDigServiceProtocol = DNSDigService.shared) {
        self.service = service
        super.init()
    }

    func queryDNS() async {
        let domain = domainInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !domain.isEmpty else { return }
        dnsResult = nil
        await executeLoadingTask {
            self.dnsResult = try await self.service.performDNSLookup(
                domain: domain,
                type: self.selectedRecordType,
                dnssec: self.dnssecEnabled
            )
        }
    }

    func runBenchmark() async {
        let domain = domainInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !domain.isEmpty else { return }
        benchmarkResult = nil
        await executeLoadingTask {
            self.benchmarkResult = try await self.service.performDNSBenchmark(
                domain: domain,
                type: self.selectedRecordType
            )
        }
    }
}
